// Cloud Functions: support. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const {
  _notifySuperAdmins,
} = require("./shared");


// ─── Tell the super admins about new feedback and new content reports ────────
//
// Both inboxes existed but nothing announced a new entry: the super admin only
// saw a problem by happening to open the screen. Each new entry now lands in
// every super admin's notifications (→ push via onNotificationCreated).
const _FEEDBACK_LABELS = {
  bug: "مشكلة", idea: "اقتراح", support: "دعم فني",
  app_issue: "خلل بالتطبيق", sponsor: "رعاية",
};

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

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    _FEEDBACK_LABELS,
  },
});
