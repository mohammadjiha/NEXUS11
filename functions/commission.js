// Cloud Functions: commission. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const {
  JOD_TO_USD,
  _assertCanManageGym,
  getStripe,
} = require("./shared");


function getCommissionRate(months) {
  if (months >= 6) return 0.03;
  if (months >= 3) return 0.05;
  return 0.07;
}

function calcCommission(monthlyPrice, months) {
  const rate = getCommissionRate(months);
  const subscriptionTotal = monthlyPrice * months;
  const commissionJod = Math.round(subscriptionTotal * rate * 1000) / 1000;
  const commissionUsdCents = Math.round(commissionJod * JOD_TO_USD * 100);
  return { rate, subscriptionTotal, commissionJod, commissionUsdCents };
}

// ─── Commission / credit auth guard ───────────────────────────────────────────
// SECURITY: every commission/credit function below moves money or grants
// credit, so each one must (1) require a real signed-in caller, and
// (2) only ever act on the CALLER'S OWN uid — never an arbitrary userUid
// supplied in the request body. The Dart client already always sends its own
// uid (see commission_service.dart), so this is a pure tightening with zero
// effect on legitimate use.
function _assertOwnUid(context, userUid) {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  if (!userUid || userUid !== context.auth.uid) {
    throw new functions.https.HttpsError(
      "permission-denied",
      "You may only act on your own account."
    );
  }
}

// ─── Credit: read and spend in one transaction ────────────────────────────────
// The balance used to be read, decided on, and decremented in three separate
// steps, so two payments at once both saw the same credit and both spent it.
// Everything that decides on the balance now happens inside one transaction,
// and the balance never goes below zero.

function _invoiceNumber(now = new Date()) {
  return `INV-${now.getFullYear()}${String(now.getMonth() + 1).padStart(2, "0")}` +
    `${String(now.getDate()).padStart(2, "0")}-${Math.floor(Math.random() * 90000 + 10000)}`;
}

async function _payerInfo(db, uid, gymId) {
  let paidByRole = "admin";
  let paidByName = "";
  let gymName = "";
  try {
    const u = await db.collection("users").doc(uid).get();
    if (u.exists) {
      const ud = u.data();
      paidByRole = ud.role || "admin";
      paidByName = `${ud.firstName || ""} ${ud.lastName || ""}`.trim() || ud.email || "";
    }
  } catch (_) {}
  if (gymId) {
    try {
      const g = await db.collection("gyms").doc(gymId).get();
      if (g.exists) gymName = g.data().gymName || g.data().name || "";
    } catch (_) {}
  }
  return { paidByRole, paidByName, gymName };
}

/**
 * Decides, inside one transaction, how much of [commissionJod] the caller's
 * credit covers. When it covers all of it (Stripe can't charge the rest),
 * the credit is spent and the paid_by_credit invoice is written in the same
 * transaction, from server numbers only. Otherwise nothing is spent yet: the
 * credit shown is reserved in the PaymentIntent and spent on verification.
 */
async function _settleWithCredit(db, uid, commissionJod, invoiceFields) {
  const userRef = db.collection("users").doc(uid);
  const info = await _payerInfo(db, uid, invoiceFields.gymId);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(userRef);
    const credit = Math.max(0, Number((snap.exists && snap.data().commissionCredit) || 0));
    const creditToUse = Math.round(Math.min(credit, commissionJod) * 1000) / 1000;
    const remainingJod = Math.max(0, commissionJod - creditToUse);
    const remainingUsdCents = Math.round(remainingJod * JOD_TO_USD * 100);
    const covered = remainingJod <= 0 || remainingUsdCents < 50;
    if (!covered) return { covered, creditToUse, remainingJod, remainingUsdCents };

    let invoiceNumber = null;
    if (creditToUse > 0) {
      tx.update(userRef, { commissionCredit: FieldValue.increment(-creditToUse) });
    }
    invoiceNumber = _invoiceNumber();
    const invoice = {
      invoiceNumber,
      paymentIntentId: "CREDIT",
      stripeAmount: 0,
      currency: "credit",
      paidByUid: uid,
      paidByRole: info.paidByRole,
      paidByName: info.paidByName,
      gymName: info.gymName,
      ...invoiceFields,
      commissionJod,
      creditUsed: creditToUse,
      status: "paid_by_credit",
      createdAt: new Date(),
    };
    tx.set(userRef.collection("commissionInvoices").doc(), invoice);
    if (invoiceFields.gymId) {
      tx.set(db.collection("gyms").doc(invoiceFields.gymId).collection("commissionInvoices").doc(), invoice);
    }
    tx.set(db.collection("commissionInvoices").doc(), invoice);
    return { covered, creditToUse, remainingJod, remainingUsdCents, invoiceNumber };
  });
}

