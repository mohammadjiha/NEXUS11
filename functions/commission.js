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

    // Check user's credit balance
    const db = getFirestore();
    const userDoc = await db.collection("users").doc(userUid).get();
    const currentCredit = userDoc.exists
      ? (userDoc.data().commissionCredit || 0)
      : 0;

    const creditToUse = Math.min(currentCredit, commissionJod);
    const remainingJod = Math.max(0, commissionJod - creditToUse);
    const remainingUsdCents = Math.round(remainingJod * JOD_TO_USD * 100);

    // If credit covers full commission, deduct and return without Stripe
    if (remainingJod <= 0 || remainingUsdCents < 50) {
      if (creditToUse > 0) {
        await db.collection("users").doc(userUid).update({
          commissionCredit: FieldValue.increment(-creditToUse),
        });
      }
      return {
        fullyPaidByCredit: true,
        creditUsed: creditToUse,
        commissionJod,
        subscriptionTotal,
        rate,
        clientSecret: null,
        paymentIntentId: null,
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
      tx.create(marker, {
        invoiceNumber: invoiceNum,
        uid: payerUid,
        amount: paymentIntent.amount,
        createdAt: FieldValue.serverTimestamp(),
      });
      if (f.creditUsed > 0) {
        tx.update(db.collection("users").doc(payerUid), {
          commissionCredit: FieldValue.increment(-f.creditUsed),
        });
      }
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
// Called when payment is fully covered by credit (no Stripe charge).
exports.saveCreditInvoice = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    const {
      userUid, gymId, gymName: gymNameArg, playerName, operationType,
      months, monthlyPrice, rate, commissionJod, creditUsed,
    } = data;

    _assertOwnUid(context, userUid);
    const db = getFirestore();
    if (gymId) {
      await _assertCanManageGym(db, context.auth.uid, gymId);
    }

    // Auto-fetch user info
    let paidByRole = 'admin';
    let paidByName = '';
    if (userUid) {
      try {
        const userDoc = await db.collection("users").doc(userUid).get();
        if (userDoc.exists) {
          const ud = userDoc.data();
          paidByRole = ud.role || 'admin';
          paidByName = `${ud.firstName || ''} ${ud.lastName || ''}`.trim() || ud.email || '';
        }
      } catch (_) {}
    }

    // Auto-fetch gym name
    let gymName = gymNameArg || '';
    if (!gymName && gymId) {
      try {
        const gymDoc = await db.collection("gyms").doc(gymId).get();
        if (gymDoc.exists) {
          const gd = gymDoc.data();
          gymName = gd.gymName || gd.name || '';
        }
      } catch (_) {}
    }

    const now = new Date();
    const invoiceNum = `INV-${now.getFullYear()}${String(now.getMonth()+1).padStart(2,'0')}${String(now.getDate()).padStart(2,'0')}-${Math.floor(Math.random()*90000+10000)}`;

    const invoice = {
      invoiceNumber: invoiceNum,
      paymentIntentId: 'CREDIT',
      stripeAmount: 0,
      currency: 'credit',
      paidByUid: userUid || '',
      paidByRole,
      paidByName,
      gymId: gymId || '',
      gymName,
      playerName: playerName || '',
      operationType: operationType || '',
      months: Number(months) || 0,
      monthlyPrice: Number(monthlyPrice) || 0,
      rate: Number(rate) || 0,
      commissionJod: Number(commissionJod) || 0,
      creditUsed: Number(creditUsed) || 0,
      status: 'paid_by_credit',
      createdAt: now,
    };

    if (userUid) {
      await db.collection("users").doc(userUid)
        .collection("commissionInvoices").add(invoice);
    }
    if (gymId) {
      await db.collection("gyms").doc(gymId)
        .collection("commissionInvoices").add(invoice);
    }
    await db.collection("commissionInvoices").add(invoice);

    return { invoiceNumber: invoiceNum };
  });

// ─── addCommissionCredit ──────────────────────────────────────────────────────
// Adds credit to a user's account (called when player is deleted).
exports.addCommissionCredit = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    const { userUid, creditAmount, reason } = data;

    if (!userUid || !creditAmount) {
      throw new functions.https.HttpsError("invalid-argument", "Missing required fields");
    }
    if (Number(creditAmount) <= 0) {
      throw new functions.https.HttpsError("invalid-argument", "creditAmount must be positive");
    }
    _assertOwnUid(context, userUid);

    const db = getFirestore();
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const callerRole = (callerDoc.exists ? (callerDoc.data().role || "") : "").toLowerCase();
    if (!callerRole || callerRole === "player") {
      throw new functions.https.HttpsError("permission-denied", "Not allowed");
    }

    await db.collection("users").doc(userUid).update({
      commissionCredit: FieldValue.increment(Number(creditAmount)),
    });

    // Log the credit transaction
    await db.collection("users").doc(userUid)
      .collection("creditHistory").add({
        amount: Number(creditAmount),
        reason: reason || "player_deleted",
        timestamp: new Date(),
      });

    return { success: true, creditAdded: creditAmount };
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

    // Check user's credit
    const db = getFirestore();
    const userDoc = await db.collection("users").doc(userUid).get();
    const currentCredit = userDoc.exists
      ? (userDoc.data().commissionCredit || 0)
      : 0;

    const creditToUse = Math.min(currentCredit, totalCommissionJod);
    const remainingJod = Math.max(0, totalCommissionJod - creditToUse);
    const remainingUsdCents = Math.round(remainingJod * JOD_TO_USD * 100);

    if (remainingJod <= 0 || remainingUsdCents < 50) {
      if (creditToUse > 0) {
        await db.collection("users").doc(userUid).update({
          commissionCredit: FieldValue.increment(-creditToUse),
        });
      }
      return {
        fullyPaidByCredit: true,
        creditUsed: creditToUse,
        totalCommissionJod,
        breakdown,
        clientSecret: null,
        paymentIntentId: null,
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
    _assertOwnUid,
    _invoiceFields,
  },
});
