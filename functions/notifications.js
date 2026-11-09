// Cloud Functions: notifications. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const {
  sendFcmToUser,
} = require("./shared");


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

// The headline and text a notification is pushed with, or null when it has
// neither. A notification with only a title, or only a text, is still sent:
// what it has becomes the headline, and _pushText (shared.js) shows it as
// the message.
function _pushFor(n) {
  const type = n && n.type;
  const title = n && typeof n.title === "string" ? n.title.trim() : "";
  const body = n && typeof n.body === "string" ? n.body.trim() : "";
  if (!title && !body) return null;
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
  const headline = title || body;
  const startsWithEmoji = /^\p{Extended_Pictographic}/u.test(headline);
  return {
    title: startsWithEmoji ? headline : `${emoji} ${headline}`,
    body: title ? body : "",
  };
}

// ─── onNotificationCreated ────────────────────────────────────────────────────
// Fires whenever a coach/admin writes a notification doc to users/{uid}/notifications.
// Sends the FCM push to the recipient's device.
exports.onNotificationCreated = functions.firestore
  .document("users/{userId}/notifications/{notifId}")
  .onCreate(async (snap, context) => {
    const { userId } = context.params;
    const n = snap.data();
    const { type, route } = n;
    const push = _pushFor(n);
    // Nothing to show at all. Said on the notification, like every other
    // outcome, so the sender is not left waiting for an answer.
    if (!push) {
      await snap.ref
        .update({ push: { status: "empty", at: FieldValue.serverTimestamp() } })
        .catch(() => {});
      return null;
    }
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
    const status = await sendFcmToUser(userId, push.title, push.body, {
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

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    topRecords,
    _linkIds,
    _pushFor,
  },
});