// ─── _invoiceFields ───────────────────────────────────────────────────────────
// The invoice's money fields come from the PaymentIntent's metadata, which the
// server wrote when it priced the payment. The request's own values are only
// a fallback for fields the metadata does not carry (a bulk payment has no
// single player name), so a client cannot relabel what it paid for or skip
// the credit it used.
function _invoiceFields(meta, req) {
  const m = meta || {};
  const r = req || {};
  const has = (k) => m[k] !== undefined && m[k] !== null && m[k] !== "";
  const num = (k, fallback) => (has(k) ? Number(m[k]) || 0 : Number(fallback) || 0);
  const commissionKey = has("commissionJod") ? "commissionJod" : "totalCommissionJod";
  return {
    playerName: has("playerName") ? String(m.playerName) : String(r.playerName || ""),
    operationType: has("operationType") ? String(m.operationType) : String(r.operationType || ""),
    months: num("months", r.months),
    monthlyPrice: num("monthlyPrice", r.monthlyPrice),
    rate: num("rate", r.rate),
    commissionJod: num(commissionKey, r.commissionJod),
    // Never from the request: the server decided how much credit to apply.
    creditUsed: Math.max(0, has("creditUsed") ? Number(m.creditUsed) || 0 : 0),
  };
}

// ─── createCommissionPayment ──────────────────────────────────────────────────
// Checks user credit first, charges only the remainder via Stripe.
exports.createCommissionPayment = functions
  .runWith({ timeoutSeconds: 30, secrets: ["STRIPE_SECRET_KEY"] })
  .https.onCall(async (data, context) => {
    const { monthlyPrice, months, gymId, playerName, operationType, userUid } = data;

    if (!monthlyPrice || !months || !gymId || !userUid) {
      throw new functions.https.HttpsError("invalid-argument", "Missing required fields");
    }

    _assertOwnUid(context, userUid);
    await _assertCanManageGym(getFirestore(), context.auth.uid, gymId);

    const { rate, subscriptionTotal, commissionJod, commissionUsdCents } =
      calcCommission(Number(monthlyPrice), Number(months));

    const db = getFirestore();
    const settled = await _settleWithCredit(db, userUid, commissionJod, {
      gymId,
      playerName: playerName || "",
      operationType: operationType || "",
      months: Number(months) || 0,
      monthlyPrice: Number(monthlyPrice) || 0,
      rate,
    });
    const { creditToUse, remainingJod, remainingUsdCents } = settled;

    // Credit covered it: already spent and invoiced, in one transaction.
    if (settled.covered) {
      return {
        fullyPaidByCredit: true,
        creditUsed: creditToUse,
        commissionJod,
        subscriptionTotal,
        rate,
        clientSecret: null,
        paymentIntentId: null,
        invoiceNumber: settled.invoiceNumber,
      };
    }

    // Create Stripe PaymentIntent for remaining amount
    // Floor at 100 cents (not 50) — this Stripe account settles in EUR, and
    // Stripe checks the EUR-converted minimum too. $0.50 ≈ €0.44, which is
    // below Stripe's ~€0.50 floor and gets rejected as "amount_too_small"
    // even though it clears the USD floor. 100 cents leaves enough buffer.
    const chargeAmount = Math.max(remainingUsdCents, 100);
    const paymentIntent = await getStripe().paymentIntents.create({
      amount: chargeAmount,
      currency: "usd",
      metadata: {
        gymId,
        userUid,
        playerName: playerName || "",
        operationType: operationType || "add_player",
        months: String(months),
        monthlyPrice: String(monthlyPrice),
        commissionJod: String(commissionJod),
        creditUsed: String(creditToUse),
        rate: String(rate),
      },
      description: `NEXUS - ${operationType} - ${playerName || ""}`,
    });

    return {
      fullyPaidByCredit: false,
      clientSecret: paymentIntent.client_secret,
      paymentIntentId: paymentIntent.id,
      commissionJod,
      remainingJod,
      creditUsed: creditToUse,
      commissionUsdCents: chargeAmount,
      subscriptionTotal,
      rate,
    };
  });

