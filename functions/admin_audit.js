// Pure helpers for the super admin's audit log (adminAuditLog). No Firestore
// here, so the rules for "what counts as a change" and "who made it" can be
// tested on their own (admin_audit.test.js).
//
// Who made a change: Firestore triggers in this SDK carry no auth context, so
// every staff write path stamps `lastEditedBy` (its own uid, enforced by
// firestore.rules) and `lastEditedAt` (a server timestamp) next to the fields
// it changes. A write that moved `lastEditedAt` was made by `lastEditedBy`; a
// write that did not was made by something that does not stamp — a Cloud
// Function, a script, or the person themselves.

// Fields on users/{uid} worth an audit entry. Everything else on the document
// (streaks, cached stats, tokens, timestamps) changes constantly and says
// nothing about what staff did to the account.
const USER_FIELDS = [
  "role", "isActive", "gymId", "assignedCoachUid", "assignedCoachName",
  "isFrozen", "freezeDays", "freezeReason",
  "subscriptionPlan", "subscriptionStart", "subscriptionEnd",
  "totalAmount", "amountPaid", "amountRemaining", "paymentMethod",
  "proFoodScan", "proFormCheck", "proAiCoachPlan", "adsDisabled",
  "exerciseReviewer", "communityBanned", "aiDisabled", "forceSignOutAt",
  "email", "phone", "firstName", "lastName",
  "deleted", "isDeleted", "boundDeviceId",
];

const GYM_FIELDS = [
  "name", "gymName", "city", "gymCity", "phone", "address",
  "gymCode", "ownerId", "isActive", "archived",
  "commissionPercent", "adsDisabled", "proFoodScan", "proFormCheck",
  "proAiCoachPlan", "maxPlayers", "maxCoaches", "plan",
];

function _plain(v) {
  if (v === undefined) return null;
  if (v === null) return null;
  // Firestore Timestamp (admin SDK) or anything with toDate().
  if (v && typeof v.toDate === "function") {
    try { return v.toDate().toISOString(); } catch (_) { return String(v); }
  }
  if (v instanceof Date) return v.toISOString();
  if (Array.isArray(v)) return v.map(_plain);
  if (typeof v === "object") {
    const o = {};
    for (const k of Object.keys(v).sort()) o[k] = _plain(v[k]);
    return o;
  }
  return v;
}

function _same(a, b) {
  return JSON.stringify(_plain(a)) === JSON.stringify(_plain(b));
}

/// [{field, before, after}] for each of [fields] that differs.
function diffFields(before, after, fields) {
  const b = before || {};
  const a = after || {};
  const out = [];
  for (const f of fields) {
    if (!_same(b[f], a[f])) {
      out.push({ field: f, before: _plain(b[f]), after: _plain(a[f]) });
    }
  }
  return out;
}

/// The uid that made this write, or null when it was not a stamped staff
/// write (see the header).
function resolveActor(before, after) {
  const a = after || {};
  const b = before || {};
  if (!a.lastEditedBy) return null;
  if (_same(a.lastEditedAt, b.lastEditedAt)) return null;
  return String(a.lastEditedBy);
}

/// What kind of change a users/{uid} write was, for the log's label.
function userAction(before, after, changes) {
  if (!before) return "user.create";
  if (!after) return "user.delete";
  const f = new Set(changes.map((c) => c.field));
  if (f.has("deleted") || f.has("isDeleted")) return "user.delete";
  if (f.has("role")) return "user.role";
  if (f.has("gymId")) return "user.transfer";
  if (f.has("isActive")) return after.isActive === false ? "user.suspend" : "user.activate";
  if (f.has("isFrozen")) return after.isFrozen ? "user.freeze" : "user.unfreeze";
  if (f.has("subscriptionEnd") || f.has("subscriptionPlan") || f.has("amountPaid") ||
      f.has("totalAmount")) return "user.subscription";
  if (f.has("assignedCoachUid")) return "user.coach";
  if (f.has("forceSignOutAt")) return "user.signout";
  if (["proFoodScan", "proFormCheck", "proAiCoachPlan", "adsDisabled",
    "exerciseReviewer", "communityBanned", "aiDisabled"].some((k) => f.has(k))) {
    return "user.features";
  }
  return "user.update";
}

function gymAction(before, after, changes) {
  if (!before) return "gym.create";
  if (!after) return "gym.delete";
  const f = new Set(changes.map((c) => c.field));
  if (f.has("archived")) return after.archived ? "gym.archive" : "gym.unarchive";
  if (f.has("isActive")) return after.isActive === false ? "gym.suspend" : "gym.activate";
  if (f.has("ownerId")) return "gym.owner";
  if (f.has("gymCode")) return "gym.code";
  return "gym.update";
}

function userLabel(u) {
  const d = u || {};
  const n = `${d.firstName || ""} ${d.lastName || ""}`.trim();
  return n || d.email || d.phone || "";
}

module.exports = {
  USER_FIELDS,
  GYM_FIELDS,
  diffFields,
  resolveActor,
  userAction,
  gymAction,
  userLabel,
};
