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
    const meta0 = paymentIntent.metadata || {};
    if (meta0.userUid && meta0.userUid !== context.auth.uid) {
      throw new functions.https.HttpsError("permission-denied", "This payment does not belong to you");
    }

    // One verification per PaymentIntent: the reserved credit is spent and
    // the invoice written once, however often the app retries. The amount
    // is the one the server reserved in the PaymentIntent, never the
    // caller's number, and never more than the balance holds now.
    const payerUid = context.auth.uid;
    const markerRef = db.collection("commissionPayments").doc(paymentIntentId);
    const reserved = Math.max(0, Number(meta0.creditUsed) || 0);
    const spent = await db.runTransaction(async (tx) => {
      const marker = await tx.get(markerRef);
      if (marker.exists) return null;
      const userRef = db.collection("users").doc(payerUid);
      const u = await tx.get(userRef);
      const balance = Math.max(0, Number((u.exists && u.data().commissionCredit) || 0));
      const use = Math.round(Math.min(balance, reserved) * 1000) / 1000;
      if (use > 0) tx.update(userRef, { commissionCredit: FieldValue.increment(-use) });
      tx.create(markerRef, { uid: payerUid, creditUsed: use, createdAt: new Date() });
      return use;
    });
    if (spent === null) {
      return { verified: true, alreadyProcessed: true };
    }

    // Auto-fetch user info (role + name)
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
    const resolvedGymId = gymId || (paymentIntent.metadata && paymentIntent.metadata.gymId) || '';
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

    // Fallback invoice fields from PaymentIntent metadata if not provided
    const meta = paymentIntent.metadata || {};
    const resolvedPlayerName = playerName || meta.playerName || '';
    const resolvedOperation = operationType || meta.operationType || '';
    const resolvedMonths = Number(months) || Number(meta.months) || 0;
    const resolvedMonthlyPrice = Number(monthlyPrice) || Number(meta.monthlyPrice) || 0;
    const resolvedRate = Number(rate) || Number(meta.rate) || 0;
    const resolvedCommissionJod = Number(commissionJod) || Number(meta.commissionJod) || 0;
    const resolvedCreditUsed = spent;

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
      playerName: resolvedPlayerName,
      operationType: resolvedOperation,
      months: resolvedMonths,
      monthlyPrice: resolvedMonthlyPrice,
      rate: resolvedRate,
      commissionJod: resolvedCommissionJod,
      creditUsed: resolvedCreditUsed,
      status: 'paid',
      createdAt: now,
    };

    await db.collection("users").doc(payerUid)
      .collection("commissionInvoices").add(invoice);
    if (resolvedGymId) {
      await db.collection("gyms").doc(resolvedGymId)
        .collection("commissionInvoices").add(invoice);
    }
    await db.collection("commissionInvoices").add(invoice);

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
  },
});