// ─── verifyCommissionPayment ──────────────────────────────────────────────────
// Verifies Stripe payment, deducts credit, and saves invoice to Firestore.
exports.verifyCommissionPayment = functions
  .runWith({ timeoutSeconds: 30, secrets: ["STRIPE_SECRET_KEY"] })
  .https.onCall(async (data, context) => {
    const {
      paymentIntentId, userUid, creditUsed,
      // Invoice fields (optional — auto-fetched from Firestore if missing)
      gymId, gymName: gymNameArg, playerName, operationType,
      months, monthlyPrice, rate, commissionJod,
    } = data;

    if (!paymentIntentId) {
      throw new functions.https.HttpsError("invalid-argument", "Missing paymentIntentId");
    }
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    if (userUid && userUid !== context.auth.uid) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "You may only act on your own account."
      );
    }

    const paymentIntent = await getStripe().paymentIntents.retrieve(paymentIntentId);

    if (paymentIntent.status !== "succeeded") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `Payment not completed. Status: ${paymentIntent.status}`
      );
    }

    const db = getFirestore();
    const meta = paymentIntent.metadata || {};

    // The PaymentIntent must be one this same person started: its metadata
    // was written by createCommissionPayment / createBulkCommissionPayment on
    // the server, so it is the source of truth — not the request.
    if (meta.userUid && meta.userUid !== context.auth.uid) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "This payment belongs to another account."
      );
    }

    // Auto-fetch user info (role + name)
    const payerUid = meta.userUid || userUid || context.auth.uid;
    let paidByRole = 'admin';
    let paidByName = '';
    try {
      const userDoc = await db.collection("users").doc(payerUid).get();
      if (userDoc.exists) {
        const ud = userDoc.data();
        paidByRole = ud.role || 'admin';
        paidByName = `${ud.firstName || ''} ${ud.lastName || ''}`.trim() || ud.email || '';
      }
    } catch (_) {}

    // Auto-fetch gym name
    const resolvedGymId = meta.gymId || gymId || '';
    if (resolvedGymId) {
      await _assertCanManageGym(db, context.auth.uid, resolvedGymId);
    }
    let gymName = gymNameArg || '';
    if (!gymName && resolvedGymId) {
      try {
        const gymDoc = await db.collection("gyms").doc(resolvedGymId).get();
        if (gymDoc.exists) {
          const gd = gymDoc.data();
          gymName = gd.gymName || gd.name || '';
        }
      } catch (_) {}
    }

    const f = _invoiceFields(meta, {
      playerName, operationType, months, monthlyPrice, rate, commissionJod, creditUsed,
    });

    // ── Save invoice to Firestore ──────────────────────────────────────────
    const now = new Date();
    const invoiceNum = `INV-${now.getFullYear()}${String(now.getMonth()+1).padStart(2,'0')}${String(now.getDate()).padStart(2,'0')}-${Math.floor(Math.random()*90000+10000)}`;

    const invoice = {
      invoiceNumber: invoiceNum,
      paymentIntentId: paymentIntentId,
      stripeAmount: paymentIntent.amount,
      currency: paymentIntent.currency,
      paidByUid: payerUid,
      paidByRole,
      paidByName,
      gymId: resolvedGymId,
      gymName,
      playerName: f.playerName,
      operationType: f.operationType,
      months: f.months,
      monthlyPrice: f.monthlyPrice,
      rate: f.rate,
      commissionJod: f.commissionJod,
      creditUsed: f.creditUsed,
      status: 'paid',
      createdAt: now,
    };

    // One payment, one invoice, one credit deduction. The marker, the credit
    // and every invoice copy are written in a single transaction, so calling
    // this twice for the same payment (a retry, a double tap, a replay) can
    // neither duplicate the invoice nor take the credit twice.
    const marker = db.collection("processedPayments").doc(paymentIntentId);
    const result = await db.runTransaction(async (tx) => {
      const done = await tx.get(marker);
      if (done.exists) {
        return { verified: true, invoiceNumber: done.data().invoiceNumber || "", duplicate: true };
      }
      // Spend what the server reserved, but never more than the balance
      // holds now: another payment may have used the credit since.
      const payerRef = db.collection("users").doc(payerUid);
      const payer = await tx.get(payerRef);
      const balance = Math.max(0, Number((payer.exists && payer.data().commissionCredit) || 0));
      const use = Math.round(Math.min(balance, f.creditUsed) * 1000) / 1000;
      invoice.creditUsed = use;

      if (use > 0) {
        tx.update(payerRef, { commissionCredit: FieldValue.increment(-use) });
      }
      tx.create(marker, {
        invoiceNumber: invoiceNum,
        uid: payerUid,
        amount: paymentIntent.amount,
        createdAt: FieldValue.serverTimestamp(),
      });

      tx.set(db.collection("users").doc(payerUid).collection("commissionInvoices").doc(), invoice);
      if (resolvedGymId) {
        tx.set(db.collection("gyms").doc(resolvedGymId).collection("commissionInvoices").doc(), invoice);
      }
      tx.set(db.collection("commissionInvoices").doc(), invoice);
      return null;
    });
    if (result) return result;

    return { verified: true, invoiceNumber: invoiceNum };
  });

