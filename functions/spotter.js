// Cloud Functions: spotter. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
// Uses no shared helper, but shared.js initialises Firebase.
require("./shared");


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

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    SPOT_STAFF,
    SPOT_COOLDOWN_MS,
    SPOT_WAVE_GAP_MS,
    SPOT_HOURLY_CAP,
    _levelRank,
    _spotEligible,
    _SPOT_TYPE_AR,
    _SPOT_ZONE_AR,
    _spotFirstName,
    AUTO_CHECKIN_MS,
  },
});
