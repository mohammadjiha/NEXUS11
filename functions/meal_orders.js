// Cloud Functions: meal orders. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const {
  _ammanNow,
  _dayKeyDaysAgo,
  _notifySuperAdmins,
} = require("./shared");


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

function _hhmm(v) {
  const m = /^(\d{1,2}):(\d{2})$/.exec(String(v || "").trim());
  return m ? Number(m[1]) * 60 + Number(m[2]) : null;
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

  // Every id is one plain path segment. A '/' in one used to make the
  // lookup throw, and the order through on the error.
  const SAFE_ID = /^[A-Za-z0-9_-]{1,128}$/;
  const offerId = String(o.offerId || "");
  if (offerId && !SAFE_ID.test(offerId)) return { ok: false, reason: "invalid" };
  let offerPrice = null;
  if (offerId) {
    const of = await db.collection("vendorOffers").doc(offerId).get();
    if (!of.exists) return { ok: false, reason: "offer_over" };
    offerPrice = Number(of.data().price || 0);
  }

  const ids = [...new Set(lines.map((l) => String((l && l.productId) || "")))];
  if (ids.some((id) => !SAFE_ID.test(id))) return { ok: false, reason: "invalid" };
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
exports.onMealOrderCreated = functions.firestore
  .document("mealOrders/{orderId}")
  .onCreate(async (snap, context) => {
    const o = snap.data() || {};
    if (!o.vendorId || o.status !== "placed") return null;

    const db = getFirestore();
    const admit = await _admitMealOrder(db, snap.ref, o).catch(async (e) => {
      // Fail closed. Letting an order through when its checks threw meant
      // an order the server never priced (or a closed kitchen's) reached the
      // kitchen as if admitted. The player is told and can order again.
      console.error("[onMealOrderCreated] admit failed — refusing the order", e);
      try {
        await snap.ref.update({
          status: "cancelled",
          cancelReason: "invalid",
          updatedAt: FieldValue.serverTimestamp(),
        });
      } catch (e2) {
        console.error("[onMealOrderCreated] could not cancel the order", e2);
      }
      return { ok: false, reason: "invalid" };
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

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    _hhmm,
    _priceMealOrder,
    _admitMealOrder,
    _REFUSE_AR,
  },
});