// ─── saveCreditInvoice ────────────────────────────────────────────────────────
// Kept so older app builds don't error, but it writes nothing any more: the
// paid_by_credit invoice is written by createCommissionPayment /
// createBulkCommissionPayment in the same transaction that spends the credit.
// It used to write an invoice from the caller's own numbers, with no credit
// checked or spent.
exports.saveCreditInvoice = functions
  .runWith({ timeoutSeconds: 10 })
  .https.onCall(async (data, context) => {
    _assertOwnUid(context, data && data.userUid);
    return { invoiceNumber: null, savedByServer: true };
  });

// ─── addCommissionCredit ──────────────────────────────────────────────────────
// Credits back the unused part of the commission paid on a player who is
// being deleted. The amount is computed here from the player's own record
// (commissionPaid and the subscription dates, which staff cannot write), and
// it is granted once per player. The caller's own number is ignored: it used
// to be taken as is, so any staff member could mint unlimited credit.
function _toDate(v) {
  if (!v) return null;
  if (typeof v.toDate === "function") return v.toDate();
  const d = new Date(v);
  return isNaN(d.getTime()) ? null : d;
}

function calcDeleteCredit(commissionPaid, start, end, now) {
  const day = 24 * 60 * 60 * 1000;
  const paid = Number(commissionPaid) || 0;
  if (paid <= 0 || !start || !end) return 0;
  const totalDays = Math.floor((end - start) / day);
  if (totalDays <= 0) return 0;
  const usedDays = Math.min(Math.max(Math.floor((now - start) / day), 0), totalDays);
  const refund = paid - paid * (usedDays / totalDays);
  return Math.max(0, Math.round(refund * 1000) / 1000);
}

