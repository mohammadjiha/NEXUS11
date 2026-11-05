const functions = require("firebase-functions");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");
const admin = require("firebase-admin");

initializeApp();

// Lazy Stripe init — avoids crash during Firebase CLI local analysis
// when env vars aren't loaded yet. The package itself is required here too,
// not at the top: loading it cost ~0.46 s of the CLI's 10-second discovery
// window on every deploy, for the four payment functions that use it.
let _stripe = null;
function getStripe() {
  if (!_stripe) {
    const Stripe = require("stripe");
    _stripe = new Stripe(process.env.STRIPE_SECRET_KEY);
  }
  return _stripe;
}
const JOD_TO_USD = 1.41;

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

    // Deduct credit that was used alongside this payment
    if (userUid && creditUsed && Number(creditUsed) > 0) {
      await db.collection("users").doc(userUid).update({
        commissionCredit: FieldValue.increment(-Number(creditUsed)),
      });
    }

    // Auto-fetch user info (role + name)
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
    const resolvedCreditUsed = Number(creditUsed) || Number(meta.creditUsed) || 0;

    // ── Save invoice to Firestore ──────────────────────────────────────────
    const now = new Date();
    const invoiceNum = `INV-${now.getFullYear()}${String(now.getMonth()+1).padStart(2,'0')}${String(now.getDate()).padStart(2,'0')}-${Math.floor(Math.random()*90000+10000)}`;

    const invoice = {
      invoiceNumber: invoiceNum,
      paymentIntentId: paymentIntentId,
      stripeAmount: paymentIntent.amount,
      currency: paymentIntent.currency,
      paidByUid: userUid || '',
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

    if (userUid) {
      await db.collection("users").doc(userUid)
        .collection("commissionInvoices").add(invoice);
    }
    if (resolvedGymId) {
      await db.collection("gyms").doc(resolvedGymId)
        .collection("commissionInvoices").add(invoice);
    }
    await db.collection("commissionInvoices").add(invoice);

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

// ─── Nexus Shop ────────────────────────────────────────────────────────────
// Central product catalog (Super Admin managed) with home-delivery
// fulfillment (no gym pickup) — buyer supplies a delivery address + phone
// at checkout, and Super Admin handles delivery + status updates from the
// web panel. Mirrors the commission-payment pattern above: create a
// PaymentIntent server-side (never trust a client-supplied price), then
// verify + fulfill (decrement stock, write the order) only after Stripe
// confirms the charge actually succeeded.

// ─── createShopPayment ────────────────────────────────────────────────────────
// Creates a Stripe PaymentIntent for a product purchase. Price and stock are
// read from Firestore server-side — the client only picks productId/quantity
// and supplies where + how to reach them for delivery.
exports.createShopPayment = functions
  .runWith({ timeoutSeconds: 30, secrets: ["STRIPE_SECRET_KEY"] })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const { productId } = data;
    const deliveryAddress = String(data.deliveryAddress || "").trim();
    const deliveryPhone = String(data.deliveryPhone || "").trim();
    const quantity = Math.max(1, Math.floor(Number(data.quantity) || 1));
    if (!productId) {
      throw new functions.https.HttpsError("invalid-argument", "Missing productId");
    }
    if (!deliveryAddress || !deliveryPhone) {
      throw new functions.https.HttpsError("invalid-argument", "Missing deliveryAddress or deliveryPhone");
    }

    const db = getFirestore();
    const productSnap = await db.collection("shopProducts").doc(productId).get();
    if (!productSnap.exists) {
      throw new functions.https.HttpsError("not-found", "Product not found");
    }
    const product = productSnap.data();
    if (product.isActive === false) {
      throw new functions.https.HttpsError("failed-precondition", "This product is no longer available");
    }
    if ((Number(product.stock) || 0) < quantity) {
      throw new functions.https.HttpsError("failed-precondition", "Not enough stock available");
    }

    const basePrice = Number(product.price) || 0;
    const discountPercent = Math.min(100, Math.max(0, Number(product.discountPercent) || 0));
    const unitPrice = Math.round(basePrice * (1 - discountPercent / 100) * 1000) / 1000;
    const totalAmount = Math.round(unitPrice * quantity * 1000) / 1000;
    // Floor at 100 cents, not 50 — this Stripe account settles in EUR, and
    // Stripe rejects amounts whose EUR-converted value falls under its own
    // minimum (~€0.50) even when the USD amount itself clears $0.50. 100
    // cents leaves enough buffer against exchange-rate movement.
    const usdCents = Math.max(100, Math.round(totalAmount * JOD_TO_USD * 100));

    const userDoc = await db.collection("users").doc(context.auth.uid).get();
    const userData = userDoc.exists ? userDoc.data() : {};
    const buyerName = `${userData.firstName || ""} ${userData.lastName || ""}`.trim();
    // Buyer's own gym, kept purely for informational/reporting purposes —
    // no longer used to route or gate fulfillment (that's delivery now).
    const buyerGymId = userData.gymId || "";

    const paymentIntent = await getStripe().paymentIntents.create({
      amount: usdCents,
      currency: "usd",
      metadata: {
        type: "shop_order",
        uid: context.auth.uid,
        productId,
        productName: product.name || "",
        productImage: (product.images && product.images[0]) || "",
        quantity: String(quantity),
        unitPrice: String(unitPrice),
        totalAmount: String(totalAmount),
        gymId: buyerGymId,
        buyerName,
        deliveryAddress,
        deliveryPhone,
      },
      description: `NEXUS Shop - ${product.name || productId} x${quantity}`,
    });

    return {
      clientSecret: paymentIntent.client_secret,
      paymentIntentId: paymentIntent.id,
      unitPrice,
      totalAmount,
      quantity,
    };
  });

// ─── verifyShopPayment ─────────────────────────────────────────────────────────
// Confirms the PaymentIntent actually succeeded, then atomically decrements
// stock and writes the order — inside a transaction so two simultaneous
// buyers can never both take the last unit.
exports.verifyShopPayment = functions
  .runWith({ timeoutSeconds: 30, secrets: ["STRIPE_SECRET_KEY"] })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const { paymentIntentId } = data;
    if (!paymentIntentId) {
      throw new functions.https.HttpsError("invalid-argument", "Missing paymentIntentId");
    }

    const paymentIntent = await getStripe().paymentIntents.retrieve(paymentIntentId);
    if (paymentIntent.status !== "succeeded") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `Payment not completed. Status: ${paymentIntent.status}`
      );
    }
    const meta = paymentIntent.metadata || {};
    if (meta.type !== "shop_order" || meta.uid !== context.auth.uid) {
      throw new functions.https.HttpsError("permission-denied", "This payment does not belong to you");
    }

    const db = getFirestore();

    // Idempotency guard — if this PaymentIntent was already turned into an
    // order (e.g. the client retried verifyShopPayment after a dropped
    // response), don't decrement stock a second time.
    const existing = await db.collection("shopOrders")
      .where("paymentIntentId", "==", paymentIntentId).limit(1).get();
    if (!existing.empty) {
      return { verified: true, orderId: existing.docs[0].id, alreadyProcessed: true };
    }

    const productId = meta.productId;
    const quantity = Number(meta.quantity) || 1;
    const productRef = db.collection("shopProducts").doc(productId);
    const orderRef = db.collection("shopOrders").doc();

    await db.runTransaction(async (tx) => {
      const productSnap = await tx.get(productRef);
      const currentStock = productSnap.exists ? Number(productSnap.data().stock) || 0 : 0;

      const orderData = {
        uid: context.auth.uid,
        buyerName: meta.buyerName || "",
        gymId: meta.gymId || "", // informational only — buyer's own gym, not a fulfillment location
        deliveryAddress: meta.deliveryAddress || "",
        deliveryPhone: meta.deliveryPhone || "",
        productId,
        productName: meta.productName || "",
        productImage: meta.productImage || "",
        unitPrice: Number(meta.unitPrice) || 0,
        quantity,
        totalAmount: Number(meta.totalAmount) || 0,
        currency: "JOD",
        paymentIntentId,
        status: "pending_delivery",
        createdAt: FieldValue.serverTimestamp(),
      };

      if (currentStock < quantity) {
        // Stock ran out between payment and now (race with another buyer).
        // The charge already succeeded, so the sale must still be recorded
        // — flagged for manual admin follow-up rather than silently going
        // negative or losing the payment.
        tx.set(orderRef, { ...orderData, stockIssue: true });
        return;
      }

      tx.update(productRef, {
        stock: FieldValue.increment(-quantity),
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.set(orderRef, orderData);
    });

    return { verified: true, orderId: orderRef.id };
  });

// ─── markShopOrderDelivered ────────────────────────────────────────────────
// Super Admin only — confirms an order was delivered to the buyer. This is
// a delivery model (no gym pickup), so there's no gym-staff branch here.
exports.markShopOrderDelivered = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const { orderId } = data;
    if (!orderId) {
      throw new functions.https.HttpsError("invalid-argument", "Missing orderId");
    }

    const db = getFirestore();
    const orderRef = db.collection("shopOrders").doc(orderId);
    const orderSnap = await orderRef.get();
    if (!orderSnap.exists) {
      throw new functions.https.HttpsError("not-found", "Order not found");
    }
    const order = orderSnap.data();
    if (order.status === "cancelled") {
      throw new functions.https.HttpsError("failed-precondition", "Order was cancelled");
    }
    if (order.status === "delivered") {
      return { success: true, alreadyDelivered: true };
    }

    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const callerData = callerDoc.exists ? callerDoc.data() : {};
    if (!_isSuperAdminRole(callerData.role)) {
      throw new functions.https.HttpsError("permission-denied", "Super Admin only");
    }

    const callerName =
      `${callerData.firstName || ""} ${callerData.lastName || ""}`.trim() ||
      callerData.email || "";

    await orderRef.update({
      status: "delivered",
      deliveredAt: FieldValue.serverTimestamp(),
      deliveredByUid: context.auth.uid,
      deliveredByName: callerName,
    });

    return { success: true };
  });

// ─── markShopOrderPreparing ────────────────────────────────────────────────
// Super Admin only — flags an order as being prepared for delivery. Purely
// a status label — no stock/payment impact. Only valid from
// pending_delivery (can't "prepare" something already delivered/cancelled).
exports.markShopOrderPreparing = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const { orderId } = data;
    if (!orderId) {
      throw new functions.https.HttpsError("invalid-argument", "Missing orderId");
    }

    const db = getFirestore();
    const orderRef = db.collection("shopOrders").doc(orderId);
    const orderSnap = await orderRef.get();
    if (!orderSnap.exists) {
      throw new functions.https.HttpsError("not-found", "Order not found");
    }
    const order = orderSnap.data();
    if (order.status !== "pending_delivery") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `Cannot move to preparing from status: ${order.status}`
      );
    }

    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const callerData = callerDoc.exists ? callerDoc.data() : {};
    if (!_isSuperAdminRole(callerData.role)) {
      throw new functions.https.HttpsError("permission-denied", "Super Admin only");
    }

    const callerName =
      `${callerData.firstName || ""} ${callerData.lastName || ""}`.trim() ||
      callerData.email || "";

    await orderRef.update({
      status: "preparing",
      preparingAt: FieldValue.serverTimestamp(),
      preparingByUid: context.auth.uid,
      preparingByName: callerName,
    });

    return { success: true };
  });

// ─── _cancelOrderAndRefund ───────────────────────────────────────────────────
// Shared by cancelShopOrder (direct admin action) and
// respondShopOrderCancellation (approving a player's request): restores
// stock in a transaction (unless the order already carried a stockIssue
// flag, meaning stock was never actually decremented for it) and flips the
// order to cancelled, then refunds the Stripe charge best-effort. A refund
// failure doesn't undo the cancellation — the sale record must not stay
// "active" just because Stripe hiccuped — it's flagged refundFailed so a
// human can retry it from the Stripe dashboard.
async function _cancelOrderAndRefund(db, orderRef, order, callerUid, callerName) {
  const productRef = db.collection("shopProducts").doc(order.productId);
  await db.runTransaction(async (tx) => {
    const productSnap = await tx.get(productRef);
    if (productSnap.exists && !order.stockIssue) {
      tx.update(productRef, {
        stock: FieldValue.increment(Number(order.quantity) || 0),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    tx.update(orderRef, {
      status: "cancelled",
      cancelledAt: FieldValue.serverTimestamp(),
      cancelledByUid: callerUid,
      cancelledByName: callerName,
      cancelRequested: false,
    });
  });

  let refunded = false;
  let refundFailed = false;
  try {
    if (order.paymentIntentId) {
      const refund = await getStripe().refunds.create({
        payment_intent: order.paymentIntentId,
      });
      refunded = refund.status === "succeeded" || refund.status === "pending";
      await orderRef.update({ refunded, refundId: refund.id });
    }
  } catch (e) {
    refundFailed = true;
    await orderRef.update({
      refundFailed: true,
      refundError: String(e.message || e),
    });
  }

  return { refunded, refundFailed };
}

// ─── cancelShopOrder ─────────────────────────────────────────────────────────
// Super Admin only, direct/unilateral cancellation (no player request
// needed — e.g. a product recall). Blocked once the order is delivered.
// Notifies the buyer either way so they're never surprised by a silent
// cancellation.
exports.cancelShopOrder = functions
  .runWith({ timeoutSeconds: 30, secrets: ["STRIPE_SECRET_KEY"] })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const { orderId } = data;
    if (!orderId) {
      throw new functions.https.HttpsError("invalid-argument", "Missing orderId");
    }

    const db = getFirestore();
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const callerData = callerDoc.exists ? callerDoc.data() : {};
    if (!_isSuperAdminRole(callerData.role)) {
      throw new functions.https.HttpsError("permission-denied", "Super Admin only");
    }

    const orderRef = db.collection("shopOrders").doc(orderId);
    const orderSnap = await orderRef.get();
    if (!orderSnap.exists) {
      throw new functions.https.HttpsError("not-found", "Order not found");
    }
    const order = orderSnap.data();
    if (order.status === "cancelled") {
      return { success: true, alreadyCancelled: true };
    }
    if (order.status === "delivered") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Cannot cancel an order that was already delivered"
      );
    }

    const callerName =
      `${callerData.firstName || ""} ${callerData.lastName || ""}`.trim() ||
      callerData.email || "";

    const { refunded, refundFailed } =
      await _cancelOrderAndRefund(db, orderRef, order, context.auth.uid, callerName);

    if (order.uid) {
      try {
        await db.collection("users").doc(order.uid).collection("notifications").add({
          title: "تم إلغاء طلبك",
          body: refunded
            ? `تم إلغاء طلب "${order.productName || ""}" من قبل الإدارة واسترجاع المبلغ.`
            : `تم إلغاء طلب "${order.productName || ""}" من قبل الإدارة — قد يتأخر استرجاع المبلغ، سيتم المتابعة يدوياً.`,
          type: "shop_cancel_approved",
          route: "/dashboard",
          read: false,
          orderId,
          createdAt: FieldValue.serverTimestamp(),
        });
      } catch (e) {
        // Non-critical — the cancellation itself already succeeded.
      }
    }

    return { success: true, refunded, refundFailed };
  });

// ─── requestShopOrderCancellation ────────────────────────────────────────────
// The buyer (player) asks to cancel their own order. This never cancels or
// refunds anything by itself — it only flags the order and notifies every
// Super Admin, who must explicitly approve or reject it via
// respondShopOrderCancellation. Blocked once the order is delivered (final
// — no take-backs on a completed handoff).
exports.requestShopOrderCancellation = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const { orderId } = data;
    if (!orderId) {
      throw new functions.https.HttpsError("invalid-argument", "Missing orderId");
    }

    const db = getFirestore();
    const orderRef = db.collection("shopOrders").doc(orderId);
    const orderSnap = await orderRef.get();
    if (!orderSnap.exists) {
      throw new functions.https.HttpsError("not-found", "Order not found");
    }
    const order = orderSnap.data();
    if (order.uid !== context.auth.uid) {
      throw new functions.https.HttpsError("permission-denied", "This is not your order");
    }
    if (order.status === "delivered") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Order was already delivered — it can no longer be cancelled"
      );
    }
    if (order.status === "cancelled") {
      throw new functions.https.HttpsError("failed-precondition", "Order is already cancelled");
    }
    if (order.cancelRequested === true) {
      return { success: true, alreadyRequested: true };
    }

    await orderRef.update({
      cancelRequested: true,
      cancelRequestedAt: FieldValue.serverTimestamp(),
    });

    // Notify every Super Admin — there may be more than one account.
    try {
      const admins = await db.collection("users")
        .where("role", "in", ["SuperAdmin", "super_admin"]).get();
      const batch = db.batch();
      admins.docs.forEach((d) => {
        const ref = db.collection("users").doc(d.id).collection("notifications").doc();
        batch.set(ref, {
          title: "طلب إلغاء من المتجر",
          body: `${order.buyerName || "لاعب"} يطلب إلغاء طلب "${order.productName || ""}"`,
          type: "shop_cancel_request",
          route: "/dashboard",
          read: false,
          orderId,
          createdAt: FieldValue.serverTimestamp(),
        });
      });
      await batch.commit();
    } catch (e) {
      // Non-critical — the request itself is already recorded either way.
    }

    return { success: true };
  });

// ─── respondShopOrderCancellation ───────────────────────────────────────────
// Super Admin only — approves or rejects a pending player cancellation
// request. Nothing is ever refunded without this explicit approval step.
exports.respondShopOrderCancellation = functions
  .runWith({ timeoutSeconds: 30, secrets: ["STRIPE_SECRET_KEY"] })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const { orderId, approve } = data;
    if (!orderId || typeof approve !== "boolean") {
      throw new functions.https.HttpsError("invalid-argument", "Missing orderId or approve");
    }

    const db = getFirestore();
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const callerData = callerDoc.exists ? callerDoc.data() : {};
    if (!_isSuperAdminRole(callerData.role)) {
      throw new functions.https.HttpsError("permission-denied", "Super Admin only");
    }

    const orderRef = db.collection("shopOrders").doc(orderId);
    const orderSnap = await orderRef.get();
    if (!orderSnap.exists) {
      throw new functions.https.HttpsError("not-found", "Order not found");
    }
    const order = orderSnap.data();
    if (!order.cancelRequested) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "No pending cancellation request for this order"
      );
    }
    if (order.status === "delivered" || order.status === "cancelled") {
      // Race: the order was fulfilled/cancelled some other way while the
      // request sat pending. Clear the stale flag and tell the caller why.
      await orderRef.update({ cancelRequested: false });
      throw new functions.https.HttpsError(
        "failed-precondition",
        `Order is already ${order.status} — nothing to respond to`
      );
    }

    const callerName =
      `${callerData.firstName || ""} ${callerData.lastName || ""}`.trim() ||
      callerData.email || "";

    if (!approve) {
      await orderRef.update({
        cancelRequested: false,
        cancelRejectedAt: FieldValue.serverTimestamp(),
        cancelRejectedByUid: context.auth.uid,
        cancelRejectedByName: callerName,
      });
      try {
        await db.collection("users").doc(order.uid).collection("notifications").add({
          title: "تم رفض طلب الإلغاء",
          body: `طلب إلغاء "${order.productName || ""}" تم رفضه من قبل الإدارة — طلبك ما زال قيد المعالجة.`,
          type: "shop_cancel_rejected",
          route: "/dashboard",
          read: false,
          orderId,
          createdAt: FieldValue.serverTimestamp(),
        });
      } catch (e) {
        // Non-critical.
      }
      return { success: true, approved: false };
    }

    const { refunded, refundFailed } =
      await _cancelOrderAndRefund(db, orderRef, order, context.auth.uid, callerName);

    try {
      await db.collection("users").doc(order.uid).collection("notifications").add({
        title: "تمت الموافقة على إلغاء طلبك",
        body: refunded
          ? `تم إلغاء طلب "${order.productName || ""}" واسترجاع المبلغ.`
          : `تم إلغاء طلب "${order.productName || ""}" — قد يتأخر استرجاع المبلغ، سيتم المتابعة يدوياً.`,
        type: "shop_cancel_approved",
        route: "/dashboard",
        read: false,
        orderId,
        createdAt: FieldValue.serverTimestamp(),
      });
    } catch (e) {
      // Non-critical.
    }

    return { success: true, approved: true, refunded, refundFailed };
  });

// ─── _authUpdateError ─────────────────────────────────────────────────────────
// Turns an Admin-SDK auth failure into a code the app can act on.
//
// admin.auth().updateUser throws auth/user-not-found when a Firestore user
// document has outlived its Auth account. No path in the app produces that:
// addPlayer creates the Auth account before the document, deletePlayerAccount
// removes the document before the account, so both fail the other way. It
// happens when an account is deleted from the Firebase Console, which knows
// nothing about Firestore — the player stays in the coach's list, with a plan
// and a subscription, and simply cannot sign in.
//
// Every caller used to let that surface as a bare INTERNAL. A coach resetting
// such a player's password got a red box containing a Dart stack trace, and a
// player using forgot-password got "internal error, contact your coach" — two
// messages that name no cause and suggest no action, for a problem that takes
// one command to fix.
//
// data-loss (not not-found) because forgot-password already uses not-found to
// mean "no account has this phone number", which is a different answer.
function _authUpdateError(err, uid) {
  const code = err && err.code ? String(err.code) : "";
  if (code === "auth/user-not-found") {
    console.error(`[auth] ORPHANED DOCUMENT: users/${uid} has no Auth account`);
    return new functions.https.HttpsError("data-loss", `auth-account-missing:${uid}`);
  }
  if (code === "auth/user-disabled") {
    return new functions.https.HttpsError("permission-denied", "account-disabled");
  }
  if (code === "auth/email-already-exists") {
    return new functions.https.HttpsError("already-exists", "email-taken");
  }
  if (code === "auth/invalid-password" || code === "auth/weak-password") {
    return new functions.https.HttpsError("invalid-argument", "weak-password");
  }
  return new functions.https.HttpsError("internal", (err && err.message) || "auth-update-failed");
}

// ─── updatePlayerPassword ─────────────────────────────────────────────────────
// Called by Admin to change a player's Firebase Auth password.
// Only gym admins/coaches of that gym (or super admin) may call this.
exports.updatePlayerPassword = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    const { targetUid, newPassword, callerUid } = data;
    // Default true to preserve old behavior for existing callers that don't
    // pass this — the "quick random-generate" reset flow SHOULD still force
    // the player to pick their own password on next login. Only the "admin
    // types a specific final password" flow passes temporary:false.
    const isTemporary = data && data.temporary === false ? false : true;

    if (!targetUid || !newPassword || newPassword.length < 6) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "targetUid and newPassword (min 6 chars) are required"
      );
    }
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Must be signed in");
    }

    const db = getFirestore();

    // Verify caller has permission: must be admin/coach of same gym OR super admin
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    if (!callerDoc.exists) {
      throw new functions.https.HttpsError("permission-denied", "Caller not found");
    }
    const callerData = callerDoc.data();
    const callerRole = (callerData.role || '').toLowerCase();

    // Players cannot change other users' passwords
    if (callerRole === 'player') {
      throw new functions.https.HttpsError("permission-denied", "Players cannot change passwords");
    }

    // Non-super-admins can only change passwords of users in their own gym.
    // _isSuperAdminRole() handles both 'super_admin' and 'SuperAdmin' (see
    // its definition below) — a plain callerRole === 'super_admin' check
    // here missed the real bootstrap super-admin account entirely, which
    // silently forced the "same gym" restriction onto super admin calls.
    if (!_isSuperAdminRole(callerData.role)) {
      const targetDoc = await db.collection("users").doc(targetUid).get();
      if (!targetDoc.exists) {
        throw new functions.https.HttpsError("not-found", "Target user not found");
      }
      const targetData = targetDoc.data();
      if (targetData.gymId !== callerData.gymId) {
        throw new functions.https.HttpsError("permission-denied", "Different gym");
      }

      // Privilege-escalation guard: a coach may ONLY reset a player's
      // password — never an admin's, owner's, another coach's, or a super
      // admin's. Without this a coach could point targetUid at the gym
      // owner's account, reset its password, and log in as owner (full
      // takeover). Admin/owner callers keep the broader reach they already
      // had (they can reset players and coaches in their own gym), so this
      // restriction is scoped to callerRole === 'coach' only.
      const targetRole = (targetData.role || '').toLowerCase();
      if (callerRole === 'coach' && targetRole !== 'player') {
        throw new functions.https.HttpsError(
          "permission-denied",
          "Coaches can only reset player passwords"
        );
      }
    }

    // Update Firebase Auth password via Admin SDK
    console.log(`[updatePlayerPassword] Updating auth for uid=${targetUid}, pwLen=${newPassword.length}`);
    try {
      await admin.auth().updateUser(targetUid, { password: newPassword });

      // While resetting, also repair a bad login email (Arabic/@gym-/uXXXX@…)
      // so the login email matches the clean displayed one. No-op if good.
      try {
        const td = (await db.collection("users").doc(targetUid).get()).data() || {};
        await _repairOnePlayer(db, targetUid, td);
      } catch (e) {
        console.warn("[updatePlayerPassword] email repair skipped:", e.message);
      }

      const updatedUser = await admin.auth().getUser(targetUid);
      console.log(`[updatePlayerPassword] ✅ Auth updated for uid=${targetUid}, email=${updatedUser.email}`);

      // Plaintext temp password lives ONLY in the locked-down
      // users/{uid}/credentials/current subcollection — never on the main
      // user doc, which is bulk-read by every staff member via the player-list
      // query. Writing it to the main doc (as this used to) leaked it to the
      // whole gym staff and undid the deliberate isolation set up by
      // coach_repository.addPlayer(). This matches exactly how addPlayer()
      // seeds the credential, and is the same doc change_password_screen.dart
      // deletes once the player picks a real password.
      await db.collection("users").doc(targetUid)
        .collection("credentials").doc("current")
        .set({
          password: newPassword,
          setAt: FieldValue.serverTimestamp(),
          setBy: context.auth.uid,
        });

      // Main user doc: only the non-sensitive flags + email. temporaryPasswordSet
      // controls whether the router forces the player into /change_password on
      // next login — only true for the "quick random password" reset flow. When
      // the admin deliberately types a specific password (temporary:false), it
      // should just work at login, no forced follow-up change that would
      // silently overwrite what the admin set. temporaryPassword is explicitly
      // DELETED here to purge any plaintext value written by older builds.
      await db.collection("users").doc(targetUid).update({
        temporaryPassword: FieldValue.delete(),
        temporaryPasswordSet: isTemporary,
        email: updatedUser.email,
        authEmail: updatedUser.email,   // the real Firebase Auth login email
        updatedAt: FieldValue.serverTimestamp(),
      });

      return { success: true, uid: targetUid, authEmail: updatedUser.email };
    } catch (authErr) {
      console.error(`[updatePlayerPassword] ❌ Auth update failed:`, authErr.code, authErr.message);
      throw _authUpdateError(authErr, targetUid);
    }
  });

// ─── Helper: send FCM push to a single user ──────────────────────────────────
//
// Returns what became of the push, as one word:
//   sent        FCM accepted it for the device
//   no_user     no users/{uid} document
//   no_token    the account has no device token — it never opened a recent
//               build, or refused notifications on the phone
//   token_dead  FCM refused the token (app removed / reinstalled); cleared
//   apns_key    Apple refused it: the APNs key in Firebase is missing/wrong
//   failed      anything else
//
// It used to return nothing, and "no token" was a console.warn nobody read:
// the in-app notification still appeared, the sender saw "sent ✅", and the
// phone stayed silent. onNotificationCreated now stores this word on the
// notification, so the sender can be told the truth.
async function sendFcmToUser(uid, title, body, data = {}) {
  const db = getFirestore();
  const userSnap = await db.collection("users").doc(uid).get();
  if (!userSnap.exists) return "no_user";
  const token = userSnap.data().fcmToken;
  if (!token) {
    console.warn(`[FCM] uid=${uid} has no fcmToken — nothing sent`);
    return "no_token";
  }
  try {
    await admin.messaging().send({
      token,
      notification: { title, body },
      data: { ...data },
      android: {
        // Delivery speed. On its own this says nothing about sound.
        priority: "high",
        notification: {
          // THE CHANNEL IS THE WHOLE THING ON ANDROID 8+.
          //
          // When the app is in the FOREGROUND the app draws the notification
          // itself and picks this channel explicitly, so it was always loud.
          // When the app is CLOSED, Android draws it — and looks for a channel
          // in the payload, then for default_notification_channel_id in the
          // manifest, and failing both drops the notification into a fallback
          // channel with DEFAULT importance: no sound, no heads-up banner.
          //
          // That is why a message "arrived" but never rang. Naming the app's
          // own high-importance channel is what makes the closed-app case
          // behave like the open-app one.
          channelId: "nexus_push_channel",
          sound: "default",
          // Heads-up banner rather than a silent row in the shade.
          notificationPriority: "PRIORITY_MAX",
          defaultVibrateTimings: true,
          // No `icon` field on purpose. FCM resolves it against res/drawable,
          // and ic_launcher lives in res/mipmap — naming it would simply fail
          // to resolve and fall back to the manifest's app icon, which is what
          // we want anyway. Leaving it out gets the same result without the
          // silent lookup miss.
        },
      },
      apns: {
        headers: { "apns-priority": "10" },
        payload: { aps: { sound: "default", badge: 1 } },
      },
    });
    // Logged on success too. Without this line a delivered push and a push
    // that was never attempted looked identical in the log — both silent —
    // and "did it go out?" could not be answered from the console.
    console.log(`[FCM] sent to uid=${uid} type=${data.type || "-"}`);
    return "sent";
  } catch (e) {
    // A token that FCM rejects as unregistered is DEAD — the app was
    // uninstalled, its data cleared, or the token rotated while the device was
    // offline. Leaving it in place means every future send to this user fails
    // the same way, forever, in a log nobody reads.
    //
    // Deleting it is also what lets the app heal itself: the client rewrites
    // the field on its next launch (see NotificationService._watchToken), so a
    // reinstalled app starts receiving again instead of staying silently
    // broken against a corpse of a token.
    const dead =
      e.code === "messaging/registration-token-not-registered" ||
      e.code === "messaging/invalid-registration-token" ||
      e.code === "messaging/invalid-argument";

    if (dead) {
      console.warn(`[FCM] uid=${uid} token is dead (${e.code}) — clearing it`);
      await db
        .collection("users")
        .doc(uid)
        .update({ fcmToken: FieldValue.delete() })
        .catch(() => {});
      return "token_dead";
    } else if (e.code === "messaging/third-party-auth-error") {
      // FCM accepted the message but Apple refused it: the project has no
      // (or a wrong) APNs authentication key. Every iPhone fails this way at
      // once, while Android keeps working — so it is named here outright.
      console.error(
        `[FCM] APNs rejected the push for uid=${uid} — upload the APNs ` +
        `Auth Key (.p8) in Firebase → Project settings → Cloud Messaging.`
      );
      return "apns_key";
    } else {
      console.warn(`[FCM] Failed to send to uid=${uid}: ${e.code} ${e.message}`);
    }
    return "failed";
  }
}

/// The heaviest [n] entries of a personalRecords map, as a plain object.
///
/// Sorted by weight so a truncated list still holds the lifts worth showing —
/// cutting the map at an arbitrary point would drop somebody's best squat and
/// keep a warm-up.
function topRecords(prs, n) {
  return Object.fromEntries(
    Object.entries(prs || {})
      .map(([k, v]) => [k, Number(v)])
      .filter(([, v]) => Number.isFinite(v) && v > 0)
      .sort((a, b) => b[1] - a[1])
      .slice(0, n)
  );
}

// ─── syncPublicProfile ────────────────────────────────────────────────────────
// Mirrors the handful of fields one gym member may see of another into
// publicProfiles/{uid}.
//
// WHY A SEPARATE COLLECTION
// ─────────────────────────
// The leaderboard used to query users/{uid} directly, and that only ever
// worked because a catch-all rule was also handing out phone, email, weight,
// subscription and balance to anyone in the same gym. Closing that emptied
// the leaderboard — correctly: the screen had never been permitted, only
// unenforced.
//
// Field-level security does not exist in Firestore: a document is readable or
// it is not. So the only way to show a name and a score without also showing
// a phone number is to put the name and the score in a different document.
// Nothing sensitive is in this one, so nothing sensitive can leak from it.
//
// Written here rather than by the client because a player must not be able to
// set their own rank. There is no client write rule for publicProfiles at
// all; the Admin SDK bypasses rules, which is the point.
//
// maxWeight comes from personalRecords (exerciseName → kg), reduced to the
// single heaviest lift. The map itself is NOT copied: it is a training
// history, and "what can they lift" is one number.
exports.syncPublicProfile = functions.firestore
  .document("users/{uid}")
  .onWrite(async (change, context) => {
    const { uid } = context.params;
    const db = getFirestore();
    const ref = db.collection("publicProfiles").doc(uid);

    const after = change.after.exists ? change.after.data() : null;

    // Gone, or no longer a player, or soft-deleted → the public entry goes
    // too. A deleted member must not keep their place on the board.
    if (!after || after.deleted === true || (after.role || "") !== "player") {
      if (change.before.exists) await ref.delete().catch(() => {});
      return null;
    }

    const before = change.before.exists ? change.before.data() : {};
    const WATCHED = [
      "firstName", "lastName", "name", "displayName", "photoUrl", "avatarId",
      "trophies", "cups", "strengthPoints", "personalRecords", "gymId",
      "currentStreak", "totalSessionsCompleted", "createdAt",
      "deleted", "role",
    ];
    // Only write when something visible actually changed. users/{uid} is
    // touched by every workout, payment and login; mirroring each one would
    // cost a write per event for a document nobody looked at.
    const changed = WATCHED.some(
      (k) => JSON.stringify(before[k]) !== JSON.stringify(after[k])
    );
    if (change.before.exists && !changed) return null;

    const name =
      [after.firstName, after.lastName].filter(Boolean).join(" ").trim() ||
      after.name ||
      after.displayName ||
      "";

    const prs = after.personalRecords || {};
    let maxWeight = 0;
    for (const v of Object.values(prs)) {
      const n = Number(v);
      if (Number.isFinite(n) && n > maxWeight) maxWeight = n;
    }

    await ref.set(
      {
        uid,
        gymId: after.gymId || "",
        name,
        photoUrl: after.photoUrl || "",
        avatarId: after.avatarId || "",
        trophies: Number(after.trophies ?? after.cups ?? 0) || 0,
        strengthPoints: Number(after.strengthPoints || 0) || 0,
        maxWeight,
        // The lifts themselves, not just the heaviest.
        //
        // This was left out at first, on the reasoning that personalRecords
        // is a training history and "what can they lift" is one number. That
        // was wrong for the screen it feeds: one number with no exercise
        // beside it says nothing, and three named lifts are the only reason
        // a player opens somebody else's profile at all. It is what they
        // came to compare.
        //
        // Capped at the top five by weight. The map grows with every
        // exercise ever logged, and a profile card is not a spreadsheet.
        personalRecords: topRecords(prs, 5),
        currentStreak: Number(after.currentStreak || 0) || 0,
        totalWorkouts: Number(after.totalSessionsCompleted || 0) || 0,
        joinedAt: after.createdAt || null,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    return null;
  });

// The ids a tapped notification opens by, as FCM data (strings only).
function _linkIds(n) {
  const out = {};
  for (const k of ["chatId", "postId", "playerId", "playerUid", "senderId", "senderName"]) {
    const v = n && n[k];
    if (typeof v === "string" && v && v.length <= 128) out[k] = v;
  }
  return out;
}

// ─── onNotificationCreated ────────────────────────────────────────────────────
// Fires whenever a coach/admin writes a notification doc to users/{uid}/notifications.
// Sends the FCM push to the recipient's device.
exports.onNotificationCreated = functions.firestore
  .document("users/{userId}/notifications/{notifId}")
  .onCreate(async (snap, context) => {
    const { userId } = context.params;
    const n = snap.data();
    const { title, body, type, route } = n;
    if (!title || !body) return null;
    // Prefix the push title with a type emoji so the alert is easy to notice
    // at a glance. Applies to every notification (admin AND coach broadcasts).
    const emoji = ({
      general: "📢",
      alert: "⚠️",
      payment: "💰",
      event: "🎉",
      // Written by the super-admin web panel (nexus_admin.html → doSendMsg).
      // It fell through to the default bell before, which was harmless but
      // made a message from the top of the product look like any other.
      super_admin_message: "📣",
      info: "ℹ️",
      // The daily nudges. Listed so they do NOT fall through to the default
      // bell — their titles already open with their own emoji, and the
      // prefix check below only skips when the two match, so an unlisted type
      // would ship "🔔 💪 …" with both.
      workout_nudge: "💪",
      meals_nudge: "🍽️",
      // The health check (onHealthScreenChanged).
      health_review: "🩺",
      health_cleared: "✅",
    })[type] || "🔔";
    // Skip the prefix when the title ALREADY opens with an emoji — any emoji,
    // not just this type's.
    //
    // The old check was `title.startsWith(emoji)`, which only recognised an
    // exact match with the mapped one. Every type whose title carried a
    // DIFFERENT emoji shipped both: "🔔 💰 تذكير بالمدفوعات",
    // "🔔 ⏰ مبلغ متأخّر", "🔔 ⏳ اشتراكك ينتهي غداً".
    //
    // Adding the missing types to the map above would not have fixed it.
    // payment_reminder alone sends two different titles — 💰 when a balance
    // is outstanding and ⏰ once it is late — and one entry per type can only
    // ever match one of them. The map is a fallback for titles with NO emoji;
    // it was never the right place to decide this.
    const startsWithEmoji = /^\p{Extended_Pictographic}/u.test(title.trim());
    const pushTitle = startsWithEmoji ? title : `${emoji} ${title}`;
    // Carry the destination, not just the kind.
    //
    // The app already handles a tapped notification end to end: it listens on
    // onMessageOpenedApp and getInitialMessage, reads data.route, checks it
    // against an allowlist and navigates. The notification document written
    // by the app and the panel has carried `route` all along.
    //
    // Only this call did not pass it on, so every push arrived with `type`
    // alone, _extractRoute found nothing it recognised, and every tap landed
    // on the /dashboard fallback — a message about a workout plan, a comment
    // and an overdue payment all opening the same screen. A channel built at
    // both ends and cut in the middle.
    //
    // An unknown or missing route still falls back to /dashboard, and the
    // allowlist on the client is what decides — a route named here that the
    // app does not permit goes nowhere.
    const status = await sendFcmToUser(userId, pushTitle, body, {
      type: type || "general",
      ...(typeof route === "string" && route ? { route } : {}),
      // Which in-app notification this push is — tapping it in the shade
      // clears the same one from the list.
      notifId: context.params.notifId,
      // What it is about, so a tap opens that exact thing — the chat, the
      // post, the player (notification_links.dart in the app). The app reads
      // the notification document for these too; this is for when it can't.
      // FCM data values must be strings.
      ..._linkIds(n),
    });
    // What reached the phone, on the notification itself — the super admin's
    // send dialog waits for this field. An update, so onCreate cannot loop.
    await snap.ref
      .update({ push: { status, at: FieldValue.serverTimestamp() } })
      .catch(() => {});
    return null;
  });

// ─── onCommunityComment ───────────────────────────────────────────────────────
// Fires when a new comment is added to communityPosts/{postId}/comments/.
// Notifies the post owner (unless they commented on their own post).
exports.onCommunityComment = functions.firestore
  .document("communityPosts/{postId}/comments/{commentId}")
  .onCreate(async (snap, context) => {
    const { postId } = context.params;
    const db = getFirestore();
    const comment = snap.data();
    const commenterId = comment.userId;
    const commenterName = comment.userName || "Someone";

    // Fetch the parent post to get the owner's uid
    const postSnap = await db.collection("communityPosts").doc(postId).get();
    if (!postSnap.exists) return null;
    const post = postSnap.data();
    const postOwnerId = post.userId;

    // Don't notify if the post owner commented on their own post
    if (!postOwnerId || postOwnerId === commenterId) return null;

    const title = "💬 تعليق جديد";
    const body = `${commenterName} علّق على منشورك`;
    const postPreview = (post.content || "").substring(0, 60);

    // Write in-app notification doc (will also trigger this function's sibling)
    await db.collection("users").doc(postOwnerId).collection("notifications").add({
      type: "community_comment",
      title,
      body,
      postId,
      postPreview,
      commenterId,
      commenterName,
      route: "/community",
      read: false,
      senderId: commenterId,
      createdAt: FieldValue.serverTimestamp(),
    });

    // No direct send here. The notification doc above fires
    // onNotificationCreated, which pushes it — sending here as well made
    // every comment ring the owner's phone twice.

    return null;
  });

// ─── Trophies (الكؤوس) ─────────────────────────────────────────────────────────
//
// Every trophy is awarded HERE, on the server. They used to be written by the
// phone (TrophyService.awardTrophiesOnce), and that made them worth nothing:
//
//   • a finished workout paid up to 35 with no daily limit — tick a few sets,
//     tap Finish, repeat every 30 seconds;
//   • the FIRST time any exercise was logged counted as a personal record
//     (+25 each), so one opening session of 8 exercises paid +200, and a
//     typed "500 kg" counted too;
//   • 7/14/30 days in a row paid 50/100/200 — rewarding training with no rest
//     day — and "a day" was a UTC day, not a day in Jordan;
//   • "Finish day" in nutrition paid 10 with nothing eaten, once per plan.
//
// The rules now (TROPHY below), for a committed player ≈ 80–110 a week:
// bronze in one–two weeks, silver in about a month, gold in two, diamond in
// four to five. superAdminRecomputeTrophies replays every player's history
// with exactly these rules, through the same functions.
const TROPHY = {
  workoutBase: 10,          // one counted workout a day…
  workoutFullBonus: 5,      // …+5 when ≥ 90 % of its planned sets were done
  workoutFullShare: 0.9,
  workoutMinMinutes: 15,    // shorter than this, or fewer sets, isn't a workout
  workoutMinSets: 6,
  prPoints: 5,              // beating an EXISTING record…
  prMaxPerSession: 2,       // …at most two per workout
  prMaxJump: 0.25,          // more than +25 % in one go is a typo, not a record
  prMaxKg: 400,             // above any real gym lift
  weekWorkouts: 3,          // the 3rd counted workout of a week (Sat → Fri)…
  weekBonus: 10,            // …pays a one-off +10
  nutritionPoints: 5,       // a finished nutrition day…
  nutritionMinShare: 0.5,   // …where at least half the plan's calories were eaten
};

function getTrophyLevel(trophies) {
  if (trophies >= 1500) return 'diamond';
  if (trophies >= 700)  return 'gold';
  if (trophies >= 300)  return 'silver';
  if (trophies >= 100)  return 'bronze';
  return 'none';
}

const _levelNames = {
  bronze:  'البرونز 🥉',
  silver:  'الفضة 🥈',
  gold:    'الذهب 🥇',
  diamond: 'الألماس 💎',
};

/// Asia/Amman day key and the Saturday that starts its week.
function _trophyDay(date) {
  const now = _ammanNow(date);
  // ISO weekday (Mon=1 … Sun=7) → days since Saturday: Sat 0, Sun 1, … Fri 6.
  const sinceSat = (now.weekday + 1) % 7;
  return { day: now.dateKey, week: _dayKeyDaysAgo(now.dateKey, sinceSat) };
}

/// When a session happened: the server's createdAt, else the phone's stamp.
function _sessionDate(session) {
  const c = session.createdAt;
  if (c && typeof c.toDate === "function") return c.toDate();
  const t = Date.parse(session.timestampIso || "");
  return Number.isFinite(t) ? new Date(t) : new Date();
}

/// Scores ONE workout session against the player's running state.
///
/// [state] = { records, trophyDay, trophyWeek, trophyWeekWorkouts } — what is
/// stored on the user doc (live) or carried through a replay (recompute).
/// Returns the points, the PRs that paid, and the next state. Pure: the live
/// trigger and the recompute call this same function, so they can't disagree.
function _scoreWorkout(session, state, when) {
  const { day, week } = _trophyDay(when);
  const records = { ...(state.records || {}) };
  const done = Number(session.completedSets) || 0;
  const total = Number(session.totalSets) || 0;
  const minutes = Number(session.durationMinutes) || 0;

  // Records are kept for every session, counted or not — they are the
  // player's history, not a reward. Only the PAYING part is limited.
  const prs = [];
  for (const ex of (session.exercisesLog || [])) {
    if (!ex || !ex.name) continue;
    let maxKg = 0;
    for (const s of (ex.sets || [])) {
      if (s && !s.skipped) {
        const kg = parseFloat(s.kg) || 0;
        if (kg > maxKg && kg <= TROPHY.prMaxKg) maxKg = kg;
      }
    }
    if (maxKg <= 0) continue;
    const prev = Number(records[ex.name]) || 0;
    if (maxKg <= prev) continue;
    records[ex.name] = maxKg;
    // The first weight ever logged is a starting point, not a record; and a
    // jump of more than a quarter is not a real one-session improvement.
    if (prev > 0 && maxKg <= prev * (1 + TROPHY.prMaxJump)) {
      prs.push({ name: ex.name, kg: maxKg, prev });
    }
  }

  const next = {
    records,
    trophyDay: state.trophyDay || null,
    trophyWeek: state.trophyWeek || null,
    trophyWeekWorkouts: Number(state.trophyWeekWorkouts) || 0,
  };

  const qualifies = minutes >= TROPHY.workoutMinMinutes &&
    done >= TROPHY.workoutMinSets;
  const firstToday = next.trophyDay !== day;
  if (!qualifies || !firstToday) {
    return { points: 0, base: 0, prs: [], paidPrs: [], weekBonus: 0, day, next };
  }

  let base = TROPHY.workoutBase;
  if (total > 0 && done / total >= TROPHY.workoutFullShare) {
    base += TROPHY.workoutFullBonus;
  }
  const paidPrs = prs
    .sort((a, b) => (b.kg - b.prev) - (a.kg - a.prev))
    .slice(0, TROPHY.prMaxPerSession);
  const prPoints = paidPrs.length * TROPHY.prPoints;

  if (next.trophyWeek !== week) {
    next.trophyWeek = week;
    next.trophyWeekWorkouts = 0;
  }
  next.trophyWeekWorkouts += 1;
  const weekBonus =
    next.trophyWeekWorkouts === TROPHY.weekWorkouts ? TROPHY.weekBonus : 0;
  next.trophyDay = day;

  return {
    points: base + prPoints + weekBonus,
    base, prs, paidPrs, weekBonus, day, next,
  };
}

/// Calories eaten that day: the stored figure, else from the macros.
function _nutritionPoints(doc) {
  const target = Number(doc.totalCaloriesTarget) || 0;
  if (target <= 0) return 0;
  let eaten = Number(doc.caloriesCurrent);
  if (!Number.isFinite(eaten) || eaten <= 0) {
    eaten = 4 * (Number(doc.proteinCurrent) || 0) +
      4 * (Number(doc.carbsCurrent) || 0) +
      9 * (Number(doc.fatCurrent) || 0);
  }
  return eaten >= target * TROPHY.nutritionMinShare ? TROPHY.nutritionPoints : 0;
}

/// Adds [amount] to a player's trophies in a transaction, once per [awardId]
/// (the award doc is the receipt — the app watches it to play the animation).
/// [extra] goes onto the user doc in the same write.
async function _grantTrophies(uid, awardId, amount, details, extra = {}) {
  const db = getFirestore();
  const userRef = db.collection("users").doc(uid);
  const awardRef = userRef.collection("trophyAwards").doc(awardId);
  return db.runTransaction(async (tx) => {
    const [u, a] = await Promise.all([tx.get(userRef), tx.get(awardRef)]);
    if (!u.exists || a.exists) return null;
    const before = Number(u.data().trophies) || 0;
    const after = before + amount;
    tx.set(awardRef, {
      id: awardId,
      amount,
      ...details,
      createdAt: FieldValue.serverTimestamp(),
    });
    const fields = { ...extra, trophyLevel: getTrophyLevel(after) };
    if (amount > 0) {
      fields.trophies = FieldValue.increment(amount);
      fields.cups = FieldValue.increment(amount);
    }
    tx.update(userRef, fields);
    return { before, after };
  });
}

async function _notifyLevelUp(uid, before, after) {
  const oldLevel = getTrophyLevel(before);
  const newLevel = getTrophyLevel(after);
  if (newLevel === oldLevel || newLevel === 'none') return;
  const levelName = _levelNames[newLevel] || newLevel;
  // Pushed by onNotificationCreated when this doc is written.
  await getFirestore().collection("users").doc(uid).collection("notifications").add({
    type:      "level_up",
    title:     `🏆 ترقية في الرانك!`,
    body:      `وصلت لمستوى ${levelName} — تحقق من الرانك في صفحة المجتمع!`,
    route:     "/community",
    read:      false,
    senderId:  uid,
    createdAt: FieldValue.serverTimestamp(),
  });
}

// ─── onWorkoutSessionCreated ──────────────────────────────────────────────────
// Fires when the app saves a finished session to
// users/{uid}/workoutHistory/{sessionId}: personal records, the (display-only)
// daily streak, the session count, and the session's trophies — see TROPHY.
exports.onWorkoutSessionCreated = functions.firestore
  .document("users/{uid}/workoutHistory/{sessionId}")
  .onCreate(async (snap, context) => {
    const { uid, sessionId } = context.params;
    const session = snap.data();

    // Player just pressed Finish without doing anything.
    if ((Number(session.completedSets) || 0) === 0) return null;

    const db = getFirestore();
    const userRef = db.collection("users").doc(uid);
    const userSnap = await userRef.get();
    if (!userSnap.exists) return null;
    const userData = userSnap.data();

    const when = _sessionDate(session);
    const result = _scoreWorkout(session, {
      records: userData.personalRecords || {},
      trophyDay: userData.trophyDay,
      trophyWeek: userData.trophyWeek,
      trophyWeekWorkouts: userData.trophyWeekWorkouts,
    }, when);

    // ── Streak — shown on the profile, no longer paid. Days in Jordan time.
    const today = result.day;
    const lastWorkoutDate = userData.lastWorkoutDate || null;
    let currentStreak = Number(userData.currentStreak) || 0;
    let longestStreak = Number(userData.longestStreak) || 0;
    const prevStreak = currentStreak;
    if (lastWorkoutDate === null) {
      currentStreak = 1;
    } else if (lastWorkoutDate !== today) {
      currentStreak = _dayKeyDaysAgo(today, 1) === lastWorkoutDate
        ? currentStreak + 1
        : 1;
    }
    if (currentStreak > longestStreak) longestStreak = currentStreak;

    const updates = {
      personalRecords: result.next.records,
      currentStreak,
      longestStreak,
      lastWorkoutDate: today,
      totalSessionsCompleted: FieldValue.increment(1),
    };
    if (result.paidPrs.length > 0) {
      updates.strengthPoints =
        FieldValue.increment(result.paidPrs.length * TROPHY.prPoints);
    }

    // Did an inactivity nudge bring them back? A session within 7 days of
    // the nudge counts as a return; later than that, the nudge simply lapses.
    // Either way the pending marker is cleared, so one nudge is scored once.
    const pendingNudge = userData.pendingInactivityNudgeId || null;
    if (pendingNudge) {
      const sentAt = userData.lastInactivityNudgeAt?.toDate?.() || null;
      const withinWindow =
        sentAt && Date.now() - sentAt.getTime() <= 7 * 24 * 60 * 60 * 1000;
      if (withinWindow) {
        await db.collection("inactivityNudges").doc(pendingNudge).set({
          returnedAt: FieldValue.serverTimestamp(),
          daysToReturn: Math.max(
            0,
            Math.round((Date.now() - sentAt.getTime()) / 86400000),
          ),
        }, { merge: true }).catch(() => {});
      }
      updates.pendingInactivityNudgeId = FieldValue.delete();
    }
    await userRef.update(updates);

    // The trophies, once per session, with the day/week state they move.
    // Always written (0 included): the award doc is how the app knows the
    // server has decided, and what to show.
    const granted = await _grantTrophies(uid, `w_${sessionId}`, result.points, {
      kind: "workout",
      base: result.base,
      prs: result.paidPrs.map((p) => p.name),
      weekBonus: result.weekBonus,
      day: result.day,
    }, {
      trophyDay: result.next.trophyDay,
      trophyWeek: result.next.trophyWeek,
      trophyWeekWorkouts: result.next.trophyWeekWorkouts,
    });

    // ── PR push — only for records that counted.
    if (result.paidPrs.length > 0) {
      const pr = result.paidPrs[0];
      await sendFcmToUser(uid, "🏋️ رقم شخصي جديد!",
        `${pr.name}: ${pr.kg} كيلو — أنت تقوى كل يوم 💪`,
        { type: "pr_achievement", route: "/dashboard" });
    }

    // ── Streak milestone push (motivation only).
    const streakMilestones = { 7: "🔥 أسبوع كامل!", 14: "🔥🔥 أسبوعان!", 30: "🔥🔥🔥 شهر كامل!" };
    if (streakMilestones[currentStreak] && currentStreak !== prevStreak) {
      await sendFcmToUser(uid,
        streakMilestones[currentStreak],
        `${currentStreak} يوم متتالي بدون انقطاع — استمر أنت على الطريق الصح!`,
        { type: "streak_milestone", route: "/dashboard" }
      );
    }

    if (granted && result.points > 0) {
      await _notifyLevelUp(uid, granted.before, granted.after);
    }
    return null;
  });

// ─── onNutritionDayFinished ───────────────────────────────────────────────────
// "Finish day" in the meal plan stamps finishedAt on
// users/{uid}/daily_nutrition/{date}. +5 trophies, once per date, when at
// least half the plan's calories were eaten — and only for today or
// yesterday, so a back-dated day can't be minted for points.
exports.onNutritionDayFinished = functions.firestore
  .document("users/{uid}/daily_nutrition/{date}")
  .onWrite(async (change, context) => {
    const { uid, date } = context.params;
    const after = change.after.exists ? change.after.data() : null;
    if (!after || !after.finishedAt) return null;
    const before = change.before.exists ? change.before.data() : {};
    if (before.finishedAt) return null; // already handled

    const today = _ammanNow().dateKey;
    if (date !== today && date !== _dayKeyDaysAgo(today, 1)) return null;

    const points = _nutritionPoints(after);
    const granted = await _grantTrophies(uid, `n_${date}`, points, {
      kind: "nutrition",
      day: date,
    });
    if (granted && points > 0) {
      await _notifyLevelUp(uid, granted.before, granted.after);
    }
    return null;
  });

// ─── superAdminRecomputeTrophies ──────────────────────────────────────────────
// Rebuilds every player's trophies from their own history with TODAY's rules
// (the same _scoreWorkout/_nutritionPoints the live triggers use), replacing
// the balances the old phone-side rules inflated.
//
//   data.dryRun (default true) — compute and report, write nothing.
//   data.gymId  (optional)     — one gym only.
//
// Personal records on the profile are left as they are; only trophies, cups,
// level, strength points and the day/week counters are rewritten.
exports.superAdminRecomputeTrophies = functions
  .runWith({ timeoutSeconds: 540, memory: "1GB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    const callerIsSa = _isSuperAdminRole(callerSnap.exists ? callerSnap.data().role : "") ||
      (context.auth.token && context.auth.token.superAdmin === true);
    if (!callerIsSa) {
      throw new functions.https.HttpsError("permission-denied", "Super admin only.");
    }

    const dryRun = !(data && data.dryRun === false);
    const gymId = String((data && data.gymId) || "").trim();

    let q = db.collection("users").where("role", "==", "player");
    if (gymId) q = q.where("gymId", "==", gymId);
    const players = await q.get();

    let beforeSum = 0;
    let afterSum = 0;
    const changes = [];
    let writer = dryRun ? null : db.batch();
    let pending = 0;

    for (const p of players.docs) {
      const u = p.data();
      const [hist, nut] = await Promise.all([
        p.ref.collection("workoutHistory").get(),
        p.ref.collection("daily_nutrition").get(),
      ]);

      const sessions = hist.docs
        .map((d) => d.data())
        .filter((s) => (Number(s.completedSets) || 0) > 0)
        .map((s) => ({ s, when: _sessionDate(s) }))
        .sort((a, b) => a.when - b.when);

      let state = { records: {}, trophyDay: null, trophyWeek: null, trophyWeekWorkouts: 0 };
      let workoutPoints = 0;
      let strength = 0;
      for (const { s, when } of sessions) {
        const r = _scoreWorkout(s, state, when);
        workoutPoints += r.points;
        strength += r.paidPrs.length * TROPHY.prPoints;
        state = r.next;
      }
      // Older days have no finishedAt (it is new); what was eaten decides.
      let nutritionPoints = 0;
      for (const d of nut.docs) nutritionPoints += _nutritionPoints(d.data());

      const total = workoutPoints + nutritionPoints;
      const before = Number(u.trophies ?? u.cups ?? 0) || 0;
      beforeSum += before;
      afterSum += total;
      if (before !== total) {
        changes.push({
          uid: p.id,
          name: [u.firstName, u.lastName].filter(Boolean).join(" ").trim() || u.email || p.id,
          before,
          after: total,
        });
      }

      if (writer) {
        writer.update(p.ref, {
          trophies: total,
          cups: total,
          trophyLevel: getTrophyLevel(total),
          strengthPoints: strength,
          trophyDay: state.trophyDay,
          trophyWeek: state.trophyWeek,
          trophyWeekWorkouts: state.trophyWeekWorkouts,
          trophiesRecomputedAt: FieldValue.serverTimestamp(),
        });
        pending++;
        if (pending >= 400) {
          await writer.commit();
          writer = db.batch();
          pending = 0;
        }
      }
    }
    if (writer && pending > 0) await writer.commit();

    changes.sort((a, b) => Math.abs(b.before - b.after) - Math.abs(a.before - a.after));
    return {
      dryRun,
      players: players.size,
      changed: changes.length,
      beforeTotal: beforeSum,
      afterTotal: afterSum,
      top: changes.slice(0, 15),
    };
  });

// ─── onCommunityLike ──────────────────────────────────────────────────────────
// Fires when a communityPost document is updated.
// If a new uid appeared in likedBy → notify the post owner.
exports.onCommunityLike = functions.firestore
  .document("communityPosts/{postId}")
  .onUpdate(async (change, context) => {
    const db = getFirestore();
    const before = change.before.data();
    const after  = change.after.data();

    const likedBefore = new Set(before.likedBy || []);
    const likedAfter  = after.likedBy || [];

    // Find the uid(s) that newly liked (not unliked)
    const newLikers = likedAfter.filter(uid => !likedBefore.has(uid));
    if (newLikers.length === 0) return null;   // it was an unlike → skip

    const postOwnerId = after.userId;
    if (!postOwnerId) return null;

    // Only process the first new liker (usually one at a time)
    const likerId = newLikers[0];

    // Don't notify if owner liked their own post
    if (likerId === postOwnerId) return null;

    // Get liker's name
    const likerSnap = await db.collection("users").doc(likerId).get();
    const likerName = likerSnap.exists
      ? ((likerSnap.data().firstName || "") + " " + (likerSnap.data().lastName || "")).trim() || "Someone"
      : "Someone";

    const title = "❤️ إعجاب جديد";
    const body  = `${likerName} أعجبه منشورك`;
    const postPreview = (after.content || "").substring(0, 60);

    // Write in-app notification
    await db.collection("users").doc(postOwnerId).collection("notifications").add({
      type: "community_like",
      title,
      body,
      postId: context.params.postId,
      postPreview,
      likerId,
      likerName,
      route: "/community",
      read: false,
      senderId: likerId,
      createdAt: FieldValue.serverTimestamp(),
    });

    // No direct send: the doc above fires onNotificationCreated, which pushes
    // it. Sending here too delivered every like twice.

    return null;
  });

// ════════════════════════════════════════════════════════════════════════════
// Gemini AI proxy — the app never holds a key; every AI call comes here.
//
// Two ways to reach Gemini, tried in this order:
//  1. Vertex AI (Google Cloud), as this project's own service account — no API
//     key at all, billed on the project's normal monthly Cloud bill. Needs the
//     "Vertex AI API" enabled on the project.
//  2. The Gemini Developer API (AI Studio) with GEMINI_API_KEY (Secret
//     Manager) — the fallback. Since 2026 it runs on PREPAID credits: when the
//     balance hits $0 every key stops at once (HTTP 402 / 429 "prepayment
//     credits are depleted") until someone tops it up. That is what stopped
//     every AI feature, and why it is no longer the only way in.
//
// GEMINI_PROVIDER (functions/.env, optional): "auto" (default: Vertex, then
// the key), "vertex" (Vertex only) or "studio" (the key only).
// VERTEX_LOCATION (optional): the Vertex location, default "global". Newer
// Gemini models are served on "global" and the us/eu multi-regions, not on
// single regions like us-central1.
// GEMINI_MODEL (optional): the model, default "gemini-3.8-flash". Gemini 2.5
// was shut down on Vertex on 2026-10-20 and answered 404 from then on.
// GEMINI_FORM_MODEL (optional): a cheaper model for the form check only, e.g.
// a Flash-Lite one (gemini_config.js). Unset = GEMINI_MODEL. If it fails the
// request, that check is answered by GEMINI_MODEL instead.
// ════════════════════════════════════════════════════════════════════════════

const GEMINI_DEFAULT_MODEL = String(process.env.GEMINI_MODEL || "gemini-3.8-flash").trim();
const nexusLlm = require("./nexus_llm");
const trainingLog = require("./training_log");
const geminiConfig = require("./gemini_config");

function _geminiProvider() {
  const p = String(process.env.GEMINI_PROVIDER || "auto").trim().toLowerCase();
  return p === "vertex" || p === "studio" ? p : "auto";
}

function _projectId() {
  if (process.env.GCLOUD_PROJECT) return process.env.GCLOUD_PROJECT;
  if (process.env.GCP_PROJECT) return process.env.GCP_PROJECT;
  try {
    return JSON.parse(process.env.FIREBASE_CONFIG || "{}").projectId || "";
  } catch (_) {
    return "";
  }
}

// The service account's OAuth token for Vertex, reused until a minute before
// it expires (the metadata server hands out ~1 h tokens).
let _vertexToken = null;
let _vertexTokenExp = 0;
async function _vertexAccessToken() {
  if (_vertexToken && Date.now() < _vertexTokenExp) return _vertexToken;
  const { applicationDefault } = require("firebase-admin/app");
  const t = await applicationDefault().getAccessToken();
  _vertexToken = t.access_token;
  _vertexTokenExp = Date.now() + Math.max(0, (t.expires_in || 0) - 60) * 1000;
  return _vertexToken;
}

// Vertex reads the camelCase JSON names; the bodies below were written with
// the Developer API's snake_case inline_data / mime_type. Same request.
function _toVertexBody(body) {
  const fixPart = (p) => {
    if (!p || !p.inline_data) return p;
    const d = p.inline_data;
    return { inlineData: { mimeType: d.mime_type || d.mimeType, data: d.data } };
  };
  const out = Object.assign({}, body);
  out.contents = (body.contents || []).map((c) =>
    Object.assign({}, c, { parts: (c.parts || []).map(fixPart) }));
  if (body.systemInstruction) {
    out.systemInstruction = Object.assign({}, body.systemInstruction, {
      parts: (body.systemInstruction.parts || []).map(fixPart),
    });
  }
  return out;
}

// Turns an upstream failure into a Callable error whose code survives the
// trip to the app with its message intact (an "internal" code would be
// replaced by a bare "INTERNAL") and tells the app whether retrying helps.
// The app maps these sentinels to its own wording (gemini_proxy_service.dart).
function _aiHttpsError(status) {
  if (status === 429 || status === 402) {
    // Quota exhausted, or (402 / 429 "depleted") the prepaid credits ran
    // out — retrying won't help until quota resets / the account is topped up.
    return new functions.https.HttpsError("resource-exhausted", "AI_QUOTA_EXCEEDED");
  }
  if (status === 403 || status === 401) {
    // Key rejected, API disabled, or billing not enabled on the project.
    return new functions.https.HttpsError("permission-denied", "AI_NOT_AUTHORIZED");
  }
  if (status === 400 || status === 404) {
    // Malformed request, an invalid key value, or a model the region lacks.
    return new functions.https.HttpsError("failed-precondition", "AI_BAD_REQUEST");
  }
  if (status >= 500) {
    // Gemini itself is down — this one IS worth retrying.
    return new functions.https.HttpsError("unavailable", "AI_UPSTREAM_DOWN");
  }
  return new functions.https.HttpsError("unknown", "AI_ERROR_" + status);
}

// One POST to a generateContent URL → the plain text, or a thrown HttpsError.
// [label] tags the log line with the route that failed.
async function _postGemini(label, url, headers, body) {
  let resp;
  try {
    resp = await fetch(url, {
      method: "POST",
      headers: Object.assign({ "Content-Type": "application/json" }, headers),
      body: JSON.stringify(body),
    });
  } catch (e) {
    console.error("[gemini:" + label + "] request failed: " + e.message);
    throw new functions.https.HttpsError("unavailable", "AI request failed: " + e.message);
  }

  if (!resp.ok) {
    const errText = await resp.text().catch(() => "");
    // ALWAYS log the real upstream reason — the app only ever sees the
    // sentinel, so without this line the cause (e.g. "prepayment credits
    // are depleted", "Vertex AI API has not been used in project …") would
    // be visible nowhere.
    console.error(
      "[gemini:" + label + "] upstream " + resp.status + ": " + errText.slice(0, 800)
    );
    throw _aiHttpsError(resp.status);
  }

  const json = await resp.json();
  const parts = json &&
    json.candidates &&
    json.candidates[0] &&
    json.candidates[0].content &&
    json.candidates[0].content.parts;
  return Array.isArray(parts)
    ? parts.map((p) => (p && p.text ? p.text : "")).join("")
    : "";
}

async function _callVertex(model, body) {
  const project = _projectId();
  if (!project) {
    throw new functions.https.HttpsError("failed-precondition", "AI_NOT_CONFIGURED");
  }
  const location = String(process.env.VERTEX_LOCATION || "global").trim();
  const host = location === "global"
    ? "aiplatform.googleapis.com"
    : location + "-aiplatform.googleapis.com";
  const url =
    "https://" + host + "/v1/projects/" + encodeURIComponent(project) +
    "/locations/" + encodeURIComponent(location) +
    "/publishers/google/models/" + encodeURIComponent(model) +
    ":generateContent";
  let token;
  try {
    token = await _vertexAccessToken();
  } catch (e) {
    console.error("[gemini:vertex] no access token: " + e.message);
    throw new functions.https.HttpsError("permission-denied", "AI_NOT_AUTHORIZED");
  }
  return _postGemini("vertex", url, { Authorization: "Bearer " + token },
    _toVertexBody(body));
}

async function _callStudio(model, body) {
  const key = String(process.env.GEMINI_API_KEY || "").trim();
  if (!key) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "AI is not configured on the server (missing GEMINI_API_KEY)."
    );
  }
  const url =
    "https://generativelanguage.googleapis.com/v1beta/models/" +
    encodeURIComponent(model) + ":generateContent";
  // The key goes in a header, not the URL, so it can't end up in a log line.
  return _postGemini("studio", url, { "x-goog-api-key": key }, body);
}

// Calls Gemini (see the routes above) and returns the plain text.
async function _callGemini(model, body) {
  const m = model || GEMINI_DEFAULT_MODEL;
  const provider = _geminiProvider();
  if (provider === "studio") return _callStudio(m, body);
  if (provider === "vertex") return _callVertex(m, body);

  try {
    return await _callVertex(m, body);
  } catch (vertexErr) {
    // Vertex not set up yet (API off, no permission) or failing: the key is
    // the fallback. When there is no key either, report Vertex's own error.
    if (!String(process.env.GEMINI_API_KEY || "").trim()) throw vertexErr;
    console.warn("[gemini] Vertex failed (" + (vertexErr.message || vertexErr) +
      ") — falling back to the API key.");
    return _callStudio(m, body);
  }
}

// ─── Gemini per-user rate limiting ────────────────────────────────────────────
// geminiGenerate/geminiChat proxy every AI call through the server (so the API
// key never reaches the client), but until now neither one capped how often a
// single signed-in user could call them. Since each call spends real Gemini
// API quota/cost, an abusive or just-buggy client (a retry loop, a scripted
// caller reusing a stolen ID token, etc.) could hammer either endpoint with no
// server-side limit at all — this is the same class of gap the
// checkLoginLock/recordLoginResult brute-force lockout above already closes
// for login attempts, just never extended to these two functions.
//
// Tracked in /geminiRateLimits/{uid} — Admin SDK only, firestore.rules denies
// all client access to this collection (same pattern as /loginAttempts).
const GEMINI_RATE_WINDOW_MS = 60 * 1000; // 1 minute rolling window
const GEMINI_RATE_MAX_CALLS = 20; // per user, per window — generous for normal
// chat/food-photo/inbody-scan usage, but caps a runaway loop's blast radius.

// Throws HttpsError("resource-exhausted", ...) if this uid has already made
// GEMINI_RATE_MAX_CALLS calls (across geminiGenerate + geminiChat combined —
// they hit the same GEMINI_API_KEY quota either way) within the current
// window; otherwise records this call and returns normally.
// The super admin's two AI switches: config/app.aiEnabled (the whole
// platform) and users/{uid}.aiDisabled (one person who abuses it). Cached for
// a minute, like the blocked words, so it costs no extra read per call.
let _aiSwitchCache = { at: 0, on: true };
async function _assertAiAllowed(db, uid) {
  if (Date.now() - _aiSwitchCache.at > 60 * 1000) {
    let on = true;
    try {
      const cfg = await db.collection("config").doc("app").get();
      on = !(cfg.exists && cfg.data().aiEnabled === false);
    } catch (_) {}
    _aiSwitchCache = { at: Date.now(), on };
  }
  if (!_aiSwitchCache.on) {
    throw new functions.https.HttpsError("unavailable", "AI_DISABLED_GLOBAL");
  }
  const me = await db.collection("users").doc(uid).get();
  if (me.exists && me.data().aiDisabled === true) {
    throw new functions.https.HttpsError("permission-denied", "AI_DISABLED_USER");
  }
}

async function _enforceGeminiRateLimit(uid, kind = "other") {
  const db = getFirestore();
  await _assertAiAllowed(db, uid);
  const ref = db.collection("geminiRateLimits").doc(uid);
  const now = Date.now();
  const month = new Date(now).toISOString().slice(0, 7);

  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const d = snap.exists ? snap.data() : {};
    const windowStartMs = d.windowStart ? d.windowStart.toMillis() : 0;
    const windowExpired = now - windowStartMs > GEMINI_RATE_WINDOW_MS;

    const count = windowExpired ? 0 : (d.count || 0);
    if (count >= GEMINI_RATE_MAX_CALLS) {
      const retryAfterMs = GEMINI_RATE_WINDOW_MS - (now - windowStartMs);
      // Sentinel + seconds. This shares the "resource-exhausted" code with the
      // upstream credit/quota failure in _callGemini, so the two MUST stay
      // distinguishable by message — otherwise a user who simply clicked too
      // fast is told the account is out of credit.
      throw new functions.https.HttpsError(
        "resource-exhausted",
        "AI_RATE_LIMITED:" + Math.max(1, Math.ceil(retryAfterMs / 1000))
      );
    }

    // Usage, for the super admin's AI screen: all-time, this month (reset
    // when the month changes), and per feature.
    const sameMonth = d.month === month;
    tx.set(
      ref,
      {
        count: count + 1,
        windowStart: windowExpired ? new Date(now) : (d.windowStart || new Date(now)),
        updatedAt: FieldValue.serverTimestamp(),
        totalCalls: FieldValue.increment(1),
        month,
        monthCalls: sameMonth ? FieldValue.increment(1) : 1,
        byKind: sameMonth
          ? { [kind]: FieldValue.increment(1) }
          : { [kind]: 1 },
        lastCallAt: FieldValue.serverTimestamp(),
      },
      sameMonth ? { merge: true } : { mergeFields: [
        "count", "windowStart", "updatedAt", "totalCalls", "month",
        "monthCalls", "byKind", "lastCallAt",
      ] }
    );
  });
}

// ─── geminiGenerate ───────────────────────────────────────────────────────────
// One-shot generation. Input: { model?, prompt, fileBase64?, mimeType?, jsonOnly? }
exports.geminiGenerate = functions
  .runWith({
    timeoutSeconds: 120,
    memory: "1GB",
    secrets: ["GEMINI_API_KEY"],
    // App Check: kept false because the app intentionally skips App Check in
    // debug builds. Set to true for production once you register an App Check
    // debug token in the Firebase console (otherwise debug calls are rejected).
    enforceAppCheck: false,
  })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    await _enforceGeminiRateLimit(context.auth.uid, "generate");

    const prompt = data && data.prompt ? String(data.prompt) : "";
    const fileBase64 = data && data.fileBase64 ? String(data.fileBase64) : "";
    const mimeType = data && data.mimeType ? String(data.mimeType) : "";
    // The form check may run on its own, cheaper model (GEMINI_FORM_MODEL).
    const model = geminiConfig.formCheckModel({
      requestedModel: data && data.model ? String(data.model) : "",
      defaultModel: GEMINI_DEFAULT_MODEL,
      prompt,
      mimeType,
      hasFile: !!fileBase64,
    });

    const parts = [];
    if (prompt) parts.push({ text: prompt });
    if (fileBase64 && mimeType) {
      parts.push({ inline_data: { mime_type: mimeType, data: fileBase64 } });
    }
    if (parts.length === 0) {
      throw new functions.https.HttpsError("invalid-argument", "Nothing to generate.");
    }

    // NEXUS's own model first for the text tasks it was trained on.
    // A plan may wait 75 s for it (a cold start is most of that): the
    // function and the app give the call 120 s, and Gemini needs well under
    // the 45 s left when it has to answer instead.
    if (!fileBase64) {
      const task = nexusLlm.taskOfPrompt(prompt);
      const own = await nexusLlm.tryComplete(
        task,
        nexusLlm.toMessages({ message: prompt }),
        {
          jsonOnly: !!(data && data.jsonOnly),
          timeoutMs: task === "nutrition_plan" || task === "workout_plan" ? 75000 : 0,
        }
      );
      if (own) return { text: own };
    }

    const body = { contents: [{ role: "user", parts }] };
    // JSON when asked; the form check also thinks at low (gemini_config.js).
    const generationConfig = geminiConfig.generateConfig({
      model,
      mimeType,
      hasFile: !!fileBase64,
      jsonOnly: !!(data && data.jsonOnly),
      prompt,
    });
    if (generationConfig) body.generationConfig = generationConfig;

    let text;
    try {
      text = await _callGemini(model, body);
    } catch (err) {
      // A model that turns the form check down (a GEMINI_FORM_MODEL the
      // region lacks, or a setting it rejects; a 400/404, not billed) gets
      // one more try on the default model with Gemini's defaults, so a form
      // check never breaks over them.
      const g = body.generationConfig || {};
      const formCheck = geminiConfig.isFormCheck({ prompt, mimeType, hasFile: !!fileBase64 });
      if (!formCheck || !err || err.message !== "AI_BAD_REQUEST") throw err;
      console.warn("[gemini] form check on " + model + " rejected — retrying on " +
        GEMINI_DEFAULT_MODEL + " with defaults.");
      delete g.thinkingConfig;
      delete g.mediaResolution;
      text = await _callGemini(GEMINI_DEFAULT_MODEL, body);
    }
    // Kept as training data for NEXUS's own model when logging is on and the
    // player opted in (training_log.js). Text tasks only, never a photo.
    if (!fileBase64) {
      await trainingLog.maybeLog(getFirestore(), context.auth.uid, trainingLog.taskForLog(prompt),
        nexusLlm.toMessages({ message: prompt }), text);
    }
    return { text };
  });

// ─── analyzeFoodPhoto ─────────────────────────────────────────────────────────
// Meal photo -> the items on the plate, each with grams and Gemini's own
// calories/macros per 100 g (see food_photo.js for how it is kept accurate).
// Input: { imageBase64, mimeType?, lang?, hint? }
// Output: { isFood, items: [{ source "ai", nameEn, nameAr, seenAs, emoji,
//   grams, gramsLow, gramsHigh, confidence, per100, portions }] }
const foodPhoto = require("./food_photo");

exports.analyzeFoodPhoto = functions
  .runWith({
    timeoutSeconds: 60,
    memory: "1GB",
    secrets: ["GEMINI_API_KEY"],
    enforceAppCheck: false,
  })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const imageBase64 = data && data.imageBase64 ? String(data.imageBase64) : "";
    const mimeType = data && data.mimeType ? String(data.mimeType) : "image/jpeg";
    if (!imageBase64 || !/^image\/(jpeg|png|webp|heic|heif)$/.test(mimeType)) {
      throw new functions.https.HttpsError("invalid-argument", "An image is required.");
    }
    // ~6 MB of base64. The app sends ~1280 px JPEGs, well under this.
    if (imageBase64.length > 8 * 1024 * 1024) {
      throw new functions.https.HttpsError("invalid-argument", "Image too large.");
    }
    await _enforceGeminiRateLimit(context.auth.uid, "food_photo");

    const prompt = foodPhoto.buildPrompt({
      lang: data && data.lang === "ar" ? "ar" : "en",
      hint: data && data.hint ? String(data.hint) : "",
    });
    const body = {
      contents: [{
        role: "user",
        parts: [
          { inline_data: { mime_type: mimeType, data: imageBase64 } },
          { text: prompt },
        ],
      }],
      // Same photo, same answer: no sampling noise in the grams.
      generationConfig: { responseMimeType: "application/json", temperature: 0 },
    };
    const text = await _callGemini(GEMINI_DEFAULT_MODEL, body);
    const result = foodPhoto.parseAnalysis(text);
    return { isFood: result.isFood, items: result.items };
  });

// ─── aiTrainingText ───────────────────────────────────────────────────────────
// The AI only EXPLAINS and SUMMARIZES training — it never decides it.
//   kind "why"     — why an exercise is in the plan, from the facts the app
//                    sends (exercise, muscle, main lift or not, goal, level,
//                    sets/reps/reps-in-reserve, joint actions);
//   kind "monthly" — a short summary of a month from the progress report's
//                    numbers.
// The model sees only those facts and is told not to diagnose, treat,
// prescribe, give nutrition numbers, change the plan or invent numbers.
// Cached in users/{uid}/aiNotes/{key} by the facts' hash, so the same
// question is answered once. The player, or staff of their gym, may ask.
const AI_TRAINING_SYSTEM = {
  ar: [
    "إنت مساعد داخل تطبيق نادي رياضي. شغلك بس تشرح أو تلخّص، معتمد على الحقائق اللي بالـ JSON وبس.",
    "ممنوع: أي تشخيص طبي، علاج أو تأهيل، أدوية أو مكمّلات، أرقام سعرات أو خطط أكل، تغيير الخطة أو اقتراح أوزان أو عدّات أو تمارين جديدة، أو أي رقم مش موجود بالحقائق.",
    "إذا بالحقائق ألم أو إصابة: جملة وحدة بتنصحه يحكي مع مدربه أو دكتور، بدون تفاصيل.",
    "الأسلوب: لهجة أردنية بسيطة ومشجّعة، جمل قصيرة، بدون عناوين ولا نقاط ولا إيموجي.",
  ].join("\n"),
  en: [
    "You are an assistant inside a gym app. Your only job is to explain or summarize, using ONLY the facts in the JSON.",
    "Never: diagnose anything, suggest treatment or rehab, medication or supplements, calorie or meal numbers, change the plan or suggest new weights, reps or exercises, or state any number that is not in the facts.",
    "If the facts mention pain or injury: one sentence advising them to talk to their coach or a doctor, nothing more.",
    "Style: plain, encouraging, short sentences, no headings, no bullet points, no emoji.",
  ].join("\n"),
};

function _aiTrainingPrompt(kind, lang, facts) {
  const json = JSON.stringify(facts);
  if (kind === "why") {
    return lang === "ar"
      ? `اشرح للاعب بـ 2 إلى 3 جمل ليش هاد التمرين موجود بخطته وعلى شو يركّز وهو بيعمله، من هالحقائق:\n${json}`
      : `In 2 to 3 sentences, explain to the player why this exercise is in their plan and what to focus on while doing it, from these facts:\n${json}`;
  }
  return lang === "ar"
    ? `لخّص للاعب شهره بـ 3 إلى 5 جمل من هالأرقام: شو منيح، وشو ممكن يتحسّن بالالتزام أو النوم أو التمرين المنتظم. ما تقترح تغيير بالخطة:\n${json}`
    : `Summarize the player's month in 3 to 5 sentences from these numbers: what went well, and what could improve in consistency, sleep or regular training. Do not suggest plan changes:\n${json}`;
}

exports.aiTrainingText = functions
  .runWith({ timeoutSeconds: 60, memory: "512MB", secrets: ["GEMINI_API_KEY"] })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const kind = String((data && data.kind) || "");
    if (kind !== "why" && kind !== "monthly") {
      throw new functions.https.HttpsError("invalid-argument", "Unknown kind.");
    }
    const lang = data && data.lang === "en" ? "en" : "ar";
    const facts = data && typeof data.facts === "object" && data.facts ? data.facts : null;
    const factsJson = facts ? JSON.stringify(facts) : "";
    if (!facts || factsJson.length > 4000) {
      throw new functions.https.HttpsError("invalid-argument", "Facts missing or too long.");
    }

    const db = getFirestore();
    const caller = context.auth.uid;
    const uid = data && data.uid ? String(data.uid) : caller;
    if (uid !== caller) {
      const player = await db.collection("users").doc(uid).get();
      if (!player.exists) {
        throw new functions.https.HttpsError("not-found", "Player not found.");
      }
      await _assertCanManageGym(db, caller, player.data().gymId || "");
    }

    const crypto = require("crypto");
    const hash = crypto.createHash("sha1").update(`${kind}|${lang}|${factsJson}`).digest("hex").slice(0, 20);
    const key = kind === "monthly"
      ? `monthly_${String(data.key || "").replace(/[^0-9-]/g, "").slice(0, 7) || "x"}_${lang}`
      : `why_${hash}`;
    const ref = db.collection("users").doc(uid).collection("aiNotes").doc(key);
    const cached = await ref.get();
    if (cached.exists && cached.data().hash === hash && cached.data().text) {
      return { text: cached.data().text, cached: true };
    }

    await _enforceGeminiRateLimit(caller, "trainingText");
    const body = {
      systemInstruction: { parts: [{ text: AI_TRAINING_SYSTEM[lang] }] },
      contents: [{ role: "user", parts: [{ text: _aiTrainingPrompt(kind, lang, facts) }] }],
      generationConfig: { temperature: 0.4, maxOutputTokens: 400 },
    };
    const text = String(await _callGemini(GEMINI_DEFAULT_MODEL, body) || "").trim().slice(0, 1500);
    if (!text) {
      throw new functions.https.HttpsError("unavailable", "AI_EMPTY");
    }
    await ref.set({
      kind, lang, hash, text,
      createdAt: FieldValue.serverTimestamp(),
    });
    return { text, cached: false };
  });

// ─── extractMenuDraft ─────────────────────────────────────────────────────────
// Kitchen menu import: a photo, a PDF, or text pasted from WhatsApp → a DRAFT
// list of { name, price, category, description }. Names and prices only, on
// purpose: the model is told NOT to guess calories, macros, ingredients or
// allergens — those must come from the kitchen. Nothing is written here; the
// app shows the draft for editing and saves it hidden (isDraft) until each
// dish is completed and confirmed.
exports.extractMenuDraft = functions
  .runWith({ timeoutSeconds: 120, memory: "1GB", secrets: ["GEMINI_API_KEY"] })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const me = await db.collection("users").doc(context.auth.uid).get();
    const role = String((me.exists && me.data().role) || "").toLowerCase();
    if (!["vendor", "super_admin", "superadmin", "dev"].includes(role)) {
      throw new functions.https.HttpsError("permission-denied", "Kitchens only.");
    }
    await _enforceGeminiRateLimit(context.auth.uid, "menuImport");

    const text = String((data && data.text) || "").slice(0, 20000);
    const fileBase64 = String((data && data.fileBase64) || "");
    const mimeType = String((data && data.mimeType) || "");
    const okMime = ["image/jpeg", "image/png", "image/webp", "image/heic", "application/pdf"];
    if (!text && !(fileBase64 && okMime.includes(mimeType))) {
      throw new functions.https.HttpsError("invalid-argument", "Send a photo, a PDF or text.");
    }
    if (fileBase64.length > 14 * 1024 * 1024) {
      throw new functions.https.HttpsError("invalid-argument", "FILE_TOO_BIG");
    }

    const prompt =
      "You read a restaurant / meal-prep kitchen menu (Arabic and/or English). " +
      "Return ONLY JSON: {\"items\":[{\"name\":string,\"price\":number|null," +
      "\"category\":string,\"description\":string}]}. " +
      "Rules: copy dish names exactly as written (keep Arabic as Arabic). " +
      "price = the number in JD/دينار if shown, else null; convert Arabic digits; " +
      "if several sizes, make one item per size with the size in the name. " +
      "category = the menu section heading if any, else \"\". " +
      "description = the short text printed under the dish if any, else \"\". " +
      "Do NOT invent or estimate calories, macros, ingredients or allergens. " +
      "Skip phone numbers, addresses, slogans and delivery fees. Max 150 items.";

    const parts = [{ text: prompt }];
    if (text) parts.push({ text: "MENU TEXT:\n" + text });
    if (fileBase64 && mimeType) parts.push({ inline_data: { mime_type: mimeType, data: fileBase64 } });

    const raw = await _callGemini(GEMINI_DEFAULT_MODEL, {
      contents: [{ role: "user", parts }],
      generationConfig: { responseMimeType: "application/json", temperature: 0 },
    });

    let items = [];
    try {
      const j = JSON.parse(raw);
      items = Array.isArray(j) ? j : (Array.isArray(j.items) ? j.items : []);
    } catch (_) {
      items = [];
    }
    const clean = items
      .map((it) => ({
        name: String((it && it.name) || "").trim().slice(0, 80),
        price: typeof (it && it.price) === "number" && it.price > 0 && it.price < 10000
          ? Math.round(it.price * 100) / 100 : null,
        category: String((it && it.category) || "").trim().slice(0, 40),
        description: String((it && it.description) || "").trim().slice(0, 200),
      }))
      .filter((it) => it.name.length > 0)
      .slice(0, 150);
    return { items: clean };
  });

// ─── warmNexusLlm ─────────────────────────────────────────────────────────────
// Called (without waiting) when the AI coach chat opens: wakes NEXUS's own
// model on Cloud Run so the player's first message doesn't also wait for its
// cold start. Does nothing when the model is off. Returns { warm: bool }.
exports.warmNexusLlm = functions
  .runWith({ timeoutSeconds: 60, memory: "256MB", enforceAppCheck: false })
  .https.onCall(async (_data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    return { warm: await nexusLlm.warm() };
  });

// ─── geminiChat ───────────────────────────────────────────────────────────────
// Multi-turn chat. Input: { model?, systemInstruction?, history?: [{role,text}], message }
// role must be "user" or "model".
exports.geminiChat = functions
  .runWith({
    timeoutSeconds: 60,
    memory: "512MB",
    secrets: ["GEMINI_API_KEY"],
    // See note above — enable in production after registering a debug token.
    enforceAppCheck: false,
  })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    await _enforceGeminiRateLimit(context.auth.uid, "chat");

    const model = (data && data.model ? String(data.model) : "") || GEMINI_DEFAULT_MODEL;
    const message = data && data.message ? String(data.message) : "";
    if (!message) {
      throw new functions.https.HttpsError("invalid-argument", "Empty message.");
    }

    const history = Array.isArray(data && data.history) ? data.history : [];
    const contents = [];
    for (const h of history) {
      if (!h) continue;
      const role = h.role === "model" ? "model" : "user";
      const text = h.text ? String(h.text) : "";
      if (text) contents.push({ role, parts: [{ text }] });
    }
    contents.push({ role: "user", parts: [{ text: message }] });

    const body = { contents };
    const sys = data && data.systemInstruction ? String(data.systemInstruction) : "";
    if (sys) body.systemInstruction = { parts: [{ text: sys }] };

    // ownModelOnly: a short in-app tip (the plan setup's «المدرب الذكي»
    // card) that only NEXUS's own model writes. When the model is off or
    // fails the reply is empty and the app keeps its built-in text: no
    // Gemini call for a line the player may not even wait for.
    if (data && data.ownModelOnly === true) {
      const tip = await nexusLlm.tryOwn(
        nexusLlm.toMessages({ system: sys, history, message }),
        { maxTokens: 160, timeoutMs: 25000 }
      );
      return { text: tip || "", source: tip ? "nexus" : "none" };
    }

    const own = await nexusLlm.tryComplete(
      nexusLlm.taskOfChat(sys, message),
      nexusLlm.toMessages({ system: sys, history, message }),
      { maxTokens: 800 }
    );
    if (own) return { text: own };

    const text = await _callGemini(model, body);
    // The coach chats NEXUS's own model can take are kept as training data
    // (training_log.js), names swapped out.
    await trainingLog.maybeLog(getFirestore(), context.auth.uid, nexusLlm.taskOfChat(sys, message),
      nexusLlm.toMessages({ system: sys, history, message }), text);
    return { text };
  });

// ════════════════════════════════════════════════════════════════════════════
// Player email repair — fixes old/bad auto-generated emails (Arabic, .nexus,
// uXXXX@, @gym-…) by changing the real Firebase Auth login email to a clean
// transliterated firstname.lastname.xxxx@gmail.com, and syncing Firestore.
// Only the Admin SDK can change an Auth email, so this lives server-side.
// ════════════════════════════════════════════════════════════════════════════

const _ARABIC_MAP = {
  "ا": "a", "أ": "a", "إ": "a", "آ": "a", "ب": "b", "ت": "t", "ث": "th",
  "ج": "j", "ح": "h", "خ": "kh", "د": "d", "ذ": "dh", "ر": "r", "ز": "z",
  "س": "s", "ش": "sh", "ص": "s", "ض": "d", "ط": "t", "ظ": "z", "ع": "a",
  "غ": "gh", "ف": "f", "ق": "q", "ك": "k", "ل": "l", "م": "m", "ن": "n",
  "ه": "h", "و": "w", "ي": "y", "ى": "a", "ة": "h", "ئ": "y", "ء": "", "ؤ": "w",
};

function _transliterate(input) {
  const stripped = (input || "").replace(
    /[ؐ-ًؚ-ْٰـ]/g, "");
  let out = "";
  for (let i = 0; i < stripped.length; i++) {
    const two = stripped.substr(i, 2);
    if (two === "لا") { out += "la"; i++; continue; }
    if (two === "ال") { out += "al"; i++; continue; }
    const ch = stripped[i];
    if (Object.prototype.hasOwnProperty.call(_ARABIC_MAP, ch)) {
      out += _ARABIC_MAP[ch];
    } else if (/[a-zA-Z]/.test(ch)) {
      out += ch.toLowerCase();
    }
  }
  out = out.replace(/[^a-z]/g, "");
  return out || "player";
}

function _genEmail(first, last) {
  const f = _transliterate(first);
  const l = _transliterate(last);
  const chars = "abcdefghjkmnpqrstuvwxyz23456789";
  let rand = "";
  for (let i = 0; i < 6; i++) {
    rand += chars[Math.floor(Math.random() * chars.length)];
  }
  const local = [f, l, rand].filter((s) => s).join(".");
  return `${local}@gmail.com`;
}

function _isBadEmail(email) {
  const e = (email || "").trim().toLowerCase();
  if (!e) return true;
  if (/[؀-ۿ]/.test(e)) return true;   // Arabic characters
  if (e.includes(".nexus")) return true;
  if (/^u\d{10,}@/.test(e)) return true;
  if (/^p09\d+@/.test(e)) return true;
  if (/@gym-/.test(e)) return true;
  return false;
}

// Returns an email guaranteed not to collide with an existing Auth user.
async function _uniqueEmail(seedEmail) {
  let candidate = seedEmail;
  for (let i = 0; i < 6; i++) {
    try {
      await admin.auth().getUserByEmail(candidate);
      // Exists → add a numeric suffix and retry.
      const at = candidate.indexOf("@");
      const local = candidate.slice(0, at);
      const domain = candidate.slice(at + 1);
      candidate = `${local}.${Math.floor(1000 + Math.random() * 9000)}@${domain}`;
    } catch (e) {
      return candidate; // not found → available
    }
  }
  return candidate;
}

// Repairs ONE player's email (Auth + Firestore + memberEmails). Returns the
// final email, or null if nothing changed.
async function _repairOnePlayer(db, uid, data) {
  let authUser;
  try {
    authUser = await admin.auth().getUser(uid);
  } catch (e) {
    return null; // no auth account
  }
  const currentEmail = authUser.email || "";
  if (!_isBadEmail(currentEmail)) return null; // already good

  const newEmail = await _uniqueEmail(
    _genEmail(data.firstName || "", data.lastName || ""));

  await admin.auth().updateUser(uid, { email: newEmail });

  const gymId = data.gymId;
  const userUpdate = {
    email: newEmail,
    authEmail: newEmail,
    updatedAt: FieldValue.serverTimestamp(),
  };
  await db.collection("users").doc(uid).update(userUpdate);

  if (gymId) {
    const gymRef = db.collection("gyms").doc(gymId);
    try {
      if (currentEmail) {
        await gymRef.collection("memberEmails")
          .doc(currentEmail.toLowerCase()).delete();
      }
      await gymRef.collection("memberEmails")
        .doc(newEmail.toLowerCase()).set({
          role: "player",
          status: "active",
          firstName: data.firstName || "",
          lastName: data.lastName || "",
          phone: data.phone || "",
          addedAt: FieldValue.serverTimestamp(),
        }, { merge: true });
      await gymRef.collection("members").doc(uid)
        .set({ email: newEmail }, { merge: true });
    } catch (e) { /* best-effort */ }
  }
  return newEmail;
}

// Matches both role-string conventions used across this codebase for the
// app-level super admin: the Dart client's canonical AppRole.superAdmin
// constant is 'super_admin', but the actual bootstrap account
// (superadmin.nexus@gmail.com, see firestore.rules) is created with role
// 'SuperAdmin' — which .toLowerCase()'s to 'superadmin' (no underscore),
// not 'super_admin'. Checking only 'super_admin' silently failed to
// recognize the real super-admin account as a super admin, and every
// Cloud Function guarded by _assertCanManageGym then wrongly enforced the
// "same gym" restriction on someone who is supposed to bypass it.
function _isSuperAdminRole(role) {
  const r = (role || "").toLowerCase();
  return r === "super_admin" || r === "superadmin";
}

async function _assertCanManageGym(db, callerUid, gymId) {
  const callerDoc = await db.collection("users").doc(callerUid).get();
  if (!callerDoc.exists) {
    throw new functions.https.HttpsError("permission-denied", "Caller not found");
  }
  const c = callerDoc.data();
  const role = (c.role || "").toLowerCase();
  if (role === "player") {
    throw new functions.https.HttpsError("permission-denied", "Not allowed");
  }
  if (!_isSuperAdminRole(c.role) && c.gymId !== gymId) {
    throw new functions.https.HttpsError("permission-denied", "Different gym");
  }
}

// ─── deletePlayerAccount ──────────────────────────────────────────────────────
// Fully deletes a player, server-side, in a way the client SDK cannot:
//   1. recursiveDelete() of users/{uid} INCLUDING every subcollection
//      (payments, credentials, notifications, metrics, …). The old client-side
//      deletePlayer() only deleted the top-level user doc, so all of those
//      subcollections were left orphaned — and orphaned payments kept counting
//      toward gym revenue via the collectionGroup('payments') query.
//   2. Removes the gym allow-list entry (memberEmails) and the members link.
//   3. Deletes accountRecovery/{phoneKey} — but ONLY when it still points at
//      THIS uid. Leaving it behind made the phone number map to a deleted uid
//      forever; the next player to reuse that number was then silently skipped
//      by importPlayer()'s conflict guard (existing.uid != newUid) and never
//      got phone-based recovery.
//   4. Deletes the Firebase Auth account, freeing the email for reuse (the
//      client SDK cannot delete another user's Auth account at all).
//
// Everything runs on the Admin SDK, so the whole thing is one server-side
// operation with no half-deleted "deleted:true but doc still present" state
// the previous two-step (batch.commit() then userRef.delete()) flow could
// leave behind.
//
// Authorization mirrors the Firestore rules: any gym manager (coach/admin/
// owner) may delete a player in their OWN gym; super admin may delete across
// gyms. A player belonging to a different gym is rejected for non-super callers.
exports.deletePlayerAccount = functions
  .runWith({ timeoutSeconds: 120, memory: "256MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const gymId = data && data.gymId ? String(data.gymId) : "";
    const playerUid = data && data.playerUid ? String(data.playerUid) : "";
    let email = (data && data.playerEmail ? String(data.playerEmail) : "")
      .trim()
      .toLowerCase();
    if (!gymId || !playerUid) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "gymId and playerUid are required."
      );
    }

    const db = getFirestore();

    // Caller must manage this gym (coach/admin/owner) or be super admin.
    await _assertCanManageGym(db, context.auth.uid, gymId);
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const callerIsSuper = _isSuperAdminRole(
      callerDoc.exists ? callerDoc.data().role : ""
    );

    // Load the target so we can (a) confirm same-gym scope and (b) resolve the
    // email/phone needed for the allow-list + accountRecovery cleanup.
    const targetRef = db.collection("users").doc(playerUid);
    const targetSnap = await targetRef.get();
    const target = targetSnap.exists ? targetSnap.data() : null;

    if (target && !callerIsSuper && target.gymId !== gymId) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "That player belongs to a different gym."
      );
    }

    let phone = "";
    if (target) {
      if (!email && target.email) email = String(target.email).trim().toLowerCase();
      if (target.phone) phone = String(target.phone);
    }

    // Soft delete keeps the user document as a record and purges everything
    // that makes the person an ACTIVE account. The panels that own an audit
    // trail pass it; a caller that wants the row gone entirely omits it.
    const softDelete = !!(data && data.softDelete);
    const result = { firestore: false, recovery: false, auth: false, soft: softDelete };

    // 1. The user document.
    //
    // WHY SOFT IS AN OPTION AT ALL
    // ────────────────────────────
    // recursiveDelete erases the row from the Excel export, and with it the
    // member's payments — which are real revenue that really happened and
    // which the gym still has to account for. The super-admin panel had been
    // marking the document deleted for exactly that reason, client-side.
    //
    // What that panel could NOT do from the browser is the part below: an
    // Auth account can only be deleted with the Admin SDK. So a "deleted"
    // member kept a live login (landing on "account suspended", which is not
    // what happened to them) and kept their email and phone reserved forever
    // — addPlayer refuses a number that still has an accountRecovery record,
    // so a returning member could not be re-added under their own number.
    //
    // Hence: the document choice is the caller's, and steps 2-4 run either
    // way. Freeing the identity is the point of deleting; keeping the record
    // is a separate question.
    if (softDelete) {
      await targetRef.set(
        {
          deleted: true,
          deletedAt: FieldValue.serverTimestamp(),
          isActive: false,
          // Snapshot the name so the export still reads correctly even if
          // the live fields are later cleared.
          _deletedName: target
            ? `${target.firstName || ""} ${target.lastName || ""}`.trim()
            : "",
        },
        { merge: true }
      );
    } else {
      await db.recursiveDelete(targetRef);
    }
    result.firestore = true;

    // 2. Remove gym allow-list entry + member link (best-effort batch).
    const batch = db.batch();
    if (email) {
      batch.delete(
        db.collection("gyms").doc(gymId).collection("memberEmails").doc(email)
      );
    }
    batch.delete(
      db.collection("gyms").doc(gymId).collection("members").doc(playerUid)
    );
    await batch.commit();

    // 3. accountRecovery/{phoneKey} — delete only if it still points at THIS
    //    uid, so a number already reassigned to someone else is never broken.
    if (phone) {
      const phoneKey = phone.replace(/\D/g, "");
      if (phoneKey) {
        const recRef = db.collection("accountRecovery").doc(phoneKey);
        const recSnap = await recRef.get();
        if (recSnap.exists && recSnap.data().uid === playerUid) {
          await recRef.delete();
          result.recovery = true;
        }
      }
    }

    // 4. Delete the Firebase Auth account (frees the email for reuse).
    try {
      await getAuth().deleteUser(playerUid);
      result.auth = true;
    } catch (e) {
      // Already gone / never existed → not an error worth failing the whole
      // delete over; the Firestore side is already clean.
      if (e && e.code !== "auth/user-not-found") {
        functions.logger.warn("deletePlayerAccount: Auth delete failed", {
          playerUid,
          code: e.code,
          message: e.message,
        });
      }
    }

    // 5. (M2) If the deleted user was a coach, clear the now-dangling coach
    //    assignment from every player who had them assigned — on BOTH the
    //    users doc and the members mirror. For a normal player delete this
    //    query is empty (no-op); for a coach it stops players from pointing at
    //    a coach uid that no longer exists.
    try {
      const assignedSnap = await db.collection("users")
        .where("gymId", "==", gymId)
        .where("assignedCoachUid", "==", playerUid)
        .get();
      if (!assignedSnap.empty) {
        let wb = db.batch();
        let ops = 0;
        for (const d of assignedSnap.docs) {
          wb.update(d.ref, {
            assignedCoachUid: FieldValue.delete(),
            assignedCoachName: FieldValue.delete(),
            updatedAt: FieldValue.serverTimestamp(),
          });
          wb.set(
            db.collection("gyms").doc(gymId).collection("members").doc(d.id),
            {
              assignedCoachUid: FieldValue.delete(),
              assignedCoachName: FieldValue.delete(),
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
          ops += 2;
          if (ops >= 400) { await wb.commit(); wb = db.batch(); ops = 0; }
        }
        if (ops > 0) await wb.commit();
        result.clearedAssignments = assignedSnap.size;
      }
    } catch (e) {
      functions.logger.warn("deletePlayerAccount: clear-assignments failed", {
        playerUid,
        message: e && e.message,
      });
    }

    return result;
  });

// ─── broadcastGymNotification ─────────────────────────────────────────────────
// (L1) Server-side gym broadcast. The client used to write the history doc and
// then loop over recipients writing users/{uid}/notifications one-by-one — if
// the app was closed mid-loop, only some members got the message. This resolves
// the recipient set server-side and fans out in batched writes so it's atomic:
// either the whole broadcast lands or the call fails. The per-recipient doc
// shape is identical to the old client write, so onNotificationCreated still
// fires the FCM push. Admin/owner (or super admin) only — matches the
// admin_notifications write rule (coach excluded).
exports.broadcastGymNotification = functions
  .runWith({ timeoutSeconds: 120, memory: "256MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const gymId = data && data.gymId ? String(data.gymId) : "";
    const title = (data && data.title ? String(data.title) : "").trim();
    const body = (data && data.body ? String(data.body) : "").trim();
    const type = ((data && data.type ? String(data.type) : "general").trim()) || "general";
    const targetGroups = Array.isArray(data && data.targetGroups)
      ? data.targetGroups.map(String) : [];
    const specificUids = Array.isArray(data && data.specificUids)
      ? data.specificUids.map(String) : [];

    if (!gymId || !title || !body || targetGroups.length === 0) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "gymId, title, body and at least one target group are required."
      );
    }

    const db = getFirestore();

    // Admin/owner of THIS gym, or super admin. (canManageGym would also let a
    // coach through; admin_notifications is admin-level, so restrict here.)
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const callerData = callerDoc.exists ? callerDoc.data() : {};
    const callerRole = (callerData.role || "").toLowerCase();
    const isSuper = _isSuperAdminRole(callerData.role);
    if (!isSuper &&
        !(["owner", "admin"].includes(callerRole) && callerData.gymId === gymId)) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "Only an admin/owner of this gym may broadcast."
      );
    }

    // 1. History doc (same shape as the old sendNotification()).
    await db.collection("gyms").doc(gymId).collection("admin_notifications").add({
      title,
      body,
      type,
      targetGroups,
      sentBy: context.auth.uid,
      sentAt: FieldValue.serverTimestamp(),
    });

    // 2. Resolve recipients server-side.
    const recipients = new Set();
    const needPlayers = targetGroups.includes("all_players") ||
      targetGroups.includes("active") || targetGroups.includes("expiring");
    if (needPlayers) {
      const playersSnap = await db.collection("users")
        .where("gymId", "==", gymId)
        .where("role", "==", "player")
        .get();
      const now = Date.now();
      const in7d = now + 7 * 24 * 60 * 60 * 1000;
      for (const doc of playersSnap.docs) {
        const p = doc.data() || {};
        if (p.deleted === true) continue;
        if (targetGroups.includes("all_players")) { recipients.add(doc.id); continue; }
        if (targetGroups.includes("active") && p.isActive !== false) recipients.add(doc.id);
        if (targetGroups.includes("expiring")) {
          const end = (p.subscriptionEnd && typeof p.subscriptionEnd.toMillis === "function")
            ? p.subscriptionEnd.toMillis() : null;
          if (end != null && end >= now && end <= in7d) recipients.add(doc.id);
        }
      }
    }
    if (targetGroups.includes("all_coaches")) {
      const coachesSnap = await db.collection("users")
        .where("gymId", "==", gymId)
        .where("role", "==", "coach")
        .get();
      for (const doc of coachesSnap.docs) {
        if ((doc.data() || {}).deleted === true) continue;
        recipients.add(doc.id);
      }
    }
    if (targetGroups.includes("specific")) {
      for (const uid of specificUids) if (uid) recipients.add(uid);
    }

    // 3. Fan-out in batched writes (≤400 docs/batch).
    let wb = db.batch();
    let ops = 0;
    let sent = 0;
    for (const uid of recipients) {
      const ref = db.collection("users").doc(uid).collection("notifications").doc();
      wb.set(ref, {
        title,
        body,
        type,
        read: false,
        senderId: context.auth.uid,
        sentBy: context.auth.uid,
        createdAt: FieldValue.serverTimestamp(),
      });
      ops++; sent++;
      if (ops >= 400) { await wb.commit(); wb = db.batch(); ops = 0; }
    }
    if (ops > 0) await wb.commit();

    return { sent };
  });

// ─── coachBroadcastToPlayers ──────────────────────────────────────────────────
// A coach sends an alert/message to THEIR assigned players. Fans out per-player
// notification docs; the onNotificationCreated trigger then delivers each as an
// FCM push WITH SOUND (the whole point — the player should actually notice it,
// not just find a silent entry in their in-app list). Admin/owner/super may
// also call it (broadcasts to whoever is assigned to them, harmless).
exports.coachBroadcastToPlayers = functions
  .runWith({ timeoutSeconds: 120, memory: "256MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const title = (data && data.title ? String(data.title) : "").trim();
    const body = (data && data.body ? String(data.body) : "").trim();
    const type = ((data && data.type ? String(data.type) : "general").trim()) || "general";
    if (!title || !body) {
      throw new functions.https.HttpsError("invalid-argument", "title and body are required.");
    }

    const db = getFirestore();
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const caller = callerDoc.exists ? (callerDoc.data() || {}) : {};
    const role = (caller.role || "").toLowerCase();
    if (!["coach", "owner", "admin"].includes(role) && !_isSuperAdminRole(caller.role)) {
      throw new functions.https.HttpsError(
        "permission-denied", "Only a coach may broadcast to their players.");
    }
    const gymId = caller.gymId ? String(caller.gymId) : "";
    if (!gymId) {
      throw new functions.https.HttpsError("failed-precondition", "Coach has no gym.");
    }

    // Recipients = players in this gym assigned to the calling coach.
    const snap = await db.collection("users")
      .where("gymId", "==", gymId)
      .where("assignedCoachUid", "==", context.auth.uid)
      .get();

    let wb = db.batch();
    let ops = 0;
    let sent = 0;
    for (const d of snap.docs) {
      const p = d.data() || {};
      if (p.deleted === true) continue;
      const ref = db.collection("users").doc(d.id).collection("notifications").doc();
      wb.set(ref, {
        title,
        body,
        type,
        read: false,
        senderId: context.auth.uid,
        sentBy: context.auth.uid,
        createdAt: FieldValue.serverTimestamp(),
      });
      ops++; sent++;
      if (ops >= 400) { await wb.commit(); wb = db.batch(); ops = 0; }
    }
    if (ops > 0) await wb.commit();

    return { sent };
  });

// ─── deleteMyAccount ──────────────────────────────────────────────────────────
// SELF-SERVICE account deletion. Google Play (Data deletion policy) and Apple
// (App Store Review Guideline 5.1.1(v)) BOTH require any app that lets users
// create an account to let them delete it from INSIDE the app. This is the
// server side of that flow: the signed-in caller deletes THEIR OWN account —
// all Firestore data (recursiveDelete of users/{uid} incl. every
// subcollection), the gym allow-list + member link, the accountRecovery entry,
// and finally the Firebase Auth account. Runs on the Admin SDK so it works even
// without a recent re-login (the client SDK's user.delete() would throw
// requires-recent-login). No admin privilege needed — a user may always delete
// themselves.
exports.deleteMyAccount = functions
  .runWith({ timeoutSeconds: 120, memory: "256MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const uid = context.auth.uid;
    const db = getFirestore();

    const selfRef = db.collection("users").doc(uid);
    const selfSnap = await selfRef.get();
    const self = selfSnap.exists ? (selfSnap.data() || {}) : {};
    const gymId = self.gymId ? String(self.gymId) : "";
    const email = (self.email ? String(self.email) : "").trim().toLowerCase();
    const phone = self.phone ? String(self.phone) : "";

    const result = { firestore: false, recovery: false, auth: false };

    // 1. Recursively delete the user doc + ALL subcollections.
    await db.recursiveDelete(selfRef);
    result.firestore = true;

    // 2. Remove gym allow-list entry + member link (if the user is in a gym).
    if (gymId) {
      const batch = db.batch();
      if (email) {
        batch.delete(
          db.collection("gyms").doc(gymId).collection("memberEmails").doc(email)
        );
      }
      batch.delete(db.collection("gyms").doc(gymId).collection("members").doc(uid));
      await batch.commit();

      // If this user was a coach, clear the now-dangling assignment from every
      // player they coached (users + members mirror).
      try {
        const assignedSnap = await db.collection("users")
          .where("gymId", "==", gymId)
          .where("assignedCoachUid", "==", uid)
          .get();
        if (!assignedSnap.empty) {
          let wb = db.batch();
          let ops = 0;
          for (const d of assignedSnap.docs) {
            wb.update(d.ref, {
              assignedCoachUid: FieldValue.delete(),
              assignedCoachName: FieldValue.delete(),
              updatedAt: FieldValue.serverTimestamp(),
            });
            wb.set(
              db.collection("gyms").doc(gymId).collection("members").doc(d.id),
              {
                assignedCoachUid: FieldValue.delete(),
                assignedCoachName: FieldValue.delete(),
                updatedAt: FieldValue.serverTimestamp(),
              },
              { merge: true }
            );
            ops += 2;
            if (ops >= 400) { await wb.commit(); wb = db.batch(); ops = 0; }
          }
          if (ops > 0) await wb.commit();
        }
      } catch (e) {
        functions.logger.warn("deleteMyAccount: clear-assignments failed", {
          uid,
          message: e && e.message,
        });
      }
    }

    // 3. accountRecovery/{phoneKey} — delete only if it still points at THIS uid.
    if (phone) {
      const phoneKey = phone.replace(/\D/g, "");
      if (phoneKey) {
        const recRef = db.collection("accountRecovery").doc(phoneKey);
        const recSnap = await recRef.get();
        if (recSnap.exists && recSnap.data().uid === uid) {
          await recRef.delete();
          result.recovery = true;
        }
      }
    }

    // 4. Delete the caller's Firebase Auth account.
    try {
      await getAuth().deleteUser(uid);
      result.auth = true;
    } catch (e) {
      if (e && e.code !== "auth/user-not-found") {
        functions.logger.warn("deleteMyAccount: Auth delete failed", {
          uid,
          code: e.code,
          message: e.message,
        });
      }
    }

    return result;
  });

// ─── fixGymPlayerEmails ───────────────────────────────────────────────────────
// Bulk-repairs every player in a gym whose Auth email is bad. Owner-triggered.
exports.fixGymPlayerEmails = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const gymId = data && data.gymId ? String(data.gymId) : "";
    if (!gymId) {
      throw new functions.https.HttpsError("invalid-argument", "gymId required");
    }

    const db = getFirestore();
    await _assertCanManageGym(db, context.auth.uid, gymId);

    const snap = await db.collection("users")
      .where("gymId", "==", gymId)
      .where("role", "==", "player")
      .get();

    let fixed = 0, skipped = 0, failed = 0;
    for (const doc of snap.docs) {
      try {
        const res = await _repairOnePlayer(db, doc.id, doc.data() || {});
        if (res) fixed++; else skipped++;
      } catch (e) {
        failed++;
      }
    }
    return { fixed, skipped, failed, total: snap.size };
  });

// ─── auditPlayerAccounts ──────────────────────────────────────────────────────
// Classifies every Firebase Auth account and (optionally) deletes ONLY the
// confirmed-junk ones. An account is deleted only when ALL of these hold:
//   1. its email matches a junk pattern (Arabic / .nexus / uXXXX@ / @gym-…),
//   2. there is NO users/{uid} Firestore doc (zero player data),
//   3. NO user doc references that email (so it isn't a mis-linked login).
// Accounts that hold player data are never touched. Run with deleteOrphans=false
// first to preview, then deleteOrphans=true to clean.
exports.auditPlayerAccounts = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const role = (callerDoc.exists ? (callerDoc.data().role || "") : "").toLowerCase();
    if (!role || role === "player") {
      throw new functions.https.HttpsError("permission-denied", "Not allowed");
    }

    const doDelete = !!(data && data.deleteOrphans === true);

    let linked = 0, mislinked = 0, orphans = 0, deleted = 0, deleteFailed = 0;
    const mislinkedSample = [];
    const orphanSample = [];

    let pageToken = undefined;
    do {
      const res = await admin.auth().listUsers(1000, pageToken);
      for (const u of res.users) {
        const email = (u.email || "").toLowerCase();
        if (!email) continue;          // phone-only / no-email accounts: skip
        if (!_isBadEmail(email)) continue; // clean emails: never touch

        // 1) Does this uid have a player document?
        const docSnap = await db.collection("users").doc(u.uid).get();
        if (docSnap.exists) { linked++; continue; }

        // 2) Is this email referenced by any user doc (mis-linked login)?
        let referenced = false;
        const q1 = await db.collection("users")
          .where("email", "==", email).limit(1).get();
        if (!q1.empty) {
          referenced = true;
        } else {
          const q2 = await db.collection("users")
            .where("authEmail", "==", email).limit(1).get();
          referenced = !q2.empty;
        }
        if (referenced) {
          mislinked++;
          if (mislinkedSample.length < 50) mislinkedSample.push(email);
          continue;
        }

        // 3) Confirmed orphan (junk email, no doc, no reference).
        orphans++;
        if (orphanSample.length < 100) orphanSample.push(email);
        if (doDelete) {
          try {
            await admin.auth().deleteUser(u.uid);
            deleted++;
          } catch (e) {
            deleteFailed++;
          }
        }
      }
      pageToken = res.pageToken;
    } while (pageToken);

    return {
      linked,
      mislinked,
      orphans,
      deleted,
      deleteFailed,
      didDelete: doDelete,
      mislinkedSample,
      orphanSample,
    };
  });

// ─── Login brute-force lockout ────────────────────────────────────────────────
// Tracks failed email/password sign-in attempts per email in
// /loginAttempts/{email} (Firestore rules deny ALL client access to this
// collection — only these Cloud Functions, via the Admin SDK, ever touch it).
//
// Both functions are intentionally callable WITHOUT context.auth: the whole
// point is to gate an attempt BEFORE the user has successfully signed in, so
// there is no auth token to check yet. This is safe because the functions
// only ever read/increment a per-email counter — they never expose or modify
// any other user data.
const MAX_LOGIN_ATTEMPTS = 5;
const LOGIN_LOCKOUT_MS = 15 * 60 * 1000; // 15 minutes

function normalizeEmailKey(email) {
  return String(email || "").trim().toLowerCase();
}

// Called by the client right before attempting sign-in.
exports.checkLoginLock = functions
  .runWith({ timeoutSeconds: 10 })
  .https.onCall(async (data) => {
    const email = normalizeEmailKey(data && data.email);
    if (!email) {
      throw new functions.https.HttpsError("invalid-argument", "Missing email");
    }

    const db = getFirestore();
    const doc = await db.collection("loginAttempts").doc(email).get();
    if (!doc.exists) {
      return { locked: false, attemptsRemaining: MAX_LOGIN_ATTEMPTS, lockedUntilMs: null };
    }

    const d = doc.data();
    const lockedUntilMs = d.lockedUntil ? d.lockedUntil.toMillis() : 0;
    if (lockedUntilMs > Date.now()) {
      return { locked: true, attemptsRemaining: 0, lockedUntilMs };
    }

    const count = d.count || 0;
    return {
      locked: false,
      attemptsRemaining: Math.max(0, MAX_LOGIN_ATTEMPTS - count),
      lockedUntilMs: null,
    };
  });

// Called by the client right after every sign-in attempt (success or failure).
exports.recordLoginResult = functions
  .runWith({ timeoutSeconds: 10 })
  .https.onCall(async (data) => {
    const email = normalizeEmailKey(data && data.email);
    const success = data && data.success === true;
    if (!email) {
      throw new functions.https.HttpsError("invalid-argument", "Missing email");
    }

    const db = getFirestore();
    const ref = db.collection("loginAttempts").doc(email);

    if (success) {
      await ref.set(
        { count: 0, lockedUntil: null, updatedAt: FieldValue.serverTimestamp() },
        { merge: true }
      );
      return { locked: false, attemptsRemaining: MAX_LOGIN_ATTEMPTS, lockedUntilMs: null };
    }

    return db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const d = snap.exists ? snap.data() : {};
      const existingLockedUntilMs = d.lockedUntil ? d.lockedUntil.toMillis() : 0;

      // Already locked — don't extend the lock further, just report it.
      if (existingLockedUntilMs > Date.now()) {
        return { locked: true, attemptsRemaining: 0, lockedUntilMs: existingLockedUntilMs };
      }

      const newCount = (d.count || 0) + 1;
      if (newCount >= MAX_LOGIN_ATTEMPTS) {
        const lockedUntilMs = Date.now() + LOGIN_LOCKOUT_MS;
        tx.set(
          ref,
          {
            count: 0, // fresh window once the lock expires
            lockedUntil: new Date(lockedUntilMs),
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
        return { locked: true, attemptsRemaining: 0, lockedUntilMs };
      }

      tx.set(
        ref,
        { count: newCount, lockedUntil: null, updatedAt: FieldValue.serverTimestamp() },
        { merge: true }
      );
      return { locked: false, attemptsRemaining: MAX_LOGIN_ATTEMPTS - newCount, lockedUntilMs: null };
    });
  });

// ─── resetPasswordViaPhone ────────────────────────────────────────────────────
// Called by ForgotPhoneScreen after the user has already completed real
// Firebase Phone Auth (signInWithCredential with a verified SMS code). We
// NEVER trust a client-supplied phone number — we only trust
// context.auth.token.phone_number, which Firebase Auth itself stamps onto the
// caller's ID token, so this cannot be spoofed by sending an arbitrary phone
// string in the request body.
//
// accountRecovery/{phoneKey} (phoneKey = digits-only phone) is maintained by
// admin/coach flows whenever a player's phone is set (see
// admin_repository.dart / coach_repository.dart) and maps a phone number to
// the Firebase Auth uid + email it belongs to.
// ─── Phone identity ───────────────────────────────────────────────────────────
//
// normalizePhone/phoneKey, transcribed from lib/src/core/utils/phone_utils.dart.
// Two normalisers drift; this one is marked as a copy so the next person knows
// which is the original.
function _foldDigits(s) {
  let out = "";
  for (const ch of String(s || "")) {
    const c = ch.codePointAt(0);
    if (c >= 0x0660 && c <= 0x0669) out += String.fromCharCode(0x30 + (c - 0x0660));
    else if (c >= 0x06f0 && c <= 0x06f9) out += String.fromCharCode(0x30 + (c - 0x06f0));
    else out += ch;
  }
  return out;
}
const _PHONE_SEPARATORS =
  /[\s()\-.\u00A0\u200B-\u200F\u202A-\u202E\u2066-\u2069]/g;

function normalizePhone(input) {
  let v = _foldDigits(input).replace(_PHONE_SEPARATORS, "").trim();
  if (!v) return "";
  if (v.startsWith("00")) v = "+" + v.slice(2);
  if (v.startsWith("+")) return v;
  if (v.startsWith("962")) return "+" + v;
  if (v.startsWith("0")) return "+962" + v.slice(1);
  return "+962" + v;
}

/// Digits only. Empty when the number cannot identify anybody — a country
/// code alone, or a fragment.
function phoneKeyOf(input) {
  const k = normalizePhone(input).replace(/[^0-9]/g, "");
  return k.length >= 11 && k !== "962" ? k : "";
}

// ─── syncPhoneKey ─────────────────────────────────────────────────────────────
// Derives users/{uid}.phoneKey from users/{uid}.phone, server-side.
//
// WHY A TRIGGER AND NOT A FIELD THE CLIENT WRITES
// ───────────────────────────────────────────────
// Six client paths create or edit a player, and every one of them would have
// to remember to normalise the phone the same way. One that forgets does not
// error — it produces an account that cannot be recovered, silently, and the
// only symptom appears months later when somebody taps "forgot password".
//
// The server derives it instead. The client keeps writing `phone` exactly as
// it does today, and no path can miss this.
exports.syncPhoneKey = functions.firestore
  .document("users/{uid}")
  .onWrite(async (change, context) => {
    if (!change.after.exists) return null;
    const after = change.after.data() || {};
    const before = change.before.exists ? change.before.data() || {} : {};

    const want = phoneKeyOf(after.phone || "");
    const have = after.phoneKey || "";
    if (want === have) return null;

    // Guard against a write loop: this function writes phoneKey, which fires
    // it again. The equality check above already stops the second pass, and
    // this second check makes that explicit rather than incidental.
    if ((before.phone || "") === (after.phone || "") &&
        (before.phoneKey || "") !== have) {
      return null;
    }

    await change.after.ref.update({
      phoneKey: want || FieldValue.delete(),
    });
    console.log(`[syncPhoneKey] ${context.params.uid}: "${have}" -> "${want}"`);
    return null;
  });

// Masks an email for display during recovery: "mohammad@gmail.com" becomes
// "m*******d@gmail.com". Enough for somebody to recognise their own address
// and not enough to learn a stranger's.
function _maskEmail(email) {
  const at = String(email || "").indexOf("@");
  if (at < 1) return "";
  const local = email.slice(0, at);
  const domain = email.slice(at);
  if (local.length <= 2) return local[0] + "*" + domain;
  return local[0] + "*".repeat(Math.min(local.length - 2, 8)) + local.slice(-1) + domain;
}

exports.resetPasswordViaPhone = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Phone OTP required.");
    }

    const verifiedPhone = context.auth.token.phone_number;
    if (!verifiedPhone) {
      throw new functions.https.HttpsError("failed-precondition", "No verified phone number.");
    }

    const newPassword = String((data && data.newPassword) || "").trim();
    if (newPassword.length < 6) {
      throw new functions.https.HttpsError("invalid-argument", "Password must be at least 6 characters.");
    }

    // The device the recovery is happening on. Verifying the SMS OTP already
    // proved ownership of this account, so we auto-rebind the one-device lock
    // to THIS device (and clear any stale pending change request) — otherwise
    // the legitimate owner gets locked out of their own account right after a
    // password reset and would have to wait for super-admin approval.
    const deviceId = String((data && data.deviceId) || "").trim();

    const db = getFirestore();
    const key = phoneKeyOf(verifiedPhone);
    if (!key) {
      throw new functions.https.HttpsError("invalid-argument", "Unusable phone number.");
    }

    // ── Who owns this number? ────────────────────────────────────────────────
    //
    // THIS IS THE ACCOUNT-TAKEOVER FIX.
    //
    // It used to read accountRecovery/{key}.uid and reset whatever it found.
    // That document holds ONE uid, and 68 of 269 accounts in this gym share a
    // phone with somebody else — brothers on a father's number, a family on
    // one line. So the index pointed at whichever account wrote to it last,
    // and a member proving ownership of a shared number was silently handed
    // control of a RELATIVE'S account. It did not error. It succeeded, on the
    // wrong person, and nothing anywhere reported it.
    //
    // The users collection is the source of truth; accountRecovery was only
    // ever an index over it, and an index that can disagree with its source
    // is worse than no index. This function runs with admin privileges, so it
    // can ask the source directly — the client still cannot, which is why the
    // collection exists at all.
    const q = await db.collection("users").where("phoneKey", "==", key).get();
    const owners = q.docs
      .filter((d) => d.data().isDeleted !== true)
      .map((d) => ({ uid: d.id, ...d.data() }));

    if (owners.length === 0) {
      throw new functions.https.HttpsError("not-found", "No account linked to this phone number.");
    }

    // Shared number. Refuse to guess, and hand back enough for the caller to
    // ask the human which account is theirs — a first name and a masked
    // email. Never a full email: proving control of a phone must not turn
    // into a way to read the addresses of everyone else who shares it.
    const chosenUid = String((data && data.chosenUid) || "").trim();
    if (owners.length > 1 && !chosenUid) {
      return {
        success: false,
        needsChoice: true,
        candidates: owners.map((o) => ({
          uid: o.uid,
          name: [o.firstName, o.lastName].filter(Boolean).join(" ").trim() || "—",
          emailHint: _maskEmail(o.email || ""),
        })),
      };
    }

    let uid = owners[0].uid;
    if (chosenUid) {
      // The choice is validated against the set the SERVER computed. A uid
      // sent by the client is otherwise just a uid — accepting it unchecked
      // would rebuild the same takeover through the front door.
      if (!owners.some((o) => o.uid === chosenUid)) {
        throw new functions.https.HttpsError(
          "permission-denied",
          "That account is not on this phone number.",
        );
      }
      uid = chosenUid;
    }

    try {
      await admin.auth().updateUser(uid, { password: newPassword });
    } catch (e) {
      throw _authUpdateError(e, uid);
    }
    console.log(`[resetPasswordViaPhone] Password reset: uid=${uid} phone=${verifiedPhone}`);

    // The player just set their own password — any admin-visible
    // temporaryPassword on file is now stale (wrong) and must never be shown
    // again. Clear it so the admin panel correctly falls back to "no
    // password on file" instead of silently displaying an outdated value.
    try {
      const update = {
        temporaryPassword: FieldValue.delete(),
        temporaryPasswordSet: false,
        updatedAt: FieldValue.serverTimestamp(),
      };
      // Rebind the one-device lock to the recovering device — ownership was
      // just proven by the SMS code — the same move as a self-service
      // transfer (transferDevice), so it counts against the same monthly
      // allowance. Over the allowance the password is still reset, but the
      // device must be approved like any other (see the device screen).
      const owner = owners.find((o) => o.uid === uid) || {};
      const moveDevice = !!deviceId &&
        String(owner.boundDeviceId || "") !== deviceId &&
        (!_isPlayerAccount(owner) ||
          _recentDeviceTransfers(owner, Date.now()).length < DEVICE_TRANSFER_LIMIT);
      if (moveDevice) {
        Object.assign(update, _deviceBindFields(
          { id: deviceId, name: String((data && data.deviceName) || "").slice(0, 60),
            platform: String((data && data.platform) || "").slice(0, 12) },
          _isPlayerAccount(owner) && String(owner.boundDeviceId || "")
            ? [..._recentDeviceTransfers(owner, Date.now()), Date.now()]
            : null,
        ));
      }
      await db.collection("users").doc(uid).update(update);
      if (moveDevice && String(owner.boundDeviceId || "")) {
        await _deviceEvent(db.collection("users").doc(uid), {
          type: "recovered",
          deviceId,
          fromDeviceId: String(owner.boundDeviceId || ""),
          fromDeviceName: String((owner.boundDevice && owner.boundDevice.name) || ""),
        });
      }
    } catch (e) {
      console.warn("[resetPasswordViaPhone] post-reset cleanup skipped:", e.message);
    }

    const email = (owners.find((o) => o.uid === uid) || {}).email || "";
    return { success: true, email };
  });

// ─── syncMyAccountRecovery ─────────────────────────────────────────────────────
// Self-service phone-change sync. Profile edits (player/coach editing their
// OWN phone from Settings) write straight to /users/{uid} from the client,
// which always succeeds — but /accountRecovery/{phoneKey} is locked to
// admins/coaches only (firestore.rules: canManageGym()), so a plain player
// could never legally write their own new mapping there, leaving
// forgot-password-via-phone broken for the number they just switched to.
//
// Call this (no arguments needed) right after a successful profile save that
// touched the phone field. It trusts nothing from the client — it re-reads
// the caller's own /users/{uid} doc (via context.auth.uid) as the source of
// truth, deletes any accountRecovery entries that still point at this uid
// under a stale/old phone key, and writes/refreshes the entry for the
// current phone. Self-healing: safe to call any time, not just on change.
exports.syncMyAccountRecovery = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Must be signed in.");
    }
    const uid = context.auth.uid;
    const db = getFirestore();

    const userSnap = await db.collection("users").doc(uid).get();
    if (!userSnap.exists) {
      throw new functions.https.HttpsError("not-found", "User profile not found.");
    }
    const userData = userSnap.data();
    const rawPhone = String(userData.phone || "").trim();
    const email = String(userData.email || userData.authEmail || "")
      .trim()
      .toLowerCase();
    const gymId = userData.gymId || "";
    const role = userData.role || "";

    let normalizedPhone = null;
    let currentKey = null;
    if (rawPhone) {
      if (rawPhone.startsWith("+")) {
        normalizedPhone = rawPhone;
      } else {
        const digits = rawPhone.replace(/\D/g, "");
        normalizedPhone = digits.startsWith("0")
          ? "+962" + digits.substring(1)
          : digits.startsWith("962")
          ? "+" + digits
          : "+962" + digits;
      }
      currentKey = normalizedPhone.replace(/\D/g, "");
    }

    // Clean up any stale entries pointing at this uid under a different
    // (old) phone key.
    const existingForUid = await db
      .collection("accountRecovery")
      .where("uid", "==", uid)
      .get();

    const batch = db.batch();
    let deleted = 0;
    for (const doc of existingForUid.docs) {
      if (doc.id !== currentKey) {
        batch.delete(doc.ref);
        deleted++;
      }
    }

    let written = false;
    if (currentKey) {
      const targetRef = db.collection("accountRecovery").doc(currentKey);
      const targetSnap = await targetRef.get();
      if (targetSnap.exists && targetSnap.data().uid !== uid) {
        throw new functions.https.HttpsError(
          "already-exists",
          "This phone number is already linked to another account."
        );
      }
      batch.set(
        targetRef,
        {
          uid,
          email,
          phone: normalizedPhone,
          gymId,
          role,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      written = true;
    }

    await batch.commit();
    console.log(
      `[syncMyAccountRecovery] uid=${uid} key=${currentKey} deleted=${deleted} written=${written}`
    );
    return { success: true, deleted, written };
  });

// ─── broadcastToAllUsers ──────────────────────────────────────────────────────
// Called from the Super Admin dashboard's broadcast dialog. Fans a
// notification out to every non-deleted user and logs it to sa_broadcasts.
// Ported over from the old functions/src/index.ts codebase — that file was
// never actually wired into the deployed functions/index.js, so this callable
// did not exist in production until now (found while cleaning up the orphaned
// TypeScript source).
// ─── broadcastToGym ───────────────────────────────────────────────────────────
//
// Super admin → every member of one gym, or every member of every gym.
//
// WHAT THIS REPLACES
// ──────────────────
// The web panel used to do this itself, and it only ever notified the gym
// OWNER: one write to gyms/{id}/super_admin_messages and one to
// users/{ownerId}/notifications. Players never received anything — so "بث لكل
// الأندية" reached a handful of owners while the panel reported success.
//
// Worse, the owner write was wrapped in `if (gym.ownerId)`. A gym with no owner
// on file got NO notification at all, and the panel still said "تم الإرسال".
// A send that quietly reaches nobody is the worst kind of bug in a broadcast
// tool: you only find out when someone asks why they never heard.
//
// Done here rather than in the browser for the same reasons broadcastToAllUsers
// is: the role check cannot be bypassed, the rate gate actually holds, and the
// fan-out finishes even if the admin closes the tab mid-send.
exports.broadcastToGym = functions
  .runWith({ timeoutSeconds: 300, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Must be signed in.");
    }

    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    const callerRole = (callerSnap.exists ? (callerSnap.data().role || "") : "").toLowerCase();
    if (callerRole !== "super_admin" && callerRole !== "superadmin" && callerRole !== "dev") {
      throw new functions.https.HttpsError("permission-denied", "Super admin only.");
    }

    const title = String((data && data.title) || "").trim();
    const body = String((data && data.body) || "").trim();
    const type = String((data && data.type) || "super_admin_message").trim();
    // Absent gymId means every gym — which is what the panel's "بث لكل
    // الأندية" always claimed to do.
    const gymId = data && data.gymId ? String(data.gymId).trim() : null;

    if (!title || !body) {
      throw new functions.https.HttpsError("invalid-argument", "title and body required.");
    }

    // Same 60s gate as broadcastToAllUsers, and the same doc — a gym broadcast
    // and a global one are both "the super admin just messaged a crowd", and
    // two of them inside a minute is a double-tap, not a plan.
    const gateRef = db.collection("sa_broadcasts").doc("_rateGate");
    await db.runTransaction(async (tx) => {
      const gate = await tx.get(gateRef);
      const last = gate.exists ? gate.data().lastSentAtMs || 0 : 0;
      if (Date.now() - last < 60 * 1000) {
        throw new functions.https.HttpsError(
          "resource-exhausted",
          "تم إرسال إشعار قبل قليل — انتظر دقيقة قبل الإرسال مرة أخرى.",
        );
      }
      tx.set(gateRef, { lastSentAtMs: Date.now(), lastSentBy: context.auth.uid });
    });

    // The gym inbox copy the owner's panel reads. Written per gym, alongside
    // the per-member notifications rather than instead of them.
    const gymIds = [];
    if (gymId) {
      gymIds.push(gymId);
    } else {
      const gymsSnap = await db.collection("gyms").get();
      for (const g of gymsSnap.docs) gymIds.push(g.id);
    }

    let batch = db.batch();
    let ops = 0;
    let sent = 0;
    let reachable = 0;
    const flush = async () => {
      if (ops > 0) {
        await batch.commit();
        batch = db.batch();
        ops = 0;
      }
    };
    const enqueue = async (ref, payload) => {
      batch.set(ref, payload);
      ops++;
      if (ops >= 400) await flush();
    };

    for (const gid of gymIds) {
      await enqueue(db.collection("gyms").doc(gid).collection("super_admin_messages").doc(), {
        title,
        body,
        type,
        gymId: gid,
        senderUid: context.auth.uid,
        senderRole: "super_admin",
        read: false,
        sentAt: FieldValue.serverTimestamp(),
      });
    }

    // Members. One query per gym rather than reading the whole users
    // collection — a where() on gymId is indexed and most sends target one gym.
    for (const gid of gymIds) {
      const members = await db.collection("users").where("gymId", "==", gid).get();
      for (const m of members.docs) {
        if (m.data().isDeleted === true) continue;
        await enqueue(
          db.collection("users").doc(m.id).collection("notifications").doc(),
          {
            title,
            body,
            type,
            route: "/dashboard",
            read: false,
            senderId: context.auth.uid,
            gymId: gid,
            createdAt: FieldValue.serverTimestamp(),
          },
        );
        sent++;
        if (m.data().fcmToken) reachable++;
      }
    }

    await flush();
    console.log(`[broadcastToGym] gyms=${gymIds.length} recipients=${sent} with a device=${reachable}`);
    return { sent, reachable, gyms: gymIds.length };
  });

exports.broadcastToAllUsers = functions
  .runWith({ timeoutSeconds: 300, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Must be signed in.");
    }

    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    const callerRole = (callerSnap.exists ? (callerSnap.data().role || "") : "").toLowerCase();
    if (callerRole !== "super_admin" && callerRole !== "superadmin" && callerRole !== "dev") {
      throw new functions.https.HttpsError("permission-denied", "Super admin only.");
    }

    const title = String((data && data.title) || "").trim();
    const body = String((data && data.body) || "").trim();
    const type = String((data && data.type) || "broadcast").trim();
    const route = String((data && data.route) || "/dashboard").trim();

    if (!title || !body) {
      throw new functions.https.HttpsError("invalid-argument", "title and body required.");
    }

    // Rate limit: at most one broadcast per 60s across all super admins. A
    // broadcast fans a notification out to EVERY user, so an accidental
    // double-tap (or a stuck retry) would otherwise spam the whole user base
    // twice. The gate is a single doc updated transactionally with the send
    // time; a second call inside the window is rejected before any write.
    const gateRef = db.collection("sa_broadcasts").doc("_rateGate");
    const MIN_GAP_MS = 60 * 1000;
    await db.runTransaction(async (tx) => {
      const gate = await tx.get(gateRef);
      const last = gate.exists ? gate.data().lastSentAtMs || 0 : 0;
      if (Date.now() - last < MIN_GAP_MS) {
        throw new functions.https.HttpsError(
          "resource-exhausted",
          "تم إرسال إشعار عام قبل قليل — انتظر دقيقة قبل الإرسال مرة أخرى.",
        );
      }
      tx.set(gateRef, { lastSentAtMs: Date.now(), lastSentBy: context.auth.uid });
    });

    // O3: fetch ALL users and filter deleted ones in code. A Firestore
    // `where("isDeleted", "!=", true)` query silently EXCLUDES every document
    // that has no isDeleted field at all — which is most legacy accounts — so
    // the "broadcast to everyone" was actually reaching only users who happen
    // to carry an explicit isDeleted:false. Reading the whole collection and
    // skipping only genuinely-deleted docs makes "everyone" mean everyone.
    const usersSnap = await db.collection("users").get();

    const BATCH_LIMIT = 400;
    let batch = db.batch();
    let opCount = 0;
    let sentTo = 0;
    // Of those, how many have a device to ring. Everyone gets the in-app
    // copy; only these get a notification outside the app.
    let reachable = 0;

    const flushBroadcast = async () => {
      if (opCount > 0) {
        await batch.commit();
        batch = db.batch();
        opCount = 0;
      }
    };

    for (const doc of usersSnap.docs) {
      if (doc.data().isDeleted === true) continue; // skip only real deletes
      const uid = doc.id;
      const notifRef = db.collection("users").doc(uid).collection("notifications").doc();

      batch.set(notifRef, {
        title,
        body,
        type,
        route,
        read: false,
        senderId: context.auth.uid,
        sentBy: context.auth.uid,
        createdAt: FieldValue.serverTimestamp(),
      });
      opCount++;
      sentTo++;
      if (doc.data().fcmToken) reachable++;

      if (opCount >= BATCH_LIMIT) await flushBroadcast();
    }

    await flushBroadcast();

    await db.collection("sa_broadcasts").add({
      title,
      body,
      type,
      route,
      sentBy: context.auth.uid,
      sentCount: sentTo,
      reachable,
      sentAt: FieldValue.serverTimestamp(),
    });

    console.log(`[broadcastToAllUsers] sent by ${context.auth.uid}, recipients=${sentTo}, with a device=${reachable}`);

    return { success: true, sentCount: sentTo, reachable };
  });

// ─── createMealVendor ─────────────────────────────────────────────────────────
// Super admin only. Creates a kitchen: an Auth account, its user document with
// role `vendor` + vendorId, and the vendors/{id} profile.
//
// THIS IS THE ONLY PLACE vendorId IS EVER GRANTED.
//
// firestore.rules lets a vendor read every order addressed to it — including a
// member's name, phone and home address. The whole boundary therefore rests on
// nobody being able to hand themselves that field. selfEditableFields() is an
// allowlist that omits it, the users rules never accept it from a client, and
// this function refuses anyone who is not a super admin. Three independent
// locks, because one of them will eventually be edited by someone who has
// forgotten why it was there.
//
// The password is generated here and returned ONCE, in the response. It is
// never stored in Firestore: a readable password on a document is a password
// that leaks with the document.
// ─── checkVendorLoginPhone ────────────────────────────────────────────────────
// Asked by «دخول المطبخ» BEFORE an SMS is sent: is this number a kitchen's
// sign-in phone? Without it the app had to sign in first and look second —
// and a number that belongs to a player or a coach signed that person in for
// a moment (their home screen flashed) before being signed out again.
// Answers only kitchen / not-kitchen / taken, nothing about who.
exports.checkVendorLoginPhone = functions
  .runWith({ timeoutSeconds: 15, memory: "256MB" })
  .https.onCall(async (data) => {
    const phone = normalizePhone(String((data && data.phone) || ""));
    if (!/^\+\d{10,15}$/.test(phone)) return { status: "invalid" };
    let user;
    try {
      user = await admin.auth().getUserByPhoneNumber(phone);
    } catch (e) {
      if (e && e.code === "auth/user-not-found") return { status: "none" };
      throw new functions.https.HttpsError("internal", "lookup failed");
    }
    const doc = await getFirestore().collection("users").doc(user.uid).get();
    const role = String((doc.exists && doc.data().role) || "").toLowerCase();
    return { status: role === "vendor" ? "vendor" : "other" };
  });

// ─── setVendorLoginPhone ─────────────────────────────────────────────────────
// Links a sign-in phone to an EXISTING kitchen account, so a kitchen created
// before phone login (email + password) can use «دخول المطبخ» with an SMS
// code. Super admin only. Refuses a number already on another Auth account —
// the phone would otherwise sign someone else in as this kitchen, or this
// kitchen in as them.
exports.setVendorLoginPhone = functions
  .runWith({ timeoutSeconds: 30, memory: "256MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Must be signed in.");
    }
    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    const callerRole = (callerSnap.exists ? (callerSnap.data().role || "") : "").toLowerCase();
    if (callerRole !== "super_admin" && callerRole !== "superadmin" && callerRole !== "dev") {
      throw new functions.https.HttpsError("permission-denied", "Super admin only.");
    }

    const vendorId = String((data && data.vendorId) || "").trim();
    const phone = normalizePhone(String((data && data.phone) || ""));
    if (!vendorId) throw new functions.https.HttpsError("invalid-argument", "vendorId required.");
    if (!/^\+\d{10,15}$/.test(phone)) {
      throw new functions.https.HttpsError("invalid-argument", "رقم الهاتف غير صحيح.");
    }

    const vRef = db.collection("vendors").doc(vendorId);
    const vSnap = await vRef.get();
    if (!vSnap.exists) throw new functions.https.HttpsError("not-found", "المطبخ مش موجود.");

    // The kitchen's account: ownerUid on the vendor, else the vendor user doc.
    let uid = String(vSnap.data().ownerUid || "");
    if (!uid) {
      const q = await db.collection("users")
        .where("vendorId", "==", vendorId).where("role", "==", "vendor").limit(1).get();
      if (!q.empty) uid = q.docs[0].id;
    }
    if (!uid) throw new functions.https.HttpsError("failed-precondition", "ما لقينا حساب المطبخ.");

    try {
      const other = await admin.auth().getUserByPhoneNumber(phone);
      if (other.uid !== uid) {
        throw new functions.https.HttpsError("already-exists", "هالرقم مربوط بحساب ثاني.");
      }
    } catch (e) {
      if (e instanceof functions.https.HttpsError) throw e;
      if (!e || e.code !== "auth/user-not-found") {
        throw new functions.https.HttpsError("internal", (e && e.message) || String(e));
      }
    }

    await admin.auth().updateUser(uid, { phoneNumber: phone });
    await vRef.set({ ownerPhone: phone, ownerUid: uid }, { merge: true });
    await db.collection("users").doc(uid).set({ phone }, { merge: true });
    console.log(`[setVendorLoginPhone] ${vendorId} → ${phone} by ${context.auth.uid}`);
    return { ok: true, phone };
  });

exports.createMealVendor = functions
  .runWith({ timeoutSeconds: 60, memory: "256MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Must be signed in.");
    }
    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    const callerRole = (callerSnap.exists ? (callerSnap.data().role || "") : "").toLowerCase();
    if (callerRole !== "super_admin" && callerRole !== "superadmin" && callerRole !== "dev") {
      throw new functions.https.HttpsError("permission-denied", "Super admin only.");
    }

    const name = String((data && data.name) || "").trim();
    const email = String((data && data.email) || "").trim().toLowerCase();
    const phone = String((data && data.phone) || "").trim();
    const description = String((data && data.description) || "").trim();
    const areas = Array.isArray(data && data.areas) ? data.areas.map(String) : [];
    const commissionPercent = Number((data && data.commissionPercent) || 0);
    const minOrderAmount = Number((data && data.minOrderAmount) || 0);
    // Partnership flow: the kitchen signs in with its phone + SMS code.
    // Email stays supported (the web panel still sends it).
    const loginPhone = (data && data.loginPhone) ? normalizePhone(String(data.loginPhone)) : "";
    const settlementCycle = ["weekly", "biweekly", "monthly"].includes(data && data.settlementCycle)
      ? data.settlementCycle : "weekly";
    const settlementMethod = ["cash", "bank", "cliq"].includes(data && data.settlementMethod)
      ? data.settlementMethod : "cash";
    const cancellationPolicy = String((data && data.cancellationPolicy) || "").trim().slice(0, 1000);

    if (!name || (!email && !loginPhone)) {
      throw new functions.https.HttpsError("invalid-argument", "name and a phone or email required.");
    }
    if (loginPhone && !/^\+\d{10,15}$/.test(loginPhone)) {
      throw new functions.https.HttpsError("invalid-argument", "رقم الهاتف غير صحيح.");
    }
    if (!(commissionPercent >= 0 && commissionPercent <= 100)) {
      throw new functions.https.HttpsError("invalid-argument", "commissionPercent must be 0..100.");
    }

    // Refuse to touch an existing account. Promoting whatever happens to sit
    // on this address — a player, a coach — would grant it the vendor read
    // scope, which is the one privilege escalation this whole design exists
    // to prevent.
    if (email) {
      try {
        await admin.auth().getUserByEmail(email);
        throw new functions.https.HttpsError(
          "already-exists",
          "هذا البريد مستخدم بالفعل — استخدم بريداً آخر للمطبخ.",
        );
      } catch (e) {
        if (e instanceof functions.https.HttpsError) throw e;
        if (e.code !== "auth/user-not-found") {
          throw new functions.https.HttpsError("internal", e.message || String(e));
        }
      }
    }
    // Same for the phone: never adopt an existing account (a player who owns
    // this number) into a kitchen.
    if (loginPhone) {
      try {
        await admin.auth().getUserByPhoneNumber(loginPhone);
        throw new functions.https.HttpsError(
          "already-exists",
          "هذا الرقم مستخدم بحساب آخر — استخدم رقماً آخر للمطبخ.",
        );
      } catch (e) {
        if (e instanceof functions.https.HttpsError) throw e;
        if (e.code !== "auth/user-not-found") {
          throw new functions.https.HttpsError("internal", e.message || String(e));
        }
      }
    }

    // Still crypto, never Math.random — a kitchen password is the key to every
    // delivery address that kitchen has ever been sent.
    //
    // WHY NOT randomBytes(15).toString("base64url") ANY MORE
    // ──────────────────────────────────────────────────────
    // That produced things like xK9_mQ2vTp-Lw8Zn4RbA: 20 characters mixing
    // case, digits, hyphens and underscores. It is read off a screen in the
    // super-admin panel, relayed to a kitchen owner by phone or WhatsApp, and
    // typed into a phone keyboard — a path with four chances to turn l into 1
    // or _ into -, and no way to recover, because password reset in this app
    // goes through phone OTP and a kitchen signs in with an email that has no
    // phone attached to it.
    //
    // NEXUS-4821-KFMR is 15 characters, unambiguous out loud, and carries
    // 10^4 * 24^4 ≈ 3.3e9 possibilities (24, not 26 — see the omissions
    // below). Weaker than the old string — and it
    // does not matter, because it is valid for exactly one login: the account
    // is created with temporaryPasswordSet, so the router forces a change
    // before the kitchen can reach any screen. Optimising the entropy of a
    // string that dies on first use, at the cost of the person having to type
    // it, is optimising the wrong end.
    //
    // I and O are left out of the letters on purpose; they are the pair that
    // gets read back as 1 and 0.
    const crypto = require("crypto");
    const LETTERS = "ABCDEFGHJKLMNPQRSTUVWXYZ"; // no I, no O
    const pick = (set, n) =>
      Array.from(crypto.randomBytes(n))
        .map((b) => set[b % set.length])
        .join("");
    // No dashes. NEXUS-4821-KFMR read as three separate things on the panel,
    // and a dash is one more character someone has to find on a phone
    // keyboard. Four letters then four digits — KFMR4821 — is the same
    // 24^4 * 10^4 ≈ 3.3e9 space in 8 characters, and still temporary: the
    // account is created with temporaryPasswordSet.
    const password = `${pick(LETTERS, 4)}${pick("0123456789", 4)}`;

    // ── The kitchen's own join code ───────────────────────────────────────
    //
    // DIGITS ONLY, AND SIX OF THEM.
    //
    // Not a style choice. The field this is typed into carries
    // FilteringTextInputFormatter.digitsOnly — the keyboard is numeric and
    // the formatter drops every non-digit as it is typed. A code of
    // MATBAKH-4821, or the word KITCHEN, cannot be entered at all: the
    // letters never reach the controller. The first version of this was
    // exactly that, and it would have shipped a code nobody could type.
    //
    // Six digits rather than four: gym codes live in the same field and are
    // numeric too (GYM-2847 stores as 2847), so a four-digit kitchen code
    // shares a shape with them and could collide. Starting at 900000 puts
    // kitchen codes in a band gyms do not use.
    //
    // Typed into the gym-code field on the first screen after onboarding,
    // which is not skippable and which a kitchen cannot satisfy with a gym
    // code because it belongs to no gym.
    //
    // WHAT IT IS AND IS NOT
    // ─────────────────────
    // It is a routing key, not a credential. It decides which screen comes
    // next and nothing else — whoever types it lands on the ordinary login
    // form, where Firebase Auth still has to accept an email and a password.
    // The kitchen is identified by its EMAIL at sign-in; this code never
    // decides whose dashboard opens.
    //
    // Unique per kitchen so the code can be handed out, recognised, and
    // revoked one kitchen at a time — which a single shared constant cannot
    // do.
    //
    // Uniqueness is enforced by the document id below, not by this loop: the
    // loop only avoids burning a retry on a collision we can see coming.
    // batch.create() is what actually refuses a duplicate.
    let joinCode = "";
    for (let attempt = 0; attempt < 8; attempt++) {
      // 900000–999999. crypto, not Math.random — not because this is a
      // secret (it is not) but because Math.random seeded per instance would
      // hand consecutive kitchens neighbouring codes.
      const n = 900000 + (crypto.randomBytes(4).readUInt32BE(0) % 100000);
      const candidate = String(n);
      const taken = await db.collection("vendorCodes").doc(candidate).get();
      if (!taken.exists) {
        joinCode = candidate;
        break;
      }
    }
    if (!joinCode) {
      throw new functions.https.HttpsError(
        "resource-exhausted",
        "تعذّر توليد كود فريد للمطبخ — حاول مرة أخرى.",
      );
    }

    const authUser = await admin.auth().createUser({
      displayName: name,
      ...(email ? { email, password, emailVerified: true } : {}),
      ...(loginPhone ? { phoneNumber: loginPhone } : {}),
    });
    const uid = authUser.uid;
    const vendorId = `VENDOR-${uid.slice(0, 8).toUpperCase()}`;

    try {
      const batch = db.batch();
      // The public lookup. batch.create() — NOT set() — because the document
      // id IS the uniqueness constraint: create fails if the code is already
      // taken, and the whole batch fails with it, so two kitchens can never
      // end up sharing a code even if the check above raced.
      //
      // Deliberately tiny. firestore.rules exposes this collection to signed-
      // OUT readers (the code has to be resolvable before anyone can log in),
      // so it carries the vendorId and nothing else. The vendors document
      // stays behind signedIn() because it holds the kitchen's phone number,
      // its owner's uid and the commission rate agreed with it.
      batch.create(db.collection("vendorCodes").doc(joinCode), {
        vendorId,
        createdAt: FieldValue.serverTimestamp(),
      });
      batch.set(db.collection("vendors").doc(vendorId), {
        name,
        description,
        phone,
        areas,
        logoUrl: "",
        // Stored on the kitchen too, so the super-admin panel can show it on
        // the row months later without a second lookup. vendorCodes is the
        // authority; this is a copy for display.
        joinCode,
        // Hidden from players until the kitchen finishes its setup and the
        // super admin presses «تفعيل» (status → active, isActive → true).
        isActive: false,
        status: "pending_setup",
        ownerPhone: loginPhone,
        settlementCycle,
        settlementMethod,
        cancellationPolicy,
        deliveryEnabled: true,
        pickupEnabled: false,
        commissionPercent,
        minOrderAmount,
        ownerUid: uid,
        createdAt: FieldValue.serverTimestamp(),
        createdBy: context.auth.uid,
      });
      batch.set(db.collection("users").doc(uid), {
        uid,
        email: email || "",
        role: "vendor",
        vendorId,
        firstName: name,
        lastName: "",
        phone: loginPhone || phone,
        // No gymId ON PURPOSE. A kitchen is not a member of any club, and
        // isSameGym() must never return true for it.
        isActive: true,
        // Forces /change_password on the very first sign-in.
        //
        // app_router.dart reads exactly this field name into
        // _temporaryPasswordSet, and mustChangePassword outranks every gate
        // below it except a forced app update — so the kitchen cannot reach
        // its dashboard, or anything else, while the generated password is
        // still live.
        //
        // Without it the string printed once in the super-admin panel stays
        // the account's real password forever, held by whoever read that
        // screen or photographed it.
        // A phone-only kitchen has no password to change — the SMS code is
        // its sign-in — so it must not be sent to /change_password.
        temporaryPasswordSet: !!email && !loginPhone,
        // TRUE, not false.
        //
        // The consent screen presents gym membership terms written for
        // players. A kitchen is not a member of any gym — it has no gymId at
        // all — so that screen has nothing to say to it, and the router's
        // consent gate would have trapped every kitchen on a page of text
        // about somebody else's contract with no way past.
        //
        // The kitchen's own agreement is the commercial one made off-app when
        // its account was commissioned, which is what this flag records.
        termsAccepted: true,
        createdAt: FieldValue.serverTimestamp(),
        createdBy: context.auth.uid,
      });
      await batch.commit();
    } catch (e) {
      // Leave no Auth account behind that no document explains. An orphaned
      // account is exactly the state that took a repair script to undo the
      // last time it happened here.
      await admin.auth().deleteUser(uid).catch(() => {});
      throw new functions.https.HttpsError("internal", e.message || String(e));
    }

    console.log(`[createMealVendor] ${vendorId} (${joinCode}) by ${context.auth.uid}`);
    // password travels back exactly once and is never persisted.
    // joinCode is safe to return again later — it is stored on the vendor.
    return {
      success: true, vendorId, uid, email, joinCode, loginPhone,
      ...(email ? { password } : {}),
    };
  });

// ─── sendSubscriptionReminders ────────────────────────────────────────────────
// Scheduled daily at 08:00 Asia/Amman. Sends expiry warnings at 3d / 2d / 1d /
// 0d before subscriptionEnd, plus a payment-due reminder when a balance is
// outstanding. Also ported over from the orphaned functions/src/index.ts —
// this scheduled job was never actually running in production before now.
function _buildExpiryMessage(daysLeft, name) {
  switch (daysLeft) {
    case 3:
      return {
        title: "⚠️ اشتراكك ينتهي بعد 3 أيام",
        body: `${name}، اشتراكك ينتهي بعد 3 أيام. تواصل مع المدرب لتجديده قبل فوات الأوان.`,
      };
    case 2:
      return {
        title: "⚠️ اشتراكك ينتهي بعد يومين",
        body: `${name}، تبقّى يومان فقط على انتهاء اشتراكك. جدّد الآن!`,
      };
    case 1:
      return {
        title: "🔔 اشتراكك ينتهي غداً!",
        body: `${name}، اشتراكك ينتهي غداً. تواصل مع المدرب فوراً لتجديده.`,
      };
    case 0:
      return {
        title: "❌ انتهى اشتراكك اليوم",
        body: `${name}، انتهى اشتراكك اليوم. تواصل مع المدرب لتجديده والاستمرار في تدريبك.`,
      };
    default:
      return { title: "تذكير الاشتراك", body: "" };
  }
}

// ─── sendDailyNudges ──────────────────────────────────────────────────────────
//
// Evening check-in: did the player train on a day they were meant to, and did
// they finish the meals they logged against?
//
// WHY 20:00 AND NOT THE 08:00 SLOT THE SUBSCRIPTION REMINDER USES
// ───────────────────────────────────────────────────────────────
// "You haven't trained today" at 8am is not a reminder, it is a statement about
// a day that has not happened. 20:00 is late enough for the absence to be real
// and early enough that the player can still do something about it.
//
// WHAT IT WILL NOT DO
// ───────────────────
//  • It never nudges once the week's workouts are all done, and never on a
//    day the player has already trained. There is no such thing as a "rest
//    day" to skip any more: the plan is a POOL of workouts for the week and
//    the player picks when to do them, so the only thing worth saying is how
//    many are left and how long is left to do them in.
//  • It never nudges a player who turned reminders off (`nudgesEnabled`).
//  • It writes at most one of each kind per player per day: the notification id
//    is derived from the date, so a retry or a double schedule overwrites
//    rather than duplicates.
/// 'yyyy-MM-dd' for a Date, in the gym's timezone rather than UTC.
function _dayKey(d) {
  return d.toLocaleDateString("en-CA", { timeZone: "Asia/Amman" });
}

/// The Saturday that starts this week, as a 'yyyy-MM-dd' key.
///
/// Mirrors weekStartSaturday() in week_pool_engine.dart. JS getDay() is
/// 0=Sun..6=Sat, so Saturday is 6 and the step back is (getDay() + 1) % 7:
/// Sat->0, Sun->1, Mon->2 ... Fri->6.
function _weekStartKey(d) {
  const start = new Date(d);
  start.setDate(start.getDate() - ((d.getDay() + 1) % 7));
  return _dayKey(start);
}

exports.sendDailyNudges = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .pubsub.schedule("0 20 * * *")
  .timeZone("Asia/Amman")
  .onRun(async (_context) => {
    const db = getFirestore();
    const now = new Date();
    const todayKey = _dayKey(now);

    const snap = await db.collection("users").where("role", "==", "player").get();

    let batch = db.batch();
    let ops = 0;
    let trained = 0;
    let meals = 0;

    const flush = async () => {
      if (ops > 0) {
        await batch.commit();
        batch = db.batch();
        ops = 0;
      }
    };
    const enqueue = async (ref, data) => {
      batch.set(ref, data);
      ops++;
      if (ops >= 400) await flush();
    };

    for (const doc of snap.docs) {
      const data = doc.data();
      if (data.isDeleted === true) continue;
      if (data.isActive === false) continue;
      // Default ON — absent means the player never touched the switch.
      if (data.nudgesEnabled === false) continue;

      const uid = doc.id;
      const name = [data.firstName, data.lastName].filter(Boolean).join(" ") || "";
      const notifCol = db.collection("users").doc(uid).collection("notifications");

      const appData = db.collection("users").doc(uid).collection("appData");
      const [setupSnap, sourceSnap, coachSnap] = await Promise.all([
        appData.doc("split_setup").get(),
        // 'plan_prefs', not 'plan_source' — the provider is named
        // planSourceProvider but the document it reads is plan_prefs. Getting
        // this wrong is silent: the read succeeds, returns nothing, and every
        // player looks like a self-plan follower.
        appData.doc("plan_prefs").get(),
        appData.doc("coach_plan").get(),
      ]);

      // ── How big is the week's pool? ──────────────────────────────────────
      const followsCoach = (sourceSnap.data()?.source || "self") === "coach";
      let poolSize;
      if (followsCoach) {
        poolSize = Object.keys(coachSnap.data()?.days || {}).length;
      } else {
        // daysPerWeek is what the player chose in setup; trainingDays is the
        // same count expressed as weekday names. Either gives the size, and
        // the names no longer mean anything.
        const setup = setupSnap.data() || {};
        poolSize =
          Number(setup.daysPerWeek) ||
          (setup.trainingDays || []).length ||
          0;
      }

      // ── Workout nudge ────────────────────────────────────────────────────
      // Not on a day the player already had the inactivity nudge (18:00):
      // two "go train" messages two hours apart is nagging, not help.
      const inactivityToday = data.lastInactivityNudgeDay === todayKey;
      if (poolSize > 0 && !inactivityToday) {
        // This week's sessions, Saturday onwards. Capped at 7 because one
        // workout a day means a week cannot hold more, so a long history
        // still costs at most seven reads.
        const weekStart = _weekStartKey(now);
        const weekSessions = await db
          .collection("users")
          .doc(uid)
          .collection("workoutHistory")
          .where("timestampIso", ">=", weekStart)
          .orderBy("timestampIso", "desc")
          .limit(7)
          .get();

        const doneDays = new Set();
        let trainedToday = false;
        for (const d of weekSessions.docs) {
          const iso = d.data()?.timestampIso || "";
          if (!iso) continue;
          const key = iso.slice(0, 10);
          doneDays.add(key);
          if (key === todayKey) trainedToday = true;
        }

        const left = Math.max(0, poolSize - doneDays.size);

        // Days remaining to use, today included. Friday is index 6, so on a
        // Wednesday (index 4) there are three left: Wed, Thu, Fri.
        const daysLeft = 7 - ((now.getDay() + 1) % 7);

        // Nothing to say when the week is finished, or when today already
        // has its session. Silence is the correct message in both cases.
        if (left > 0 && !trainedToday) {
          trained++;
          const urgent = left >= daysLeft;
          await enqueue(notifCol.doc(`nudge_workout_${todayKey}`), {
            title: urgent ? "⏳ باقي وقت قليل" : "💪 تمرينك لسّا مستنّيك",
            body: urgent
              ? `باقي عندك ${left} تمارين و${daysLeft} أيام. لو ما بلّشت اليوم رح يفوتك.`
              : name
                ? `${name}، باقي عندك ${left} تمارين هالأسبوع و${daysLeft} أيام. اختار واحد وابدأ.`
                : `باقي عندك ${left} تمارين هالأسبوع و${daysLeft} أيام. اختار واحد وابدأ.`,
            type: "workout_nudge",
            route: "/dashboard",
            read: false,
            createdAt: FieldValue.serverTimestamp(),
          });
        }
      }

      // ── Meals nudge ──────────────────────────────────────────────────────
      //
      // Only for a player who HAS a plan for today. An empty tracking doc means
      // no meals were ever assigned, not that the player skipped them — and
      // "you didn't finish your 0 meals" is not a message worth sending.
      const trackingSnap = await db
        .collection("users")
        .doc(uid)
        .collection("daily_nutrition")
        .doc(todayKey)
        .get();

      const tracking = trackingSnap.data()?.coachMealTracking;
      if (Array.isArray(tracking) && tracking.length > 0) {
        const done = tracking.filter((m) => m && m.completed === true).length;
        const total = tracking.length;

        if (done < total) {
          meals++;
          const left = total - done;
          await enqueue(notifCol.doc(`nudge_meals_${todayKey}`), {
            title: "🍽️ باقي عندك وجبات",
            body:
              done === 0
                ? `ما سجّلت ولا وجبة اليوم من أصل ${total}. كمّل قبل ما ينتهي اليوم.`
                : `خلّصت ${done} من ${total}. باقي ${left} — كمّلهم.`,
            type: "meals_nudge",
            route: "/dashboard",
            read: false,
            createdAt: FieldValue.serverTimestamp(),
          });
        }
      }
    }

    await flush();
    console.log(
      `[sendDailyNudges] ${snap.size} players · workout=${trained} · meals=${meals} · day=${todayKey}`,
    );
  });

// ─── Adaptive coaching: plan suggestions ──────────────────────────────────────
//
// After each workout the player rates it (easy … too hard) and may flag pain.
// That write lands on the session doc as `feedback`, and this trigger reads
// the player's last few sessions to suggest ONE concrete change per exercise
// when the numbers clearly call for it. It never changes a plan by itself:
// every suggestion waits for the coach — or, for a player without a coach,
// the player — to approve, edit or reject it.
//
// THE RULES (per exercise, over its last appearances)
//  • up    — the last 2 times: every set done at the TOP of the rep range, and
//            not rated hard. → +5% weight (at least +2.5 kg), rounded to 2.5;
//            bodyweight → one more set (max 5).
//  • down  — the last 2 times: sets missed, reps under the range, or rated
//            "too hard". → −10% weight; bodyweight → rep range lowered by 2.
//  • stall — the last 3 times: same weight, reps not improving, neither easy
//            nor failing. → a lighter week (−10%) to break the plateau.
//  • pain  — the player flagged it. → NO load change; the coach is told.
// One pending suggestion per exercise (a newer one replaces it), nothing new
// for 10 days after a decision on it, and at most 3 per workout.

function _parseRepRange(reps) {
  const m = String(reps || "").match(/(\d+)\s*[-–]\s*(\d+)/);
  if (m) return [Number(m[1]), Number(m[2])];
  const n = parseInt(reps, 10);
  return Number.isFinite(n) && n > 0 ? [n, n] : null;
}

function _round25(x) {
  return Math.max(0, Math.round(x / 2.5) * 2.5);
}

function _exerciseSlug(name) {
  return String(name || "")
    .toLowerCase()
    .replace(/[^a-z0-9؀-ۿ]+/g, "_")
    .replace(/^_+|_+$/g, "")
    .slice(0, 80) || "exercise";
}

/// [trustRir] false during the player's first weeks: "how many reps were
/// left" is a skill people learn, and early answers are mostly guesses, so
/// the suggestions lean on reps, sets and the session rating alone until then.
function _appearance(exLog, feedback, trustRir = true) {
  const sets = Array.isArray(exLog.sets) ? exLog.sets : [];
  const range = _parseRepRange(exLog.targetReps);
  const done = sets.filter((x) => x && !x.skipped);
  const reps = done.map((x) => parseInt(x.reps, 10)).filter(Number.isFinite);
  const kgs = done.map((x) => parseFloat(x.kg)).filter(Number.isFinite);
  const rirs = !trustRir ? [] : done
    .map((x) => (typeof x.rir === "number" ? x.rir : null))
    .filter((v) => v !== null);
  const rating = feedback && typeof feedback.rating === "number" ? feedback.rating : null;
  const avgRir = rirs.length ? rirs.reduce((a, b) => a + b, 0) / rirs.length : null;
  const allDone = sets.length > 0 && done.length === sets.length;
  const topReps = !!range && reps.length > 0 && reps.length === done.length &&
    reps.every((r) => r >= range[1]);
  const underReps = !!range && reps.some((r) => r < range[0]);
  return {
    range,
    allDone,
    topReps,
    underReps,
    anySkipped: done.length < sets.length,
    avgRir,
    rating,
    maxKg: kgs.length ? Math.max(...kgs) : 0,
    maxReps: reps.length ? Math.max(...reps) : 0,
    targetSets: Number(exLog.targetSets) || sets.length || 0,
    targetReps: String(exLog.targetReps || ""),
    targetWeight: Number(exLog.targetWeight) || 0,
    easy: allDone && topReps && !(rating !== null && rating >= 3) &&
      !(avgRir !== null && avgRir < 1),
    hard: done.length < sets.length || underReps || rating === 4 ||
      (avgRir !== null && avgRir === 0 && rating !== null && rating >= 3),
  };
}

function _fmtKg(x) {
  return Number.isInteger(x) ? String(x) : x.toFixed(1);
}

/// One suggestion for an exercise from its appearances (newest first), or null.
function _suggestFor(name, apps) {
  const a = apps[0];
  if (!a) return null;
  const w = a.targetWeight > 0 ? a.targetWeight : a.maxKg;
  const cur = { sets: a.targetSets, reps: a.targetReps, weight: w };

  if (apps.length >= 2 && apps[0].easy && apps[1].easy) {
    const hi = a.range ? a.range[1] : null;
    const rirNote = a.avgRir !== null && a.avgRir >= 2
      ? { ar: ` وضل معك تقريباً ${Math.round(a.avgRir)} تكرارات`, en: ` with about ${Math.round(a.avgRir)} reps left` }
      : { ar: "", en: "" };
    if (w > 0) {
      const nw = _round25(Math.max(w * 1.05, w + 2.5));
      return {
        kind: "weight_up",
        current: cur,
        proposed: { ...cur, weight: nw },
        reasonAr: `آخر جلستين خلّصت كل الجولات بأعلى التكرار${hi ? ` (${hi})` : ""}${rirNote.ar}. وقت ترفع الوزن من ${_fmtKg(w)} لـ ${_fmtKg(nw)} كغ.`,
        reasonEn: `Last two sessions: every set done at the top of the range${hi ? ` (${hi})` : ""}${rirNote.en}. Time to go from ${_fmtKg(w)} to ${_fmtKg(nw)} kg.`,
      };
    }
    if (cur.sets > 0 && cur.sets < 5) {
      return {
        kind: "volume_up",
        current: cur,
        proposed: { ...cur, sets: cur.sets + 1 },
        reasonAr: `آخر جلستين خلّصت كل الجولات بأعلى التكرار${rirNote.ar}. جولة زيادة (${cur.sets + 1} بدل ${cur.sets}).`,
        reasonEn: `Last two sessions: every set at the top of the range${rirNote.en}. One more set (${cur.sets + 1} instead of ${cur.sets}).`,
      };
    }
    return null;
  }

  if (apps.length >= 2 && apps[0].hard && apps[1].hard) {
    const why = a.rating === 4
      ? { ar: "قيّمت الجلسة صعب كثير", en: "you rated the session too hard" }
      : a.anySkipped
        ? { ar: "ما قدرت تكمّل كل الجولات", en: "sets were left unfinished" }
        : { ar: "التكرارات كانت أقل من المطلوب", en: "reps fell short of the range" };
    if (w > 0) {
      const nw = _round25(w * 0.9);
      if (nw > 0 && nw < w) {
        return {
          kind: "weight_down",
          current: cur,
          proposed: { ...cur, weight: nw },
          reasonAr: `آخر جلستين ${why.ar}. تخفيف الوزن من ${_fmtKg(w)} لـ ${_fmtKg(nw)} كغ بيخلّيك تكمّل الجولات بأداء صح.`,
          reasonEn: `Last two sessions: ${why.en}. Dropping from ${_fmtKg(w)} to ${_fmtKg(nw)} kg lets you finish every set with good form.`,
        };
      }
    }
    if (a.range && a.range[0] > 3) {
      const lo = Math.max(1, a.range[0] - 2);
      const hi = Math.max(lo, a.range[1] - 2);
      const nr = lo === hi ? String(lo) : `${lo}-${hi}`;
      return {
        kind: "reps_down",
        current: cur,
        proposed: { ...cur, reps: nr },
        reasonAr: `آخر جلستين ${why.ar}. نزّل التكرار لـ ${nr} لحد ما تقوى عليه.`,
        reasonEn: `Last two sessions: ${why.en}. Lower the reps to ${nr} until it gets easier.`,
      };
    }
    return null;
  }

  if (apps.length >= 3 && w > 0) {
    const [n, m, o] = apps;
    const sameW = n.maxKg > 0 && n.maxKg === m.maxKg && m.maxKg === o.maxKg;
    const noGain = n.maxReps <= o.maxReps;
    if (sameW && noGain && !n.easy && !n.hard) {
      const nw = _round25(w * 0.9);
      if (nw > 0 && nw < w) {
        return {
          kind: "deload",
          current: cur,
          proposed: { ...cur, weight: nw },
          reasonAr: `3 جلسات على نفس الوزن (${_fmtKg(n.maxKg)} كغ) بدون تحسّن بالتكرار. أسبوع أخف (${_fmtKg(nw)} كغ) بيساعدك تكسر الثبات وترجع أقوى.`,
          reasonEn: `3 sessions at the same weight (${_fmtKg(n.maxKg)} kg) with no rep gains. A lighter week (${_fmtKg(nw)} kg) helps break the plateau.`,
        };
      }
    }
  }
  return null;
}

exports.onWorkoutFeedback = functions.firestore
  .document("users/{uid}/workoutHistory/{sessionId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    // Only the moment the rating is first attached.
    if (before.feedback || !after.feedback) return null;

    const { uid, sessionId } = context.params;
    const db = getFirestore();
    const userRef = db.collection("users").doc(uid);
    const user = (await userRef.get()).data() || {};
    const name = [user.firstName, user.lastName].filter(Boolean).join(" ").trim() || "لاعب";

    // Who decides: the coach for a coach-plan session, the player otherwise.
    const coachUid = user.assignedCoachUid || null;
    const target = after.source === "coach" && coachUid ? "coach" : "self";
    const routineId = after.routineId || null;
    const routineName = after.routineName || "";

    const pain = Array.isArray(after.feedback.painExercises)
      ? after.feedback.painExercises.filter((x) => typeof x === "string")
      : [];

    // The player's recent sessions, newest first (this one included).
    const recent = await userRef.collection("workoutHistory")
      .orderBy("timestampIso", "desc").limit(10).get();
    const sessions = recent.docs.map((d) => d.data());

    const sugCol = userRef.collection("planSuggestions");
    const cooldownMs = 10 * 86400000;
    const writes = [];

    // Reps-in-reserve calibration: ignored for the first two weeks of
    // logging (one week for someone training 3+ years — their sense of it is
    // already reliable). See _appearance.
    let trustRir = true;
    let tired = false;
    try {
      const [firstSnap, setupSnap, reviewSnap] = await Promise.all([
        userRef.collection("workoutHistory").orderBy("timestampIso", "asc").limit(1).get(),
        userRef.collection("appData").doc("split_setup").get(),
        userRef.collection("weeklyReviews").orderBy("createdAt", "desc").limit(1).get(),
      ]);
      const firstIso = firstSnap.empty ? "" : String(firstSnap.docs[0].data().timestampIso || "");
      const firstMs = Date.parse(firstIso);
      const years = Number(((setupSnap.data() || {}).setupData || {}).yearsTraining);
      const calibrationMs = (years >= 3 ? 7 : 14) * 86400000;
      trustRir = Number.isFinite(firstMs) && Date.now() - firstMs >= calibrationMs;
      // A hard week in the weekly review (poor sleep, low energy or heavy
      // soreness in two areas) holds every "do more" suggestion until the
      // player reports a better one. Only a review from the last 8 days counts.
      if (!reviewSnap.empty) {
        const r = reviewSnap.docs[0].data();
        const at = r.createdAt && r.createdAt.toMillis ? r.createdAt.toMillis() : 0;
        tired = r.fatigue === true && Date.now() - at < 8 * 86400000;
      }
    } catch (e) {
      console.warn("[onWorkoutFeedback] calibration/review read failed:", e.message);
    }

    // ── Pain: tell, don't adjust ──────────────────────────────────────────
    for (const ex of pain) {
      writes.push({
        id: `pain_${_exerciseSlug(ex)}`,
        data: {
          kind: "pain",
          exercise: ex,
          routineId,
          routineName,
          target,
          current: null,
          proposed: null,
          reasonAr: `اللاعب حسّ بألم بتمرين ${ex}. ما في اقتراح تلقائي لهاد التمرين — راجع معه قبل الجلسة الجاية.`,
          reasonEn: `The player felt pain in ${ex}. No automatic suggestion for it — check in before the next session.`,
        },
      });
    }

    // ── Load suggestions ─────────────────────────────────────────────────
    const log = Array.isArray(after.exercisesLog) ? after.exercisesLog : [];
    let made = 0;
    for (const exLog of log) {
      if (made >= 3) break;
      const exName = exLog && exLog.name;
      if (!exName || pain.includes(exName)) continue;
      // Old sessions logged before targets existed cannot be judged.
      if (exLog.targetReps === undefined) continue;

      const apps = [];
      for (const s of sessions) {
        const e = (s.exercisesLog || []).find((x) => x && x.name === exName);
        if (e && e.targetReps !== undefined) apps.push(_appearance(e, s.feedback, trustRir));
        if (apps.length >= 3) break;
      }
      const sug = _suggestFor(exName, apps);
      if (!sug) continue;
      if (tired && (sug.kind === "weight_up" || sug.kind === "volume_up")) continue;
      writes.push({
        id: _exerciseSlug(exName),
        data: { ...sug, exercise: exName, routineId, routineName, target },
      });
      made++;
    }

    let written = 0;
    for (const w of writes) {
      const ref = sugCol.doc(w.id);
      const prev = (await ref.get()).data();
      // Respect a recent decision on the same exercise.
      const decidedAt = prev?.decidedAt?.toDate?.()?.getTime?.() || 0;
      if (prev && prev.status !== "pending" && Date.now() - decidedAt < cooldownMs) continue;
      await ref.set({
        ...w.data,
        status: "pending",
        sessionId,
        createdAt: FieldValue.serverTimestamp(),
        decidedAt: null,
        decidedBy: null,
      });
      written++;
    }
    if (written === 0) return null;

    // Counters the coach's lists read from the player doc.
    const pendingCount = (await sugCol.where("status", "==", "pending").count().get()).data().count;
    await userRef.update({
      pendingPlanSuggestions: pendingCount,
      ...(pain.length ? { lastPainFlagAt: FieldValue.serverTimestamp() } : {}),
    });

    // Tell whoever decides.
    const loadCount = writes.filter((w) => w.data.kind !== "pain").length;
    if (target === "coach") {
      const title = pain.length ? "⚠️ لاعب حسّ بألم" : "💡 اقتراح لتعديل خطة";
      const body = pain.length
        ? `${name} حسّ بألم بـ ${pain.join("، ")}. شوف التفاصيل وراجع معه.`
        : `${name}: ${loadCount} اقتراح لتعديل خطته حسب أدائه. راجعها ووافق أو عدّل.`;
      await db.collection("users").doc(coachUid).collection("notifications").add({
        title, body, type: "plan_suggestion", route: "/coach_dashboard",
        playerId: uid, read: false, senderId: uid,
        createdAt: FieldValue.serverTimestamp(),
      });
    } else {
      // Pain on the player's OWN plan: the app has already acted (the
      // exercise left the plan, the area rests two weeks) and doesn't
      // diagnose — but their coach should know and check in. Before, only
      // lastPainFlagAt was set, which the coach saw only by opening a list.
      if (pain.length && coachUid) {
        await db.collection("users").doc(coachUid).collection("notifications").add({
          title: "🩹 لاعبك حسّ بألم",
          body: `${name} حسّ بألم بـ ${pain.join("، ")} بخطته التلقائية. التطبيق شال التمرين وريّح المنطقة أسبوعين. راجع معه، وإذا ضل الوجع وجّهه لمختص.`,
          type: "plan_suggestion", route: "/coach_dashboard",
          playerId: uid, read: false, senderId: uid,
          createdAt: FieldValue.serverTimestamp(),
        });
      }
    }
    if (target !== "coach" && loadCount > 0) {
      await userRef.collection("notifications").add({
        title: "💡 خطتك جاهزة تتطوّر",
        body: `عندك ${loadCount} اقتراح لتعديل تمارينك حسب أدائك. راجعها بصفحة التمرين.`,
        type: "plan_suggestion", route: "/dashboard", read: false,
        senderId: uid, createdAt: FieldValue.serverTimestamp(),
      });
    }
    return null;
  });

/// When a suggestion is decided: refresh the pending counter, and tell a
/// coach-plan player what their coach changed.
exports.onPlanSuggestionDecided = functions.firestore
  .document("users/{uid}/planSuggestions/{sid}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    if (before.status !== "pending" || after.status === "pending") return null;

    const { uid } = context.params;
    const db = getFirestore();
    const userRef = db.collection("users").doc(uid);
    const pendingCount = (await userRef.collection("planSuggestions")
      .where("status", "==", "pending").count().get()).data().count;
    await userRef.update({ pendingPlanSuggestions: pendingCount });

    if (after.target === "coach" && after.decidedBy && after.decidedBy !== uid) {
      await _logCoachAction(after.decidedBy, "decisions");
    }

    const applied = after.status === "approved" || after.status === "edited";
    if (applied && after.target === "coach" && after.kind !== "pain") {
      const p = after.applied || after.proposed || {};
      const detail = after.kind === "weight_up" || after.kind === "weight_down" || after.kind === "deload"
        ? `${after.exercise}: ${_fmtKg(Number(after.current?.weight) || 0)} ← ${_fmtKg(Number(p.weight) || 0)} كغ`
        : after.kind === "volume_up"
          ? `${after.exercise}: ${p.sets} جولات`
          : after.kind === "reps_down"
            ? `${after.exercise}: ${p.reps} تكرار`
            : after.kind === "muscle_lighten"
              ? `${MUSCLE_AR[after.muscle] || after.exercise}: أسبوع أخف`
              : after.kind === "muscle_volume_up"
                ? `${MUSCLE_AR[after.muscle] || after.exercise}: جولة زيادة`
                : after.kind === "muscle_swap"
                  ? `${MUSCLE_AR[after.muscle] || after.exercise}: تبديل تمرين مساعد`
                  : after.exercise;
      await userRef.collection("notifications").add({
        title: "🏋️ مدربك عدّل خطتك",
        body: `حسب أدائك بآخر الجلسات — ${detail}`,
        type: "plan_update", route: "/dashboard", read: false,
        senderId: after.decidedBy || uid,
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    return null;
  });

// ─── Adaptive coaching: muscle-level rules (weekly review) ───────────────────
//
// The per-exercise suggestions above look at one lift at a time. This looks
// at each MUSCLE across the player's weekly reviews, where the app has
// written, per muscle, the week's working sets and whether its lifts went
// up, held or slipped (weekly_review_provider.dart: weekFromLog).
//
// THE RULES (latest review = this week, previous = the one before, ≤ 3 weeks)
//  • strain  — performance down AND a hard week (fatigue, or that area very
//              sore). → a lighter week for that muscle: about a third fewer
//              sets on its exercises for 7 days, then back to normal.
//  • plateau — performance flat in BOTH reviews, and both weeks well kept
//              (≥ 80% of planned sessions, 6 h+ sleep, not a hard week).
//              → below the top of the level's useful weekly range: +1 set on
//              the muscle's first exercise each day it is trained; at the top
//              already: swap one of its assistance exercises.
//  • watch   — one bad week (down, or tired / very sore): no change, just
//              marked so the coach sees it.
// Like the rest of the adaptive coaching, nothing changes by itself: each
// suggestion waits for the coach (coach plan) or the player (own plan).
// One suggestion per muscle; 14 days after a decision before a new one; at
// most 2 per review.

const MUSCLE_AREA = {
  Chest: "chest", Back: "back", Traps: "back", Shoulders: "shoulders",
  Legs: "legs", Biceps: "arms", Triceps: "arms", Forearms: "arms",
};
const MUSCLE_AR = {
  Chest: "الصدر", Back: "الظهر", Traps: "الترابيس", Shoulders: "الأكتاف",
  Legs: "الأرجل", Biceps: "البايسبس", Triceps: "الترايسبس", Forearms: "الساعد", Abs: "البطن",
};

function _weeklySetRange(level) {
  const l = String(level || "").toLowerCase();
  if (l.includes("adv") || l.includes("متقدم")) return { low: 12, high: 22 };
  if (l.includes("inter") || l.includes("متوسط")) return { low: 10, high: 20 };
  return { low: 6, high: 12 };
}

function _reviewKeptWell(r) {
  const planned = Number(r.sessionsPlanned) || 0;
  const done = Number(r.sessionsDone) || 0;
  const adherent = planned > 0 ? done / planned >= 0.8 : done >= 2;
  return adherent && Number(r.sleepBucket) >= 1 && r.fatigue !== true;
}

/// Each muscle's status from the latest review [r0] and the one before [r1]
/// (or null). Pure, so it can be checked on its own.
function _muscleStatuses(r0, r1, level) {
  const range = _weeklySetRange(level);
  const out = {};
  const muscles = (r0 && typeof r0.muscles === "object" && r0.muscles) || {};
  for (const [m, v] of Object.entries(muscles)) {
    if (!v || typeof v !== "object") continue;
    const sets = Number(v.sets) || 0;
    if (sets <= 0) continue;
    const t0 = String(v.trend || "unknown");
    const prev = r1 && r1.muscles && r1.muscles[m];
    const t1 = prev ? String(prev.trend || "unknown") : "unknown";
    const area = MUSCLE_AREA[m];
    const sore = area && r0.soreness ? Number(r0.soreness[area]) || 0 : 0;
    const strained = r0.fatigue === true || sore >= 2;
    let status;
    let action = null;
    if (t0 === "down" && strained) {
      status = "strain";
      action = "muscle_lighten";
    } else if (t0 === "flat" && t1 === "flat" && r1 &&
        _reviewKeptWell(r0) && _reviewKeptWell(r1)) {
      status = "plateau";
      action = sets < range.high ? "muscle_volume_up" : "muscle_swap";
    } else if (t0 === "down" || strained) {
      status = "watch";
    } else if (t0 === "up") {
      status = "progress";
    } else {
      status = "steady";
    }
    out[m] = {
      status, action, trend: t0, prevTrend: t1, sets,
      stalled: Array.isArray(v.stalled) ? v.stalled.filter((x) => typeof x === "string").slice(0, 4) : [],
    };
  }
  return out;
}

function _muscleSuggestion(m, st) {
  const ar = MUSCLE_AR[m] || m;
  if (st.action === "muscle_lighten") {
    return {
      kind: "muscle_lighten",
      proposed: { muscle: m, factor: 0.67, days: 7 },
      reasonAr: `أداء ${ar} نزل هالأسبوع مع تعب عالي. أسبوع أخف لهالعضلة (جولات أقل بالثلث تقريباً لمدة 7 أيام) بيخلّيها تتعافى، وبعدها بترجع الخطة متل ما هي.`,
      reasonEn: `${m} performance dropped this week along with high fatigue. A lighter week for it (about a third fewer sets for 7 days) lets it recover; then the plan goes back to normal.`,
    };
  }
  if (st.action === "muscle_volume_up") {
    return {
      kind: "muscle_volume_up",
      proposed: { muscle: m, addSets: 1 },
      reasonAr: `${ar} ثابت بآخر مراجعتين مع إنك ملتزم ونومك منيح (${st.sets} جولة بالأسبوع). زيادة صغيرة: جولة زيادة على أول تمرين لـ${ar} بكل يوم بتتمرّنها فيه.`,
      reasonEn: `${m} has held flat for two reviews while you trained consistently and slept well (${st.sets} sets a week). A small step up: one more set on its first exercise each day it is trained.`,
    };
  }
  return {
    kind: "muscle_swap",
    proposed: { muscle: m, stalled: st.stalled },
    reasonAr: `${ar} ثابت بآخر مراجعتين، وحجمه الأسبوعي (${st.sets} جولة) واصل لأعلى النطاق المفيد لمستواك. بدل ما نزيد جولات: نبدّل تمرين مساعد بتمرين قريب منه، والتمرين الأساسي بيضل متل ما هو.`,
    reasonEn: `${m} has held flat for two reviews and its weekly volume (${st.sets} sets) is already at the top of the useful range for your level. Instead of more sets: swap an assistance exercise for a close alternative; the main lift stays.`,
  };
}

exports.onWeeklyReviewWritten = functions.firestore
  .document("users/{uid}/weeklyReviews/{weekId}")
  .onWrite(async (change, context) => {
    if (!change.after.exists) return null;
    const { uid } = context.params;
    const db = getFirestore();
    const userRef = db.collection("users").doc(uid);

    const [userSnap, prefsSnap, setupSnap, reviewsSnap] = await Promise.all([
      userRef.get(),
      userRef.collection("appData").doc("plan_prefs").get(),
      userRef.collection("appData").doc("split_setup").get(),
      userRef.collection("weeklyReviews").orderBy("weekStart", "desc").limit(2).get(),
    ]);
    const user = userSnap.data() || {};
    if (reviewsSnap.empty) return null;
    const r0 = reviewsSnap.docs[0].data();
    let r1 = reviewsSnap.docs[1] ? reviewsSnap.docs[1].data() : null;
    // The one before only counts if it is within three weeks.
    if (r1) {
      const gap = Date.parse(r0.weekStart) - Date.parse(r1.weekStart);
      if (!(gap > 0 && gap <= 21 * 86400000)) r1 = null;
    }
    const level = ((setupSnap.data() || {}).setupData || {}).experienceLevel || "";
    const statuses = _muscleStatuses(r0, r1, level);

    // What the coach (and the player) can see: every muscle's status.
    await userRef.collection("trainingSignals").doc("latest").set({
      weekStart: r0.weekStart || context.params.weekId,
      muscles: statuses,
      updatedAt: FieldValue.serverTimestamp(),
    });

    // «كيف إصابتك؟» answered "worse" (a new answer, not a re-save of the
    // same) → the coach (or the gym's staff), and the player is reminded to
    // see a doctor. The plan keeps training around the injury either way.
    const wasWorse = change.before.exists && (change.before.data() || {}).injuryStatus === "worse";
    if (change.after.id === reviewsSnap.docs[0].id && r0.injuryStatus === "worse" && !wasWorse) {
      const hs = user.healthScreen || {};
      const ids = (hs.answers || {}).injury === true && Array.isArray(hs.injuryAreas) ? hs.injuryAreas : [];
      const pname = [user.firstName, user.lastName].filter(Boolean).join(" ").trim() || "لاعب";
      const what = ids.length ? ` (${_injuryText(ids)})` : "";
      await _tellHealthReviewers(db, user, uid, {
        title: "⚠️ إصابة لاعب صارت أسوأ",
        body: `${pname} قال بمراجعته الأسبوعية إن إصابته${what} صارت أسوأ. نصحه التطبيق يراجع دكتور — تواصل معه وراجع خطته.`,
      });
      await userRef.collection("notifications").add({
        title: "🩹 إصابتك صارت أسوأ",
        body: "راجع دكتور أو أخصائي علاج طبيعي لو سمحت. مدربك وصله تنبيه، وخطتك بتضل ماشية حوالين الإصابة.",
        type: "health_review", route: "/dashboard", read: false,
        senderId: uid, createdAt: FieldValue.serverTimestamp(),
      });
    }

    const coachUid = user.assignedCoachUid || null;
    const prefs = prefsSnap.data() || {};
    const target = prefs.source === "coach" && coachUid ? "coach" : "self";

    // Strain first (it protects), then plateaus with the most sets.
    const candidates = Object.entries(statuses)
      .filter(([, st]) => st.action)
      .sort((a, b) => {
        const pa = a[1].action === "muscle_lighten" ? 0 : 1;
        const pb = b[1].action === "muscle_lighten" ? 0 : 1;
        return pa - pb || b[1].sets - a[1].sets;
      });
    if (candidates.length === 0) return null;

    const sugCol = userRef.collection("planSuggestions");
    const cooldownMs = 14 * 86400000;
    let written = 0;
    for (const [m, st] of candidates) {
      if (written >= 2) break;
      const ref = sugCol.doc(`muscle_${_exerciseSlug(m)}`);
      const prev = (await ref.get()).data();
      const decidedAt = prev?.decidedAt?.toDate?.()?.getTime?.() || 0;
      if (prev && prev.status !== "pending" && Date.now() - decidedAt < cooldownMs) continue;
      const sug = _muscleSuggestion(m, st);
      await ref.set({
        ...sug,
        exercise: m,
        muscle: m,
        current: null,
        routineId: null,
        routineName: "",
        target,
        status: "pending",
        reviewWeek: r0.weekStart || context.params.weekId,
        createdAt: FieldValue.serverTimestamp(),
        decidedAt: null,
        decidedBy: null,
      });
      written++;
    }
    if (written === 0) return null;

    const pendingCount = (await sugCol.where("status", "==", "pending").count().get()).data().count;
    await userRef.update({ pendingPlanSuggestions: pendingCount });

    const name = [user.firstName, user.lastName].filter(Boolean).join(" ").trim() || "لاعب";
    if (target === "coach") {
      await db.collection("users").doc(coachUid).collection("notifications").add({
        title: "💡 اقتراح من المراجعة الأسبوعية",
        body: `${name}: ${written} اقتراح على مستوى العضلة حسب مراجعته الأسبوعية. راجعها ووافق أو ارفض.`,
        type: "plan_suggestion", route: "/coach_dashboard",
        playerId: uid, read: false, senderId: uid,
        createdAt: FieldValue.serverTimestamp(),
      });
    } else {
      await userRef.collection("notifications").add({
        title: "💡 من مراجعتك الأسبوعية",
        body: `عندك ${written} اقتراح لتعديل خطتك حسب أسبوعك. راجعها بصفحة التمرين.`,
        type: "plan_suggestion", route: "/dashboard", read: false,
        senderId: uid, createdAt: FieldValue.serverTimestamp(),
      });
    }
    return null;
  });

// ─── onHealthScreenChanged ───────────────────────────────────────────────────
//
// The health check before an automatic plan (health_screen_provider.dart): a
// "yes" stops the player's automatic plan until gym staff look at it. The
// coach used to find out only by opening the player — the player waited on
// someone who had not been told. Now:
//
//   • a NEW "yes" (one that wasn't a yes before — the form re-saves on every
//     tap once all five are answered, so only the change counts) → a
//     notification to the player's coach, or to the gym's owner/admins when
//     no coach is assigned. It lands in their notifications list and, through
//     onNotificationCreated → sendFcmToUser, rings on the phone with the app
//     closed (the high-importance channel).
//   • the coach clears it (healthClearance written) → the player is told their
//     automatic plan runs again.
// Injury ids (lib/.../models/injury_catalog.dart), plus the pain areas the
// first version of the question saved.
const _INJURY_AREA_AR = {
  shoulder_tendon: "التهاب أو ألم أوتار الكتف",
  shoulder_instability: "خلع أو رخاوة بالكتف",
  chest_strain: "شد بعضلة الصدر",
  neck_strain: "شد بالرقبة",
  elbow_tendon: "التهاب وتر الكوع",
  wrist: "التواء أو ألم بالرسغ",
  disc: "ديسك (انزلاق غضروفي)",
  lower_back_strain: "شد بأسفل الظهر",
  hip_groin: "شد بالورك أو الفخذ الداخلي",
  hamstring: "شد بالعضلة الخلفية للفخذ",
  knee_pain: "ألم الركبة أو وتر الرضفة",
  knee_ligament: "رباط صليبي أو غضروف الركبة",
  ankle: "التواء الكاحل",
  shoulder: "الكتف",
  elbow: "الكوع",
  lower_back: "أسفل الظهر",
  hip: "الورك",
  knee: "الركبة",
  other: "إصابة مش موجودة بالقائمة",
};

// injury_catalog.dart → kPainMovements, in the coach's words.
const _PAIN_MOVE_AR = {
  overhead: "رفع اليدين فوق الراس", press: "الدفع من الصدر", pull: "السحب",
  squat: "ثني الركبة", hinge: "الانحناء للأمام", trunk: "ثني الجذع",
  twist: "لفّ الجذع", grip: "القبض وثني الرسغ",
};
const _injuryText = (ids) => (ids || []).map((a) => _INJURY_AREA_AR[a] || a).join("، ");

// Who hears about a player's health: their coach, or the gym's owner and
// admins when no coach is assigned.
async function _healthReviewers(db, user) {
  const coachUid = user.assignedCoachUid || null;
  if (coachUid) return [{ uid: coachUid, route: "/coach_dashboard" }];
  if (!user.gymId) return [];
  const staff = await db.collection("users")
    .where("gymId", "==", user.gymId)
    .where("role", "in", ["owner", "admin"])
    .get();
  return staff.docs.map((d) => ({ uid: d.id, route: "/admin" }));
}

async function _tellHealthReviewers(db, user, playerUid, { title, body }) {
  const recipients = await _healthReviewers(db, user);
  if (!recipients.length) return 0;
  const batch = db.batch();
  for (const r of recipients) {
    batch.set(db.collection("users").doc(r.uid).collection("notifications").doc(), {
      title, body,
      type: "health_review",
      route: r.route,
      playerId: playerUid,
      read: false,
      senderId: playerUid,
      createdAt: FieldValue.serverTimestamp(),
    });
  }
  await batch.commit();
  return recipients.length;
}

const _HEALTH_Q_AR = {
  heart: "القلب أو الضغط",
  symptoms: "ألم بالصدر أو دوخة",
  injury: "إصابة أو عملية",
  meds: "دوا دائم (قلب/ضغط/سكري)",
  other: "حالة صحية ثانية",
};

exports.onHealthScreenChanged = functions.firestore
  .document("users/{uid}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    const { uid } = context.params;
    const ms = (t) => (t && typeof t.toMillis === "function" ? t.toMillis() : 0);
    const yesSet = (hs) => {
      const a = (hs && hs.answers) || {};
      return Object.keys(a).filter((k) => a[k] === true);
    };
    const db = getFirestore();
    const name = [after.firstName, after.lastName].filter(Boolean).join(" ").trim() || "لاعب";

    // 1) Waiting for a review that wasn't before (a first "yes", or answers
    //    saved again after a clearance — which re-opens the hold, see
    //    HealthScreen.needsReview), or a new "yes" on top → whoever reviews.
    //    Re-saving the same answers while already waiting tells no one again.
    const needsReview = (d) => {
      const hs = d.healthScreen || {};
      if (hs.flagged !== true) return false;
      const cleared = ms((d.healthClearance || {}).at);
      return cleared === 0 || cleared < ms(hs.at);
    };
    const yesBefore = new Set(yesSet(before.healthScreen));
    const yesAfter = yesSet(after.healthScreen);
    const fresh = yesAfter.filter((k) => !yesBefore.has(k));
    // An injury in a known area does not stop the plan (the app trains
    // around it — HealthScreen.holds): the coach is told about a new injury
    // or a new area, without the "on hold" wording.
    const areasOf = (d) => {
      const hs = d.healthScreen || {};
      const a = hs.answers || {};
      return a.injury === true && Array.isArray(hs.injuryAreas) ? hs.injuryAreas : [];
    };
    const areasBefore = new Set(areasOf(before));
    const areasAfter = areasOf(after);
    const newAreas = areasAfter.filter((a) => !areasBefore.has(a));
    // 1c) «إصابة ثانية» with the movement that hurts: the plan runs without
    //     that movement (HealthScreen.lookWanted) and the coach is asked to
    //     review it at the same time — not "on hold".
    const needsLook = (d) => {
      const hs = d.healthScreen || {};
      if (hs.reviewWanted !== true) return false;
      const cleared = ms((d.healthClearance || {}).at);
      return cleared === 0 || cleared < ms(hs.at);
    };
    const holdNews = needsReview(after) && (!needsReview(before) || fresh.length > 0);
    const lookNews = !holdNews && needsLook(after) && !needsLook(before);
    const injuryNews = !holdNews && !lookNews && newAreas.length > 0 && !needsReview(after);
    if (holdNews || injuryNews || lookNews) {
      const labels = yesAfter.map((k) => _HEALTH_Q_AR[k] || k).join("، ");
      const areaText = _injuryText(areasAfter);
      const moves = ((after.healthScreen || {}).painMovements || [])
        .map((m) => _PAIN_MOVE_AR[m] || m).join("، ");
      const told = await _tellHealthReviewers(db, after, uid, {
        title: holdNews
          ? "🩺 فحص صحي بحاجة لمراجعتك"
          : lookNews ? "🩹 إصابة بحاجة لمراجعتك" : "🩹 لاعب عنده إصابة",
        body: holdNews
          ? `${name} جاوب «نعم» بالفحص الصحي: ${labels}${areaText ? ` (${areaText})` : ""}. خطته مسودة لحد ما تراجع أجوبته وتعتمدها.`
          : lookNews
            ? [
              ((after.healthScreen || {}).answers || {}).meds === true
                ? `${name} بياخد دوا دائم (قلب أو ضغط أو سكري). خطته التلقائية شغّالة — اسأله عنه وعدّل إذا لزم.`
                : null,
              moves
                ? `${name} عنده إصابة مش من القائمة، وحكى إنه بتوجعه: ${moves}. خطته التلقائية كمّلت بدون هالحركات. راجع معه وتأكد إنها مناسبة.`
                : null,
            ].filter(Boolean).join(" ")
            : `${name} عنده إصابة: ${areaText}. خطته التلقائية صارت تمشي حواليها: شالت التمارين اللي بتضغط عليها، وخفّفت العضلات اللي حواليها، وزادت تمرين تأهيل. إذا على خطتك، عدّل تمارينه وراجع معه.`,
      });
      if (told) {
        console.log(`[health] uid=${uid} ${holdNews ? "hold" : lookNews ? "look" : "injury"} (${yesAfter.join(",")}${areasAfter.length ? ` @ ${areasAfter.join(",")}` : ""}) → ${told} reviewer(s)`);
      } else {
        console.warn(`[health] uid=${uid} flagged but no coach or gym staff to tell`);
      }
    }

    // 1b) The player said an injury has healed (healthScreen.healed, see
    //     HealthScreenRepository.saveAnswers) → the coach, so they know its
    //     movements are back — at 70 % for two weeks.
    const healedOf = (d) => ((d.healthScreen || {}).healed) || {};
    const healedAt = ms(healedOf(after).at);
    if (healedAt > 0 && healedAt !== ms(healedOf(before).at)) {
      const ids = Array.isArray(healedOf(after).injuries) ? healedOf(after).injuries : [];
      if (ids.length) {
        await _tellHealthReviewers(db, after, uid, {
          title: "✅ لاعب طابت إصابته",
          body: `${name} حكى إنه طاب من: ${_injuryText(ids)}. التمارين رجعت لخطته التلقائية بالتدريج (70% من آخر وزن لأسبوعين).`,
        });
      }
    }

    // 2) Cleared by the coach → the player.
    const clearedAt = ms((after.healthClearance || {}).at);
    if (clearedAt > 0 && clearedAt !== ms((before.healthClearance || {}).at)) {
      const by = (after.healthClearance || {}).byName || "مدربك";
      await db.collection("users").doc(uid).collection("notifications").add({
        title: "✅ تمت مراجعة فحصك الصحي",
        body: `${by} راجع أجوبتك — خطتك التلقائية رجعت تشتغل. تمرين موفّق!`,
        type: "health_cleared",
        route: "/dashboard",
        read: false,
        senderId: (after.healthClearance || {}).byUid || "",
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    return null;
  });

// ─── onTrainingSetupChanged ──────────────────────────────────────────────────
//
// The player's own plan over the months (training_conditions.dart): their
// coach hears when the level changes (up after a level-up offer, down for a
// while after a long break or a plan that was too much, back up again) and
// when they mark themselves sick. Only the assigned coach — the gym's
// owner/admins are not told about every player's level.
const _LEVEL_AR = { beginner: "مبتدئ", intermediate: "متوسط", advanced: "متقدم" };

exports.onTrainingSetupChanged = functions.firestore
  .document("users/{uid}/appData/split_setup")
  .onUpdate(async (change, context) => {
    const b = (change.before.data() || {}).setupData || {};
    const a = (change.after.data() || {}).setupData || {};
    const levelFrom = String(b.experienceLevel || "").toLowerCase();
    const levelTo = String(a.experienceLevel || "").toLowerCase();
    const levelChanged = levelFrom && levelTo && levelFrom !== levelTo;
    const sickBefore = typeof b.sickUntil === "string" ? b.sickUntil : "";
    const sickAfter = typeof a.sickUntil === "string" ? a.sickUntil : "";
    const sickNew = sickAfter && sickAfter !== sickBefore &&
      Date.parse(sickAfter) + 86400000 > Date.now() &&
      (!sickBefore || Date.parse(sickAfter) > Date.parse(sickBefore));
    if (!levelChanged && !sickNew) return null;

    const { uid } = context.params;
    const db = getFirestore();
    const user = (await db.collection("users").doc(uid).get()).data() || {};
    const coachUid = user.assignedCoachUid || null;
    if (!coachUid) return null;
    const name = [user.firstName, user.lastName].filter(Boolean).join(" ").trim() || "لاعب";
    const notes = [];
    if (levelChanged) {
      const order = ["beginner", "intermediate", "advanced"];
      const up = order.indexOf(levelTo) > order.indexOf(levelFrom);
      const temp = !up && typeof a.levelBefore === "string" && a.levelBefore;
      notes.push({
        title: up ? "📈 لاعب طلع مستوى" : "📉 لاعب نزل مستوى",
        body: up
          ? `${name} صار ${_LEVEL_AR[levelTo] || levelTo} بخطته التلقائية (كان ${_LEVEL_AR[levelFrom] || levelFrom}). بلّشت دورة جديدة.`
          : `${name} نزل لمستوى ${_LEVEL_AR[levelTo] || levelTo}${temp ? " مؤقتاً لدورة" : ""} (كان ${_LEVEL_AR[levelFrom] || levelFrom})${temp ? " — بعد غياب طويل أو خطة تقيلة عليه" : ""}. احكي معه إذا لزم.`,
      });
    }
    if (sickNew) {
      const d = new Date(Date.parse(sickAfter));
      notes.push({
        title: "🤒 لاعب مريض",
        body: `${name} علّم حاله مريض لحد ${d.getUTCDate()}/${d.getUTCMonth() + 1}. خطته التلقائية موقّفة، وبعدها بترجع أخف أسبوع.`,
      });
    }
    const batch = db.batch();
    for (const n of notes) {
      batch.set(db.collection("users").doc(coachUid).collection("notifications").doc(), {
        ...n,
        type: "training_update",
        route: "/coach_dashboard",
        playerId: uid,
        read: false,
        senderId: uid,
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    return null;
  });

// ─── sendInactivityNudges ─────────────────────────────────────────────────────
//
// One personal message to a player who has stopped training, before the gap
// turns into a cancelled membership.
//
// WHO GETS IT
//  • a player, active, not frozen, not deleted, reminders not switched off;
//  • whose subscription has not already run out (renewal is its own flow);
//  • who has not trained for INACTIVITY_DAYS or more — counted from their last
//    logged session, or from the day they joined if they never trained;
//  • and who has not had one of these in the last 7 days.
//
// HOW IT IS MEASURED
// Every nudge is recorded in inactivityNudges/{id} (no gymId field on
// purpose: the gym-wide catch-all rule keys on gymId, so without it only the
// server and super admins can read these). onWorkoutSessionCreated stamps
// `returnedAt` if a session follows within 7 days, which is the one number
// this feature exists to move: did they come back?
const INACTIVITY_DAYS = 4;

function _daysBetweenKeys(fromKey, toKey) {
  const a = Date.UTC(+fromKey.slice(0, 4), +fromKey.slice(5, 7) - 1, +fromKey.slice(8, 10));
  const b = Date.UTC(+toKey.slice(0, 4), +toKey.slice(5, 7) - 1, +toKey.slice(8, 10));
  return Math.round((b - a) / 86400000);
}

function _inactivityMessage(days, firstName) {
  const hi = firstName ? `${firstName}، ` : "";
  if (days >= 14) {
    return {
      title: "👋 الرجعة أسهل مما بتتخيّل",
      body: `${hi}صار لك ${days} يوم بعيد. خطتك جاهزة — افتح وابدأ بتمرين خفيف اليوم.`,
    };
  }
  if (days >= 7) {
    return {
      title: "🔥 اشتقنالك بالنادي",
      body: `${hi}صار لك ${days} أيام بدون تمرين. 30 دقيقة اليوم بترجّعك عالخط.`,
    };
  }
  return {
    title: "💪 لا تخلّي الاستراحة تطوّل",
    body: `${hi}صار لك ${days} أيام بدون تمرين. تمرين واحد اليوم بيحافظ على تقدّمك.`,
  };
}

exports.sendInactivityNudges = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .pubsub.schedule("0 18 * * *")
  .timeZone("Asia/Amman")
  .onRun(async (_context) => {
    const db = getFirestore();
    const now = new Date();
    const todayKey = _dayKey(now);
    const weekMs = 7 * 24 * 60 * 60 * 1000;

    const snap = await db.collection("users").where("role", "==", "player").get();
    let sent = 0;

    for (const doc of snap.docs) {
      const data = doc.data();
      if (data.isDeleted === true || data.isActive === false) continue;
      if (data.isFrozen === true) continue;
      if (data.nudgesEnabled === false) continue;

      const subEnd = data.subscriptionEnd?.toDate?.() || null;
      if (subEnd && subEnd < now) continue;

      const lastNudge = data.lastInactivityNudgeAt?.toDate?.() || null;
      if (lastNudge && now - lastNudge < weekMs) continue;

      // Last activity: the last logged session, or joining day if none.
      let fromKey = typeof data.lastWorkoutDate === "string" &&
        /^\d{4}-\d{2}-\d{2}$/.test(data.lastWorkoutDate)
        ? data.lastWorkoutDate
        : null;
      if (!fromKey) {
        const created = data.createdAt?.toDate?.() || null;
        if (!created) continue;
        fromKey = _dayKey(created);
      }
      const days = _daysBetweenKeys(fromKey, todayKey);
      if (days < INACTIVITY_DAYS) continue;

      const uid = doc.id;
      const msg = _inactivityMessage(days, (data.firstName || "").trim());
      const nudgeRef = db.collection("inactivityNudges").doc(`${uid}_${todayKey}`);

      const batch = db.batch();
      // The in-app notification — onNotificationCreated turns it into a push.
      batch.set(
        db.collection("users").doc(uid).collection("notifications")
          .doc(`inactivity_${todayKey}`),
        {
          title: msg.title,
          body: msg.body,
          type: "inactivity_nudge",
          route: "/dashboard",
          read: false,
          createdAt: FieldValue.serverTimestamp(),
        },
      );
      batch.set(nudgeRef, {
        uid,
        gymKey: data.gymId || null,
        coachUid: data.assignedCoachUid || null,
        daysInactive: days,
        sentAt: FieldValue.serverTimestamp(),
        returnedAt: null,
      });
      batch.update(doc.ref, {
        lastInactivityNudgeAt: FieldValue.serverTimestamp(),
        lastInactivityNudgeDay: todayKey,
        pendingInactivityNudgeId: nudgeRef.id,
      });
      await batch.commit();
      sent++;
    }

    console.log(`[sendInactivityNudges] ${snap.size} players · sent=${sent} · day=${todayKey}`);
  });

/// How many inactivity nudges went out in the last [days] days for a gym, and
/// how many of those players logged a session within 7 days of theirs.
///
/// For the gym's admin/owner/coach and super admins. Read on the server
/// because inactivityNudges is not readable by clients (see above).
exports.inactivityNudgeStats = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  const db = getFirestore();
  const gymId = String((data && data.gymId) || "").trim();
  const days = Math.min(90, Math.max(7, Number(data && data.days) || 30));
  if (!gymId) {
    throw new functions.https.HttpsError("invalid-argument", "gymId required.");
  }

  const caller = (await db.collection("users").doc(context.auth.uid).get()).data() || {};
  const role = (caller.role || "").toLowerCase();
  const allowed = _isSuperAdminRole(caller.role) ||
    (["owner", "admin", "gym_admin", "coach"].includes(role) && caller.gymId === gymId);
  if (!allowed) {
    throw new functions.https.HttpsError("permission-denied", "Not your gym.");
  }

  const since = Date.now() - days * 86400000;
  // Only the 7-day window can be judged: a nudge sent yesterday has not had
  // its week yet, so it is counted as "waiting", not as a failure.
  const judgeBefore = Date.now() - 7 * 86400000;
  const snap = await db.collection("inactivityNudges").where("gymKey", "==", gymId).get();

  let sent = 0, returned = 0, judged = 0, returnedJudged = 0, waiting = 0;
  for (const d of snap.docs) {
    const n = d.data();
    const at = n.sentAt?.toDate?.()?.getTime?.() || 0;
    if (at < since) continue;
    sent++;
    const came = !!n.returnedAt;
    if (came) returned++;
    if (at <= judgeBefore) {
      judged++;
      if (came) returnedJudged++;
    } else if (!came) {
      waiting++;
    }
  }
  return {
    days,
    sent,
    returned,
    waiting,
    // The rate over nudges that have had their full week.
    returnRate: judged > 0 ? returnedJudged / judged : null,
  };
});

// ─── Member journey (Member Success Engine) ──────────────────────────────────
//
// Where every player is in their membership, recomputed once a day, with the
// reasons in data and one suggested next step for the coach.
//
// STAGES
//  new       joined in the last NEW_DAYS days
//  regular   trained in the last 7 days and at least REGULAR_MIN_28 times in 28
//  attention something needs a look: 7–13 idle days, training less than once a
//            week, pain reported this week, or the subscription ending soon
//  frozen    membership paused on purpose
//  lapsed    14+ idle days, never trained after the first weeks, or the
//            subscription ran out more than LAPSED_EXPIRED_DAYS ago
//
// WHERE IT IS WRITTEN (server only — no client can write any of these)
//  users/{uid}/journey/current      the player's own stage (player, coach, admin)
//  gyms/{gymId}/journey/latest      today's snapshot of every member of the gym
//  gyms/{gymId}/journeyDaily/{day}  counts per stage and the moves since the
//                                   previous run — the history that makes the
//                                   feature measurable ("how many came back")
const JOURNEY_NEW_DAYS = 21;
const JOURNEY_REGULAR_MIN_28 = 4;
const JOURNEY_LAPSED_EXPIRED_DAYS = 14;

/// Pure: the stage, reasons and next step for one player. [sessions28] is the
/// number of sessions logged in the last 28 days.
function _journeyFor(data, todayKey, sessions28, now) {
  const reasons = [];
  const r = (code, n) => reasons.push(n == null ? { code } : { code, n });

  const created = data.createdAt?.toDate?.() || null;
  const joinedDays = created ? _daysBetweenKeys(_dayKey(created), todayKey) : null;
  const lw = typeof data.lastWorkoutDate === "string" &&
    /^\d{4}-\d{2}-\d{2}$/.test(data.lastWorkoutDate) ? data.lastWorkoutDate : null;
  const idle = lw ? _daysBetweenKeys(lw, todayKey) : null;
  const total = Number(data.totalSessionsCompleted) || 0;

  const subEnd = data.subscriptionEnd?.toDate?.() || null;
  const subLeft = subEnd ? _daysBetweenKeys(todayKey, _dayKey(subEnd)) : null;
  const pain = data.lastPainFlagAt?.toDate?.() || null;
  const painRecent = !!pain && (now - pain) < 7 * 86400000;
  const pending = Number(data.pendingPlanSuggestions) || 0;
  const owes = Number(data.amountRemaining) || 0;

  // Frozen first: a paused member is not chased for anything.
  if (data.isFrozen === true) {
    r("frozen");
    return { stage: "frozen", reasons, next: "none" };
  }

  // Subscription over for a while: the membership itself has lapsed.
  if (subLeft != null && subLeft < -JOURNEY_LAPSED_EXPIRED_DAYS) {
    r("sub_expired", -subLeft);
    return { stage: "lapsed", reasons, next: "win_back" };
  }

  // New: the first weeks, whatever they did — the job is to get them going.
  if (joinedDays != null && joinedDays <= JOURNEY_NEW_DAYS) {
    if (total === 0 && idle == null) r("new_not_started", joinedDays);
    else r("new_started", total);
    if (painRecent) r("pain");
    return {
      stage: "new",
      reasons,
      next: painRecent ? "review_plan_pain"
        : (total === 0 && idle == null) ? (joinedDays >= 2 ? "welcome" : "none")
        : "first_weeks_checkin",
    };
  }

  // Lapsed: long gap, or never trained after the first weeks.
  if (idle == null || idle >= 14) {
    if (idle == null) r("never_trained");
    else r("idle", idle);
    if (subLeft != null && subLeft < 0) r("sub_expired", -subLeft);
    return { stage: "lapsed", reasons, next: "win_back" };
  }

  // Attention: collect every reason, pick the most useful single next step.
  let next = null;
  if (painRecent) { r("pain"); next = next || "review_plan_pain"; }
  if (idle >= 7) { r("idle", idle); next = next || "check_in"; }
  if (sessions28 < JOURNEY_REGULAR_MIN_28) {
    r("low_frequency", sessions28);
    next = next || "review_plan";
  }
  if (subLeft != null && subLeft < 0) { r("sub_expired", -subLeft); next = next || "renewal"; }
  else if (subLeft != null && subLeft <= 7) { r("sub_ending", subLeft); next = next || "renewal"; }
  if (next) {
    if (owes > 0) r("owes", Math.round(owes * 100) / 100);
    if (pending > 0) r("suggestions", pending);
    return { stage: "attention", reasons, next };
  }

  // Regular.
  r("steady", sessions28);
  const streak = Number(data.currentStreak) || 0;
  if (streak >= 3) r("streak", streak);
  if (pending > 0) r("suggestions", pending);
  return {
    stage: "regular",
    reasons,
    next: pending > 0 ? "review_suggestions" : "none",
  };
}

exports.computeMemberJourney = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .pubsub.schedule("30 3 * * *")
  .timeZone("Asia/Amman")
  .onRun(async (_context) => {
    const db = getFirestore();
    const now = new Date();
    const todayKey = _dayKey(now);
    const since28 = new Date(now.getTime() - 28 * 86400000).toISOString().slice(0, 19);

    const snap = await db.collection("users").where("role", "==", "player").get();

    // Yesterday's snapshot per gym: where each member was, and since when.
    const prevByGym = new Map();
    const prevFor = async (gymId) => {
      if (prevByGym.has(gymId)) return prevByGym.get(gymId);
      const d = await db.collection("gyms").doc(gymId).collection("journey").doc("latest").get();
      const members = (d.exists && d.data().members) || {};
      prevByGym.set(gymId, members);
      return members;
    };

    const byGym = new Map(); // gymId → { members, counts, transitions }
    let userWrites = db.batch();
    let ops = 0;
    const flush = async () => {
      if (ops > 0) { await userWrites.commit(); userWrites = db.batch(); ops = 0; }
    };

    for (const doc of snap.docs) {
      const data = doc.data();
      if (data.isDeleted === true || data.isActive === false) continue;
      const uid = doc.id;

      // Sessions in the last 28 days — only asked for players who trained in
      // that window at all, which is most of the query cost saved.
      let sessions28 = 0;
      const lw = typeof data.lastWorkoutDate === "string" ? data.lastWorkoutDate : null;
      if (lw && /^\d{4}-\d{2}-\d{2}$/.test(lw) && _daysBetweenKeys(lw, todayKey) <= 28) {
        try {
          const c = await db.collection("users").doc(uid).collection("workoutHistory")
            .where("timestampIso", ">=", since28).count().get();
          sessions28 = c.data().count || 0;
        } catch (e) {
          console.warn(`[journey] count failed uid=${uid}: ${e.message}`);
        }
      }

      const j = _journeyFor(data, todayKey, sessions28, now);
      const gymId = typeof data.gymId === "string" && data.gymId ? data.gymId : null;

      let since = todayKey;
      let from = null;
      if (gymId) {
        const prev = (await prevFor(gymId))[uid];
        if (prev && prev.s === j.stage && prev.since) since = prev.since;
        if (prev && prev.s !== j.stage) from = prev.s;

        if (!byGym.has(gymId)) byGym.set(gymId, { members: {}, counts: {}, transitions: {} });
        const g = byGym.get(gymId);
        g.members[uid] = {
          s: j.stage, r: j.reasons, n: j.next, since,
          coach: data.assignedCoachUid || null,
        };
        g.counts[j.stage] = (g.counts[j.stage] || 0) + 1;
        if (from) g.transitions[`${from}>${j.stage}`] = (g.transitions[`${from}>${j.stage}`] || 0) + 1;
      }

      userWrites.set(
        db.collection("users").doc(uid).collection("journey").doc("current"),
        {
          stage: j.stage, reasons: j.reasons, next: j.next, since,
          previousStage: from, sessions28, day: todayKey,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      ops++;
      if (ops >= 400) await flush();
    }
    await flush();

    for (const [gymId, g] of byGym) {
      const gymRef = db.collection("gyms").doc(gymId);
      const batch = db.batch();
      batch.set(gymRef.collection("journey").doc("latest"), {
        day: todayKey, counts: g.counts, members: g.members,
        updatedAt: FieldValue.serverTimestamp(),
      });
      batch.set(gymRef.collection("journeyDaily").doc(todayKey), {
        day: todayKey, counts: g.counts, transitions: g.transitions,
        updatedAt: FieldValue.serverTimestamp(),
      });
      await batch.commit();
    }

    console.log(`[computeMemberJourney] ${snap.size} players · gyms=${byGym.size} · day=${todayKey}`);
  });

// ─── Coach activity (Club 360) ───────────────────────────────────────────────
//
// Counts what each coach does, per day, so the owner can see coaching work
// next to its results. Counts only — no message text, no plan content.
//
//   gyms/{gymId}/coachActivity/{yyyy-MM-dd}
//     { day, coaches: { <coachUid>: { messages, planEdits, nutritionEdits,
//                                     sessions, notes, decisions } } }
//
// Written only by the server (Admin SDK). Staff of the gym can read it.
const COACH_ACTION_ROLES = new Set(["coach", "owner", "admin", "gym_admin"]);

async function _logCoachAction(coachUid, kind) {
  if (!coachUid || typeof coachUid !== "string") return;
  try {
    const db = getFirestore();
    const u = (await db.collection("users").doc(coachUid).get()).data() || {};
    const role = String(u.role || "").toLowerCase();
    const gymId = typeof u.gymId === "string" ? u.gymId : "";
    if (!gymId || !COACH_ACTION_ROLES.has(role)) return;
    const day = _dayKey(new Date());
    await db.collection("gyms").doc(gymId).collection("coachActivity").doc(day).set({
      day,
      coaches: { [coachUid]: { [kind]: FieldValue.increment(1) } },
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  } catch (e) {
    console.warn(`[coachActivity] ${kind} uid=${coachUid}: ${e.message}`);
  }
}

// A chat message sent by a coach.
exports.onCoachChatMessage = functions.firestore
  .document("chats/{chatId}/messages/{messageId}")
  .onCreate(async (snap) => {
    const m = snap.data() || {};
    await _logCoachAction(m.senderId, "messages");
    return null;
  });

// A coach edited a player's workout plan (one save = one edit).
exports.onCoachPlanWritten = functions.firestore
  .document("users/{uid}/appData/coach_plan")
  .onWrite(async (change) => {
    if (!change.after.exists) return null;
    const a = change.after.data() || {};
    const b = change.before.exists ? change.before.data() || {} : {};
    const at = a.updatedAt?.toMillis?.() || 0;
    const bt = b.updatedAt?.toMillis?.() || 0;
    if (at === bt) return null;
    await _logCoachAction(a.coachId, "planEdits");
    return null;
  });

// A coach scheduled (or moved) a session with a player.
exports.onCoachSessionWritten = functions.firestore
  .document("users/{uid}/appData/coach_session")
  .onWrite(async (change) => {
    if (!change.after.exists) return null;
    const a = change.after.data() || {};
    const b = change.before.exists ? change.before.data() || {} : {};
    const at = a.sessionAt?.toMillis?.() || 0;
    const bt = b.sessionAt?.toMillis?.() || 0;
    if (!at || at === bt) return null;
    await _logCoachAction(a.setByCoachUid, "sessions");
    return null;
  });

// A coach saved a player's nutrition plan.
exports.onCoachNutritionWritten = functions.firestore
  .document("users/{uid}/coachNutritionPlan/current")
  .onWrite(async (change) => {
    if (!change.after.exists) return null;
    const a = change.after.data() || {};
    await _logCoachAction(a.coachUid, "nutritionEdits");
    return null;
  });

// ─── onProgressNoteWritten ────────────────────────────────────────────────────
// The coach wrote (or rewrote) their note on a player's monthly progress
// report — tell the player, once per month's note: the notification id is
// derived from the month, so an edit refreshes it instead of stacking.
exports.onProgressNoteWritten = functions.firestore
  .document("users/{uid}/progressNotes/{monthId}")
  .onWrite(async (change, context) => {
    if (!change.after.exists) return null;
    const after = change.after.data() || {};
    const before = change.before.exists ? change.before.data() || {} : {};
    if ((before.note || "") === (after.note || "")) return null;

    const { uid, monthId } = context.params;
    await _logCoachAction(after.coachId, "notes");
    const coach = (after.coachName || "").trim();
    await getFirestore().collection("users").doc(uid)
      .collection("notifications").doc(`progress_note_${monthId}`)
      .set({
        title: "📋 ملاحظة جديدة على تقرير تقدّمك",
        body: coach
          ? `${coach} كتبلك ملاحظة على تقرير الشهر — افتحه وشوف.`
          : "مدربك كتبلك ملاحظة على تقرير الشهر — افتحه وشوف.",
        type: "progress_note",
        route: "/progress_report",
        read: false,
        senderId: after.coachId || null,
        createdAt: FieldValue.serverTimestamp(),
      });
    return null;
  });

// ─── club360Stats ─────────────────────────────────────────────────────────────
//
// Club 360: one call that answers "where is the club gaining or losing" for a
// period, next to the period before it of the same length.
//
//   data: { gymId, period: 'month' | '30' | '90' }
//
// For the gym's owner/admin and super admins (it shows money). Everything is
// read with the Admin SDK because some of it (kitchen and shop orders, other
// members' payments across the gym) is not readable by any client.
//
// HOW EACH NUMBER IS MADE
//  members      users of the gym with role 'player' (not deleted)
//  new          createdAt inside the window
//  training     players with ≥1 logged session in the window
//  renewed      distinct players with a renewal payment in the window (type
//               'renewal', or a 'subscription' payment from a member who
//               joined more than 3 days before it)
//  lapsed       subscription ended inside the window and still not renewed
//  collected    sum of payments dated inside the window
//  overdue      current amountRemaining > 0 (a snapshot, no history)
//  plans        users/{uid}/appData/plan_prefs.source, and whether a coach
//               nutrition plan exists
//  coaches      assigned players, how many trained, and the coachActivity
//               counters (tracked from the day those triggers were deployed)
//  sales        meal and shop orders placed by the gym's members (not
//               cancelled) — count and amount paid by members
const AMMAN_OFFSET_MS = 3 * 60 * 60 * 1000;

function _ammanMidnight(y, m, d) {
  // Amman is UTC+3 all year (no DST since 2022).
  return new Date(Date.UTC(y, m - 1, d) - AMMAN_OFFSET_MS);
}

/// The current and previous windows for a period, as Dates and local keys.
function _club360Windows(period, now) {
  const today = _dayKey(now); // yyyy-MM-dd, Amman
  const [y, m, d] = today.split("-").map(Number);
  const tomorrow = new Date(_ammanMidnight(y, m, d).getTime() + 86400000);
  let curStart, prevStart, prevEnd;
  if (period === "month") {
    curStart = _ammanMidnight(y, m, 1);
    // Same number of days at the start of the previous month.
    const py = m === 1 ? y - 1 : y;
    const pm = m === 1 ? 12 : m - 1;
    prevStart = _ammanMidnight(py, pm, 1);
    const daysInPrev = new Date(Date.UTC(py, pm, 0)).getUTCDate();
    prevEnd = _ammanMidnight(py, pm, Math.min(d, daysInPrev) + 0);
    prevEnd = new Date(prevEnd.getTime() + 86400000);
  } else {
    const n = period === "90" ? 90 : 30;
    curStart = new Date(tomorrow.getTime() - n * 86400000);
    prevStart = new Date(curStart.getTime() - n * 86400000);
    prevEnd = curStart;
  }
  const localIso = (dt) => new Date(dt.getTime() + AMMAN_OFFSET_MS).toISOString().slice(0, 19);
  return {
    curStart, curEnd: tomorrow, prevStart, prevEnd,
    keys: {
      curStart: _dayKey(curStart), curEnd: today,
      prevStart: _dayKey(prevStart), prevEnd: _dayKey(new Date(prevEnd.getTime() - 1)),
    },
    iso: {
      curStart: localIso(curStart), curEnd: localIso(tomorrow),
      prevStart: localIso(prevStart), prevEnd: localIso(prevEnd),
    },
  };
}

const _inWin = (t, a, b) => t != null && t >= a && t < b;

exports.club360Stats = functions
  .runWith({ timeoutSeconds: 120, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const gymId = String((data && data.gymId) || "").trim();
    const period = ["month", "30", "90"].includes(String(data && data.period))
      ? String(data.period) : "month";
    if (!gymId) throw new functions.https.HttpsError("invalid-argument", "gymId required.");

    const caller = (await db.collection("users").doc(context.auth.uid).get()).data() || {};
    const role = String(caller.role || "").toLowerCase();
    const allowed = _isSuperAdminRole(caller.role) ||
      (["owner", "admin", "gym_admin"].includes(role) && caller.gymId === gymId);
    if (!allowed) throw new functions.https.HttpsError("permission-denied", "Not your gym.");

    const now = new Date();
    const W = _club360Windows(period, now);
    const t = (ts) => ts?.toDate?.()?.getTime?.() ?? null;
    const cS = W.curStart.getTime(), cE = W.curEnd.getTime();
    const pS = W.prevStart.getTime(), pE = W.prevEnd.getTime();

    // ── Members ─────────────────────────────────────────────────────────
    const usersSnap = await db.collection("users").where("gymId", "==", gymId).get();
    const players = [];
    const coachesById = new Map();
    for (const doc of usersSnap.docs) {
      const u = doc.data();
      if (u.isDeleted === true) continue;
      const r = String(u.role || "").toLowerCase();
      if (r === "player" || r === "") players.push({ id: doc.id, ...u });
      else if (r === "coach") coachesById.set(doc.id, u);
    }
    const playerIds = new Set(players.map((p) => p.id));

    let active = 0, frozen = 0, newCur = 0, newPrev = 0;
    let lapsedCur = 0, endingSoon = 0;
    let overdueTotal = 0, overdueCount = 0, overdueExpiredTotal = 0, overdueExpiredCount = 0;
    const weekMs = 7 * 86400000;
    const weeks = new Array(12).fill(0);
    const trendStart = cE - 12 * weekMs;

    for (const p of players) {
      if (p.isActive !== false) active++;
      if (p.isFrozen === true) frozen++;
      const created = t(p.createdAt);
      if (_inWin(created, cS, cE)) newCur++;
      if (_inWin(created, pS, pE)) newPrev++;
      if (created != null && created >= trendStart && created < cE) {
        weeks[Math.min(11, Math.floor((created - trendStart) / weekMs))]++;
      }
      const end = t(p.subscriptionEnd);
      if (end != null && _inWin(end, cS, cE) && end < now.getTime()) lapsedCur++;
      if (end != null && end >= now.getTime() && end < now.getTime() + weekMs) endingSoon++;
      const owes = Number(p.amountRemaining) || 0;
      if (owes > 0) {
        overdueTotal += owes; overdueCount++;
        if (end != null && end < now.getTime()) { overdueExpiredTotal += owes; overdueExpiredCount++; }
      }
    }

    // ── Payments ────────────────────────────────────────────────────────
    let collectedCur = 0, collectedPrev = 0, paymentsCur = 0, paymentsPrev = 0;
    const renewedCur = new Set(), renewedPrev = new Set();
    const createdById = new Map(players.map((p) => [p.id, t(p.createdAt)]));
    try {
      const pay = await db.collectionGroup("payments")
        .where("gymId", "==", gymId).orderBy("createdAt", "desc").get();
      for (const d of pay.docs) {
        const x = d.data();
        const at = t(x.paymentDate) ?? t(x.createdAt);
        if (at == null || at < pS) continue;
        const amount = Number(x.amount) || 0;
        const uid = x.playerUid || d.ref.parent.parent?.id || "";
        const type = String(x.type || "subscription");
        const joined = createdById.get(uid);
        const isRenewal = type === "renewal" ||
          (type === "subscription" && joined != null && joined < at - 3 * 86400000);
        if (_inWin(at, cS, cE)) {
          collectedCur += amount; paymentsCur++;
          if (isRenewal && uid) renewedCur.add(uid);
        } else if (_inWin(at, pS, pE)) {
          collectedPrev += amount; paymentsPrev++;
          if (isRenewal && uid) renewedPrev.add(uid);
        }
      }
    } catch (e) {
      console.warn(`[club360] payments: ${e.message}`);
    }
    // A member who lapsed and then renewed inside the window is not lapsed.
    const renewalRate = (renewedCur.size + lapsedCur) === 0
      ? null : renewedCur.size / (renewedCur.size + lapsedCur);

    // ── Training and plans ──────────────────────────────────────────────
    const horizonKey = W.keys.prevStart;
    let trainingCur = 0, trainingPrev = 0, sessionsCur = 0, sessionsPrev = 0;
    const sessionsByPlayer = new Map();
    const chunks = (arr, n) => {
      const out = [];
      for (let i = 0; i < arr.length; i += n) out.push(arr.slice(i, i + n));
      return out;
    };
    const recent = players.filter((p) =>
      typeof p.lastWorkoutDate === "string" && p.lastWorkoutDate >= horizonKey);
    for (const group of chunks(recent, 25)) {
      await Promise.all(group.map(async (p) => {
        const col = db.collection("users").doc(p.id).collection("workoutHistory");
        try {
          const [c, q] = await Promise.all([
            col.where("timestampIso", ">=", W.iso.curStart)
              .where("timestampIso", "<", W.iso.curEnd).count().get(),
            col.where("timestampIso", ">=", W.iso.prevStart)
              .where("timestampIso", "<", W.iso.prevEnd).count().get(),
          ]);
          const cur = c.data().count || 0, prev = q.data().count || 0;
          sessionsByPlayer.set(p.id, cur);
          sessionsCur += cur; sessionsPrev += prev;
          if (cur > 0) trainingCur++;
          if (prev > 0) trainingPrev++;
        } catch (e) {
          console.warn(`[club360] sessions uid=${p.id}: ${e.message}`);
        }
      }));
    }

    const plans = { coach: 0, self: 0, none: 0, coachNutrition: 0 };
    for (const group of chunks(players, 100)) {
      const prefRefs = group.map((p) =>
        db.collection("users").doc(p.id).collection("appData").doc("plan_prefs"));
      const nutRefs = group.map((p) =>
        db.collection("users").doc(p.id).collection("coachNutritionPlan").doc("current"));
      const [prefs, nuts] = await Promise.all([db.getAll(...prefRefs), db.getAll(...nutRefs)]);
      for (const s of prefs) {
        const x = s.exists ? s.data() : null;
        if (!x || x.chosen !== true) plans.none++;
        else if (x.source === "coach") plans.coach++;
        else plans.self++;
      }
      for (const s of nuts) if (s.exists) plans.coachNutrition++;
    }

    // ── Coaches ─────────────────────────────────────────────────────────
    const actCur = {}, actPrev = {};
    let trackingSince = null;
    try {
      const acts = await db.collection("gyms").doc(gymId).collection("coachActivity")
        .where("day", ">=", W.keys.prevStart).get();
      const first = await db.collection("gyms").doc(gymId).collection("coachActivity")
        .orderBy("day").limit(1).get();
      trackingSince = first.empty ? null : first.docs[0].data().day || null;
      for (const d of acts.docs) {
        const x = d.data();
        const day = x.day || d.id;
        const bucket = day >= W.keys.curStart ? actCur
          : day <= W.keys.prevEnd ? actPrev : null;
        if (!bucket) continue;
        for (const [uid, counts] of Object.entries(x.coaches || {})) {
          bucket[uid] = bucket[uid] || {};
          for (const [k, v] of Object.entries(counts || {})) {
            bucket[uid][k] = (bucket[uid][k] || 0) + (Number(v) || 0);
          }
        }
      }
    } catch (e) {
      console.warn(`[club360] coachActivity: ${e.message}`);
    }
    for (const uid of [...Object.keys(actCur), ...Object.keys(actPrev)]) {
      if (!coachesById.has(uid)) {
        const u = (await db.collection("users").doc(uid).get()).data();
        if (u && u.gymId === gymId) coachesById.set(uid, u);
      }
    }
    const coaches = [...coachesById.entries()].map(([uid, u]) => {
      const mine = players.filter((p) => p.assignedCoachUid === uid);
      return {
        uid,
        name: `${u.firstName || ""} ${u.lastName || ""}`.trim() || u.email || "",
        players: mine.length,
        trainingPlayers: mine.filter((p) => (sessionsByPlayer.get(p.id) || 0) > 0).length,
        sessions: mine.reduce((s, p) => s + (sessionsByPlayer.get(p.id) || 0), 0),
        actions: actCur[uid] || {},
        actionsPrev: actPrev[uid] || {},
      };
    }).sort((a, b) => b.players - a.players);
    const unassigned = players.filter((p) => !p.assignedCoachUid).length;

    // ── Sales by the gym's members ──────────────────────────────────────
    const sales = {
      mealOrdersCur: 0, mealAmountCur: 0, mealOrdersPrev: 0, mealAmountPrev: 0,
      shopOrdersCur: 0, shopAmountCur: 0, shopOrdersPrev: 0, shopAmountPrev: 0,
    };
    try {
      const meals = await db.collection("mealOrders")
        .where("createdAt", ">=", W.prevStart).get();
      for (const d of meals.docs) {
        const x = d.data();
        if (!playerIds.has(x.uid) || x.status === "cancelled") continue;
        const at = t(x.createdAt);
        const amt = Number(x.totalAmount) || 0;
        if (_inWin(at, cS, cE)) { sales.mealOrdersCur++; sales.mealAmountCur += amt; }
        else if (_inWin(at, pS, pE)) { sales.mealOrdersPrev++; sales.mealAmountPrev += amt; }
      }
    } catch (e) {
      console.warn(`[club360] mealOrders: ${e.message}`);
    }
    try {
      const shop = await db.collection("shopOrders").where("gymId", "==", gymId).get();
      for (const d of shop.docs) {
        const x = d.data();
        if (!playerIds.has(x.uid) || x.status === "cancelled") continue;
        const at = t(x.createdAt);
        const amt = Number(x.totalAmount) || 0;
        if (_inWin(at, cS, cE)) { sales.shopOrdersCur++; sales.shopAmountCur += amt; }
        else if (_inWin(at, pS, pE)) { sales.shopOrdersPrev++; sales.shopAmountPrev += amt; }
      }
    } catch (e) {
      console.warn(`[club360] shopOrders: ${e.message}`);
    }

    const r2 = (v) => Math.round(v * 100) / 100;
    return {
      period,
      window: W.keys,
      members: {
        total: players.length, active, frozen, newCur, newPrev,
        trainingCur, trainingPrev, signupsWeekly: weeks,
      },
      renewals: {
        renewedCur: renewedCur.size, renewedPrev: renewedPrev.size,
        lapsedCur, renewalRate, endingSoon,
      },
      money: {
        collectedCur: r2(collectedCur), collectedPrev: r2(collectedPrev),
        paymentsCur, paymentsPrev,
        overdueTotal: r2(overdueTotal), overdueCount,
        overdueExpiredTotal: r2(overdueExpiredTotal), overdueExpiredCount,
      },
      plans: { ...plans, sessionsCur, sessionsPrev },
      coaches, unassigned, trackingSince,
      sales: Object.fromEntries(Object.entries(sales).map(([k, v]) => [k, r2(v)])),
    };
  });

// ─── Spotter Signal — «حدا يسنّدني؟» ─────────────────────────────────────────
//
// A member mid-set asks for a spot. The request goes to people who are INSIDE
// the gym right now (checked on their phone against the gym's location and
// radius, recorded as gyms/{gymId}/spotPresence/{uid} with an expiry) and who
// are able to help:
//   • staff (coach/owner/admin) who switched "on duty" — always eligible;
//   • members who switched "I take spot requests", of the SAME gender, whose
//     experience level is the same or higher and whose strength points are at
//     least 80% of the requester's.
// Two waves: staff + trusted spotters first; if nobody accepts within 30 s,
// everyone else eligible. The first to accept takes it (acceptSpotRequest).
// Requests expire after a few minutes. No phone numbers are shared — the two
// can chat in the app once one has accepted.
//
// After the spot, the requester says whether it helped. That builds each
// helper's record in spotterStats/{uid}: 3+ helps at 80%+ makes them
// "trusted" (first wave); 3+ misses under 40% stops requests reaching them.
const SPOT_STAFF = new Set(["coach", "owner", "admin", "gym_admin"]);
const SPOT_COOLDOWN_MS = 5 * 60 * 1000;
const SPOT_WAVE_GAP_MS = 30 * 1000;
const SPOT_HOURLY_CAP = 6;

function _levelRank(level) {
  const l = String(level || "").toLowerCase();
  if (l.includes("adv") || l.includes("expert") || l.includes("متقدم")) return 2;
  if (l.includes("inter") || l.includes("متوسط")) return 1;
  return 0;
}

/// Pure: can [helper] take a request from [requester]?
function _spotEligible(requester, helper) {
  const role = String(helper.role || "").toLowerCase();
  if (SPOT_STAFF.has(role)) return { ok: true, staff: true };
  const g1 = String(requester.gender || "").toLowerCase().trim();
  const g2 = String(helper.gender || "").toLowerCase().trim();
  if (!g1 || !g2 || g1 !== g2) return { ok: false, why: "gender" };
  if (_levelRank(helper.fitnessLevel) < _levelRank(requester.fitnessLevel)) {
    return { ok: false, why: "level" };
  }
  const rs = Number(requester.strengthPoints) || 0;
  const hs = Number(helper.strengthPoints) || 0;
  if (rs > 0 && hs < rs * 0.8) return { ok: false, why: "strength" };
  return { ok: true, staff: false };
}

const _SPOT_TYPE_AR = {
  spot: "مساند بالتمرين",
  form: "تصحيح الأداء",
  machine: "مساعدة بجهاز",
  weights: "تركيب أو فك أوزان",
};
const _SPOT_ZONE_AR = {
  free_weights: "منطقة الأوزان",
  machines: "منطقة الأجهزة",
  cardio: "السير والكارديو",
  stretch: "منطقة الإطالة",
  other: "",
};

function _spotFirstName(u) {
  return String(u.firstName || "").trim() || "لاعب";
}

exports.onSpotRequestCreated = functions
  .runWith({ timeoutSeconds: 90, memory: "256MB" })
  .firestore.document("spotRequests/{id}")
  .onCreate(async (snap, context) => {
    const db = getFirestore();
    const reqRef = snap.ref;
    const r = snap.data() || {};
    const now = Date.now();
    const gymId = String(r.gymId || "");
    const uid = String(r.requesterUid || "");

    const requester = (await db.collection("users").doc(uid).get()).data() || {};
    if (!gymId || requester.gymId !== gymId) {
      await reqRef.update({ status: "invalid" });
      return null;
    }

    // One request per 5 minutes.
    const mine = await db.collection("spotRequests").where("requesterUid", "==", uid).get();
    const recent = mine.docs.filter((d) => d.id !== snap.id &&
      (d.data().createdAt?.toMillis?.() || 0) > now - SPOT_COOLDOWN_MS);
    if (recent.length > 0) {
      await reqRef.update({ status: "cooldown" });
      return null;
    }

    // Who is in the gym now.
    const presSnap = await db.collection("gyms").doc(gymId).collection("spotPresence")
      .where("until", ">", new Date(now)).get();
    const pres = presSnap.docs.filter((d) => d.id !== uid && d.data().accepting === true);
    if (pres.length === 0) {
      await reqRef.update({ status: "no_helpers", notified: 0 });
      return null;
    }
    const users = await db.getAll(...pres.map((d) => db.collection("users").doc(d.id)));
    const stats = await db.getAll(...pres.map((d) => db.collection("spotterStats").doc(d.id)));
    const hourKey = new Date(now).toISOString().slice(0, 13);

    const wave1 = [], wave2 = [];
    pres.forEach((p, i) => {
      const u = users[i].exists ? users[i].data() : null;
      if (!u || u.gymId !== gymId || u.isDeleted === true) return;
      const st = stats[i].exists ? stats[i].data() : {};
      if (st.blocked === true) return;
      const e = _spotEligible(requester, u);
      if (!e.ok) return;
      const pd = p.data();
      if (!e.staff && pd.notifyHour === hourKey && (pd.notifyCount || 0) >= SPOT_HOURLY_CAP) return;
      (e.staff || st.trusted === true ? wave1 : wave2).push({ uid: p.id, ref: p.ref, pd });
    });

    if (wave1.length + wave2.length === 0) {
      await reqRef.update({ status: "no_helpers", notified: 0 });
      return null;
    }

    const name = _spotFirstName(requester);
    const weight = Number(r.weight) || 0;
    const what = [
      _SPOT_TYPE_AR[r.helpType] || _SPOT_TYPE_AR.spot,
      String(r.exercise || "").trim(),
      weight > 0 ? `${weight} كغ` : "",
    ].filter(Boolean).join(" · ");
    const where = [_SPOT_ZONE_AR[r.zone] || "", String(r.place || "").trim()]
      .filter(Boolean).join(" — ");
    const body = [what, where].filter(Boolean).join(" — ");

    const send = async (list) => {
      const batch = db.batch();
      for (const h of list) {
        batch.set(db.collection("users").doc(h.uid).collection("notifications").doc(`spot_${snap.id}`), {
          title: `🙋 ${name} بحاجة لمساندة`,
          body,
          type: "spot_request",
          route: `/spot_request?id=${snap.id}`,
          read: false,
          senderId: uid,
          createdAt: FieldValue.serverTimestamp(),
        });
        const same = h.pd.notifyHour === hourKey;
        batch.set(h.ref, {
          notifyHour: hourKey,
          notifyCount: same ? FieldValue.increment(1) : 1,
        }, { merge: true });
      }
      batch.update(reqRef, { notified: FieldValue.increment(list.length) });
      await batch.commit();
    };

    if (wave1.length > 0) {
      await send(wave1);
      await reqRef.update({ wave: 1 });
      if (wave2.length === 0) return null;
      await new Promise((res) => setTimeout(res, SPOT_WAVE_GAP_MS));
      const again = (await reqRef.get()).data() || {};
      const exp = again.expiresAt?.toMillis?.() || 0;
      if (again.status !== "open" || exp < Date.now()) return null;
    }
    await send(wave2);
    await reqRef.update({ wave: 2 });
    return null;
  });

exports.acceptSpotRequest = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  const db = getFirestore();
  const id = String((data && data.id) || "");
  if (!id) throw new functions.https.HttpsError("invalid-argument", "id required.");
  const me = context.auth.uid;
  const reqRef = db.collection("spotRequests").doc(id);

  let requesterUid = "", helperName = "", exercise = "";
  await db.runTransaction(async (tx) => {
    const s = await tx.get(reqRef);
    if (!s.exists) throw new functions.https.HttpsError("not-found", "gone");
    const r = s.data();
    if (r.requesterUid === me) throw new functions.https.HttpsError("failed-precondition", "own");
    if (r.status !== "open") throw new functions.https.HttpsError("failed-precondition", "taken");
    if ((r.expiresAt?.toMillis?.() || 0) < Date.now()) {
      throw new functions.https.HttpsError("failed-precondition", "expired");
    }
    const [meDoc, reqDoc, presDoc] = await Promise.all([
      tx.get(db.collection("users").doc(me)),
      tx.get(db.collection("users").doc(r.requesterUid)),
      tx.get(db.collection("gyms").doc(r.gymId).collection("spotPresence").doc(me)),
    ]);
    const u = meDoc.data() || {};
    if (u.gymId !== r.gymId) throw new functions.https.HttpsError("permission-denied", "gym");
    const until = presDoc.exists ? presDoc.data().until?.toMillis?.() || 0 : 0;
    if (until < Date.now()) {
      throw new functions.https.HttpsError("failed-precondition", "not_in_gym");
    }
    const e = _spotEligible(reqDoc.data() || {}, u);
    if (!e.ok) throw new functions.https.HttpsError("permission-denied", "not_eligible");
    helperName = _spotFirstName(u);
    requesterUid = r.requesterUid;
    exercise = String(r.exercise || "");
    tx.update(reqRef, {
      status: "accepted",
      acceptedBy: me,
      acceptedByName: helperName,
      acceptedByStaff: e.staff === true,
      acceptedAt: FieldValue.serverTimestamp(),
    });
  });

  await db.collection("users").doc(requesterUid).collection("notifications")
    .doc(`spot_ok_${id}`).set({
      title: `💪 ${helperName} جاي يسنّدك`,
      body: exercise ? `على ${exercise} — افتح المحادثة.` : "افتح المحادثة واتفقوا وين تلتقوا.",
      type: "spot_accepted",
      route: `/spot_chat?id=${id}`,
      read: false,
      senderId: me,
      createdAt: FieldValue.serverTimestamp(),
    });
  return { ok: true };
});

// The record behind «المساندات الموثّقة»:
//   • completed — counted ONLY when both sides confirmed «تمت المساعدة»;
//   • ratingSum / ratingCount / tagCounts — the requester's optional rating
//     of the helper (stars + tags like سريع، متعاون، شرحه واضح);
//   • asRequesterSum / asRequesterCount — the helper's rating of the requester;
//   • helped / notHelped / trusted / blocked — the wave-1 trust score, now fed
//     by stars (3+ = helped). The legacy one-tap rating (1.5.0) still counts.
exports.onSpotRequestRated = functions.firestore
  .document("spotRequests/{id}")
  .onUpdate(async (change) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    const helper = String(after.acceptedBy || "");
    if (!helper) return null;
    const db = getFirestore();

    const bump = async (uid, fn) => {
      const ref = db.collection("spotterStats").doc(uid);
      await db.runTransaction(async (tx) => {
        const s = await tx.get(ref);
        const st = s.exists ? s.data() : {};
        const patch = fn(st);
        const helped = patch.helped ?? (Number(st.helped) || 0);
        const notHelped = patch.notHelped ?? (Number(st.notHelped) || 0);
        const total = helped + notHelped;
        const score = total > 0 ? helped / total : 0;
        tx.set(ref, {
          ...patch,
          score,
          trusted: helped >= 3 && score >= 0.8,
          blocked: notHelped >= 3 && score < 0.4,
          updatedAt: FieldValue.serverTimestamp(),
        }, { merge: true });
      });
    };

    // A completed help (both confirmed).
    if (before.status !== "done" && after.status === "done" && after.confirmedBy) {
      await bump(helper, (st) => ({ completed: (Number(st.completed) || 0) + 1 }));
    }

    // Requester → helper rating.
    const rh = after.ratingForHelper;
    if (rh && !before.ratingForHelper) {
      const stars = Math.max(1, Math.min(5, Number(rh.stars) || 0));
      const tags = Array.isArray(rh.tags) ? rh.tags.slice(0, 5).map(String) : [];
      await bump(helper, (st) => {
        const tc = { ...(st.tagCounts || {}) };
        for (const t of tags) tc[t] = (Number(tc[t]) || 0) + 1;
        return {
          ratingSum: (Number(st.ratingSum) || 0) + stars,
          ratingCount: (Number(st.ratingCount) || 0) + 1,
          tagCounts: tc,
          helped: (Number(st.helped) || 0) + (stars >= 3 ? 1 : 0),
          notHelped: (Number(st.notHelped) || 0) + (stars >= 3 ? 0 : 1),
        };
      });
    }

    // Helper → requester rating.
    const rr = after.ratingForRequester;
    if (rr && !before.ratingForRequester && after.requesterUid) {
      const stars = Math.max(1, Math.min(5, Number(rr.stars) || 0));
      await bump(String(after.requesterUid), (st) => ({
        asRequesterSum: (Number(st.asRequesterSum) || 0) + stars,
        asRequesterCount: (Number(st.asRequesterCount) || 0) + 1,
      }));
    }

    // Legacy one-tap verdict.
    if (!before.rating && ["helped", "not_helped"].includes(after.rating)) {
      await bump(helper, (st) => ({
        completed: (Number(st.completed) || 0) + (after.rating === "helped" ? 1 : 0),
        helped: (Number(st.helped) || 0) + (after.rating === "helped" ? 1 : 0),
        notHelped: (Number(st.notHelped) || 0) + (after.rating === "not_helped" ? 1 : 0),
      }));
    }

    // Tell the other side when one asks to finish / when it is confirmed.
    if (!before.doneRequestedBy && after.doneRequestedBy && after.status === "accepted") {
      const other = after.doneRequestedBy === helper ? after.requesterUid : helper;
      const who = after.doneRequestedBy === helper ? (after.acceptedByName || "المساعد") : (after.requesterName || "اللاعب");
      await db.collection("users").doc(String(other)).collection("notifications").add({
        title: "✅ تمت المساعدة؟",
        body: `${who} بيقول خلصت المساعدة — أكّد من المحادثة.`,
        type: "spot_done_request",
        route: `/spot_chat?id=${change.after.id}`,
        read: false,
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    return null;
  });

// A chat message → push to the other side (the one who did not write it).
exports.onSpotMessageCreated = functions.firestore
  .document("spotRequests/{id}/messages/{mid}")
  .onCreate(async (snap, context) => {
    const m = snap.data() || {};
    const db = getFirestore();
    const r = (await db.collection("spotRequests").doc(context.params.id).get()).data() || {};
    const helper = String(r.acceptedBy || "");
    if (!helper) return null;
    const from = String(m.from || "");
    const to = from === helper ? String(r.requesterUid || "") : helper;
    if (!to || to === from) return null;
    const name = from === helper ? (r.acceptedByName || "المساعد") : (r.requesterName || "اللاعب");
    await db.collection("users").doc(to).collection("notifications").add({
      title: `💬 ${name}`,
      body: String(m.text || "").slice(0, 120),
      type: "spot_message",
      route: `/spot_chat?id=${context.params.id}`,
      read: false,
      senderId: from,
      createdAt: FieldValue.serverTimestamp(),
    });
    return null;
  });

// ─── Automatic attendance from location ───────────────────────────────────────
//
// The player's phone, while the app is open inside the gym's circle, records
// "seen here now" on gyms/{gymId}/visits/{uid}_{yyyy-MM-dd}: firstSeenAt when
// the visit starts, lastSeenAt on every later sighting — both SERVER
// timestamps (the rules insist), so the 30 minutes cannot be typed in.
//
// Once lastSeenAt − firstSeenAt reaches 30 minutes, this writes the same
// check-in document the reception's check-in button writes — so it appears
// everywhere check-ins already appear (admin check-in list, the coach's
// "checked in today" card, attendance reports) — marked auto: true.
const AUTO_CHECKIN_MS = 30 * 60 * 1000;

exports.onGymVisitWritten = functions.firestore
  .document("gyms/{gymId}/visits/{visitId}")
  .onWrite(async (change, context) => {
    if (!change.after.exists) return null;
    const v = change.after.data() || {};
    if (v.checkedIn === true) return null;
    const first = v.firstSeenAt?.toMillis?.() || 0;
    const last = v.lastSeenAt?.toMillis?.() || 0;
    if (!first || !last || last - first < AUTO_CHECKIN_MS) return null;

    const { gymId } = context.params;
    const uid = String(v.uid || "");
    const dateKey = String(v.dateKey || "");
    if (!uid || !/^\d{4}-\d{2}-\d{2}$/.test(dateKey)) return null;

    const db = getFirestore();
    const user = (await db.collection("users").doc(uid).get()).data() || {};
    if (user.gymId !== gymId) return null;

    const checkins = db.collection("gyms").doc(gymId).collection("checkins");
    const existing = await checkins.where("playerUid", "==", uid)
      .where("dateKey", "==", dateKey).limit(1).get();

    const batch = db.batch();
    if (existing.empty) {
      const name = `${user.firstName || ""} ${user.lastName || ""}`.trim() || user.email || "";
      batch.set(checkins.doc(), {
        playerUid: uid,
        playerName: name,
        timestamp: FieldValue.serverTimestamp(),
        checkedInAt: new Date(first).toISOString(),
        dateKey,
        addedBy: "auto_location",
        auto: true,
      });
    }
    batch.set(change.after.ref, {
      checkedIn: true,
      checkedInAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    await batch.commit();
    return null;
  });

// ─── Tell the super admins about new feedback and new content reports ────────
//
// Both inboxes existed but nothing announced a new entry: the super admin only
// saw a problem by happening to open the screen. Each new entry now lands in
// every super admin's notifications (→ push via onNotificationCreated).
const _FEEDBACK_LABELS = {
  bug: "مشكلة", idea: "اقتراح", support: "دعم فني",
  app_issue: "خلل بالتطبيق", sponsor: "رعاية",
};

async function _notifySuperAdmins(docId, payload) {
  const db = getFirestore();
  const snap = await db.collection("users")
    .where("role", "in", ["super_admin", "SuperAdmin"]).get();
  if (snap.empty) {
    console.warn("[notifySuperAdmins] no super admin accounts found");
    return;
  }
  const batch = db.batch();
  for (const d of snap.docs) {
    batch.set(d.ref.collection("notifications").doc(docId), {
      ...payload,
      read: false,
      createdAt: FieldValue.serverTimestamp(),
    });
  }
  await batch.commit();
}

exports.onFeedbackCreated = functions.firestore
  .document("feedback/{id}")
  .onCreate(async (snap, context) => {
    const f = snap.data() || {};
    const cat = _FEEDBACK_LABELS[f.category] || "ملاحظة";
    const msg = String(f.message || "").trim();
    await _notifySuperAdmins(`feedback_${context.params.id}`, {
      title: `🎧 ${cat} جديد${f.name ? ` · ${f.name}` : ""}`,
      body: msg.length > 140 ? `${msg.slice(0, 140)}…` : msg,
      type: "sa_feedback",
      route: "/super_admin",
      senderId: f.uid || null,
    });
    return null;
  });

// ── Live support chat ────────────────────────────────────────────────────────
// A message from the user pings every super admin; a reply (or the closing
// note) from the super admin pings the user and opens their chat on tap.
exports.onSupportMessageCreated = functions.firestore
  .document("supportTickets/{ticketId}/messages/{messageId}")
  .onCreate(async (snap, context) => {
    const m = snap.data() || {};
    const { ticketId, messageId } = context.params;
    const db = getFirestore();
    const tSnap = await db.collection("supportTickets").doc(ticketId).get();
    if (!tSnap.exists) return null;
    const t = tSnap.data() || {};
    const text = String(m.text || "").trim();
    const short = text.length > 140 ? `${text.slice(0, 140)}…` : text;

    if (m.sender === "user") {
      await _notifySuperAdmins(`support_${ticketId}_${messageId}`, {
        title: `💬 دعم مباشر${t.userName ? ` · ${t.userName}` : ""}`,
        body: short || "رسالة جديدة",
        type: "sa_support",
        route: "/super_admin",
        senderId: t.uid || null,
      });
      return null;
    }

    if ((m.sender === "admin" || m.sender === "system") && t.uid) {
      await db.collection("users").doc(t.uid)
        .collection("notifications").doc(`support_${messageId}`).set({
          title: m.sender === "system" ? "✅ الدعم" : "💬 ردّ من الدعم",
          body: short || "ردّ جديد",
          type: "support",
          route: "/support_chat",
          read: false,
          createdAt: FieldValue.serverTimestamp(),
        });
    }
    return null;
  });

exports.onContentReportCreated = functions.firestore
  .document("contentReports/{id}")
  .onCreate(async (snap, context) => {
    const r = snap.data() || {};
    const what = { post: "منشور", comment: "تعليق", message: "رسالة", user: "مستخدم" }[r.targetType] || "محتوى";
    const who = r.reportedUserName ? ` (${r.reportedUserName})` : "";
    const reason = String(r.reason || "").trim();
    await _notifySuperAdmins(`report_${context.params.id}`, {
      title: `🚩 بلاغ عن ${what}${who}`,
      body: reason || String(r.contentSnapshot || "").slice(0, 140),
      type: "sa_report",
      route: "/super_admin",
      senderId: r.reporterId || null,
    });
    return null;
  });

exports.sendSubscriptionReminders = functions
  .runWith({ timeoutSeconds: 300, memory: "512MB" })
  .pubsub.schedule("0 8 * * *")
  .timeZone("Asia/Amman")
  .onRun(async (_context) => {
    const db = getFirestore();
    const now = new Date();
    const today = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));

    const snap = await db.collection("users").where("role", "==", "player").get();

    const REMINDER_DAYS = [3, 2, 1, 0];
    // Days AFTER expiry on which an unpaid balance is chased again.
    const OVERDUE_DAYS = [1, 3, 7, 14, 30];
    // And BEFORE expiry, an unpaid balance is raised weekly — but only
    // inside the last four weeks. A debt with three months left on the
    // subscription is not yet a collection problem, and treating it as one
    // is how an app gets muted before it has anything urgent to say.
    const DUE_WEEKLY_MAX_DAYS = 28;
    const MS_PER_DAY = 24 * 60 * 60 * 1000;

    const BATCH_LIMIT = 400;
    let batch = db.batch();
    let opCount = 0;

    const flush = async () => {
      if (opCount > 0) {
        await batch.commit();
        batch = db.batch();
        opCount = 0;
      }
    };

    const enqueue = async (ref, data) => {
      batch.set(ref, data);
      opCount++;
      if (opCount >= BATCH_LIMIT) await flush();
    };

    for (const doc of snap.docs) {
      const data = doc.data();
      if (data.isDeleted === true) continue;
      // A trial's end is not a club subscription to renew or pay for:
      // trialMaintenance sends its own reminder.
      if (data.accountType === "trial") continue;

      const subEndTs = data.subscriptionEnd;
      if (!subEndTs || typeof subEndTs.toDate !== "function") continue;

      const subEnd = subEndTs.toDate();
      const subEndDay = new Date(Date.UTC(subEnd.getUTCFullYear(), subEnd.getUTCMonth(), subEnd.getUTCDate()));
      const daysLeft = Math.round((subEndDay.getTime() - today.getTime()) / MS_PER_DAY);

      // OVERDUE_DAYS is why this is not a single `continue` any more.
      //
      // daysLeft goes negative the day after a subscription ends, matched
      // nothing in REMINDER_DAYS, and hit `continue` — so a member went
      // completely silent at the exact moment collection starts. The four
      // reminders all landed BEFORE the money was late and none after.
      //
      // Now: the expiry notice still fires only on 3/2/1/0, but an unpaid
      // balance keeps nudging afterwards on a decreasing cadence — day 1, 3,
      // 7, 14, 30 past expiry. Not daily. A daily demand for money is how an
      // app gets muted, and a muted app collects nothing.
      const overdue = -daysLeft;
      const amountRemaining = Number(data.amountRemaining || 0);
      const owes = amountRemaining > 0;

      const isReminderDay = REMINDER_DAYS.includes(daysLeft);
      // `owes` is part of the condition, not just of what gets written.
      // Without it the guard admitted a fully-paid member on every overdue
      // day, walked the whole body, and enqueued nothing — five pointless
      // passes per member per cycle, and a guard whose name no longer
      // described what it let through.
      const isOverdueDay =
        owes && overdue > 0 && OVERDUE_DAYS.includes(overdue);
      // The weekly pre-expiry nudge. Without this arm the outer guard still
      // blocked every unpaid member who was not inside the four-day
      // countdown — which was the whole point of decoupling the two, and a
      // simulation caught that the first attempt had not actually done it.
      const isWeeklyDueDay =
        owes &&
        daysLeft > 3 &&
        daysLeft <= DUE_WEEKLY_MAX_DAYS &&
        daysLeft % 7 === 0;

      if (!isReminderDay && !isOverdueDay && !isWeeklyDueDay) continue;

      const uid = doc.id;
      const endDateStr = subEnd.toISOString().split("T")[0];
      const notifCol = db.collection("users").doc(uid).collection("notifications");

      const firstName = data.firstName || "";
      const lastName = data.lastName || "";
      const name = [firstName, lastName].filter(Boolean).join(" ") || "عزيزي اللاعب";

      // The expiry notice belongs to the countdown only. Sending "your
      // subscription ends in 3 days" to someone 14 days past the end would
      // be worse than silence.
      if (isReminderDay) {
        const { title: exTitle, body: exBody } = _buildExpiryMessage(daysLeft, name);

        await enqueue(notifCol.doc(`expiry_${daysLeft}d_${endDateStr}`), {
          title: exTitle,
          body: exBody,
          type: "subscription_reminder",
          route: "/dashboard",
          createdAt: FieldValue.serverTimestamp(),
        });
      }

      // The payment reminder used to be nested inside the expiry window, so a
      // member owing 150 JD with a month left on their subscription was told
      // nothing at all — the reminder only existed on four days of the month.
      // A debt does not wait for a renewal date, so neither does this.
      if (owes) {
        // Keyed on the day offset so each nudge is its own document. The ID
        // is deterministic, and onNotificationCreated fires on CREATE only —
        // so a second run on the same day overwrites and pushes nothing.
        const slot = isOverdueDay ? `over${overdue}d` : `${daysLeft}d`;
        // `slot` is unique per day-offset either way, so the weekly arm and
        // the countdown arm can never collide on the same document.
        const late = overdue > 0;
        await enqueue(notifCol.doc(`payment_reminder_${slot}_${endDateStr}`), {
          title: late ? "⏰ مبلغ متأخّر" : "💰 تذكير بالمدفوعات",
          body: late
            ? `${name}، مضى ${overdue} يوم على انتهاء اشتراكك وباقي عليك ${amountRemaining} JD. تواصل مع المدرب لتجديد اشتراكك.`
            : `${name}، لديك مبلغ ${amountRemaining} JD غير مدفوع. يرجى التواصل مع المدرب لإتمام الدفع.`,
          type: "payment_reminder",
          route: "/dashboard",
          createdAt: FieldValue.serverTimestamp(),
        });
      }
    }

    await flush();
    console.log(`[sendSubscriptionReminders] processed ${snap.size} players, today=${today.toISOString()}`);
  });

// ═══════════════════════════════════════════════════════════════════════════
// MEAL DELIVERY HAND-OFF
// ═══════════════════════════════════════════════════════════════════════════
//
// A delivery has two claims, made by two different parties:
//
//   status  = 'delivered'   the KITCHEN says it handed the food over
//   receipt = confirmed |   the PLAYER says whether it actually arrived
//             disputed
//
// They are separate fields because they are separate facts. A design that
// stores them in one field has to destroy one of them the moment they
// disagree — which is precisely the moment anybody cares.
//
// firestore.rules enforces the split: the kitchen's update clause allows only
// ['status','deliveredAt','updatedAt'], so a kitchen cannot confirm its own
// delivery or award itself a rating, and the player's clauses only fire from
// the exact state the other party left behind.
//
// The three functions below are the parts that cannot live in the app:
//   onMealDelivered        — the kitchen may not write into a player's
//                            notifications subcollection (no rule permits it)
//   autoConfirmMealDeliveries — nobody is running the app 24 hours later
//   onMealRated            — a player may not write to a kitchen's document

// ─── onMealDelivered ─────────────────────────────────────────────────────────
// Raises the "did it arrive?" prompt the moment a kitchen marks an order
// delivered.
//
// WHY THIS IS A TRIGGER AND NOT A WRITE FROM THE KITCHEN'S APP
// ────────────────────────────────────────────────────────────
// Every `allow create` branch on users/{uid}/notifications requires
// canManageGym() (same gym — a kitchen has no gymId at all, on purpose), a
// chat thread, or a player writing to their own coach. A kitchen matches
// none of them. The client write was written, and would have been refused
// silently inside a catch: no notification, no error, and nothing in any log
// to explain why players never got asked.
exports.onMealDelivered = functions.firestore
  .document("mealOrders/{orderId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};

    // The TRANSITION, not the state. Without the before-check this fires on
    // every subsequent edit of an already-delivered order and re-notifies the
    // player each time.
    if (before.status === "delivered" || after.status !== "delivered") return null;
    if (!after.uid) return null;

    const db = getFirestore();
    let kitchen = "المطبخ";
    try {
      const v = await db.collection("vendors").doc(String(after.vendorId || "")).get();
      if (v.exists && v.data().name) kitchen = v.data().name;
    } catch (_) {
      // Name is decoration; the question still makes sense without it.
    }

    await db.collection("users").doc(after.uid).collection("notifications").add({
      title: "📦 وصل طلبك؟",
      body: `${kitchen} علّم طلبك كمُسلَّم. أكّد إنك استلمته، أو بلّغ إذا ما وصل.`,
      type: "meal_delivery",
      // Lands them where the two buttons actually are. A notification that
      // asks a question and opens a screen with no answer on it is worse than
      // no notification.
      route: "/my_meal_orders",
      orderId: context.params.orderId,
      read: false,
      createdAt: FieldValue.serverTimestamp(),
    });

    console.log(`[onMealDelivered] asked ${after.uid} about ${context.params.orderId}`);
    return null;
  });

// ─── onMealOrderReady ────────────────────────────────────────────────────────
// A pickup order marked «جاهز» by the kitchen: tell the player to come for it.
// Server-side for the same reason as onMealDelivered — a kitchen cannot write
// into a player's notifications. Delivery orders are not notified here; their
// next step (on the way / delivered) already is.
exports.onMealOrderReady = functions.firestore
  .document("mealOrders/{orderId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    if (before.status === "ready" || after.status !== "ready") return null;
    if (after.fulfillment !== "pickup" || !after.uid) return null;

    const db = getFirestore();
    let kitchen = "المطبخ";
    try {
      const v = await db.collection("vendors").doc(String(after.vendorId || "")).get();
      if (v.exists && v.data().name) kitchen = v.data().name;
    } catch (_) {
      // Name is decoration.
    }
    await db.collection("users").doc(after.uid).collection("notifications").add({
      title: "✅ طلبك جاهز",
      body: `${kitchen} جهّز طلبك — تفضّل استلمه. الدفع نقداً عند الاستلام.`,
      type: "meal_ready",
      route: "/my_meal_orders",
      orderId: context.params.orderId,
      read: false,
      createdAt: FieldValue.serverTimestamp(),
    });
    return null;
  });

// ─── onMealOrderCreated ──────────────────────────────────────────────────────
// Tells the kitchen the moment a player orders from it.
//
// This did not exist. Every other step of an order notified somebody — the
// player on delivery, the kitchen and super admin on a dispute — but the
// first step, the one the whole feature exists for, told no one. A kitchen
// learned of an order only by happening to open the app, which for someone
// cooking with their hands full means a lunch order found at 3pm.
//
// Written server-side for the same reason onMealDelivered is: no rule lets a
// player write into a kitchen owner's notifications, and none should.
// Asia/Amman calendar parts for "now": day key, ISO weekday (1 = Monday) and
// minutes after midnight — what a kitchen's hours are written in.
function _ammanNow(d = new Date()) {
  const parts = Object.fromEntries(new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Amman", year: "numeric", month: "2-digit", day: "2-digit",
    hour: "2-digit", minute: "2-digit", weekday: "short", hour12: false,
  }).formatToParts(d).map((p) => [p.type, p.value]));
  const wd = { Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7 }[parts.weekday] || 1;
  const hour = Number(parts.hour) % 24;
  return {
    dateKey: `${parts.year}-${parts.month}-${parts.day}`,
    weekday: wd,
    minutes: hour * 60 + Number(parts.minute),
  };
}

function _hhmm(v) {
  const m = /^(\d{1,2}):(\d{2})$/.exec(String(v || "").trim());
  return m ? Number(m[1]) * 60 + Number(m[2]) : null;
}

function _dayKeyDaysAgo(dateKey, n) {
  const d = new Date(`${dateKey}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() - n);
  return d.toISOString().slice(0, 10);
}

// The server half of «منع الطلب برّا الدوام/فوق الطاقة». The app already
// refuses; this catches what slips through (two phones at the cap at once,
// an old app build). Counts live in the PRIVATE vendors/{id}/stats/daily
// doc; only "full today" / "sold out today" are published.
// What an order should cost, from the kitchen's own documents — never from
// the numbers the phone wrote. Every line's unit price must be the listing's
// (or the live offer's), every extra must be one the listing offers, at its
// price, each once, and the total must add up. A mismatch is REFUSED, not
// corrected: charging more than the screen showed would be worse than not
// taking the order, and a lower price is either a menu that changed while the
// player looked at it, or a doctored phone. The commission is always the
// server's own: total × the kitchen's agreed rate.
async function _priceMealOrder(db, o, v) {
  const lines = Array.isArray(o.lines) ? o.lines : [];
  if (lines.length === 0 || lines.length > 30) return { ok: false, reason: "invalid" };
  const near = (a, b) => Math.abs(Number(a) - Number(b)) < 0.005;

  const offerId = String(o.offerId || "");
  let offerPrice = null;
  if (offerId) {
    const of = await db.collection("vendorOffers").doc(offerId).get();
    if (!of.exists) return { ok: false, reason: "offer_over" };
    offerPrice = Number(of.data().price || 0);
  }

  const ids = [...new Set(lines.map((l) => String((l && l.productId) || "")))];
  if (ids.some((id) => !id)) return { ok: false, reason: "invalid" };
  const snaps = await Promise.all(ids.map((id) => db.collection("vendorProducts").doc(id).get()));
  const products = {};
  snaps.forEach((ps) => { if (ps.exists) products[ps.id] = ps.data() || {}; });

  let total = 0;
  for (const l of lines) {
    const p = products[String(l.productId)];
    if (!p || String(p.vendorId) !== String(o.vendorId) ||
        p.isActive === false || p.isDraft === true || p.needsReview === true) {
      return { ok: false, reason: "unavailable" };
    }
    const qty = Number(l.quantity);
    if (!Number.isInteger(qty) || qty < 1 || qty > 50) return { ok: false, reason: "invalid" };
    const unit = offerPrice !== null ? offerPrice : Number(p.price || 0);
    if (!near(l.unitPrice || 0, unit)) return { ok: false, reason: "price_changed" };

    const menu = {};
    for (const x of Array.isArray(p.options) ? p.options : []) {
      menu[String((x && x.name) || "").trim()] = Number((x && x.price) || 0);
    }
    let extras = 0;
    const seen = new Set();
    for (const op of Array.isArray(l.options) ? l.options : []) {
      const name = String((op && op.name) || "").trim();
      if (!Object.prototype.hasOwnProperty.call(menu, name) || seen.has(name)) {
        return { ok: false, reason: "price_changed" };
      }
      seen.add(name);
      if (!near((op && op.price) || 0, menu[name])) return { ok: false, reason: "price_changed" };
      extras += menu[name];
    }
    total += (unit + extras) * qty;
  }
  total = Math.round(total * 1000) / 1000;
  if (!near(o.totalAmount || 0, total)) return { ok: false, reason: "price_changed" };

  // The kitchen's minimum, for an ordinary order. A closing offer is priced to
  // clear what is left, and a weekly bundle is a week of meals — neither is
  // held to it.
  const isBundle = Array.isArray(o.schedule) && o.schedule.length > 0;
  const min = Number(v.minOrderAmount || 0);
  if (!offerId && !isBundle && min > 0 && total + 0.0005 < min) {
    return { ok: false, reason: "below_minimum" };
  }
  const rate = Number(v.commissionPercent || 0);
  return { ok: true, total, commission: Math.round(total * rate * 10) / 1000 };
}

async function _admitMealOrder(db, orderRef, o) {
  const vendorRef = db.collection("vendors").doc(String(o.vendorId));

  // ── The price first, outside the transaction (it only reads the menu).
  const v0 = (await vendorRef.get()).data() || {};
  const priced = await _priceMealOrder(db, o, v0);
  if (!priced.ok) {
    await orderRef.update({
      status: "cancelled",
      cancelReason: priced.reason,
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { ok: false, reason: priced.reason };
  }
  if (Math.abs(Number(o.commission || 0) - priced.commission) >= 0.0005) {
    await orderRef.update({ commission: priced.commission });
  }

  const statsRef = vendorRef.collection("stats").doc("daily");
  const now = _ammanNow();
  const lines = Array.isArray(o.lines) ? o.lines : [];
  const productIds = [...new Set(lines.map((l) => String(l.productId || "")).filter(Boolean))];

  const isBundle = Array.isArray(o.schedule) && o.schedule.length > 0;
  const offerId = String(o.offerId || "");
  const offerRef = offerId ? db.collection("vendorOffers").doc(offerId) : null;

  return db.runTransaction(async (tx) => {
    const vSnap = await tx.get(vendorRef);
    if (!vSnap.exists) return { ok: false, reason: "closed" };
    const v = vSnap.data() || {};
    const liveNow = v.isActive !== false && (!v.status || v.status === "active");

    // ── A limited offer: its own quantity and deadline, not the day's cap.
    if (offerRef) {
      const of = (await tx.get(offerRef)).data();
      const qty = lines.reduce((s, l) => s + Math.max(1, Number(l.quantity || 1)), 0);
      const ends = of && of.endsAt && of.endsAt.toMillis ? of.endsAt.toMillis() : 0;
      const priceOk = lines.length === 1 &&
        Math.abs(Number(lines[0].unitPrice || 0) - Number((of && of.price) || 0)) < 0.001;
      const ok = liveNow && of && of.active !== false && String(of.vendorId) === String(o.vendorId) &&
        ends > Date.now() && Number(of.remaining || 0) >= qty && priceOk;
      if (!ok) {
        tx.update(orderRef, {
          status: "cancelled",
          cancelReason: liveNow ? "offer_over" : "closed",
          updatedAt: FieldValue.serverTimestamp(),
        });
        return { ok: false, reason: liveNow ? "offer_over" : "closed" };
      }
      const left = Number(of.remaining || 0) - qty;
      tx.update(offerRef, {
        remaining: left,
        ...(left <= 0 ? { active: false, soldOut: true } : {}),
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(orderRef, { offerTaken: qty });
      return { ok: true };
    }

    // ── A weekly bundle is placed ahead for later days: only "is the kitchen
    // live" applies now; each day's dish is cooked from the prep board.
    if (isBundle) {
      if (!liveNow) {
        tx.update(orderRef, {
          status: "cancelled",
          cancelReason: "closed",
          updatedAt: FieldValue.serverTimestamp(),
        });
        return { ok: false, reason: "closed" };
      }
      return { ok: true };
    }

    const stats = (await tx.get(statsRef)).data() || {};
    const pSnaps = await Promise.all(productIds.map((id) =>
      tx.get(db.collection("vendorProducts").doc(id))));

    const live = v.isActive !== false && (!v.status || v.status === "active");
    let reason = "";
    if (!live) reason = "closed";
    const days = Array.isArray(v.openDays) ? v.openDays.map(Number) : [];
    if (!reason && days.length && !days.includes(now.weekday)) reason = "closed_today";
    const last = _hhmm(v.cutoffTime) ?? _hhmm(v.closeTime);
    if (!reason && last !== null && now.minutes > last) reason = "after_cutoff";

    const counts = (stats.counts && typeof stats.counts === "object") ? stats.counts : {};
    const today = Number(counts[now.dateKey] || 0);
    const cap = Number(v.maxOrdersPerDay || 0);
    if (!reason && cap > 0 && today >= cap) reason = "full";

    const pCounts = (stats.productCounts && typeof stats.productCounts === "object")
      ? stats.productCounts : {};
    const qtyBy = {};
    for (const l of lines) {
      const id = String(l.productId || "");
      if (id) qtyBy[id] = (qtyBy[id] || 0) + Math.max(1, Number(l.quantity || 1));
    }
    let soldOut = false;
    pSnaps.forEach((ps) => {
      if (!ps.exists) return;
      const lim = Number((ps.data() || {}).dailyLimit || 0);
      if (lim <= 0) return;
      const sold = Number(((pCounts[ps.id] || {})[now.dateKey]) || 0);
      if (sold + (qtyBy[ps.id] || 0) > lim) soldOut = true;
    });
    if (!reason && soldOut) reason = "sold_out";

    if (reason) {
      tx.update(orderRef, {
        status: "cancelled",
        cancelReason: reason,
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { ok: false, reason };
    }

    // Admit: count it, and keep only the last 14 days of keys.
    const since = _dayKeyDaysAgo(now.dateKey, 14);
    const keep = (m) => Object.fromEntries(Object.entries(m || {}).filter(([k]) => k >= since));
    const newCounts = keep(counts);
    newCounts[now.dateKey] = today + 1;
    const newP = {};
    for (const [pid, m] of Object.entries(pCounts)) newP[pid] = keep(m);
    for (const [pid, q] of Object.entries(qtyBy)) {
      newP[pid] = newP[pid] || {};
      newP[pid][now.dateKey] = Number(newP[pid][now.dateKey] || 0) + q;
    }
    tx.set(statsRef, {
      counts: newCounts,
      productCounts: newP,
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.update(orderRef, { counted: true, countedDate: now.dateKey });

    if (cap > 0 && today + 1 >= cap) {
      tx.update(vendorRef, { fullDates: [now.dateKey] });
    }
    pSnaps.forEach((ps) => {
      if (!ps.exists) return;
      const lim = Number((ps.data() || {}).dailyLimit || 0);
      if (lim > 0 && Number((newP[ps.id] || {})[now.dateKey] || 0) >= lim) {
        tx.update(ps.ref, { soldOutDates: [now.dateKey] });
      }
    });
    return { ok: true };
  });
}

const _REFUSE_AR = {
  closed: "المطبخ مش مستقبل طلبات هلأ",
  closed_today: "المطبخ مسكّر اليوم",
  after_cutoff: "انتهى وقت الطلب لليوم",
  full: "المطبخ وصل حدّه من الطلبات اليوم",
  sold_out: "صنف بطلبك خلص لليوم",
  offer_over: "العرض خلص أو انتهى وقته",
  price_changed: "السعر تغيّر بالقائمة — افتحها واطلب من جديد",
  unavailable: "صنف بطلبك مش متوفر هلأ",
  below_minimum: "الطلب أقل من الحد الأدنى للمطبخ",
  invalid: "الطلب ناقص — جرّب من جديد",
};

exports.onMealOrderCreated = functions.firestore
  .document("mealOrders/{orderId}")
  .onCreate(async (snap, context) => {
    const o = snap.data() || {};
    if (!o.vendorId || o.status !== "placed") return null;

    const db = getFirestore();
    const admit = await _admitMealOrder(db, snap.ref, o).catch((e) => {
      // Never lose a real order to a counting failure.
      console.error("[onMealOrderCreated] admit failed — letting it through", e);
      return { ok: true };
    });
    if (!admit.ok) {
      if (o.uid) {
        await db.collection("users").doc(String(o.uid)).collection("notifications").add({
          title: "⚠️ ما انقبل طلبك",
          body: _REFUSE_AR[admit.reason] || "المطبخ ما قدر يستقبل الطلب",
          type: "meal_order_refused",
          route: "/my_meal_orders",
          read: false,
          createdAt: FieldValue.serverTimestamp(),
        });
      }
      return null;
    }

    const v = await db.collection("vendors").doc(String(o.vendorId)).get();
    if (!v.exists) return null;
    const ownerUid = v.data().ownerUid;
    if (!ownerUid) return null;

    // What to cook, in the notification itself: the first dish and how many
    // more. A kitchen should be able to decide from the lock screen whether
    // to stop what it is doing.
    const lines = Array.isArray(o.lines) ? o.lines : [];
    const first = lines[0] && lines[0].productName ? String(lines[0].productName) : "";
    const more = lines.length > 1 ? ` و${lines.length - 1} غيره` : "";
    const total = Number(o.totalAmount || 0).toFixed(2);

    await db.collection("users").doc(ownerUid).collection("notifications").add({
      title: "🍱 طلب جديد",
      body: `${o.playerName || "زبون"} طلب ${first}${more} — ${total} د.أ`,
      type: "meal_order_new",
      route: "/vendor",
      orderId: context.params.orderId,
      read: false,
      createdAt: FieldValue.serverTimestamp(),
    });
    console.log(`[onMealOrderCreated] ${o.vendorId} ← ${context.params.orderId}`);
    return null;
  });

// A cancelled order that had been counted frees its slot (and its units).
exports.onMealOrderCancelled = functions.firestore
  .document("mealOrders/{orderId}")
  .onUpdate(async (change) => {
    const b = change.before.data() || {};
    const a = change.after.data() || {};
    if (b.status === "cancelled" || a.status !== "cancelled") return null;
    const db = getFirestore();

    // An offer order gives its portions back while the offer still runs.
    if (a.offerId && Number(a.offerTaken || 0) > 0) {
      const ref = db.collection("vendorOffers").doc(String(a.offerId));
      await db.runTransaction(async (tx) => {
        const of = (await tx.get(ref)).data();
        if (!of) return;
        const ends = of.endsAt && of.endsAt.toMillis ? of.endsAt.toMillis() : 0;
        if (ends <= Date.now()) return;
        tx.update(ref, {
          remaining: Number(of.remaining || 0) + Number(a.offerTaken),
          // Re-open only what the system closed, never a kitchen's own stop.
          ...(of.soldOut ? { active: true, soldOut: false } : {}),
        });
        tx.update(change.after.ref, { offerTaken: 0 });
      }).catch((e) => console.error("[onMealOrderCancelled] offer", e));
      return null;
    }
    if (!a.counted) return null;
    const vendorRef = db.collection("vendors").doc(String(a.vendorId));
    const statsRef = vendorRef.collection("stats").doc("daily");
    const day = String(a.countedDate || "");
    if (!day) return null;
    const lines = Array.isArray(a.lines) ? a.lines : [];
    await db.runTransaction(async (tx) => {
      const st = (await tx.get(statsRef)).data() || {};
      const counts = st.counts || {};
      const pc = st.productCounts || {};
      counts[day] = Math.max(0, Number(counts[day] || 0) - 1);
      for (const l of lines) {
        const id = String(l.productId || "");
        if (!id || !pc[id]) continue;
        pc[id][day] = Math.max(0, Number(pc[id][day] || 0) - Math.max(1, Number(l.quantity || 1)));
      }
      tx.set(statsRef, { counts, productCounts: pc }, { merge: true });
      tx.update(change.after.ref, { counted: false });
      // Re-open the day; the next order recomputes it.
      tx.update(vendorRef, { fullDates: FieldValue.arrayRemove(day) });
      for (const id of [...new Set(lines.map((l) => String(l.productId || "")).filter(Boolean))]) {
        tx.set(db.collection("vendorProducts").doc(id),
          { soldOutDates: FieldValue.arrayRemove(day) }, { merge: true });
      }
    }).catch((e) => console.error("[onMealOrderCancelled]", e));
    return null;
  });

// Kitchen onboarding: submitted → tell the super admins; activated → tell the
// kitchen.
exports.onVendorStatusChanged = functions.firestore
  .document("vendors/{vendorId}")
  .onUpdate(async (change, context) => {
    const b = change.before.data() || {};
    const a = change.after.data() || {};
    if ((b.status || "") === (a.status || "")) return null;
    const db = getFirestore();
    if (a.status === "pending_review") {
      await _notifySuperAdmins(`vendor_review_${context.params.vendorId}_${Date.now()}`, {
        title: `🍱 مطبخ جاهز للمراجعة · ${a.name || ""}`,
        body: "كمّل إعداد صفحته وبستنّى تفعيلك",
        type: "sa_vendor_review",
        route: "/super_admin",
      });
    }
    if (a.status === "active" && a.ownerUid) {
      await db.collection("users").doc(String(a.ownerUid)).collection("notifications").add({
        title: "✅ تم تفعيل مطبخك",
        body: "صفحتك صارت ظاهرة للاعبين وبتقدر تستقبل طلبات",
        type: "vendor_activated",
        route: "/vendor",
        read: false,
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    return null;
  });

// ─── autoConfirmMealDeliveries ───────────────────────────────────────────────
// Closes deliveries the player never answered.
//
// WHY A TIMEOUT EXISTS AT ALL
// ───────────────────────────
// Most people will not tap anything. Without this, orders sit at
// receipt='pending' forever: the player can never rate (rating requires
// 'confirmed'), and a kitchen's rating count never leaves zero. The feature
// would look built and produce nothing.
//
// 24 hours, counted from deliveredAt — NOT updatedAt, which moves on every
// write and would let a kitchen restart the player's window to object simply
// by editing the order.
//
// Silence is read as agreement, which is the same convention every delivery
// platform uses, and the direction that errs toward the party who was
// actually there.
exports.autoConfirmMealDeliveries = functions
  .runWith({ timeoutSeconds: 300, memory: "256MB" })
  .pubsub.schedule("0 * * * *")
  .timeZone("Asia/Amman")
  .onRun(async (_context) => {
    const db = getFirestore();
    const cutoff = new Date(Date.now() - 24 * 60 * 60 * 1000);

    // deliveredAt < cutoff does the date filtering in Firestore rather than
    // in memory. Orders written before this feature shipped have no
    // deliveredAt field, so they do not match this query at all — which is
    // correct: nobody was ever asked about them.
    const snap = await db
      .collection("mealOrders")
      .where("status", "==", "delivered")
      .where("receipt", "==", "pending")
      .where("deliveredAt", "<", cutoff)
      .limit(400)
      .get();

    if (snap.empty) return null;

    const batch = db.batch();
    for (const doc of snap.docs) {
      batch.update(doc.ref, {
        receipt: "confirmed",
        receiptAt: FieldValue.serverTimestamp(),
        // Marked so a dispute raised later can be told apart from a player
        // who actually pressed the button. Nothing branches on it today; it
        // exists so the question "did they confirm or did we?" has an answer
        // when somebody eventually asks it.
        receiptAuto: true,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();

    console.log(`[autoConfirmMealDeliveries] closed ${snap.size} orders`);
    return null;
  });

// ─── onMealRated ─────────────────────────────────────────────────────────────
// Keeps vendors/{id}.ratingSum and .ratingCount.
//
// WHY THE APP CANNOT DO THIS
// ──────────────────────────
// A player has no write access to a kitchen's document, and giving them one
// so they could bump a counter would hand every signed-in user the ability to
// rewrite any kitchen's name, phone and commission rate.
//
// WHY SUM AND COUNT RATHER THAN AN AVERAGE
// ────────────────────────────────────────
// An average has to be read before it can be updated, which makes two players
// rating the same kitchen in the same second a lost write. increment() is
// applied atomically on the server, so concurrent raters cannot tread on each
// other.
exports.onMealRated = functions.firestore
  .document("mealOrders/{orderId}")
  .onUpdate(async (change, _context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};

    const was = Number(before.rating || 0);
    const now = Number(after.rating || 0);

    // First rating only. The rules already refuse a second one
    // (resource.data.get('rating',0) == 0), so `was` should always be 0 here
    // — this is the second lock, for the paths that bypass rules entirely:
    // the Admin SDK, a console edit, a future migration script.
    if (was !== 0 || now < 1 || now > 5) return null;
    if (!after.vendorId) return null;

    await getFirestore().collection("vendors").doc(String(after.vendorId)).update({
      ratingSum: FieldValue.increment(now),
      ratingCount: FieldValue.increment(1),
    });

    console.log(`[onMealRated] ${after.vendorId} += ${now}`);
    return null;
  });

// ─── deleteMealVendor ─────────────────────────────────────────────────────────
// Super admin only. Removes a kitchen and everything that belongs to it.
//
// WHAT IS DELETED, AND WHAT IS DELIBERATELY NOT
// ─────────────────────────────────────────────
// Deleted:  vendors/{id}, vendorCodes/{joinCode}, every vendorProducts doc
//           for it, users/{ownerUid}, its Firebase Auth account, and
//           everything under vendorAssets/{id}/ in Storage.
//
// KEPT:     mealOrders.
//
// The orders are not an oversight. Each one carries frozen totalAmount and
// commission figures — they ARE the revenue record for this kitchen, and
// deleting them restates months of books as if the trade never happened.
// They are also the player's own history: my_meal_orders_screen reads
// mealOrders where uid == me, and an order vanishing from under somebody who
// paid for it is not a kitchen being removed, it is a customer's receipt
// being destroyed.
//
// Nothing breaks by keeping them. An order is self-contained by design —
// productName, prices, options and the player's details are all copied onto
// it at checkout, precisely because a kitchen cannot be read by the player
// and must not be needed to render their own order. Verified rather than
// assumed: my_meal_orders_screen.dart contains no reference to `vendors` or
// to vendorId at all.
//
// ORDER OF OPERATIONS
// ───────────────────
// Firestore first, Auth last. If this dies halfway, the state it leaves is a
// live Auth account whose documents are gone — which locks the kitchen out
// (the router needs users/{uid}.role) and is visible in the panel as an
// account with no vendor. The reverse order would leave a kitchen document
// with no way to sign in and no way to tell that from a healthy one.
// ─── superAdminDeleteUser ─────────────────────────────────────────────────────
// «حذف الحساب» on the super admin's person page — for ANY account, with or
// without a gym (players, coaches, owners, kitchens). deletePlayerAccount is
// gym-scoped (it needs a gymId and cleans that gym's member lists), so a
// kitchen or a gymless user could not be deleted at all.
//
// Same meaning as the player delete: the person can never sign in again and
// their email and phone are freed (Auth user deleted); the users/{uid} doc is
// kept as a tombstone (deleted: true) so payments and orders still resolve.
// A kitchen also loses its storefront: products, join code, pictures and the
// vendors doc — its past orders are kept. Super admin accounts (and yourself)
// are refused.
exports.superAdminDeleteUser = functions
  .runWith({ timeoutSeconds: 300, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    if (!_isSuperAdminRole(callerSnap.exists ? callerSnap.data().role : "")) {
      throw new functions.https.HttpsError("permission-denied", "Super admin only.");
    }
    const uid = String((data && data.uid) || "").trim();
    if (!uid) throw new functions.https.HttpsError("invalid-argument", "uid required.");
    if (uid === context.auth.uid) {
      throw new functions.https.HttpsError("failed-precondition", "ما بتقدر تحذف حسابك إنت.");
    }

    const ref = db.collection("users").doc(uid);
    const snap = await ref.get();
    const u = snap.exists ? snap.data() : {};
    if (_isSuperAdminRole(u.role || "")) {
      throw new functions.https.HttpsError("failed-precondition", "ما بينحذف حساب سوبر أدمن من هون.");
    }
    const report = { userDoc: false, gym: false, recovery: false, vendor: false, auth: false };
    const email = String(u.email || "").trim().toLowerCase();
    const gymId = String(u.gymId || "").trim();

    // ── A kitchen: take down its storefront (orders are kept).
    const vendorId = String(u.vendorId || "").trim();
    if (String(u.role || "").toLowerCase() === "vendor" && vendorId) {
      const vRef = db.collection("vendors").doc(vendorId);
      const vSnap = await vRef.get();
      if (vSnap.exists) {
        const v = vSnap.data();
        const prods = await db.collection("vendorProducts").where("vendorId", "==", vendorId).get();
        for (let i = 0; i < prods.docs.length; i += 400) {
          const batch = db.batch();
          for (const d of prods.docs.slice(i, i + 400)) batch.delete(d.ref);
          await batch.commit();
        }
        const offers = await db.collection("vendorOffers").where("vendorId", "==", vendorId).get();
        for (const d of offers.docs) await d.ref.delete().catch(() => {});
        if (v.joinCode) await db.collection("vendorCodes").doc(String(v.joinCode)).delete().catch(() => {});
        try {
          await admin.storage().bucket().deleteFiles({ prefix: `vendorAssets/${vendorId}/` });
        } catch (e) {
          console.warn(`[superAdminDeleteUser] storage cleanup failed: ${e.message}`);
        }
        await vRef.delete();
        report.vendor = true;
      }
    }

    // ── Gym membership lists.
    if (gymId) {
      const batch = db.batch();
      batch.delete(db.collection("gyms").doc(gymId).collection("members").doc(uid));
      if (email) batch.delete(db.collection("gyms").doc(gymId).collection("memberEmails").doc(email));
      await batch.commit().catch(() => {});
      // Players assigned to this person as their coach.
      const assigned = await db.collection("users")
        .where("gymId", "==", gymId).where("assignedCoachUid", "==", uid).get().catch(() => null);
      if (assigned && !assigned.empty) {
        let wb = db.batch();
        let ops = 0;
        for (const d of assigned.docs) {
          wb.update(d.ref, {
            assignedCoachUid: FieldValue.delete(),
            assignedCoachName: FieldValue.delete(),
            updatedAt: FieldValue.serverTimestamp(),
          });
          ops++;
          if (ops >= 400) { await wb.commit(); wb = db.batch(); ops = 0; }
        }
        if (ops > 0) await wb.commit();
      }
      report.gym = true;
    }

    // ── Phone recovery index.
    const phoneKey = String(u.phone || "").replace(/\D/g, "");
    if (phoneKey) {
      const recRef = db.collection("accountRecovery").doc(phoneKey);
      const rec = await recRef.get();
      if (rec.exists && rec.data().uid === uid) {
        await recRef.delete();
        report.recovery = true;
      }
    }

    // ── Tombstone the profile (payments and orders keep resolving).
    if (snap.exists) {
      await ref.set({
        deleted: true,
        deletedAt: FieldValue.serverTimestamp(),
        deletedBy: context.auth.uid,
        isActive: false,
        _deletedName: `${u.firstName || ""} ${u.lastName || ""}`.trim(),
      }, { merge: true });
      report.userDoc = true;
    }

    // ── Sign-in gone: email and phone are free again.
    try {
      await getAuth().deleteUser(uid);
      report.auth = true;
    } catch (e) {
      if (!e || e.code !== "auth/user-not-found") {
        throw new functions.https.HttpsError("internal", "Auth delete failed: " + (e && e.message));
      }
    }

    console.log(`[superAdminDeleteUser] ${uid} by ${context.auth.uid}`, report);
    return { success: true, ...report };
  });

exports.deleteMealVendor = functions
  .runWith({ timeoutSeconds: 300, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Must be signed in.");
    }
    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    const caller = callerSnap.exists ? callerSnap.data() : {};
    const callerRole = String(caller.role || "").toLowerCase();

    const vendorId = String((data && data.vendorId) || "").trim();
    const confirmName = String((data && data.confirmName) || "").trim();
    if (!vendorId) {
      throw new functions.https.HttpsError("invalid-argument", "vendorId required.");
    }

    // Two callers may delete a kitchen: the super admin, any kitchen; and the
    // kitchen itself, ITS OWN — which is the in-app "delete my account" that
    // App Store guideline 5.1.1(v) requires of any app with sign-in.
    //
    // Why a kitchen does not use deleteMyAccount: that function is built for
    // gym members. It removes the user document and the gym membership, and
    // knows nothing about vendors — so a kitchen deleting itself through it
    // would leave its vendors document live, still shown to players, still
    // taking orders nobody will cook, with its menu, join code and pictures
    // all left behind. Deleting a kitchen is this function's job, so the
    // kitchen comes here.
    //
    // "Its own" is read from the caller's user document, which the rules
    // never let a client write vendorId into — see createMealVendor.
    const isSuper = callerRole === "super_admin" || callerRole === "superadmin" || callerRole === "dev";
    const isOwner = callerRole === "vendor" && String(caller.vendorId || "") === vendorId;
    if (!isSuper && !isOwner) {
      throw new functions.https.HttpsError("permission-denied", "Not allowed.");
    }

    const vSnap = await db.collection("vendors").doc(vendorId).get();
    if (!vSnap.exists) {
      throw new functions.https.HttpsError("not-found", "هذا المطبخ غير موجود.");
    }
    const v = vSnap.data();

    // The name has to be typed back, and it is checked HERE rather than only
    // in the browser. A confirmation enforced only by the page that asks for
    // it is not a confirmation — anything that can call this function can
    // skip it. This is the lock; the panel's dialog is the courtesy.
    if (confirmName !== String(v.name || "").trim()) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "اسم المطبخ غير مطابق — لم يُحذف شيء.",
      );
    }

    const report = { products: 0, assets: 0, code: false, userDoc: false, authUser: false };

    // ── 1. The menu ──────────────────────────────────────────────────────
    // Chunked at 400: a Firestore batch takes 500 writes, and a kitchen with
    // a large menu would silently exceed it in one commit.
    const prods = await db.collection("vendorProducts")
      .where("vendorId", "==", vendorId).get();
    for (let i = 0; i < prods.docs.length; i += 400) {
      const batch = db.batch();
      for (const d of prods.docs.slice(i, i + 400)) batch.delete(d.ref);
      await batch.commit();
    }
    report.products = prods.size;

    // ── 2. The join code ─────────────────────────────────────────────────
    // Read from the vendor document rather than searched for, so a kitchen
    // created before join codes existed simply has nothing to delete.
    if (v.joinCode) {
      await db.collection("vendorCodes").doc(String(v.joinCode)).delete();
      report.code = true;
    }

    // ── 3. Logo and cover ────────────────────────────────────────────────
    // Best-effort: a missing bucket or an already-empty prefix must not stop
    // the deletion. Orphaned image files are untidy; a half-deleted kitchen
    // that still answers is worse.
    try {
      await admin.storage().bucket().deleteFiles({ prefix: `vendorAssets/${vendorId}/` });
      report.assets = 1;
    } catch (e) {
      console.warn(`[deleteMealVendor] storage cleanup failed: ${e.message}`);
    }

    // ── 4. The kitchen itself ────────────────────────────────────────────
    await db.collection("vendors").doc(vendorId).delete();

    // ── 5. The account ───────────────────────────────────────────────────
    if (v.ownerUid) {
      await db.collection("users").doc(v.ownerUid).delete().catch(() => {});
      report.userDoc = true;
      try {
        await getAuth().deleteUser(v.ownerUid);
        report.authUser = true;
      } catch (e) {
        // auth/user-not-found is a success here — the account is already gone.
        if (e.code !== "auth/user-not-found") {
          console.warn(`[deleteMealVendor] auth delete failed: ${e.message}`);
        }
      }
    }

    // Counted, not deleted. Reported back so the panel can say plainly how
    // many records were kept and why, instead of leaving the super admin to
    // wonder whether they vanished.
    const orders = await db.collection("mealOrders")
      .where("vendorId", "==", vendorId).count().get();

    console.log(`[deleteMealVendor] ${vendorId} "${v.name}" by ${context.auth.uid} — ` +
      `products=${report.products} code=${report.code} auth=${report.authUser} ` +
      `ordersKept=${orders.data().count}`);

    return { success: true, ...report, ordersKept: orders.data().count };
  });

// ─── subscriptionMaintenance ──────────────────────────────────────────────────
// Daily, just after midnight Asia/Amman. Two clean-ups that the app and the
// security rules already allow for, made permanent in the data:
//
//  1. A freeze whose frozenAt + freezeDays has passed is lifted — isFrozen
//     false and the freeze fields cleared, on the user AND the gym's member
//     mirror — and the player is told their subscription is running again.
//     (The app and the rules already stop treating it as frozen at that
//     moment; this clears the flag so every list shows the truth too.)
//
//  2. A subscriptionEnd stored as a date STRING ("2026-09-21") — which the
//     rules cannot compare to a time, so it never expired — becomes a
//     Timestamp at the last second of that day in Amman, the same way the
//     app now saves every end date.
function _endOfAmmanDay(value) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(value || "").trim());
  if (!m) return null;
  // Jordan is on UTC+3 all year round.
  const d = new Date(`${m[1]}-${m[2]}-${m[3]}T23:59:59+03:00`);
  return isNaN(d.getTime()) ? null : admin.firestore.Timestamp.fromDate(d);
}

exports.subscriptionMaintenance = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .pubsub.schedule("5 0 * * *")
  .timeZone("Asia/Amman")
  .onRun(async (_context) => {
    const db = getFirestore();
    const now = Date.now();
    const snap = await db.collection("users").where("role", "==", "player").get();

    let batch = db.batch();
    let ops = 0;
    const flush = async () => {
      if (ops > 0) { await batch.commit(); batch = db.batch(); ops = 0; }
    };
    let unfrozen = 0;
    let fixedDates = 0;

    for (const doc of snap.docs) {
      const d = doc.data();
      if (d.isDeleted === true) continue;
      const updates = {};

      // 1. A freeze that has run its days.
      const frozenAtMs = d.frozenAt && typeof d.frozenAt.toMillis === "function"
        ? d.frozenAt.toMillis() : null;
      const days = Number(d.freezeDays) || 0;
      if (d.isFrozen === true && frozenAtMs != null && days > 0 &&
          now >= frozenAtMs + days * 86400000) {
        updates.isFrozen = false;
        updates.frozenAt = FieldValue.delete();
        updates.freezeDays = FieldValue.delete();
        updates.freezeReason = FieldValue.delete();
      }

      // 2. An end date stored as text.
      if (typeof d.subscriptionEnd === "string") {
        const ts = _endOfAmmanDay(d.subscriptionEnd);
        if (ts) updates.subscriptionEnd = ts;
      }

      if (Object.keys(updates).length === 0) continue;
      updates.updatedAt = FieldValue.serverTimestamp();
      batch.update(doc.ref, updates);
      ops++;

      // The member mirror, only when there is one — never create a stray row.
      if (typeof d.gymId === "string" && d.gymId) {
        const mirrorRef = db.collection("gyms").doc(d.gymId)
          .collection("members").doc(doc.id);
        const mirror = await mirrorRef.get();
        if (mirror.exists) {
          batch.set(mirrorRef, updates, { merge: true });
          ops++;
        }
      }

      if (updates.isFrozen === false) {
        unfrozen++;
        batch.set(doc.ref.collection("notifications").doc(), {
          title: "▶️ رجع اشتراكك",
          body: "خلص التجميد، وصار فيك ترجع تتمرّن وتستعمل التطبيق عادي.",
          type: "subscription_unfrozen",
          read: false,
          createdAt: FieldValue.serverTimestamp(),
        });
        ops++;
      }
      if (updates.subscriptionEnd) fixedDates++;
      if (ops >= 450) await flush();
    }
    await flush();
    console.log(`subscriptionMaintenance: unfrozen=${unfrozen} fixedDates=${fixedDates}`);
    return null;
  });

// ─── superAdminTransferPlayer ─────────────────────────────────────────────────
// Super admin only. Moves a player from their gym to another one — with their
// subscription (plan, dates, amounts, any freeze) exactly as it is, or without
// it (the new gym then sets one). Everything that ties a player to a gym moves
// in ONE batch, so a half-moved player can't happen:
//
//   users/{uid}                    gymId, gymCode, coach (new one or none)
//   gyms/{to}/members/{uid}        created from the player's record
//   gyms/{from}/members/{uid}      removed (the old gym's lists drop them)
//   gyms/{to}/memberEmails/{email} created; the old gym's entry removed
//   accountRecovery/{phoneKey}     points at the new gym
//   users/{uid}/appData/plan_prefs back to their own plan (the old gym's
//                                  coach can't follow them any more)
//   gyms/{from}/spotPresence/{uid} removed
//
// Plus a notification to the player and to the new gym's owner/admins, and a
// playerTransfers/{id} record of who moved whom, from where, to where.
//
// Payments already made stay on the old gym's books (each payment carries
// its own gymId); what is still owed (amountRemaining) moves with the player.
exports.superAdminTransferPlayer = functions
  .runWith({ timeoutSeconds: 120, memory: "256MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    const callerIsSa = _isSuperAdminRole(callerSnap.exists ? callerSnap.data().role : "") ||
      (context.auth.token && context.auth.token.superAdmin === true);
    if (!callerIsSa) {
      throw new functions.https.HttpsError("permission-denied", "Super admin only.");
    }

    const uid = String((data && data.uid) || "").trim();
    const toGymId = String((data && data.toGymId) || "").trim();
    const coachUid = String((data && data.coachUid) || "").trim();
    const keepSub = !(data && data.keepSubscription === false);
    const note = String((data && data.note) || "").trim().slice(0, 300);
    if (!uid || !toGymId) {
      throw new functions.https.HttpsError("invalid-argument", "uid and toGymId required.");
    }

    const userRef = db.collection("users").doc(uid);
    const toGymRef = db.collection("gyms").doc(toGymId);
    const [uSnap, toSnap] = await Promise.all([userRef.get(), toGymRef.get()]);
    if (!uSnap.exists) {
      throw new functions.https.HttpsError("not-found", "اللاعب مش موجود.");
    }
    const u = uSnap.data();
    if (u.deleted === true || u.isDeleted === true) {
      throw new functions.https.HttpsError("failed-precondition", "هاد الحساب محذوف.");
    }
    if (String(u.role || "").toLowerCase() !== "player") {
      throw new functions.https.HttpsError("failed-precondition", "بس اللاعبين بينتقلوا بين الأندية من هون.");
    }
    if (!toSnap.exists) {
      throw new functions.https.HttpsError("not-found", "النادي الجديد مش موجود.");
    }
    const fromGymId = String(u.gymId || "").trim();
    if (fromGymId === toGymId) {
      throw new functions.https.HttpsError("failed-precondition", "اللاعب أصلاً بهاد النادي.");
    }
    const g = toSnap.data();
    const toGymCode = String(g.gymCode || g.code || toGymId);
    const toGymName = String(g.name || g.gymName || toGymId);
    let fromGymName = fromGymId;
    if (fromGymId) {
      const f = await db.collection("gyms").doc(fromGymId).get();
      if (f.exists) fromGymName = String(f.data().name || f.data().gymName || fromGymId);
    }

    // The new coach, if one was picked — must belong to the new gym.
    let coachName = "";
    if (coachUid) {
      const c = await db.collection("users").doc(coachUid).get();
      const cd = c.exists ? c.data() : {};
      const role = String(cd.role || "").toLowerCase();
      if (!c.exists || String(cd.gymId || "") !== toGymId ||
          !["coach", "admin", "owner"].includes(role)) {
        throw new functions.https.HttpsError("failed-precondition", "المدرب المختار مش من النادي الجديد.");
      }
      coachName = `${cd.firstName || ""} ${cd.lastName || ""}`.trim();
    }

    const email = String(u.email || "").trim().toLowerCase();
    const playerName = `${u.firstName || ""} ${u.lastName || ""}`.trim() || email;
    const nowTs = admin.firestore.Timestamp.now();

    const oldMemberRef = fromGymId
      ? db.collection("gyms").doc(fromGymId).collection("members").doc(uid) : null;
    const oldEmailRef = fromGymId && email
      ? db.collection("gyms").doc(fromGymId).collection("memberEmails").doc(email) : null;
    const presenceRef = fromGymId
      ? db.collection("gyms").doc(fromGymId).collection("spotPresence").doc(uid) : null;
    const prefsRef = userRef.collection("appData").doc("plan_prefs");
    const recKey = phoneKeyOf(u.phone || "") || String(u.phone || "").replace(/\D/g, "");
    const recRef = recKey ? db.collection("accountRecovery").doc(recKey) : null;

    const [oldMember, oldEmail, presence, prefs, rec] = await Promise.all([
      oldMemberRef ? oldMemberRef.get() : null,
      oldEmailRef ? oldEmailRef.get() : null,
      presenceRef ? presenceRef.get() : null,
      prefsRef.get(),
      recRef ? recRef.get() : null,
    ]);

    // ── The player's own record.
    const coachFields = coachUid
      ? { assignedCoachUid: coachUid, assignedCoachName: coachName }
      : { assignedCoachUid: FieldValue.delete(), assignedCoachName: FieldValue.delete() };
    const subReset = keepSub ? {} : {
      // Without the subscription: it ends now; the new gym sets the next one.
      subscriptionPlan: FieldValue.delete(),
      subscriptionStart: FieldValue.delete(),
      subscriptionEnd: nowTs,
      totalAmount: 0,
      amountPaid: 0,
      amountRemaining: 0,
      discountAmount: 0,
      isFrozen: false,
      frozenAt: FieldValue.delete(),
      freezeDays: FieldValue.delete(),
      freezeReason: FieldValue.delete(),
    };
    const userUpdate = {
      gymId: toGymId,
      gymCode: toGymCode,
      ...coachFields,
      ...subReset,
      transferredFrom: fromGymId || null,
      transferredAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };

    // ── The new gym's member row, built from the record (not copied from the
    // old gym's row, which can carry that gym's leftovers).
    const after = { ...u, ...(keepSub ? {} : {
      subscriptionEnd: nowTs, totalAmount: 0, amountPaid: 0, amountRemaining: 0, discountAmount: 0,
    }) };
    const pick = (k) => (after[k] === undefined || after[k] === null ? undefined : after[k]);
    const memberRow = {
      uid,
      email,
      gymId: toGymId,
      gymCode: toGymCode,
      role: "player",
      displayName: playerName,
      phone: u.phone || "",
      status: u.isActive === false ? "suspended" : "active",
      ...coachFields,
      joinedAt: FieldValue.serverTimestamp(),
      transferredFrom: fromGymId || null,
      updatedAt: FieldValue.serverTimestamp(),
    };
    for (const k of ["subscriptionPlan", "subscriptionStart", "subscriptionEnd", "totalAmount",
      "discountAmount", "amountPaid", "amountRemaining", "paymentMethod",
      "isFrozen", "freezeDays", "freezeReason"]) {
      if (k === "subscriptionPlan" && !keepSub) continue;
      if (k === "subscriptionStart" && !keepSub) continue;
      if (["isFrozen", "freezeDays", "freezeReason"].includes(k) && !keepSub) continue;
      const v = pick(k);
      if (v !== undefined) memberRow[k] = v;
    }

    const batch = db.batch();
    batch.update(userRef, userUpdate);
    batch.set(toGymRef.collection("members").doc(uid), memberRow, { merge: true });
    if (oldMember && oldMember.exists) batch.delete(oldMemberRef);

    if (email) {
      const old = oldEmail && oldEmail.exists ? oldEmail.data() : {};
      batch.set(toGymRef.collection("memberEmails").doc(email), {
        role: "player",
        status: "active",
        firstName: u.firstName || old.firstName || "",
        lastName: u.lastName || old.lastName || "",
        phone: u.phone || old.phone || "",
        gymCode: toGymCode,
        ...coachFields,
        addedBy: context.auth.uid,
        addedAt: FieldValue.serverTimestamp(),
        transferredFrom: fromGymId || null,
      }, { merge: true });
      if (oldEmail && oldEmail.exists) batch.delete(oldEmailRef);
    }

    if (rec && rec.exists && rec.data().uid === uid) {
      batch.update(recRef, { gymId: toGymId, updatedAt: FieldValue.serverTimestamp() });
    }
    if (prefs && prefs.exists) {
      batch.set(prefsRef, {
        source: "self",
        chosen: false,
        lockedByCoach: false,
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
    }
    if (presence && presence.exists) batch.delete(presenceRef);

    const endDate = keepSub && u.subscriptionEnd && typeof u.subscriptionEnd.toDate === "function"
      ? u.subscriptionEnd.toDate() : null;
    const endText = endDate ? endDate.toLocaleDateString("en-CA", { timeZone: "Asia/Amman" }) : "";

    batch.set(db.collection("playerTransfers").doc(), {
      uid,
      playerName,
      fromGymId: fromGymId || null,
      fromGymName,
      toGymId,
      toGymName,
      keepSubscription: keepSub,
      subscriptionEnd: keepSub ? (u.subscriptionEnd || null) : nowTs,
      amountRemaining: keepSub ? Number(u.amountRemaining) || 0 : 0,
      coachUid: coachUid || null,
      note,
      by: context.auth.uid,
      at: FieldValue.serverTimestamp(),
    });

    batch.set(userRef.collection("notifications").doc(), {
      title: "🏋️ انتقلت لنادي جديد",
      body: keepSub
        ? `صرت مسجّل بنادي ${toGymName}${endText ? `، واشتراكك مستمر لحد ${endText}` : ""}.`
        : `صرت مسجّل بنادي ${toGymName}. النادي رح يفعّلك اشتراك جديد.`,
      type: "gym_transfer",
      read: false,
      senderId: context.auth.uid,
      createdAt: FieldValue.serverTimestamp(),
    });

    await batch.commit();

    // Tell the new gym's owner/admins (best-effort, after the move is done).
    try {
      const staff = await db.collection("users")
        .where("gymId", "==", toGymId)
        .where("role", "in", ["owner", "admin"])
        .get();
      if (!staff.empty) {
        const nb = db.batch();
        for (const s of staff.docs) {
          nb.set(s.ref.collection("notifications").doc(), {
            title: "👋 لاعب انتقل لناديكم",
            body: keepSub
              ? `${playerName} انتقل من ${fromGymName || "نادي ثاني"}${endText ? ` باشتراك لحد ${endText}` : ""}.`
              : `${playerName} انتقل من ${fromGymName || "نادي ثاني"} — بحاجة لاشتراك جديد.`,
            type: "gym_transfer_in",
            read: false,
            senderId: context.auth.uid,
            createdAt: FieldValue.serverTimestamp(),
          });
        }
        await nb.commit();
      }
    } catch (e) {
      console.warn(`[superAdminTransferPlayer] staff notify failed: ${e.message}`);
    }

    console.log(`[superAdminTransferPlayer] ${uid} ${fromGymId} -> ${toGymId} keepSub=${keepSub} by ${context.auth.uid}`);
    return { success: true, fromGymId, toGymId, keepSubscription: keepSub };
  });

// ════════════════════════════════════════════════════════════════════════════
// One-device lock (players only)
// ════════════════════════════════════════════════════════════════════════════
//
// A player's account is used on ONE phone at a time, so a membership can't be
// handed around. Super admin, gym staff and kitchens are never locked — they
// legitimately use a phone and a tablet.
//
// It used to live entirely in the app: the sign-in screen compared the phone's
// id with users/{uid}.boundDeviceId and signed a mismatch back out. Three
// holes: Google and Apple sign-in never ran the check; it only ran AT sign-in,
// so a phone that was already in stayed in for ever (also after an approved
// move — two phones on one account); and the router let the player in before
// the check answered, then threw them out with no reason given.
//
// Now the server decides and the app follows a live flag:
//   deviceCheckIn         every session — binds the first phone, otherwise
//                         just reports; never signs anyone out.
//   startDeviceTransfer   the self-service SMS move — switched OFF
//   + transferDevice      (DEVICE_SELF_TRANSFER): refused, kept so an older
//                         app gets a clear answer.
//   requestDeviceApproval «ابعت طلب لـ NEXUS»: the super admins are told.
//   decideDeviceRequest   approve / reject — the super admin only.
//   deviceResetBinding    unbind (super admin only); the next phone to open
//                         the account owns it.
// The phone that is no longer bound sees the block screen at once (the app
// watches boundDeviceId), so there is never more than one phone in.
//
// On users/{uid} — written here only; firestore.rules lets no client write
// any of these (the old self-written request fields and first-bind clause
// are closed; an app build from before this cannot file a request any more and
// should be force-updated). Requests an older build filed earlier may carry no
// pendingDevice name — the panels show the id.
// Fields:
//   boundDeviceId, boundDevice {id,name,platform,since},
//   pendingDeviceId, pendingDevice {id,name,platform,at}, deviceChangeRequested,
//   deviceChangeRequestedAt, deviceRequestStatus 'pending'|'approved'|'rejected',
//   deviceRequestDeviceId, deviceRequestDecidedAt, deviceRequestDecidedBy,
//   deviceTransfers [ms…] (self-service moves, last 30 days),
//   deviceTransferChallenge {deviceId, atMs}.
// History: users/{uid}/deviceEvents/{id} {type, deviceId, deviceName, platform,
//   fromDeviceId, fromDeviceName, byUid, byName, byRole, at} — read by the
//   player, their gym's admins and the super admin; written only here.
//
// Limit worth knowing: the device id comes from the phone, so a modified app
// can lie about it. What the server guarantees is that the account is bound to
// one id at a time and moves only through these doors; an honest app on a
// second phone is shut out immediately.

const DEVICE_TRANSFER_LIMIT = 2;
// The owner's call: a player may NOT move their account to a new phone by
// themselves — the only way is «ابعت طلب لـ NEXUS», decided by the super
// admin. Older apps still calling start/transferDevice are refused.
const DEVICE_SELF_TRANSFER = false;
const DEVICE_TRANSFER_WINDOW_MS = 30 * 24 * 60 * 60 * 1000;
const DEVICE_CHALLENGE_MAX_AGE_MS = 5 * 60 * 1000;

function _isPlayerAccount(u) {
  return String((u && u.role) || "").toLowerCase() === "player";
}

function _tsToMs(v) {
  if (!v) return 0;
  if (typeof v === "number") return v;
  if (typeof v.toMillis === "function") return v.toMillis();
  if (typeof v._seconds === "number") return v._seconds * 1000;
  const t = Date.parse(v);
  return isNaN(t) ? 0 : t;
}

/// Self-service moves inside the last 30 days, oldest first.
function _recentDeviceTransfers(u, now) {
  const list = Array.isArray(u && u.deviceTransfers) ? u.deviceTransfers : [];
  return list
    .map(_tsToMs)
    .filter((t) => t > 0 && now - t < DEVICE_TRANSFER_WINDOW_MS)
    .sort((a, b) => a - b);
}

/// The device the app says it is: id (required for anything to happen), a
/// readable name ("Samsung SM-S918B", "iPhone 15 Pro") and the platform.
function _deviceFromCall(data) {
  const s = (v, max) => String(v == null ? "" : v).trim().slice(0, max);
  const platform = s(data && data.platform, 12).toLowerCase();
  return {
    id: s(data && data.deviceId, 200),
    name: s(data && data.deviceName, 60),
    platform: platform === "android" || platform === "ios" ? platform : "",
  };
}

async function _deviceLockEnabled(db) {
  try {
    const snap = await db.collection("config").doc("security").get();
    return snap.exists && snap.data().deviceLockEnabled === true;
  } catch (e) {
    // Fail open, like the app always has: a read error must never lock a
    // paying member out.
    console.warn("[device] config read failed, treating lock as off:", e.message);
    return false;
  }
}

/// The fields that make [dev] the account's device and close any request.
/// [transfers] — the new self-service history, or null to leave it alone.
function _deviceBindFields(dev, transfers) {
  const f = {
    boundDeviceId: dev.id,
    boundDevice: {
      id: dev.id,
      name: dev.name || "",
      platform: dev.platform || "",
      since: FieldValue.serverTimestamp(),
    },
    pendingDeviceId: FieldValue.delete(),
    pendingDevice: FieldValue.delete(),
    deviceChangeRequested: false,
    deviceChangeRequestedAt: FieldValue.delete(),
    deviceTransferChallenge: FieldValue.delete(),
    updatedAt: FieldValue.serverTimestamp(),
  };
  if (transfers) f.deviceTransfers = transfers;
  return f;
}

async function _deviceEvent(userRef, ev) {
  try {
    await userRef.collection("deviceEvents").add({
      ...ev,
      at: FieldValue.serverTimestamp(),
    });
  } catch (e) {
    console.warn("[device] history not written:", e.message);
  }
}

function _personName(u) {
  return [u && u.firstName, u && u.lastName].filter(Boolean).join(" ").trim() ||
    String((u && u.email) || "");
}

/// What the device screen needs, for the device that asked.
function _deviceStatusFor(u, dev, lockOn, now) {
  const bound = String(u.boundDeviceId || "").trim();
  const recent = _recentDeviceTransfers(u, now);
  const transfersLeft = Math.max(0, DEVICE_TRANSFER_LIMIT - recent.length);
  let status = "ok";
  if (!lockOn) status = "off";
  else if (!_isPlayerAccount(u)) status = "exempt";
  else if (dev.id && bound && bound !== dev.id) status = "locked";
  const bd = u.boundDevice || {};
  return {
    status,
    boundDeviceName: String(bd.name || ""),
    boundDevicePlatform: String(bd.platform || ""),
    // Moving the account yourself (an SMS code) is switched off: a new phone
    // goes only through a request NEXUS approves (DEVICE_SELF_TRANSFER).
    selfTransfer: DEVICE_SELF_TRANSFER,
    transfersLeft: DEVICE_SELF_TRANSFER ? transfersLeft : 0,
    transferLimit: DEVICE_TRANSFER_LIMIT,
    nextTransferAtMs: !DEVICE_SELF_TRANSFER || transfersLeft > 0 ? 0 : recent[0] + DEVICE_TRANSFER_WINDOW_MS,
    hasPhone: !!phoneKeyOf(u.phone || ""),
  };
}

function _requireDevice(dev) {
  if (!dev.id) {
    throw new functions.https.HttpsError("invalid-argument", "DEVICE_UNKNOWN");
  }
}

// ─── deviceCheckIn ───────────────────────────────────────────────────────────
exports.deviceCheckIn = functions
  .runWith({ timeoutSeconds: 20 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const ref = db.collection("users").doc(context.auth.uid);
    const dev = _deviceFromCall(data);
    const lockOn = await _deviceLockEnabled(db);

    let boundNow = false;
    const u = await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) return null;
      const cur = snap.data();
      if (!lockOn || !_isPlayerAccount(cur) || !dev.id) return cur;
      const bound = String(cur.boundDeviceId || "").trim();
      if (!bound) {
        // The first phone to open the account owns it.
        tx.update(ref, _deviceBindFields(dev, null));
        boundNow = true;
        return { ...cur, boundDeviceId: dev.id, boundDevice: { name: dev.name, platform: dev.platform } };
      }
      // Accounts bound by the old app have an id and no name — fill it in
      // the first time that phone checks in, so the panels can say what it is.
      if (bound === dev.id && dev.name && !(cur.boundDevice && cur.boundDevice.name)) {
        tx.update(ref, {
          boundDevice: { id: dev.id, name: dev.name, platform: dev.platform, since: FieldValue.serverTimestamp() },
        });
      }
      return cur;
    });
    if (!u) return { status: "ok" };
    if (boundNow) {
      await _deviceEvent(ref, { type: "bound", deviceId: dev.id, deviceName: dev.name, platform: dev.platform });
    }
    return _deviceStatusFor(u, dev, lockOn, Date.now());
  });

// ─── startDeviceTransfer ─────────────────────────────────────────────────────
// Step 1 of the self-service move. The account's number is detached from its
// Firebase sign-in, and the time is written down for this device. The app then
// sends the SMS to that number and links it back with the code
// (User.updatePhoneNumber) — which Firebase only allows with a valid code. So
// in step 2 "the number is linked again" proves the code was entered after
// step 1, without trusting anything the app says.
exports.startDeviceTransfer = functions
  .runWith({ timeoutSeconds: 20 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    if (!DEVICE_SELF_TRANSFER) {
      throw new functions.https.HttpsError("failed-precondition", "SELF_TRANSFER_OFF");
    }
    const uid = context.auth.uid;
    const db = getFirestore();
    const ref = db.collection("users").doc(uid);
    const dev = _deviceFromCall(data);
    _requireDevice(dev);
    const now = Date.now();
    const snap = await ref.get();
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "No profile.");
    const u = snap.data();
    const lockOn = await _deviceLockEnabled(db);
    const view = _deviceStatusFor(u, dev, lockOn, now);
    if (view.status !== "locked") return view;
    if (!view.hasPhone) {
      throw new functions.https.HttpsError("failed-precondition", "NO_PHONE");
    }
    if (view.transfersLeft <= 0) {
      throw new functions.https.HttpsError("resource-exhausted", "TRANSFER_LIMIT");
    }

    // A second tap within a minute reuses the running challenge instead of
    // detaching the number again.
    const ch = u.deviceTransferChallenge || {};
    if (ch.deviceId === dev.id && now - _tsToMs(ch.atMs) < 60 * 1000) {
      return { ...view, phone: normalizePhone(u.phone) };
    }

    try {
      const authUser = await admin.auth().getUser(uid);
      if (authUser.phoneNumber) {
        await admin.auth().updateUser(uid, { phoneNumber: null });
      }
    } catch (e) {
      console.error("[startDeviceTransfer] could not detach the number:", e.message);
      throw new functions.https.HttpsError("internal", "TRANSFER_START_FAILED");
    }
    await ref.update({ deviceTransferChallenge: { deviceId: dev.id, atMs: now } });
    return { ...view, phone: normalizePhone(u.phone) };
  });

// ─── transferDevice ──────────────────────────────────────────────────────────
exports.transferDevice = functions
  .runWith({ timeoutSeconds: 20 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    if (!DEVICE_SELF_TRANSFER) {
      throw new functions.https.HttpsError("failed-precondition", "SELF_TRANSFER_OFF");
    }
    const uid = context.auth.uid;
    const db = getFirestore();
    const ref = db.collection("users").doc(uid);
    const dev = _deviceFromCall(data);
    _requireDevice(dev);
    const lockOn = await _deviceLockEnabled(db);

    const first = await ref.get();
    if (!first.exists) throw new functions.https.HttpsError("not-found", "No profile.");
    const u0 = first.data();
    const now = Date.now();
    if (_deviceStatusFor(u0, dev, lockOn, now).status !== "locked") {
      return _deviceStatusFor(u0, dev, lockOn, now);
    }

    // The proof: a challenge for THIS device from the last five minutes, and
    // the account's number linked to the sign-in again since then.
    const ch = u0.deviceTransferChallenge || {};
    if (ch.deviceId !== dev.id || now - _tsToMs(ch.atMs) > DEVICE_CHALLENGE_MAX_AGE_MS) {
      throw new functions.https.HttpsError("failed-precondition", "NEEDS_SMS");
    }
    let linked = "";
    try {
      linked = (await admin.auth().getUser(uid)).phoneNumber || "";
    } catch (e) {
      throw new functions.https.HttpsError("internal", "AUTH_READ_FAILED");
    }
    const want = phoneKeyOf(u0.phone || "");
    if (!want || phoneKeyOf(linked) !== want) {
      throw new functions.https.HttpsError("failed-precondition", "NEEDS_SMS");
    }

    let from = { id: "", name: "" };
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const u = snap.data() || {};
      const recent = _recentDeviceTransfers(u, now);
      if (recent.length >= DEVICE_TRANSFER_LIMIT) {
        throw new functions.https.HttpsError("resource-exhausted", "TRANSFER_LIMIT");
      }
      from = {
        id: String(u.boundDeviceId || ""),
        name: String((u.boundDevice && u.boundDevice.name) || ""),
      };
      tx.update(ref, {
        ..._deviceBindFields(dev, [...recent, now]),
        deviceRequestStatus: FieldValue.delete(),
        deviceRequestDeviceId: FieldValue.delete(),
      });
    });
    await _deviceEvent(ref, {
      type: "transferred",
      deviceId: dev.id,
      deviceName: dev.name,
      platform: dev.platform,
      fromDeviceId: from.id,
      fromDeviceName: from.name,
      byUid: uid,
    });
    console.log(`[transferDevice] ${uid}: ${from.id} -> ${dev.id}`);
    const after = (await ref.get()).data() || {};
    return _deviceStatusFor(after, dev, lockOn, Date.now());
  });

// ─── requestDeviceApproval ───────────────────────────────────────────────────
exports.requestDeviceApproval = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const uid = context.auth.uid;
    const db = getFirestore();
    const ref = db.collection("users").doc(uid);
    const dev = _deviceFromCall(data);
    _requireDevice(dev);
    const lockOn = await _deviceLockEnabled(db);
    const snap = await ref.get();
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "No profile.");
    const u = snap.data();
    const view = _deviceStatusFor(u, dev, lockOn, Date.now());
    if (view.status !== "locked") return view;

    // Asking again from the same phone changes nothing and pings nobody.
    if (u.deviceChangeRequested === true && String(u.pendingDeviceId || "") === dev.id) {
      return view;
    }

    await ref.update({
      pendingDeviceId: dev.id,
      pendingDevice: {
        id: dev.id,
        name: dev.name,
        platform: dev.platform,
        at: FieldValue.serverTimestamp(),
      },
      deviceChangeRequested: true,
      deviceChangeRequestedAt: FieldValue.serverTimestamp(),
      deviceRequestStatus: "pending",
      deviceRequestDeviceId: dev.id,
      deviceRequestDecidedAt: FieldValue.delete(),
      deviceRequestDecidedBy: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    await _deviceEvent(ref, {
      type: "requested",
      deviceId: dev.id,
      deviceName: dev.name,
      platform: dev.platform,
      byUid: uid,
    });

    // The request goes to NEXUS: the super admins decide (a push to their
    // phones too — onNotificationCreated). The gym is not asked.
    try {
      const q = await db.collection("users")
        .where("role", "in", ["super_admin", "SuperAdmin", "superadmin"])
        .get();
      const who = _personName(u) || "لاعب";
      let gymName = "";
      const gymId = String(u.gymId || "").trim();
      if (gymId) {
        try {
          gymName = String(((await db.collection("gyms").doc(gymId).get()).data() || {}).name || "");
        } catch (_) { /* the name is only for the text */ }
      }
      const from = String((u.boundDevice && u.boundDevice.name) || "");
      await Promise.all(q.docs.map((d) =>
        db.collection("users").doc(d.id).collection("notifications").add({
          title: "📱 طلب تغيير جهاز",
          body: `${who}${gymName ? ` (${gymName})` : ""} بدّه ينقل حسابه` +
            `${from ? ` من ${from}` : ""} إلى ${dev.name || "جهاز جديد"}. اقبل أو ارفض.`,
          type: "device_request",
          route: "/super_admin",
          targetUid: uid,
          read: false,
          createdAt: FieldValue.serverTimestamp(),
        })));
    } catch (e) {
      console.warn("[requestDeviceApproval] approvers not notified:", e.message);
    }

    return _deviceStatusFor((await ref.get()).data() || {}, dev, lockOn, Date.now());
  });

/// The caller may decide on [target]'s device: the super admin, or an
/// admin/owner of the same gym. Returns the caller's profile.
async function _assertDeviceApprover(db, callerUid, target) {
  const callerSnap = await db.collection("users").doc(callerUid).get();
  const c = callerSnap.exists ? callerSnap.data() : {};
  // NEXUS decides a player's phone — not the gym ([target] kept for the
  // signature; a gym's own admin could approve their gym's players before).
  if (_isSuperAdminRole(c.role || "")) return c;
  throw new functions.https.HttpsError("permission-denied", "NOT_ALLOWED");
}

// ─── decideDeviceRequest ─────────────────────────────────────────────────────
exports.decideDeviceRequest = functions
  .runWith({ timeoutSeconds: 20 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const uid = String((data && data.uid) || "").trim();
    const approve = data && data.approve === true;
    if (!uid) throw new functions.https.HttpsError("invalid-argument", "uid required.");
    const db = getFirestore();
    const ref = db.collection("users").doc(uid);
    const snap = await ref.get();
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "No such user.");
    const t = snap.data();
    const caller = await _assertDeviceApprover(db, context.auth.uid, t);

    const pendingId = String(t.pendingDeviceId || "").trim();
    if (t.deviceChangeRequested !== true || !pendingId) {
      throw new functions.https.HttpsError("failed-precondition", "NO_REQUEST");
    }
    const pd = t.pendingDevice || {};
    const byName = _personName(caller);
    const decided = {
      deviceRequestStatus: approve ? "approved" : "rejected",
      deviceRequestDeviceId: pendingId,
      deviceRequestDecidedAt: FieldValue.serverTimestamp(),
      deviceRequestDecidedBy: byName,
    };
    if (approve) {
      await ref.update({
        ..._deviceBindFields(
          { id: pendingId, name: String(pd.name || ""), platform: String(pd.platform || "") },
          null,
        ),
        ...decided,
      });
    } else {
      await ref.update({
        pendingDeviceId: FieldValue.delete(),
        pendingDevice: FieldValue.delete(),
        deviceChangeRequested: false,
        deviceChangeRequestedAt: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
        ...decided,
      });
    }
    await _deviceEvent(ref, {
      type: approve ? "approved" : "rejected",
      deviceId: pendingId,
      deviceName: String(pd.name || ""),
      platform: String(pd.platform || ""),
      fromDeviceId: String(t.boundDeviceId || ""),
      fromDeviceName: String((t.boundDevice && t.boundDevice.name) || ""),
      byUid: context.auth.uid,
      byName,
      byRole: String(caller.role || ""),
    });
    try {
      await ref.collection("notifications").add({
        title: approve ? "✅ انقبل جهازك الجديد" : "📱 انرفض طلب تغيير الجهاز",
        body: approve
          ? `صار حسابك على ${pd.name || "الجهاز الجديد"}. افتح التطبيق وكمّل.`
          : "حسابك ضل على جهازك القديم. تواصل مع النادي إذا في غلط.",
        type: "device_request",
        route: "/dashboard",
        read: false,
        createdAt: FieldValue.serverTimestamp(),
      });
    } catch (e) {
      console.warn("[decideDeviceRequest] player not notified:", e.message);
    }
    console.log(`[decideDeviceRequest] ${uid} ${approve ? "approved" : "rejected"} by ${context.auth.uid}`);
    return { success: true };
  });

// ─── deviceResetBinding ──────────────────────────────────────────────────────
exports.deviceResetBinding = functions
  .runWith({ timeoutSeconds: 20 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const uid = String((data && data.uid) || "").trim();
    if (!uid) throw new functions.https.HttpsError("invalid-argument", "uid required.");
    const db = getFirestore();
    const ref = db.collection("users").doc(uid);
    const snap = await ref.get();
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "No such user.");
    const t = snap.data();
    const caller = await _assertDeviceApprover(db, context.auth.uid, t);
    await ref.update({
      boundDeviceId: FieldValue.delete(),
      boundDevice: FieldValue.delete(),
      pendingDeviceId: FieldValue.delete(),
      pendingDevice: FieldValue.delete(),
      deviceChangeRequested: false,
      deviceChangeRequestedAt: FieldValue.delete(),
      deviceRequestStatus: FieldValue.delete(),
      deviceRequestDeviceId: FieldValue.delete(),
      deviceTransferChallenge: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    await _deviceEvent(ref, {
      type: "reset",
      fromDeviceId: String(t.boundDeviceId || ""),
      fromDeviceName: String((t.boundDevice && t.boundDevice.name) || ""),
      byUid: context.auth.uid,
      byName: _personName(caller),
      byRole: String(caller.role || ""),
    });
    return { success: true };
  });

// ─── Library submissions: suggest an exercise or a food ──────────────────────
//
// A player or coach suggests what the shared library lacks; a super admin
// decides. The suggestion goes into `librarySubmissions` as pending — a queue
// only its author and the super admins can read — and NOTHING reaches
// `exercises` or `foods` until reviewLibrarySubmission approves it.
//
// Both sides go through this file, never through the client SDK: the rules
// deny every client write to librarySubmissions, exercises and foods (bar the
// super admin's own library screen). So the moderation in
// library_moderation.js cannot be skipped by a modified app — the only way in
// is past it.
//
// The author may use their own suggestion while it waits: a private copy is
// written next to their other private data (users/{uid}/customExercises, or
// users/{uid}/scannedFoods for a food, which their search already reads).
// Approval replaces it with the public entry; rejection removes it.
const libMod = require("./library_moderation");

const LIB_SUBMITTER_ROLES = new Set(["player", "independent", "coach"]);
const LIB_KIND_AR = { exercise: "تمرين", food: "طعام" };

// The super admin's own blocked words (moderation/library.blockedWords), on
// top of the built-in list. Cached for a minute: read on every submission, it
// would cost a document read each time for a list that changes rarely.
let _libBlockedCache = { at: 0, words: [] };
async function _libExtraBlocked(db) {
  if (Date.now() - _libBlockedCache.at < 60 * 1000) return _libBlockedCache.words;
  let words = [];
  try {
    const snap = await db.collection("moderation").doc("library").get();
    const list = snap.exists ? snap.data().blockedWords : null;
    if (Array.isArray(list)) {
      words = list.map((w) => String(w || "").trim()).filter(Boolean).slice(0, 2000);
    }
  } catch (e) {
    console.warn("[library] blocked words unreadable, built-in list only:", e.message);
  }
  _libBlockedCache = { at: Date.now(), words };
  return words;
}

function _libValidate(kind, raw, extraBlocked, forPublish = false) {
  try {
    return kind === "exercise"
      ? libMod.validateExercise(raw, { extraBlocked, forPublish })
      : libMod.validateFood(raw, { extraBlocked });
  } catch (e) {
    if (e instanceof libMod.ValidationError) {
      throw new functions.https.HttpsError("invalid-argument", e.message);
    }
    throw e;
  }
}

function _libDisplayName(kind, item) {
  return kind === "exercise" ? (item.NameAr || item.Name) : (item.nameAr || item.name);
}

function _libKeys(kind, item) {
  const names = kind === "exercise" ? [item.Name, item.NameAr] : [item.name, item.nameAr];
  return [...new Set(names.filter(Boolean).map(libMod.nameKey).filter((k) => k.length >= 2))];
}

/// Already in the shared library under this name? Only the Firestore part can
/// be checked here — the bundled asset is on the phone, and the app checks it
/// before sending (and the review screen shows the super admin any match).
async function _libPublicDuplicate(db, kind, item) {
  const col = db.collection(kind === "exercise" ? "exercises" : "foods");
  const probes = kind === "exercise"
    ? [["Name", item.Name], ["NameAr", item.NameAr]]
    : [["nameLower", String(item.name || "").toLowerCase()], ["nameAr", item.nameAr]];
  for (const [field, value] of probes) {
    if (!value) continue;
    const s = await col.where(field, "==", value).limit(1).get();
    if (!s.empty) return true;
  }
  return false;
}

function _libPrivateRef(db, uid, kind, subId) {
  const user = db.collection("users").doc(uid);
  return kind === "exercise"
    ? user.collection("customExercises").doc(subId)
    : user.collection("scannedFoods").doc(`sub_${subId}`);
}

function _libPrivateDoc(kind, item, subId, status) {
  if (kind === "exercise") {
    return { ...item, submissionId: subId, status, updatedAt: FieldValue.serverTimestamp() };
  }
  return {
    ...item,
    id: `sub_${subId}`,
    servings: 1,
    tags: [],
    namePrefixes: libMod.enPrefixes(item.name),
    namePrefixesAr: libMod.arPrefixes(item.nameAr || ""),
    source: "submission",
    submissionId: subId,
    status,
    updatedAt: FieldValue.serverTimestamp(),
  };
}

exports.submitLibraryItem = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const uid = context.auth.uid;
    const kind = data && data.kind;
    if (kind !== "exercise" && kind !== "food") {
      throw new functions.https.HttpsError("invalid-argument", "kind must be exercise or food.");
    }
    // Rough size cap before any parsing: the largest legitimate exercise
    // (12 steps × 2 languages × 300 chars + warnings) is well under this.
    if (JSON.stringify((data && data.item) || {}).length > 20000) {
      throw new functions.https.HttpsError("invalid-argument", "الاقتراح أكبر من المسموح");
    }

    const db = getFirestore();
    const meSnap = await db.collection("users").doc(uid).get();
    const me = meSnap.exists ? meSnap.data() : null;
    const role = String((me && me.role) || "").toLowerCase();
    if (!me || !LIB_SUBMITTER_ROLES.has(role)) {
      throw new functions.https.HttpsError("permission-denied", "الاقتراح للاعبين والمدربين فقط");
    }
    if (me.isActive === false || me.isFrozen === true) {
      throw new functions.https.HttpsError("permission-denied", "الحساب غير فعّال حالياً");
    }

    const extra = await _libExtraBlocked(db);
    const item = _libValidate(kind, data.item, extra);

    // Rate limits, over the caller's own history. A handful of documents per
    // person, so read in full rather than adding a composite index for it.
    const mine = await db.collection("librarySubmissions")
      .where("uid", "==", uid).limit(200).get();
    const dayAgo = Date.now() - 24 * 60 * 60 * 1000;
    let pending = 0, today = 0;
    for (const d of mine.docs) {
      const s = d.data();
      if (s.status === "pending") pending++;
      const at = s.createdAt && s.createdAt.toMillis ? s.createdAt.toMillis() : 0;
      if (at > dayAgo) today++;
    }
    if (pending >= libMod.LIMITS.maxPendingPerUser) {
      throw new functions.https.HttpsError("resource-exhausted",
        `عندك ${pending} اقتراحات بانتظار المراجعة — استنّى الرد عليها أولاً`);
    }
    if (today >= libMod.LIMITS.maxPerDay) {
      throw new functions.https.HttpsError("resource-exhausted", "وصلت الحد اليومي للاقتراحات، جرّب بكرا");
    }

    const keys = _libKeys(kind, item);
    if (keys.length) {
      const same = await db.collection("librarySubmissions")
        .where("nameKeys", "array-contains-any", keys.slice(0, 10)).limit(20).get();
      if (same.docs.some((d) => d.data().kind === kind && d.data().status === "pending")) {
        throw new functions.https.HttpsError("already-exists", "في اقتراح بنفس الاسم بانتظار المراجعة");
      }
    }
    if (await _libPublicDuplicate(db, kind, item)) {
      throw new functions.https.HttpsError("already-exists", "موجود بالمكتبة بنفس الاسم");
    }

    const submitterName = `${me.firstName || ""} ${me.lastName || ""}`.trim() || me.email || "";
    const ref = db.collection("librarySubmissions").doc();
    const batch = db.batch();
    batch.set(ref, {
      kind,
      status: "pending",
      uid,
      submitterName,
      submitterRole: role,
      // Not `gymId`: the gym-scoped catch-all at the bottom of firestore.rules
      // would hand every member of the gym this document. The collection is
      // excluded there too; the name is a second lock.
      submitterGymId: me.gymId || null,
      item,
      nameKeys: keys,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    batch.set(_libPrivateRef(db, uid, kind, ref.id), _libPrivateDoc(kind, item, ref.id, "pending"));
    await batch.commit();

    const display = _libDisplayName(kind, item);
    await _notifySuperAdmins(`libsub_${ref.id}`, {
      title: `📝 اقتراح ${LIB_KIND_AR[kind]} جديد${submitterName ? ` · ${submitterName}` : ""}`,
      body: `«${display}» بانتظار موافقتك قبل ما يظهر لكل اللاعبين`,
      type: "library_submission",
      route: "/super_admin",
      senderId: uid,
    });

    return { id: ref.id, item };
  });

exports.reviewLibrarySubmission = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    if (!_isSuperAdminRole(callerSnap.exists ? callerSnap.data().role : "")) {
      throw new functions.https.HttpsError("permission-denied", "Super admin only.");
    }
    const id = String((data && data.id) || "");
    const decision = data && data.decision;
    if (!/^[A-Za-z0-9]{1,64}$/.test(id) || !["approve", "reject"].includes(decision)) {
      throw new functions.https.HttpsError("invalid-argument", "id and decision required.");
    }

    const extra = await _libExtraBlocked(db);
    const ref = db.collection("librarySubmissions").doc(id);
    const result = await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) throw new functions.https.HttpsError("not-found", "No such submission.");
      const sub = snap.data();
      if (sub.status !== "pending") {
        throw new functions.https.HttpsError("failed-precondition", "تمت مراجعته مسبقاً");
      }
      const kind = sub.kind;
      const privateRef = _libPrivateRef(db, sub.uid, kind, id);

      if (decision === "reject") {
        let reason;
        try {
          reason = libMod.cleanReason(data.reason);
        } catch (e) {
          throw new functions.https.HttpsError("invalid-argument", e.message);
        }
        tx.update(ref, {
          status: "rejected",
          rejectReason: reason || null,
          reviewedBy: context.auth.uid,
          reviewedAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
        tx.delete(privateRef);
        return { kind, uid: sub.uid, item: sub.item, reason };
      }

      // Approve: the super admin's edits if sent, the stored item otherwise —
      // either way validated again, to the stricter publishing bar. The stored
      // copy was checked on the way in, but by the blocked-word list of that
      // day; and an edit is new text.
      const item = _libValidate(kind, data.item || sub.item, extra, true);
      const publicId = `sub_${id}`;
      if (kind === "exercise") {
        const clash = await tx.get(
          db.collection("exercises").where("Name", "==", item.Name).limit(1));
        if (!clash.empty) {
          throw new functions.https.HttpsError("already-exists", "في تمرين بالمكتبة بنفس الاسم الإنجليزي");
        }
        // The author may already have this exercise in saved routines under
        // its submitted name; keep that findable if the super admin renamed it.
        const before = sub.item && sub.item.Name;
        tx.set(db.collection("exercises").doc(publicId), {
          ...item,
          Aliases: before && before !== item.Name ? [before] : [],
          Image: "",
          // exercises_repository.dart orders the overlay by sortIndex, and a
          // document without the field is left out of that query entirely.
          sortIndex: Date.now(),
          source: "user_submission",
          submissionId: id,
          submittedBy: sub.uid,
          approvedBy: context.auth.uid,
          approvedAt: FieldValue.serverTimestamp(),
        });
      } else {
        tx.set(db.collection("foods").doc(publicId), {
          name: item.name,
          nameLower: item.name.toLowerCase(),
          namePrefixes: libMod.enPrefixes(item.name),
          nameAr: item.nameAr || "",
          namePrefixesAr: libMod.arPrefixes(item.nameAr || ""),
          emoji: item.emoji,
          servingSize: item.servingSize,
          calories: item.calories,
          protein: item.protein,
          carbs: item.carbs,
          fat: item.fat,
          fiber: item.fiber,
          gymScore: item.gymScore,
          tags: [],
          tagText: "",
          source: "user_submission",
          submissionId: id,
          submittedBy: sub.uid,
          approvedBy: context.auth.uid,
          approvedAt: FieldValue.serverTimestamp(),
        });
      }
      tx.update(ref, {
        status: "approved",
        item,
        publishedId: publicId,
        reviewedBy: context.auth.uid,
        reviewedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      // The public entry now carries it for everyone, the author included.
      tx.delete(privateRef);
      return { kind, uid: sub.uid, item };
    });

    const display = _libDisplayName(result.kind, result.item);
    const approved = decision === "approve";
    await db.collection("users").doc(result.uid)
      .collection("notifications").doc(`libreview_${id}`).set({
        title: approved ? "✅ انقبل اقتراحك" : "❌ ما انقبل اقتراحك",
        body: approved
          ? `صار «${display}» بمكتبة التطبيق لكل اللاعبين. شكراً إلك!`
          : `«${display}»${result.reason ? ` — ${result.reason}` : ""}`,
        type: "library_review",
        route: "/my_submissions",
        read: false,
        createdAt: FieldValue.serverTimestamp(),
      });

    return { success: true, status: approved ? "approved" : "rejected" };
  });

// ─────────────────────────────────────────────────────────────────────────────
// NEXUS Scan: «فيه عطل» — a member reported a machine broken.
//
// The gym's owner/admins and the coaches allowed to manage machines are told.
// A second report from a DIFFERENT member while the first is still open marks
// the machine `flagged` («في بلاغ عطل — قيد التحقق», shown to players); only
// staff put it under maintenance or clear it. A member's repeat report on the
// same machine is dropped quietly — no flood of notices.
// ─────────────────────────────────────────────────────────────────────────────
exports.onMachineReport = functions.firestore
  .document("gyms/{gymId}/machine_reports/{reportId}")
  .onCreate(async (snap, context) => {
    const { gymId } = context.params;
    const r = snap.data() || {};
    const db = getFirestore();
    const machineRef = db.collection("gyms").doc(gymId).collection("machines").doc(String(r.machineId || "_"));
    const machine = await machineRef.get();
    if (!machine.exists) {
      await snap.ref.delete();
      return null;
    }
    const open = await db.collection("gyms").doc(gymId).collection("machine_reports")
      .where("machineId", "==", machine.id)
      .where("resolved", "==", false)
      .get();
    const others = open.docs.filter((d) => d.id !== snap.id);
    if (others.some((d) => d.data().uid === r.uid)) {
      await snap.ref.delete();
      return { skipped: "repeat" };
    }
    const reporters = new Set(open.docs.map((d) => d.data().uid));
    if (reporters.size >= 2 && machine.data().flagged !== true) {
      await machineRef.update({ flagged: true });
    }

    // Everyone who manages the machines: the owner, admins and coaches.
    const [staff, reporter] = await Promise.all([
      db.collection("users").where("gymId", "==", gymId).where("role", "in", ["owner", "admin", "coach"]).get(),
      db.collection("users").doc(String(r.uid || "_")).get(),
    ]);
    const to = new Set(staff.docs.map((d) => d.id));
    to.delete(r.uid);
    if (!to.size) return null;
    const m = machine.data();
    const who = [(reporter.data() || {}).firstName, (reporter.data() || {}).lastName]
      .filter(Boolean).join(" ").trim() || "لاعب";
    const note = typeof r.note === "string" && r.note.trim() ? ` — «${r.note.trim().slice(0, 300)}»` : "";
    const body = `${who} بلّغ عن عطل بـ${m.name || "جهاز"} (${m.code || ""})${note}.` +
      (reporters.size >= 2 ? ` صار في ${reporters.size} بلاغات، واللاعبين بيشوفوا «قيد التحقق».` : "");
    const batch = db.batch();
    for (const uid of to) {
      batch.set(db.collection("users").doc(uid).collection("notifications").doc(), {
        title: "🔧 بلاغ عطل بجهاز",
        body,
        type: "machine_report",
        route: "/gym_machines",
        read: false,
        senderId: r.uid || "",
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    return { told: to.size };
  });

// ─────────────────────────────────────────────────────────────────────────────
// «رفيق الالتزام» — two players of the same gym train together, by choice.
//
// buddies/{pairId}, pairId = the two uids sorted and joined by "_". Written
// ONLY here; the two members read it (firestore.rules), nobody else — not
// even the gym (a gymId on it must never open it to the gym catch-all).
//   members [a, b], gymId, names {uid: first name}, status 'pending' |
//   'active' | 'ended' | 'declined' | 'blocked', invitedBy, blockedBy,
//   endedBy (a uid, or 'checkin' when the private question ended it — then
//   nobody learns who said no),
//   kind 'ongoing' (a standing buddy) | 'once' (one shared workout; missing
//   on older pairs = ongoing),
//   target (sessions TOGETHER a week), together {week, n}, togetherTotal,
//   overlap [slot] (when both are free — the only part of either schedule
//   the other sees), availSet {uid: bool},
//   plan {days [sat…], date, time, by, agreed, agreedOn} — the agreed time,
//   sessions {day: {rsvp {uid: coming|postpone|excuse}, out {uid:
//     together|postponed|excused}, status, counted, remind, ask}},
//   week, progress {uid: n}, lastDone {uid: day}, goalDone {uid: week}
//     (each one's own workouts — only "trained today" is shown),
//   hideProgress {uid} (hide my commitment), muted {uid} (messages and
//   cheers), muteReminders {uid}, shareHistory {uid}, shareWorkout {uid},
//   shared {uid: {day, title, exercises}} (names only, never weights),
//   pausedUntil (day), checkIn {open, reason, at, votes {uid: yes|no}},
//   lastCheckInAt, badge {votes {uid: bool}, on},
//   lastCheer {from, key, at}, cheers {uid: {day, n}}, notes {uid: {day, n}}.
// Each player's free slots live in buddies/{pairId}/avail/{uid}, readable by
// that player alone.
// What a buddy sees is exactly this: a first name, trained today or not
// (unless hidden), the shared plan and how each answered it, the together
// count, and ready-made messages. No weights, plan, food, injuries or place.
// ─────────────────────────────────────────────────────────────────────────────

const buddyRules = require("./buddy_rules");

const BUDDY_CHEERS = buddyRules.QUICK;
const BUDDY_CHEERS_PER_DAY = 6;
const BUDDY_NOTES_PER_DAY = 2;

const _pairId = (a, b) => [a, b].sort().join("_");
const _firstName = (u) => String((u && u.firstName) || "").trim() || "رفيقك";
const _kindOf = (p) => (p && p.kind === "once" ? "once" : "ongoing");

/// "18:00" → "6:00 مساءً", for notices.
function _buddyTime(t) {
  const m = buddyRules.minutesOf(t);
  if (m == null) return String(t || "");
  const h = Math.floor(m / 60);
  const mm = String(m % 60).padStart(2, "0");
  const h12 = h % 12 === 0 ? 12 : h % 12;
  return `${h12}:${mm} ${h < 12 ? "صباحاً" : "مساءً"}`;
}

const _BUDDY_DAY_AR = {
  sat: "السبت", sun: "الأحد", mon: "الاثنين", tue: "الثلاثاء",
  wed: "الأربعاء", thu: "الخميس", fri: "الجمعة",
};

function _buddyPlanText(p) {
  const plan = p.plan || {};
  const time = _buddyTime(plan.time);
  if (_kindOf(p) === "once") return `${_BUDDY_DAY_AR[buddyRules.dayNameOf(plan.date)] || plan.date} ${time}`;
  return `كل ${(plan.days || []).map((d) => _BUDDY_DAY_AR[d]).join(" و")} ${time}`;
}

function _buddyErr(code, msg) {
  return new functions.https.HttpsError(code, msg);
}

/// The pair of [uid], refreshed to this week: a new week starts the counts
/// from zero.
function _buddyThisWeek(p, now) {
  const { week } = _trophyDay(now);
  if (p.week === week) return { ...p };
  const progress = {};
  for (const m of p.members || []) progress[m] = 0;
  return { ...p, week, progress };
}

async function _buddyNotice(db, to, title, body) {
  await db.collection("users").doc(to).collection("notifications").add({
    title, body,
    type: "buddy",
    route: "/buddy",
    read: false,
    createdAt: FieldValue.serverTimestamp(),
  });
}

/// One buddy notice to [to], unless they muted it or it is over today's cap.
/// Returns the counter fields to write on the pair.
async function _buddyNotify(db, pair, to, { title, body }, day) {
  if ((pair.muted || {})[to] === true) return {};
  const c = (pair.notes || {})[to] || {};
  const n = c.day === day ? (c.n || 0) : 0;
  if (n >= BUDDY_NOTES_PER_DAY) return {};
  await _buddyNotice(db, to, title, body);
  return { [`notes.${to}`]: { day, n: n + 1 } };
}

/// About the plan or a session — the part they agreed to hear. Muted
/// reminders silence it; a pause silences it for both.
async function _buddyTellPlan(db, pair, to, title, body, today) {
  if (!to) return;
  if ((pair.muteReminders || {})[to] === true) return;
  if (pair.pausedUntil && pair.pausedUntil >= today) return;
  await _buddyNotice(db, to, title, body);
}

/// The caller's open pairs (pending or active).
async function _myOpenPairs(db, uid) {
  const q = await db.collection("buddies")
    .where("members", "array-contains", uid)
    .where("status", "in", ["pending", "active"])
    .get();
  return q.docs;
}

/// One standing buddy at a time, and one shared one-off on top of it.
async function _myOpenPairOfKind(db, uid, kind) {
  return (await _myOpenPairs(db, uid)).find((d) => _kindOf(d.data()) === kind) || null;
}

async function _buddyCaller(db, context) {
  if (!context.auth) throw _buddyErr("unauthenticated", "Sign in required.");
  const snap = await db.collection("users").doc(context.auth.uid).get();
  const u = snap.data() || {};
  if (!_isPlayerAccount(u) || !u.gymId) throw _buddyErr("permission-denied", "PLAYERS_ONLY");
  return { uid: context.auth.uid, u };
}

/// A member of [pairId] calling: the pair as stored.
async function _buddyPairFor(db, pairId, uid) {
  const ref = db.collection("buddies").doc(String(pairId || "_"));
  const snap = await ref.get();
  const p = snap.data();
  if (!p || !(p.members || []).includes(uid)) throw _buddyErr("not-found", "NO_PAIR");
  return { ref, p };
}

async function _buddyActivePairFor(db, pairId, uid) {
  const r = await _buddyPairFor(db, pairId, uid);
  if (r.p.status !== "active") throw _buddyErr("failed-precondition", "NOT_ACTIVE");
  return r;
}

const _otherOf = (p, uid) => (p.members || []).find((m) => m !== uid);
const _nameOf = (p, uid) => (p.names || {})[uid] || "رفيقك";

/// The badge on both public profiles, on or off.
async function _buddyBadgeOnProfiles(db, p, on) {
  for (const m of p.members || []) {
    await db.collection("publicProfiles").doc(m)
      .set({ buddyBadge: on }, { merge: true })
      .catch(() => {});
  }
}

// ─── buddyInvite ─────────────────────────────────────────────────────────────
exports.buddyInvite = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid, u } = await _buddyCaller(db, context);
  const to = String((data && data.toUid) || "").trim();
  const kind = (data && data.kind) === "once" ? "once" : "ongoing";
  const target = Math.max(1, Math.min(7, parseInt((data && data.target) || 2, 10) || 2));
  if (!to || to === uid) throw _buddyErr("invalid-argument", "BAD_TARGET");
  const other = (await db.collection("users").doc(to).get()).data();
  if (!other || !_isPlayerAccount(other) || other.isDeleted === true || other.gymId !== u.gymId) {
    throw _buddyErr("failed-precondition", "NOT_IN_GYM");
  }
  const id = _pairId(uid, to);
  const ref = db.collection("buddies").doc(id);
  const old = (await ref.get()).data();
  if (old && old.status === "blocked") throw _buddyErr("failed-precondition", "BLOCKED");
  // A no is a no for a week: no asking the same person again and again.
  const since = Date.now() - _tsToMs(old && old.updatedAt);
  if (old && old.status === "declined" && old.invitedBy === uid && since < 7 * 86400000) {
    throw _buddyErr("failed-precondition", "RECENTLY_DECLINED");
  }
  if (old && (old.status === "pending" || old.status === "active")) {
    throw _buddyErr("already-exists", "ALREADY");
  }
  if (await _myOpenPairOfKind(db, uid, kind)) throw _buddyErr("failed-precondition", "YOU_HAVE_ONE");
  if (await _myOpenPairOfKind(db, to, kind)) throw _buddyErr("failed-precondition", "THEY_HAVE_ONE");
  const now = new Date();
  // A fresh document: nothing of an old, ended pair carries over.
  await ref.set({
    members: [uid, to].sort(),
    gymId: u.gymId,
    names: { [uid]: _firstName(u), [to]: _firstName(other) },
    status: "pending",
    invitedBy: uid,
    kind,
    target: kind === "once" ? 1 : target,
    week: _trophyDay(now).week,
    progress: { [uid]: 0, [to]: 0 },
    together: { week: _trophyDay(now).week, n: 0 },
    togetherTotal: 0,
    lastDone: {},
    goalDone: {},
    hideProgress: {},
    muted: {},
    muteReminders: {},
    shareHistory: {},
    shareWorkout: {},
    shared: {},
    overlap: [],
    availSet: {},
    sessions: {},
    cheers: {},
    notes: {},
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  await _buddyNotice(db, to,
    kind === "once" ? "🤝 دعوة لتمرين مشترك" : "🤝 دعوة رفيق التزام",
    kind === "once"
      ? `${_firstName(u)} بدّه تتمرّنوا سوا مرة وحدة. اقبل وبعدين اتفقوا على يوم.`
      : `${_firstName(u)} بدّه يكون رفيق التزامك: تتمرّنوا سوا ${target === 1 ? "مرة" : target === 2 ? "مرتين" : `${target} مرات`} بالأسبوع. اقبل أو ارفض.`);
  return { pairId: id };
});

// ─── buddyRespond ────────────────────────────────────────────────────────────
exports.buddyRespond = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid, u } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyPairFor(db, data && data.pairId, uid);
  if (p.status !== "pending" || p.invitedBy === uid) throw _buddyErr("failed-precondition", "NOT_PENDING");
  const accept = data && data.accept === true;
  const mine = accept ? await _myOpenPairOfKind(db, uid, _kindOf(p)) : null;
  if (mine && mine.id !== ref.id) throw _buddyErr("failed-precondition", "YOU_HAVE_ONE");
  const now = new Date();
  await ref.update({
    status: accept ? "active" : "declined",
    week: _trophyDay(now).week,
    progress: Object.fromEntries((p.members || []).map((m) => [m, 0])),
    startedAt: accept ? FieldValue.serverTimestamp() : FieldValue.delete(),
    lastCheckInAt: accept ? FieldValue.serverTimestamp() : FieldValue.delete(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  await _buddyNotice(db, p.invitedBy,
    accept ? "🤝 قبل الدعوة" : "🤝 دعوة رفيق الالتزام",
    accept
      ? `${_firstName(u)} قبل. حدّدوا أوقاتكم المتاحة والتطبيق بيقترح وقت يناسبكم.`
      : `${_firstName(u)} ما قدر هالفترة. بتقدر تدعي حدا تاني وقت ما بدك.`);
  return { status: accept ? "active" : "declined" };
});

// ─── buddyAvailability: when I am free (only the overlap is shared) ──────────
exports.buddyAvailability = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const slots = buddyRules.cleanSlots(data && data.slots);
  const other = _otherOf(p, uid);
  await ref.collection("avail").doc(uid).set({ slots, updatedAt: FieldValue.serverTimestamp() });
  const theirs = ((await ref.collection("avail").doc(other).get()).data() || {}).slots || [];
  const overlap = buddyRules.overlap(slots, theirs);
  const first = (p.availSet || {})[uid] !== true;
  await ref.update({
    overlap,
    [`availSet.${uid}`]: slots.length > 0,
    updatedAt: FieldValue.serverTimestamp(),
  });
  // Once: when I set mine first, a gentle word to the other to set theirs.
  if (first && slots.length > 0 && (p.availSet || {})[other] !== true) {
    const { day } = _trophyDay(new Date());
    const counters = await _buddyNotify(db, p, other, {
      title: "🗓️ متى بتقدر تتمرّن؟",
      body: `${_nameOf(p, uid)} حدّد أوقاته. حدّد أوقاتك والتطبيق بيقترح وقت يناسبكم انتو التنين.`,
    }, day);
    if (Object.keys(counters).length) await ref.update(counters);
  }
  return { overlap };
});

// ─── buddyPlan: propose a time, accept it, or train without one ──────────────
exports.buddyPlan = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const action = String((data && data.action) || "");
  const { day: today } = _trophyDay(new Date());
  const other = _otherOf(p, uid);
  const kind = _kindOf(p);
  if (action === "propose") {
    const plan = buddyRules.cleanPlan(data, kind, today);
    if (!plan) throw _buddyErr("invalid-argument", "BAD_PLAN");
    const next = { ...plan, by: uid, agreed: false, at: FieldValue.serverTimestamp() };
    await ref.update({ plan: next, updatedAt: FieldValue.serverTimestamp() });
    await _buddyTellPlan(db, p, other, "🗓️ موعد مقترح",
      `${_nameOf(p, uid)} اقترح: ${_buddyPlanText({ ...p, plan })}. وافق أو اقترح غيره.`, today);
    return { ok: true };
  }
  if (action === "accept") {
    const plan = p.plan || {};
    if (!plan.time || plan.agreed === true || plan.by === uid) throw _buddyErr("failed-precondition", "NO_PROPOSAL");
    await ref.update({ "plan.agreed": true, "plan.agreedOn": today, updatedAt: FieldValue.serverTimestamp() });
    await _buddyTellPlan(db, p, plan.by, "✅ اتفقتوا على موعد",
      `${_nameOf(p, uid)} وافق: ${_buddyPlanText(p)}. بنذكّركم قبلها بساعتين.`, today);
    return { ok: true };
  }
  if (action === "clear") {
    await ref.update({ plan: FieldValue.delete(), updatedAt: FieldValue.serverTimestamp() });
    return { ok: true };
  }
  throw _buddyErr("invalid-argument", "BAD_ACTION");
});

/// A session day the caller may answer for: today or later for an RSVP,
/// today or the last three days for «تمرّنا سوا».
function _buddySessionDay(data, today, { past }) {
  const day = String((data && data.day) || today);
  if (!buddyRules.isDayKey(day)) throw _buddyErr("invalid-argument", "BAD_DAY");
  const ahead = buddyRules.daysBetween(today, day);
  if (past ? (ahead > 0 || ahead < -3) : (ahead < 0 || ahead > 14)) {
    throw _buddyErr("failed-precondition", "BAD_DAY");
  }
  return day;
}

/// [s] settled: the together count moves once, when both said so; a one-off
/// done together asks, privately, whether to keep going.
function _buddySettle(p, day, s, fields) {
  const status = buddyRules.sessionStatus(s, p.members);
  fields[`sessions.${day}.status`] = status;
  if (status === "together" && s.counted !== true) {
    const { week } = _trophyDay(new Date(`${day}T12:00:00Z`));
    const t = p.together || {};
    fields[`sessions.${day}.counted`] = true;
    fields.together = { week, n: (t.week === week ? (t.n || 0) : 0) + 1 };
    fields.togetherTotal = (p.togetherTotal || 0) + 1;
    if (_kindOf(p) === "once") {
      fields.checkIn = { open: true, reason: "once", at: FieldValue.serverTimestamp(), votes: {} };
    }
  }
  // A one-off put off goes back to choosing a day.
  if (status === "postponed" && _kindOf(p) === "once") fields["plan.agreed"] = false;
  return status;
}

// ─── buddyRsvp: «جاي» / «تأجيل» / «اعتذار» before a session ────────────────
exports.buddyRsvp = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const answer = String((data && data.answer) || "");
  if (!buddyRules.RSVPS.includes(answer)) throw _buddyErr("invalid-argument", "BAD_ANSWER");
  const { day: today } = _trophyDay(new Date());
  const day = _buddySessionDay(data, today, { past: false });
  if (!buddyRules.isSessionDay(p.plan, _kindOf(p), day)) throw _buddyErr("failed-precondition", "NO_SESSION");
  const s0 = (p.sessions || {})[day] || {};
  const s = { ...s0, rsvp: { ...(s0.rsvp || {}), [uid]: answer } };
  const fields = { [`sessions.${day}.rsvp.${uid}`]: answer, updatedAt: FieldValue.serverTimestamp() };
  _buddySettle(p, day, s, fields);
  await ref.update(fields);
  const other = _otherOf(p, uid);
  const name = _nameOf(p, uid);
  const when = day === today ? "اليوم" : (_BUDDY_DAY_AR[buddyRules.dayNameOf(day)] || day);
  const body = {
    coming: `${name} جاي ${when} 👍`,
    postpone: `${name} بدّه يأجّل تمرين ${when}. اتفقوا على وقت تاني.`,
    excuse: `${name} اعتذر عن تمرين ${when} 🙏`,
  }[answer];
  await _buddyTellPlan(db, p, other, "🤝 رفيق الالتزام", body, today);
  return { ok: true };
});

// ─── buddyConfirm: after it — «تمرّنا سوا» / «أجّلنا» / «ما قدرت أجي» ──────
exports.buddyConfirm = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const outcome = String((data && data.outcome) || "");
  if (!buddyRules.OUTCOMES.includes(outcome)) throw _buddyErr("invalid-argument", "BAD_ANSWER");
  const { day: today } = _trophyDay(new Date());
  // Any recent day — training together without a set time counts too.
  const day = _buddySessionDay(data, today, { past: true });
  const s0 = (p.sessions || {})[day] || {};
  if (s0.counted === true) throw _buddyErr("failed-precondition", "ALREADY");
  const s = { ...s0, out: { ...(s0.out || {}), [uid]: outcome } };
  const fields = { [`sessions.${day}.out.${uid}`]: outcome, updatedAt: FieldValue.serverTimestamp() };
  const status = _buddySettle(p, day, s, fields);
  await ref.update(fields);
  const other = _otherOf(p, uid);
  const name = _nameOf(p, uid);
  let body = null;
  if (outcome === "excused") body = `${name} اعتذر هالمرة 🙏`;
  else if (outcome === "postponed") body = `${name}: أجّلنا التمرين. اتفقوا على وقت تاني.`;
  else if (status === "together") body = `انحسبت 🤝 تمرّنتوا سوا ${(p.togetherTotal || 0) + 1} مرة لحد هلّق.`;
  else if ((s.out || {})[other] == null) body = `${name} أكّد إنكم تمرّنتوا سوا. أكّد إنت كمان 🤝`;
  if (body) await _buddyTellPlan(db, p, other, "🤝 رفيق الالتزام", body, today);
  return { status };
});

/// One more workout of [uid]'s own in [pairRef]: counted once a day, and
/// the buddy hears of it (unless hidden or muted, and within the daily cap).
/// [session] — the logged workout, for «شارك ملخص تمريني».
async function _buddyCountWorkout(db, pairRef, uid, now, session) {
  const { day } = _trophyDay(now);
  let notice = null;
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(pairRef);
    const p0 = snap.data();
    if (!p0 || p0.status !== "active") return;
    const p = _buddyThisWeek(p0, now);
    const fields = {};
    if (session && (p.shareWorkout || {})[uid] === true) {
      const names = (Array.isArray(session.exercisesLog) ? session.exercisesLog : [])
        .map((e) => String((e && e.name) || "").trim())
        .filter(Boolean);
      fields[`shared.${uid}`] = {
        day,
        title: String(session.dayName || session.routineName || "").slice(0, 60),
        exercises: [...new Set(names)].slice(0, 10).map((n) => n.slice(0, 60)),
      };
    }
    if ((p.lastDone || {})[uid] !== day) {
      const n = ((p.progress || {})[uid] || 0) + 1;
      Object.assign(fields, {
        week: p.week,
        progress: { ...(p.progress || {}), [uid]: n },
        [`lastDone.${uid}`]: day,
      });
      // Hidden: the buddy is not told. Otherwise one quiet line a day.
      if ((p.hideProgress || {})[uid] !== true) {
        notice = {
          to: _otherOf(p, uid),
          pair: p,
          title: "💪 رفيقك تمرّن اليوم",
          body: `${_nameOf(p, uid)} أنجز تمرينه اليوم 💪`,
        };
      }
    }
    if (Object.keys(fields).length === 0) return;
    fields.updatedAt = FieldValue.serverTimestamp();
    tx.update(pairRef, fields);
  });
  if (notice && notice.to) {
    const counters = await _buddyNotify(db, notice.pair, notice.to, notice, day);
    if (Object.keys(counters).length) await pairRef.update(counters);
  }
  return !!notice;
}

// ─── buddyDone: a workout not logged in the app (older app builds) ───────────
exports.buddyDone = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const counted = await _buddyCountWorkout(db, ref, uid, new Date(), null);
  return { counted };
});

// A session logged in the app counts by itself, in every pair the player is in.
exports.onBuddyWorkout = functions.firestore
  .document("users/{uid}/workoutHistory/{sessionId}")
  .onCreate(async (snap, context) => {
    const { uid } = context.params;
    const db = getFirestore();
    const q = await db.collection("buddies")
      .where("members", "array-contains", uid)
      .where("status", "==", "active")
      .limit(3)
      .get();
    const session = snap.data() || {};
    for (const d of q.docs) {
      await _buddyCountWorkout(db, d.ref, uid, _sessionDate(session), session);
    }
    return null;
  });

// ─── buddyCheer: a ready-made message ────────────────────────────────────────
exports.buddyCheer = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const key = String((data && data.key) || "");
  const text = BUDDY_CHEERS[key];
  if (!text) throw _buddyErr("invalid-argument", "BAD_CHEER");
  const { day } = _trophyDay(new Date());
  const c = (p.cheers || {})[uid] || {};
  const n = c.day === day ? (c.n || 0) : 0;
  if (n >= BUDDY_CHEERS_PER_DAY) throw _buddyErr("resource-exhausted", "CHEER_LIMIT");
  const to = _otherOf(p, uid);
  await ref.update({
    [`cheers.${uid}`]: { day, n: n + 1 },
    lastCheer: { from: uid, key, at: FieldValue.serverTimestamp() },
    updatedAt: FieldValue.serverTimestamp(),
  });
  if (to && (p.muted || {})[to] !== true) {
    await _buddyNotice(db, to, `${_nameOf(p, uid)}`, text);
  }
  return { left: BUDDY_CHEERS_PER_DAY - n - 1 };
});

// ─── buddySettings: privacy, the goal, a pause ───────────────────────────────
exports.buddySettings = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyPairFor(db, data && data.pairId, uid);
  const f = { updatedAt: FieldValue.serverTimestamp() };
  for (const k of ["muted", "muteReminders", "hideProgress", "shareHistory", "shareWorkout"]) {
    if (typeof (data && data[k]) === "boolean") f[`${k}.${uid}`] = data[k];
  }
  if (data && data.shareWorkout === false) f[`shared.${uid}`] = FieldValue.delete();
  if (data && data.target != null && p.status === "active") {
    f.target = Math.max(1, Math.min(7, parseInt(data.target, 10) || p.target || 2));
  }
  // A pause for both: no reminders, no plan, nobody is told who asked.
  if (data && data.pauseDays != null && p.status === "active") {
    const n = parseInt(data.pauseDays, 10) || 0;
    if (n <= 0) f.pausedUntil = FieldValue.delete();
    else f.pausedUntil = buddyRules.addDays(_trophyDay(new Date()).day, Math.min(n, 28));
  }
  await ref.update(f);
  return { ok: true };
});

// ─── buddyCheckIn: «حاب تكملوا كرفقاء التزام؟» — private, both must say yes ─
exports.buddyCheckIn = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const ci = p.checkIn || {};
  if (ci.open !== true) throw _buddyErr("failed-precondition", "NO_QUESTION");
  const vote = (data && data.vote) === "yes" ? "yes" : "no";
  if (vote === "no") {
    // Ends quietly. Neither learns who said no: both see «انتهت الفترة».
    await ref.update({
      status: "ended",
      endedBy: "checkin",
      endedAt: FieldValue.serverTimestamp(),
      checkIn: FieldValue.delete(),
      "badge.on": false,
      updatedAt: FieldValue.serverTimestamp(),
    });
    if ((p.badge || {}).on === true) await _buddyBadgeOnProfiles(db, p, false);
    return { status: "ended" };
  }
  const votes = { ...(ci.votes || {}), [uid]: "yes" };
  const both = (p.members || []).every((m) => votes[m] === "yes");
  if (!both) {
    await ref.update({ [`checkIn.votes.${uid}`]: "yes", updatedAt: FieldValue.serverTimestamp() });
    return { status: "waiting" };
  }
  const f = {
    checkIn: FieldValue.delete(),
    lastCheckInAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  };
  // A one-off both want more of becomes a standing buddy — only if neither
  // already has one.
  if (ci.reason === "once") {
    for (const m of p.members || []) {
      const other = await _myOpenPairOfKind(db, m, "ongoing");
      if (other && other.id !== ref.id) {
        await ref.update({ [`checkIn.votes.${uid}`]: "yes", updatedAt: FieldValue.serverTimestamp() });
        throw _buddyErr("failed-precondition", m === uid ? "YOU_HAVE_ONE" : "THEY_HAVE_ONE");
      }
    }
    Object.assign(f, { kind: "ongoing", target: 2, plan: FieldValue.delete() });
  }
  await ref.update(f);
  const { day } = _trophyDay(new Date());
  for (const m of p.members || []) {
    await _buddyTellPlan(db, p, m, "🤝 مكمّلين سوا",
      ci.reason === "once"
        ? "صرتوا رفقاء التزام دائمين. اتفقوا على أيامكم."
        : "انتو التنين بدكم تكمّلوا. يلا!", day);
  }
  return { status: "continued" };
});

// ─── buddyBadge: «رفيق تمرين نشط», shown only if both want it ────────────────
exports.buddyBadge = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  if ((p.togetherTotal || 0) < buddyRules.BADGE_AT) throw _buddyErr("failed-precondition", "NOT_YET");
  const show = data && data.show === true;
  const votes = { ...((p.badge || {}).votes || {}), [uid]: show };
  const on = (p.members || []).every((m) => votes[m] === true);
  await ref.update({
    [`badge.votes.${uid}`]: show,
    "badge.on": on,
    updatedAt: FieldValue.serverTimestamp(),
  });
  if (on !== ((p.badge || {}).on === true)) await _buddyBadgeOnProfiles(db, p, on);
  return { on };
});

// ─── buddyEnd: end it, or block (no new invite either way) ───────────────────
exports.buddyEnd = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyPairFor(db, data && data.pairId, uid);
  const block = data && data.block === true;
  // Quietly: the other side sees «الربط انتهى» on the buddy screen — no
  // notification, nobody is embarrassed.
  await ref.update({
    status: block ? "blocked" : "ended",
    ...(block ? { blockedBy: uid } : {}),
    endedBy: uid,
    endedAt: FieldValue.serverTimestamp(),
    "badge.on": false,
    updatedAt: FieldValue.serverTimestamp(),
  });
  if ((p.badge || {}).on === true) await _buddyBadgeOnProfiles(db, p, false);
  return { status: block ? "blocked" : "ended", was: p.status };
});

// ─── buddyTick: the shared reminder, «كيف كان؟», and the periodic question ───
// Every 15 minutes. Two hours before an agreed session both are reminded
// (unless they muted reminders, answered already, or paused); an hour and a
// half after it, whoever has not said how it went is asked. Once a day (the
// 09:00 tick) the private «حاب تكملوا؟» opens for pairs 4 weeks on, an
// unanswered one-off question lapses, and old sessions are dropped.
exports.buddyTick = functions
  .runWith({ timeoutSeconds: 300, memory: "256MB" })
  .pubsub.schedule("every 15 minutes")
  .timeZone("Asia/Amman")
  .onRun(async () => {
    const db = getFirestore();
    const now = new Date();
    const amman = _ammanNow(now);
    const today = amman.dateKey;
    const daily = amman.minutes >= 9 * 60 && amman.minutes < 9 * 60 + 15;
    const snap = await db.collection("buddies").where("status", "==", "active").get();
    for (const doc of snap.docs) {
      const p = doc.data();
      const f = {};
      try {
        const paused = p.pausedUntil && p.pausedUntil >= today;
        const plan = p.plan || {};
        const start = buddyRules.minutesOf(plan.time);
        if (!paused && start != null && buddyRules.isSessionDay(plan, _kindOf(p), today)) {
          const s = (p.sessions || {})[today] || {};
          const status = buddyRules.sessionStatus(s, p.members);
          const due = buddyRules.dueNotices(start, amman.minutes);
          if (due.remind && s.remind !== true && status === "open") {
            f[`sessions.${today}.remind`] = true;
            for (const m of p.members || []) {
              if ((s.rsvp || {})[m]) continue;
              await _buddyTellPlan(db, p, m, `🤝 تمرينك مع ${_nameOf(p, _otherOf(p, m))} الساعة ${_buddyTime(plan.time)}`,
                "جاي اليوم؟ افتح وردّ: جاي، تأجيل، أو اعتذار.", today);
            }
          }
          if (due.ask && s.ask !== true && status === "open") {
            f[`sessions.${today}.ask`] = true;
            for (const m of p.members || []) {
              if ((s.out || {})[m]) continue;
              await _buddyTellPlan(db, p, m, "🤝 كيف كان تمرينكم؟",
                `أكّد: تمرّنا سوا، أو أجّلنا. ${_nameOf(p, _otherOf(p, m))} بيشوف بس جوابك.`, today);
            }
          }
        }
        if (daily) {
          const ci = p.checkIn || {};
          const since = (Date.now() - _tsToMs(ci.at || p.lastCheckInAt || p.startedAt)) / 86400000;
          if (ci.open !== true && _kindOf(p) === "ongoing" && since >= buddyRules.CHECKIN_EVERY_DAYS) {
            f.checkIn = { open: true, reason: "period", at: FieldValue.serverTimestamp(), votes: {} };
            for (const m of p.members || []) {
              await _buddyNotice(db, m, "💬 سؤال خاص",
                `حاب تكمّل مع ${_nameOf(p, _otherOf(p, m))} كرفقاء التزام؟ جوابك ما حدا بيشوفه.`);
            }
          } else if (ci.open === true && ci.reason === "once" && since >= 7) {
            // A one-off nobody wanted to extend: it simply ends.
            Object.assign(f, { status: "ended", endedBy: "checkin", endedAt: FieldValue.serverTimestamp(), checkIn: FieldValue.delete() });
          } else if (ci.open === true && ci.reason === "period" && since >= 14) {
            // Silence is not a no: the question closes and they carry on.
            Object.assign(f, { checkIn: FieldValue.delete(), lastCheckInAt: FieldValue.serverTimestamp() });
          }
          // Not in the same write as a sessions.{day} field — Firestore
          // refuses a map and a path inside it together; the next day prunes.
          const kept = buddyRules.prunedSessions(p.sessions, today);
          const touching = Object.keys(f).some((k) => k.startsWith("sessions."));
          if (!touching && Object.keys(kept).length !== Object.keys(p.sessions || {}).length) f.sessions = kept;
          if (p.pausedUntil && p.pausedUntil < today) f.pausedUntil = FieldValue.delete();
        }
        if (Object.keys(f).length) await doc.ref.update(f);
      } catch (e) {
        console.warn(`[buddyTick] ${doc.id}: ${e.message}`);
      }
    }
    return null;
  });

// ═══════════════════════════════════════════════════════════════════════════
// «طلب تجربة NEXUS» — a trial of the app, asked for from the person's own phone
// ═══════════════════════════════════════════════════════════════════════════
//
// There is no open sign-up: nobody gets an account by asking. The person
// proves their number with an SMS code (Firebase phone sign-in), fills in a
// short form, and a trialRequests/{id} document is created HERE — never by the
// client (firestore.rules: trialRequests is read-only to its owner). Only a
// super admin decides it (reviewTrialRequest); an approval is what creates the
// users/{uid} document, so until then the phone-only Auth account can reach
// nothing but its own request.
//
//   trialRequests/{id}   the request, its status and its audit history
//   trialPhones/{key}    how many requests this number has sent, ever
//   users/{uid}.trial    the running trial: status, days, features, dates
//
// The rules of it — statuses, transitions, limits, validation — live in
// trial_requests.js, with tests beside them.
const trialRules = require("./trial_requests");
// The modular Timestamp: TrialTs is not always defined
// when the app is initialised through firebase-admin/app (it was undefined on
// the emulator).
const { Timestamp: TrialTs } = require("firebase-admin/firestore");

function _trialHttps(e) {
  if (e instanceof functions.https.HttpsError) return e;
  if (e instanceof trialRules.TrialError) return new functions.https.HttpsError(e.code, e.message);
  console.error("[trial] unexpected", e);
  return new functions.https.HttpsError("internal", "صار خطأ، جرّب كمان مرة.");
}

/// One history line on a request: what it became, who did it, when.
/// A plain Timestamp, not serverTimestamp() — arrays cannot hold the sentinel.
function _trialHistory(status, by, byRole, note) {
  return {
    status,
    by: by || "system",
    byRole,
    at: TrialTs.now(),
    ...(note ? { note: String(note).slice(0, 300) } : {}),
  };
}

/// A push to someone who has no users/{uid} document yet — a requester before
/// approval. sendFcmToUser reads the token off the user document, which does
/// not exist for them, so the request carries the token it was sent with.
async function _pushToToken(token, title, body, data = {}) {
  if (!token) return "no_token";
  try {
    await admin.messaging().send({
      token,
      notification: { title, body },
      data: { type: "trial", route: "/trial_status", ...data },
      android: {
        priority: "high",
        notification: { channelId: "nexus_push_channel", sound: "default" },
      },
      apns: { headers: { "apns-priority": "10" }, payload: { aps: { sound: "default" } } },
    });
    return "sent";
  } catch (e) {
    console.warn(`[trial] push failed: ${e.code || e.message}`);
    return "failed";
  }
}

async function _trialCallerIsSuperAdmin(db, context) {
  if (context.auth && context.auth.token && context.auth.token.superAdmin === true) {
    return true;
  }
  const s = await db.collection("users").doc(context.auth.uid).get();
  return _isSuperAdminRole(s.exists ? s.data().role : "");
}

/// Does this number already belong to somebody with an account? Either an
/// Auth account that has a profile, or a profile that lists the number.
/// One person, one account: they sign in instead of asking for a trial.
async function _phoneHasAccount(db, phone, key, exceptUid) {
  try {
    const u = await admin.auth().getUserByPhoneNumber(phone);
    if (u.uid !== exceptUid) {
      const doc = await db.collection("users").doc(u.uid).get();
      if (doc.exists) return true;
    }
  } catch (e) {
    if (!e || e.code !== "auth/user-not-found") throw e;
  }
  const q = await db.collection("users").where("phoneKey", "==", key).limit(1).get();
  return !q.empty && q.docs[0].id !== exceptUid;
}

// ─── checkTrialPhone ─────────────────────────────────────────────────────────
// Asked BEFORE the SMS is sent, so a member's number is never signed in from
// the trial screen (their own home would open under it). Answers only:
// ok / account / limit / invalid — nothing about whose number it is.
exports.checkTrialPhone = functions
  .runWith({ timeoutSeconds: 15, memory: "256MB" })
  .https.onCall(async (data) => {
    const phone = normalizePhone(String((data && data.phone) || ""));
    const key = phoneKeyOf(phone);
    if (!/^\+\d{10,15}$/.test(phone) || !key) return { status: "invalid" };
    const db = getFirestore();
    if (await _phoneHasAccount(db, phone, key, null)) return { status: "account" };
    const [counter, open] = await Promise.all([
      db.collection("trialPhones").doc(key).get(),
      db.collection("trialRequests").where("phoneKey", "==", key)
        .where("status", "in", trialRules.OPEN_STATUSES).limit(1).get(),
    ]);
    // A request already open is not a refusal: after the code they see it.
    if (!open.empty) return { status: "ok" };
    const a = trialRules.checkPhoneAllowance(counter.exists ? counter.data() : null, []);
    return { status: a.ok ? "ok" : "limit" };
  });

// ─── submitTrialRequest ──────────────────────────────────────────────────────
// The form, from a phone-verified session. The number is the one on the
// caller's ID token — proven by the SMS code — never one sent in the call.
exports.submitTrialRequest = functions
  .runWith({ timeoutSeconds: 30, memory: "256MB" })
  .https.onCall(async (data, context) => {
    try {
      if (!context.auth) {
        throw new functions.https.HttpsError("unauthenticated", "تحقق من رقمك أولاً.");
      }
      const phone = normalizePhone(String(context.auth.token.phone_number || ""));
      const key = phoneKeyOf(phone);
      if (!key) {
        throw new functions.https.HttpsError("failed-precondition", "تحقق من رقمك أولاً.");
      }
      const uid = context.auth.uid;
      const form = trialRules.validateSubmission(data);
      const fcmToken = String((data && data.fcmToken) || "").slice(0, 4096) || null;
      const db = getFirestore();

      const userDoc = await db.collection("users").doc(uid).get();
      if (userDoc.exists || await _phoneHasAccount(db, phone, key, uid)) {
        throw new functions.https.HttpsError("already-exists",
          "هالرقم عنده حساب بـ NEXUS. سجّل دخولك بدل طلب تجربة.");
      }

      const counterRef = db.collection("trialPhones").doc(key);
      const reqRef = db.collection("trialRequests").doc();
      const result = await db.runTransaction(async (tx) => {
        const [counter, existing] = await Promise.all([
          tx.get(counterRef),
          tx.get(db.collection("trialRequests").where("phoneKey", "==", key)),
        ]);
        const allowance = trialRules.checkPhoneAllowance(
          counter.exists ? counter.data() : null,
          existing.docs.map((d) => ({ id: d.id, status: d.data().status })));
        if (!allowance.ok) {
          if (allowance.reason === "open") return { id: allowance.requestId, existing: true };
          throw new functions.https.HttpsError("resource-exhausted",
            "وصلت للحد الأقصى من طلبات التجربة لهذا الرقم. تواصل مع NEXUS.");
        }
        const now = FieldValue.serverTimestamp();
        tx.set(reqRef, {
          uid,
          phone,
          phoneKey: key,
          name: form.name,
          city: form.city,
          goal: form.goal,
          goalNote: form.goalNote,
          status: trialRules.STATUS.pending,
          fcmToken,
          createdAt: now,
          updatedAt: now,
          history: [_trialHistory(trialRules.STATUS.pending, uid, "requester")],
        });
        tx.set(counterRef, {
          count: FieldValue.increment(1),
          lastRequestId: reqRef.id,
          lastRequestAt: now,
          uid,
        }, { merge: true });
        return { id: reqRef.id, existing: false };
      });

      if (!result.existing) {
        await _notifySuperAdmins(`trial_${result.id}`, {
          title: `🧪 طلب تجربة جديد · ${form.name}`,
          body: [trialRules.GOALS[form.goal], form.city].filter(Boolean).join(" · "),
          type: "sa_trial",
          route: "/super_admin?open=trials",
          senderId: uid,
        }).catch((e) => console.warn("[trial] notify failed", e));
      }
      return { id: result.id, existing: result.existing };
    } catch (e) {
      throw _trialHttps(e);
    }
  });

// ─── answerTrialRequest ──────────────────────────────────────────────────────
// The requester's reply to «بحاجة لمعلومات». Back to the queue as pending.
exports.answerTrialRequest = functions
  .runWith({ timeoutSeconds: 30, memory: "256MB" })
  .https.onCall(async (data, context) => {
    try {
      if (!context.auth) throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
      const id = String((data && data.requestId) || "");
      if (!/^[A-Za-z0-9]{1,64}$/.test(id)) {
        throw new functions.https.HttpsError("invalid-argument", "requestId required.");
      }
      const answer = trialRules.cleanAnswer(data && data.answer);
      const db = getFirestore();
      const ref = db.collection("trialRequests").doc(id);
      const name = await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists || snap.data().uid !== context.auth.uid) {
          throw new functions.https.HttpsError("not-found", "الطلب مش موجود.");
        }
        const r = snap.data();
        if (!trialRules.canTransition(r.status, trialRules.STATUS.pending, "requester")) {
          throw new functions.https.HttpsError("failed-precondition", "الطلب مش بانتظار ردّك.");
        }
        const token = String((data && data.fcmToken) || "").slice(0, 4096);
        tx.update(ref, {
          status: trialRules.STATUS.pending,
          infoAnswer: answer,
          infoAnsweredAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
          ...(token ? { fcmToken: token } : {}),
          history: FieldValue.arrayUnion(
            _trialHistory(trialRules.STATUS.pending, context.auth.uid, "requester", answer)),
        });
        return r.name;
      });
      await _notifySuperAdmins(`trial_${id}_answer_${Date.now()}`, {
        title: `🧪 ردّ على طلب تجربة · ${name}`,
        body: answer.length > 140 ? `${answer.slice(0, 140)}…` : answer,
        type: "sa_trial",
        route: "/super_admin?open=trials",
        senderId: context.auth.uid,
      }).catch(() => {});
      return { ok: true };
    } catch (e) {
      throw _trialHttps(e);
    }
  });

// ─── reviewTrialRequest ──────────────────────────────────────────────────────
// Super admin only: approve (days, features, when the clock starts), reject
// (an optional reason) or ask for more information. Club owners and coaches
// cannot: a trial is NEXUS's to give, not a club's.
//
// Approving creates users/{uid} — a player with NO gymId, so isSameGym() can
// never be true for it and no club's members, plans or chats are readable —
// and records on the request who approved it, when, and for how long.
exports.reviewTrialRequest = functions
  .runWith({ timeoutSeconds: 30, memory: "256MB" })
  .https.onCall(async (data, context) => {
    try {
      if (!context.auth) throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
      const db = getFirestore();
      if (!(await _trialCallerIsSuperAdmin(db, context))) {
        throw new functions.https.HttpsError("permission-denied", "للسوبر أدمن فقط.");
      }
      const id = String((data && data.requestId) || "");
      if (!/^[A-Za-z0-9]{1,64}$/.test(id)) {
        throw new functions.https.HttpsError("invalid-argument", "requestId required.");
      }
      const d = trialRules.validateDecision(data);
      const adminUid = context.auth.uid;
      const adminSnap = await db.collection("users").doc(adminUid).get();
      const a = adminSnap.exists ? adminSnap.data() : {};
      const adminName = `${a.firstName || ""} ${a.lastName || ""}`.trim() || String(a.email || adminUid);

      const ref = db.collection("trialRequests").doc(id);
      const out = await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) throw new functions.https.HttpsError("not-found", "الطلب مش موجود.");
        const r = snap.data();
        const S = trialRules.STATUS;
        const reviewed = {
          reviewedBy: adminUid,
          reviewedByName: adminName,
          reviewedAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        };

        if (d.decision === "reject") {
          if (!trialRules.canTransition(r.status, S.rejected, "admin")) {
            throw new functions.https.HttpsError("failed-precondition", "تمت مراجعة الطلب مسبقاً.");
          }
          tx.update(ref, {
            ...reviewed,
            status: S.rejected,
            rejectReason: d.reason,
            history: FieldValue.arrayUnion(_trialHistory(S.rejected, adminUid, "admin", d.reason)),
          });
          return { r, status: S.rejected };
        }

        if (d.decision === "needs_info") {
          if (!trialRules.canTransition(r.status, S.needsInfo, "admin")) {
            throw new functions.https.HttpsError("failed-precondition", "تمت مراجعة الطلب مسبقاً.");
          }
          tx.update(ref, {
            ...reviewed,
            status: S.needsInfo,
            infoQuestion: d.question,
            infoRequestedAt: FieldValue.serverTimestamp(),
            infoAnswer: FieldValue.delete(),
            history: FieldValue.arrayUnion(_trialHistory(S.needsInfo, adminUid, "admin", d.question)),
          });
          return { r, status: S.needsInfo };
        }

        // Approve.
        const startNow = d.startMode === "on_approval";
        const target = startNow ? S.active : S.approved;
        if (!trialRules.canTransition(r.status, target, "admin")) {
          throw new functions.https.HttpsError("failed-precondition", "تمت مراجعة الطلب مسبقاً.");
        }
        const userRef = db.collection("users").doc(r.uid);
        const userSnap = await tx.get(userRef);
        if (userSnap.exists) {
          throw new functions.https.HttpsError("already-exists",
            "صاحب الطلب عنده حساب أصلاً — ما بننشئ حساب ثاني.");
        }
        const nowMs = Date.now();
        const Ts = TrialTs;
        const win = trialRules.trialWindow(nowMs, d.days);
        const activateBy = nowMs + trialRules.LIMITS.activationWindowDays * trialRules.DAY_MS;
        const subEndMs = startNow ? win.endMs : trialRules.provisionalEnd(nowMs, d.days);
        const decision = {
          by: adminUid,
          byName: adminName,
          at: Ts.fromMillis(nowMs),
          days: d.days,
          features: d.features,
          startMode: d.startMode,
          ...(d.note ? { note: d.note } : {}),
        };
        const { firstName, lastName } = trialRules.splitName(r.name);
        const pro = {};
        for (const f of trialRules.PRO_FEATURES) if (d.features.includes(f)) pro[f] = true;

        tx.set(userRef, {
          uid: r.uid,
          role: "player",
          accountType: "trial",
          firstName,
          lastName,
          phone: r.phone,
          email: "",
          ...(r.city ? { city: r.city } : {}),
          trainingGoal: r.goal,
          isActive: true,
          ...(r.fcmToken ? { fcmToken: r.fcmToken } : {}),
          ...pro,
          // The rules' accountUsable() reads this: the server is what ends a
          // trial, whatever the app does. Until the trial is opened it is the
          // outer limit (activation window + days); startMyTrial tightens it.
          subscriptionEnd: Ts.fromMillis(subEndMs),
          trial: {
            requestId: id,
            status: target,
            days: d.days,
            features: d.features,
            startMode: d.startMode,
            approvedAt: Ts.fromMillis(nowMs),
            approvedBy: adminUid,
            ...(startNow
              ? { startedAt: Ts.fromMillis(win.startMs), endsAt: Ts.fromMillis(win.endMs) }
              : { activateBy: Ts.fromMillis(activateBy) }),
            remindersSent: [],
          },
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
          registeredBy: adminUid,
        });
        tx.update(ref, {
          ...reviewed,
          status: target,
          decision,
          ...(startNow
            ? { trialStartedAt: Ts.fromMillis(win.startMs), trialEndsAt: Ts.fromMillis(win.endMs) }
            : {}),
          history: FieldValue.arrayUnion(_trialHistory(S.approved, adminUid, "admin",
            `${d.days} يوم · ${d.features.join(", ")}`)),
        });
        return { r, status: target };
      });

      const r = out.r;
      const S = trialRules.STATUS;
      if (out.status === S.approved || out.status === S.active) {
        // The user document exists now, so the ordinary path delivers it:
        // onNotificationCreated pushes it to the token copied onto it.
        await db.collection("users").doc(r.uid).collection("notifications")
          .doc(`trial_approved_${id}`).set({
            title: "تمت الموافقة على تجربتك 🎉",
            body: "ادخل الآن وابدأ تجربتك في NEXUS. ستجد تاريخ انتهاء التجربة في ملفك الشخصي.",
            type: "trial",
            route: "/dashboard",
            read: false,
            createdAt: FieldValue.serverTimestamp(),
          });
      } else if (out.status === S.needsInfo) {
        await _pushToToken(r.fcmToken, "طلبك بحاجة لمعلومات إضافية",
          d.question.length > 140 ? `${d.question.slice(0, 140)}…` : d.question);
      } else if (out.status === S.rejected) {
        await _pushToToken(r.fcmToken, "تحديث على طلب تجربتك",
          "راجعنا طلبك. افتح التطبيق لتشوف التفاصيل.");
      }
      console.log(`[trial] ${id} → ${out.status} by ${adminUid}`);
      return { status: out.status };
    } catch (e) {
      throw _trialHttps(e);
    }
  });

// ─── startMyTrial ────────────────────────────────────────────────────────────
// The first sign-in after an approval starts the clock (startMode
// first_login). Called by the app; the dates are the server's. Calling it
// again once started changes nothing.
exports.startMyTrial = functions
  .runWith({ timeoutSeconds: 15, memory: "256MB" })
  .https.onCall(async (_data, context) => {
    try {
      if (!context.auth) throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
      const db = getFirestore();
      const userRef = db.collection("users").doc(context.auth.uid);
      return await db.runTransaction(async (tx) => {
        const snap = await tx.get(userRef);
        const u = snap.exists ? snap.data() : null;
        const t = u && u.accountType === "trial" ? u.trial : null;
        if (!t) throw new functions.https.HttpsError("failed-precondition", "ما في تجربة على هالحساب.");
        const S = trialRules.STATUS;
        if (t.status === S.active) {
          return { status: t.status, endsAt: t.endsAt ? t.endsAt.toMillis() : null };
        }
        if (!trialRules.canTransition(t.status, S.active, "requester")) {
          return { status: t.status };
        }
        if (t.activateBy && Date.now() >= t.activateBy.toMillis()) {
          return { status: t.status }; // the daily job expires it
        }
        const win = trialRules.trialWindow(Date.now(), Number(t.days) || trialRules.LIMITS.defaultDays);
        const Ts = TrialTs;
        tx.update(userRef, {
          "trial.status": S.active,
          "trial.startedAt": Ts.fromMillis(win.startMs),
          "trial.endsAt": Ts.fromMillis(win.endMs),
          "trial.activateBy": FieldValue.delete(),
          subscriptionEnd: Ts.fromMillis(win.endMs),
          updatedAt: FieldValue.serverTimestamp(),
        });
        if (t.requestId) {
          tx.update(db.collection("trialRequests").doc(t.requestId), {
            status: S.active,
            trialStartedAt: Ts.fromMillis(win.startMs),
            trialEndsAt: Ts.fromMillis(win.endMs),
            updatedAt: FieldValue.serverTimestamp(),
            history: FieldValue.arrayUnion(_trialHistory(S.active, context.auth.uid, "requester")),
          });
        }
        return { status: S.active, endsAt: win.endMs };
      });
    } catch (e) {
      throw _trialHttps(e);
    }
  });

/// Ends a trial: its status, the PRO switches it had turned on, its request.
/// The account and everything in it stay — no second account, no deletion.
function _trialExpireWrites(db, batch, doc, why) {
  const u = doc.data();
  const t = u.trial || {};
  const S = trialRules.STATUS;
  const updates = {
    "trial.status": S.expired,
    "trial.expiredAt": FieldValue.serverTimestamp(),
    "trial.expiredWhy": why,
    updatedAt: FieldValue.serverTimestamp(),
  };
  for (const f of trialRules.PRO_FEATURES) {
    if ((t.features || []).includes(f)) updates[f] = false;
  }
  // Never started: its outer limit may still be weeks away — close it now.
  if (why === "never_started") updates.subscriptionEnd = TrialTs.now();
  batch.update(doc.ref, updates);
  if (t.requestId) {
    batch.update(db.collection("trialRequests").doc(t.requestId), {
      status: S.expired,
      updatedAt: FieldValue.serverTimestamp(),
      history: FieldValue.arrayUnion(_trialHistory(S.expired, "system", "system", why)),
    });
  }
  batch.set(doc.ref.collection("notifications").doc(`trial_expired_${t.requestId || doc.id}`), {
    title: "انتهت تجربتك في NEXUS",
    body: "حسابك وبياناتك محفوظة. تواصل مع NEXUS أو انضم لنادٍ لتكمل بنفس الحساب.",
    type: "trial",
    route: "/dashboard",
    read: false,
    createdAt: FieldValue.serverTimestamp(),
  });
}

// ─── trialMaintenance ────────────────────────────────────────────────────────
// Daily: a reminder before a trial ends (two days before, and on the day),
// and the end itself. An approved trial never opened stops waiting after the
// activation window.
exports.trialMaintenance = functions
  .runWith({ timeoutSeconds: 300, memory: "256MB" })
  .pubsub.schedule("0 9 * * *")
  .timeZone("Asia/Amman")
  .onRun(async () => {
    const db = getFirestore();
    const nowMs = Date.now();
    const snap = await db.collection("users")
      .where("accountType", "==", "trial")
      .where("trial.status", "in", [trialRules.STATUS.approved, trialRules.STATUS.active])
      .get();
    let batch = db.batch();
    let ops = 0;
    let expired = 0;
    let reminded = 0;
    const flush = async () => {
      if (ops > 0) { await batch.commit(); batch = db.batch(); ops = 0; }
    };
    for (const doc of snap.docs) {
      const t = doc.data().trial || {};
      const act = trialRules.maintenanceAction({
        status: t.status,
        endsAtMs: t.endsAt && t.endsAt.toMillis ? t.endsAt.toMillis() : null,
        activateByMs: t.activateBy && t.activateBy.toMillis ? t.activateBy.toMillis() : null,
        remindersSent: t.remindersSent || [],
      }, nowMs);
      if (!act) continue;
      if (act.kind === "expire") {
        _trialExpireWrites(db, batch, doc, act.why);
        ops += 3;
        expired++;
      } else {
        const msg = trialRules.reminderText(act.daysLeft);
        batch.set(doc.ref.collection("notifications").doc(`trial_reminder_${act.daysLeft}_${t.requestId || ""}`), {
          ...msg,
          type: "trial",
          route: "/profile",
          read: false,
          createdAt: FieldValue.serverTimestamp(),
        });
        batch.update(doc.ref, { "trial.remindersSent": FieldValue.arrayUnion(act.daysLeft) });
        ops += 2;
        reminded++;
      }
      if (ops >= 400) await flush();
    }
    await flush();
    console.log(`[trialMaintenance] expired=${expired} reminded=${reminded}`);
    return null;
  });

// ─── onTrialAccountJoinedGym ─────────────────────────────────────────────────
// «أصبح عضوًا»: a club linked the trial account to a membership (for example
// the super admin's «نقل لنادي», superAdminTransferPlayer). Same account, same
// data; the trial's own PRO switches go, the club's subscription takes over.
exports.onTrialAccountJoinedGym = functions.firestore
  .document("users/{uid}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    if (after.accountType !== "trial") return null;
    const hadGym = String(before.gymId || "").trim() !== "";
    const hasGym = String(after.gymId || "").trim() !== "";
    if (hadGym || !hasGym) return null;
    const db = getFirestore();
    const t = after.trial || {};
    const S = trialRules.STATUS;
    const updates = {
      accountType: "member",
      "trial.status": S.member,
      "trial.memberAt": FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };
    for (const f of trialRules.PRO_FEATURES) {
      if ((t.features || []).includes(f)) updates[f] = false;
    }
    const batch = db.batch();
    batch.update(change.after.ref, updates);
    if (t.requestId) {
      batch.update(db.collection("trialRequests").doc(t.requestId), {
        status: S.member,
        memberGymId: after.gymId,
        updatedAt: FieldValue.serverTimestamp(),
        history: FieldValue.arrayUnion(_trialHistory(S.member, "system", "system", after.gymId)),
      });
    }
    await batch.commit();
    console.log(`[trial] ${context.params.uid} became a member of ${after.gymId}`);
    return null;
  });

// ═════════════════════════════════════════════════════════════════════════════
// Super admin oversight: the audit log and the account controls that need the
// Admin SDK. See admin_audit.js for what is logged and how the actor is known.
// ═════════════════════════════════════════════════════════════════════════════
const audit = require("./admin_audit");

async function _assertSuperAdmin(db, context) {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  const me = await db.collection("users").doc(context.auth.uid).get();
  if (!me.exists || !_isSuperAdminRole(me.data().role)) {
    throw new functions.https.HttpsError("permission-denied", "Super admin only.");
  }
  return me.data();
}

// Names for the actor, cached per instance: the same few staff make most of
// the changes, and each lookup is a read.
const _actorCache = new Map();
async function _actorInfo(db, uid) {
  if (!uid) return { actorName: "", actorRole: "system" };
  const hit = _actorCache.get(uid);
  if (hit && Date.now() - hit.at < 10 * 60 * 1000) return hit.info;
  let info = { actorName: "", actorRole: "" };
  try {
    const s = await db.collection("users").doc(uid).get();
    if (s.exists) {
      const d = s.data();
      info = { actorName: audit.userLabel(d), actorRole: String(d.role || "") };
    }
  } catch (_) {}
  _actorCache.set(uid, { at: Date.now(), info });
  return info;
}

async function _writeAudit(db, entry) {
  const actor = await _actorInfo(db, entry.actorUid);
  await db.collection("adminAuditLog").add({
    ...entry,
    actorUid: entry.actorUid || null,
    actorName: actor.actorName,
    actorRole: entry.actorUid ? actor.actorRole : "system",
    source: "server",
    at: FieldValue.serverTimestamp(),
  });
}

exports.auditUserChanges = functions.firestore
  .document("users/{uid}")
  .onWrite(async (change, context) => {
    const before = change.before.exists ? change.before.data() : null;
    const after = change.after.exists ? change.after.data() : null;
    const changes = audit.diffFields(before, after, audit.USER_FIELDS);
    // A new account and a removed one are always worth a line; otherwise only
    // a change to a tracked field is.
    if (before && after && changes.length === 0) return null;
    const db = getFirestore();
    const d = after || before || {};
    await _writeAudit(db, {
      action: audit.userAction(before, after, changes),
      targetType: "user",
      targetId: context.params.uid,
      targetLabel: audit.userLabel(d),
      targetRole: String(d.role || ""),
      gymId: String(d.gymId || (before && before.gymId) || ""),
      actorUid: audit.resolveActor(before, after),
      changes: changes.slice(0, 40),
    });
    return null;
  });

exports.auditGymChanges = functions.firestore
  .document("gyms/{gymId}")
  .onWrite(async (change, context) => {
    const before = change.before.exists ? change.before.data() : null;
    const after = change.after.exists ? change.after.data() : null;
    const changes = audit.diffFields(before, after, audit.GYM_FIELDS);
    if (before && after && changes.length === 0) return null;
    const db = getFirestore();
    const d = after || before || {};
    await _writeAudit(db, {
      action: audit.gymAction(before, after, changes),
      targetType: "gym",
      targetId: context.params.gymId,
      targetLabel: String(d.name || d.gymName || context.params.gymId),
      gymId: context.params.gymId,
      actorUid: audit.resolveActor(before, after),
      changes,
    });
    return null;
  });

// Payments carry `registeredBy` themselves; a deleted one is logged with
// what it was, since the record itself is gone.
exports.auditPaymentChanges = functions.firestore
  .document("users/{uid}/payments/{paymentId}")
  .onWrite(async (change, context) => {
    const before = change.before.exists ? change.before.data() : null;
    const after = change.after.exists ? change.after.data() : null;
    const fields = ["amount", "planName", "paymentMethod", "totalAmount",
      "amountRemaining", "startDate", "endDate"];
    const changes = audit.diffFields(before, after, fields);
    if (before && after && changes.length === 0) return null;
    const db = getFirestore();
    const d = after || before || {};
    const action = !before ? "payment.create" : !after ? "payment.delete" : "payment.update";
    let label = String(d.playerName || "");
    if (!label) {
      const u = await db.collection("users").doc(context.params.uid).get();
      label = u.exists ? audit.userLabel(u.data()) : "";
    }
    await _writeAudit(db, {
      action,
      targetType: "user",
      targetId: context.params.uid,
      targetLabel: label,
      gymId: String(d.gymId || ""),
      // Who registered it; on a delete, nobody stamps — the log says so.
      actorUid: action === "payment.create" ? String(d.registeredBy || "") || null : null,
      changes,
      paymentId: context.params.paymentId,
    });
    return null;
  });

// Signs a person out of every phone now: the refresh tokens are revoked (no
// new ID token after the current one, at most an hour), and forceSignOutAt
// tells the open app to sign out at once (app_router.dart).
exports.superAdminForceSignOut = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    const db = getFirestore();
    await _assertSuperAdmin(db, context);
    const uid = String((data && data.uid) || "").trim();
    if (!uid) throw new functions.https.HttpsError("invalid-argument", "uid required.");
    if (uid === context.auth.uid) {
      throw new functions.https.HttpsError("failed-precondition", "ما بتقدر تطلّع حسابك إنت من هون.");
    }
    try {
      await getAuth().revokeRefreshTokens(uid);
    } catch (e) {
      if (e.code !== "auth/user-not-found") throw e;
    }
    await db.collection("users").doc(uid).set({
      forceSignOutAt: FieldValue.serverTimestamp(),
      lastEditedBy: context.auth.uid,
      lastEditedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    return { ok: true };
  });

// A new sign-in email for an account: Auth, the profile, the gym's invite
// list (memberEmails is keyed by email), the owner's private record and the
// phone-recovery entry, so every place that finds the account by email
// still does.
exports.superAdminChangeEmail = functions
  .runWith({ timeoutSeconds: 60 })
  .https.onCall(async (data, context) => {
    const db = getFirestore();
    await _assertSuperAdmin(db, context);
    const uid = String((data && data.uid) || "").trim();
    const email = String((data && data.email) || "").trim().toLowerCase();
    if (!uid) throw new functions.https.HttpsError("invalid-argument", "uid required.");
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      throw new functions.https.HttpsError("invalid-argument", "الإيميل مش صحيح.");
    }
    const ref = db.collection("users").doc(uid);
    const snap = await ref.get();
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "الحساب مش موجود.");
    const u = snap.data();
    if (_isSuperAdminRole(u.role) && uid !== context.auth.uid) {
      throw new functions.https.HttpsError("failed-precondition", "ما بيتغيّر إيميل سوبر أدمن ثاني من هون.");
    }
    const old = String(u.email || "").trim().toLowerCase();
    if (old === email) return { ok: true, unchanged: true };
    try {
      const other = await getAuth().getUserByEmail(email);
      if (other.uid !== uid) {
        throw new functions.https.HttpsError("already-exists", "الإيميل مستعمل بحساب ثاني.");
      }
    } catch (e) {
      if (e instanceof functions.https.HttpsError) throw e;
      if (e.code !== "auth/user-not-found") throw e;
    }
    await getAuth().updateUser(uid, { email, emailVerified: true });

    const batch = db.batch();
    batch.set(ref, {
      email,
      emailVerified: true,
      lastEditedBy: context.auth.uid,
      lastEditedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    const gymId = String(u.gymId || "").trim();
    if (gymId && old) {
      const gymRef = db.collection("gyms").doc(gymId);
      const inv = await gymRef.collection("memberEmails").doc(old).get();
      if (inv.exists) {
        batch.set(gymRef.collection("memberEmails").doc(email), inv.data());
        batch.delete(inv.ref);
      }
      const gym = await gymRef.get();
      if (gym.exists && gym.data().ownerId === uid) {
        batch.set(gymRef.collection("private").doc("owner"), { ownerEmail: email }, { merge: true });
      }
    }
    const rec = await db.collection("accountRecovery").where("uid", "==", uid).get();
    for (const d of rec.docs) batch.set(d.ref, { email, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    await batch.commit();
    return { ok: true };
  });

// The login lock (5 wrong passwords → 15 minutes) for one account: read it,
// or lift it. /loginAttempts is closed to every client.
exports.superAdminLoginLock = functions
  .runWith({ timeoutSeconds: 15 })
  .https.onCall(async (data, context) => {
    const db = getFirestore();
    await _assertSuperAdmin(db, context);
    const email = normalizeEmailKey(data && data.email);
    if (!email) throw new functions.https.HttpsError("invalid-argument", "Missing email");
    const ref = db.collection("loginAttempts").doc(email);
    if (data && data.clear === true) {
      await ref.set({ count: 0, lockedUntil: null, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    }
    const s = await ref.get();
    const d = s.exists ? s.data() : {};
    const lockedUntilMs = d.lockedUntil ? d.lockedUntil.toMillis() : 0;
    let lastSignInMs = null;
    try {
      const au = await getAuth().getUserByEmail(email);
      lastSignInMs = au.metadata.lastSignInTime ? Date.parse(au.metadata.lastSignInTime) : null;
    } catch (_) {}
    return {
      failedAttempts: d.count || 0,
      locked: lockedUntilMs > Date.now(),
      lockedUntilMs: lockedUntilMs || null,
      lastSignInMs,
    };
  });

// AI usage per person (geminiRateLimits is closed to clients), with the
// person's name, role and gym joined in for the screen.
exports.superAdminAiUsage = functions
  .runWith({ timeoutSeconds: 60, memory: "512MB" })
  .https.onCall(async (data, context) => {
    const db = getFirestore();
    await _assertSuperAdmin(db, context);
    const month = new Date().toISOString().slice(0, 7);
    const snap = await db.collection("geminiRateLimits").get();
    const rows = snap.docs.map((d) => {
      const x = d.data();
      const sameMonth = x.month === month;
      return {
        uid: d.id,
        totalCalls: x.totalCalls || 0,
        monthCalls: sameMonth ? (x.monthCalls || 0) : 0,
        byKind: sameMonth ? (x.byKind || {}) : {},
        lastCallMs: x.lastCallAt ? x.lastCallAt.toMillis()
          : (x.updatedAt ? x.updatedAt.toMillis() : null),
      };
    });
    const refs = rows.map((r) => db.collection("users").doc(r.uid));
    for (let i = 0; i < refs.length; i += 300) {
      const docs = refs.length ? await db.getAll(...refs.slice(i, i + 300)) : [];
      docs.forEach((s, j) => {
        const r = rows[i + j];
        const u = s.exists ? s.data() : {};
        r.name = audit.userLabel(u);
        r.role = String(u.role || "");
        r.gymId = String(u.gymId || "");
        r.aiDisabled = u.aiDisabled === true;
      });
    }
    rows.sort((a, b) => b.monthCalls - a.monthCalls || b.totalCalls - a.totalCalls);
    return { month, rows };
  });
