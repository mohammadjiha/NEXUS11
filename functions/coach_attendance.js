// Cloud Functions: coach attendance. Loaded by index.js.
//
// A coach checks in (inside the gym's circle) and out from the app; the record
// is gyms/{gymId}/coachAttendance/{coachUid}_{yyyy-MM-dd}, with SERVER times
// (see firestore.rules). This tells the gym's owner and admins, each time, so
// the attendance reaches them without opening the screen. The notification
// document fires onNotificationCreated, which sends the push.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
require("./shared");

const LATE_GRACE_MIN = 10;
const MANAGER_ROLES = ["owner", "admin", "gym_admin"];

function _pad(n) {
  return String(n).padStart(2, "0");
}

/// "9:05 ص" for a Date, shifted by the coach phone's UTC offset (minutes).
function _clock(date, tzOffset) {
  const off = Number.isFinite(Number(tzOffset)) ? Number(tzOffset) : 180;
  const local = new Date(date.getTime() + off * 60000);
  const h = local.getUTCHours();
  const m = local.getUTCMinutes();
  const h12 = h % 12 === 0 ? 12 : h % 12;
  return `${h12}:${_pad(m)} ${h < 12 ? "ص" : "م"}`;
}

/// Minutes from the shift's start ("HH:mm" on dateKey, local) to [date].
function _minutesFromShift(date, dateKey, hhmm, tzOffset) {
  if (typeof hhmm !== "string" || !/^\d{1,2}:\d{2}$/.test(hhmm)) return null;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(String(dateKey || ""))) return null;
  const off = Number.isFinite(Number(tzOffset)) ? Number(tzOffset) : 180;
  const [y, mo, d] = dateKey.split("-").map(Number);
  const [h, mi] = hhmm.split(":").map(Number);
  const startUtc = Date.UTC(y, mo - 1, d, h, mi) - off * 60000;
  return Math.round((date.getTime() - startUtc) / 60000);
}

/// What the owner is told, or null when nothing changed worth telling.
function _messageFor(before, after) {
  const name = String(after.coachName || "").trim() || "مدرب";
  const tz = after.tzOffset;
  const inAt = after.checkInAt && after.checkInAt.toDate ? after.checkInAt.toDate() : null;
  const outAt = after.checkOutAt && after.checkOutAt.toDate ? after.checkOutAt.toDate() : null;
  const hadOut = !!(before && before.checkOutAt);

  if (!before && inAt) {
    const late = _minutesFromShift(inAt, after.dateKey, after.shiftStart, tz);
    const lateTxt = late != null && late > LATE_GRACE_MIN ? ` — متأخر ${late} دقيقة` : "";
    return {
      kind: "in",
      title: `🟢 ${name} سجّل حضور`,
      body: `الساعة ${_clock(inAt, tz)}${lateTxt}` +
        (after.shiftStart && after.shiftEnd ? ` · دوامه ${after.shiftStart}–${after.shiftEnd}` : ""),
    };
  }
  if (before && !hadOut && outAt) {
    const worked = inAt ? Math.max(0, Math.round((outAt - inAt) / 60000)) : null;
    const workedTxt = worked != null ? ` · مدة الدوام ${Math.floor(worked / 60)}س ${worked % 60}د` : "";
    const outside = after.checkOutInside === false ? " (من برّا النادي ⚠️)" : "";
    return {
      kind: "out",
      title: `🔴 ${name} سجّل انصراف`,
      body: `الساعة ${_clock(outAt, tz)}${outside}${workedTxt}`,
    };
  }
  return null;
}

exports.onCoachAttendanceWritten = functions.firestore
  .document("gyms/{gymId}/coachAttendance/{recId}")
  .onWrite(async (change, context) => {
    if (!change.after.exists) return null;
    const before = change.before.exists ? change.before.data() : null;
    const after = change.after.data() || {};
    const msg = _messageFor(before, after);
    if (!msg) return null;

    const { gymId, recId } = context.params;
    const db = getFirestore();
    const managers = await db.collection("users")
      .where("gymId", "==", gymId)
      .where("role", "in", MANAGER_ROLES)
      .get();
    if (managers.empty) return null;

    const batch = db.batch();
    for (const m of managers.docs) {
      batch.set(m.ref.collection("notifications").doc(`coach_att_${msg.kind}_${recId}`), {
        title: msg.title,
        body: msg.body,
        type: "coach_attendance",
        route: "/admin",
        read: false,
        senderId: String(after.coachUid || ""),
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    return null;
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: { _clock, _minutesFromShift, _messageFor, LATE_GRACE_MIN, MANAGER_ROLES },
});