exports.addCommissionCredit = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    const { userUid, reason } = data || {};
    if (!userUid) {
      throw new functions.https.HttpsError("invalid-argument", "Missing required fields");
    }
    _assertOwnUid(context, userUid);
    // Older apps send only reason "player_deleted:<uid>".
    let playerUid = String((data && data.playerUid) || "");
    const m = String(reason || "").match(/^player_deleted:([A-Za-z0-9_-]{1,128})$/);
    if (!playerUid && m) playerUid = m[1];
    if (!/^[A-Za-z0-9_-]{1,128}$/.test(playerUid)) {
      throw new functions.https.HttpsError("invalid-argument", "playerUid required");
    }

    const db = getFirestore();
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const caller = callerDoc.exists ? callerDoc.data() : {};
    const callerRole = String(caller.role || "").toLowerCase();
    if (!["owner", "admin"].includes(callerRole) || !caller.gymId) {
      throw new functions.https.HttpsError("permission-denied", "Not allowed");
    }

    const playerRef = db.collection("users").doc(playerUid);
    const userRef = db.collection("users").doc(userUid);
    const credited = await db.runTransaction(async (tx) => {
      const ps = await tx.get(playerRef);
      if (!ps.exists) {
        throw new functions.https.HttpsError("not-found", "Player not found");
      }
      const p = ps.data();
      if (p.gymId !== caller.gymId || String(p.role || "").toLowerCase() !== "player") {
        throw new functions.https.HttpsError("permission-denied", "Not your gym's player");
      }
      if (p.commissionCreditGrantedAt) return 0;
      const amount = calcDeleteCredit(p.commissionPaid,
        _toDate(p.subscriptionStart), _toDate(p.subscriptionEnd), new Date());
      tx.update(playerRef, { commissionCreditGrantedAt: new Date() });
      if (amount > 0) {
        tx.update(userRef, { commissionCredit: FieldValue.increment(amount) });
        tx.set(userRef.collection("creditHistory").doc(), {
          amount,
          reason: `player_deleted:${playerUid}`,
          timestamp: new Date(),
        });
      }
      return amount;
    });

    return { success: true, creditAdded: credited };
  });

// ─── createBulkCommissionPayment ─────────────────────────────────────────────
// For bulk player import — calculates total commission for all players.
exports.createBulkCommissionPayment = functions
  .runWith({ timeoutSeconds: 60, secrets: ["STRIPE_SECRET_KEY"] })
  .https.onCall(async (data, context) => {
    const { players, gymId, userUid } = data;
    // players: [{monthlyPrice, months, playerName}]

    if (!players || !players.length || !gymId || !userUid) {
      throw new functions.https.HttpsError("invalid-argument", "Missing required fields");
    }

    _assertOwnUid(context, userUid);
    await _assertCanManageGym(getFirestore(), context.auth.uid, gymId);

    // Calculate total commission
    let totalCommissionJod = 0;
    const breakdown = players.map((p) => {
      const { rate, commissionJod } = calcCommission(
        Number(p.monthlyPrice),
        Number(p.months)
      );
      totalCommissionJod += commissionJod;
      return { playerName: p.playerName, commissionJod, rate };
    });
    totalCommissionJod = Math.round(totalCommissionJod * 1000) / 1000;

    const db = getFirestore();
    const settled = await _settleWithCredit(db, userUid, totalCommissionJod, {
      gymId,
      playerName: `Bulk Import (${players.length} players)`,
      operationType: "bulk_import",
      months: 0,
      monthlyPrice: 0,
      rate: 0,
    });
    const { creditToUse, remainingJod, remainingUsdCents } = settled;

    if (settled.covered) {
      return {
        fullyPaidByCredit: true,
        creditUsed: creditToUse,
        totalCommissionJod,
        breakdown,
        clientSecret: null,
        paymentIntentId: null,
        invoiceNumber: settled.invoiceNumber,
      };
    }

    // Floor at 100 cents, not 50 — see createBulkCommissionPayment comment
    // above for why (EUR-settlement minimum, not just the USD minimum).
    const chargeAmount = Math.max(remainingUsdCents, 100);
    const paymentIntent = await getStripe().paymentIntents.create({
      amount: chargeAmount,
      currency: "usd",
      metadata: {
        gymId,
        userUid,
        operationType: "bulk_import",
        playerCount: String(players.length),
        totalCommissionJod: String(totalCommissionJod),
        creditUsed: String(creditToUse),
      },
      description: `NEXUS - Bulk import ${players.length} players`,
    });

    return {
      fullyPaidByCredit: false,
      clientSecret: paymentIntent.client_secret,
      paymentIntentId: paymentIntent.id,
      totalCommissionJod,
      remainingJod,
      creditUsed: creditToUse,
      breakdown,
    };
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    getCommissionRate,
    calcCommission,
    calcDeleteCredit,
    _assertOwnUid,
    _invoiceFields,
  },
});
