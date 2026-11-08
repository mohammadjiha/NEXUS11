// Cloud Functions: library. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const libMod = require("./library_moderation");
const {
  _isSuperAdminRole,
  _notifySuperAdmins,
} = require("./shared");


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

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    LIB_SUBMITTER_ROLES,
    LIB_KIND_AR,
    _libBlockedCache,
    _libExtraBlocked,
    _libValidate,
    _libDisplayName,
    _libKeys,
    _libPublicDuplicate,
    _libPrivateRef,
    _libPrivateDoc,
  },
});
