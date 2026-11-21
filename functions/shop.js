// Cloud Functions: shop. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const {
  JOD_TO_USD,
  _isSuperAdminRole,
  getStripe,
} = require("./shared");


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
    // The PaymentIntent id IS the order id, and the check happens inside
    // the transaction: two verify calls racing for one payment can no
    // longer both pass the lookup above and write two orders (and take the
    // stock twice). The second one finds the first one's order and stops.
    if (!/^[A-Za-z0-9_]{1,200}$/.test(String(paymentIntentId))) {
      throw new functions.https.HttpsError("invalid-argument", "Bad paymentIntentId");
    }
    const orderRef = db.collection("shopOrders").doc(String(paymentIntentId));

    const already = await db.runTransaction(async (tx) => {
      if ((await tx.get(orderRef)).exists) return true;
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
        tx.create(orderRef, { ...orderData, stockIssue: true });
        return false;
      }

      tx.update(productRef, {
        stock: FieldValue.increment(-quantity),
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.create(orderRef, orderData);
      return false;
    });

    return already
      ? { verified: true, orderId: orderRef.id, alreadyProcessed: true }
      : { verified: true, orderId: orderRef.id };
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

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    _cancelOrderAndRefund,
  },
});
