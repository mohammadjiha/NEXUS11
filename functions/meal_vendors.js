// Cloud Functions: meal vendors. Loaded by index.js.

const functions = require("firebase-functions");
const phoneLookupLimit = require("./phone_lookup_limit");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");
const admin = require("firebase-admin");
const {
  normalizePhone,
} = require("./shared");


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
  .https.onCall(async (data, context) => {
    phoneLookupLimit.requireAppCheckIfOn(context);
    const phone = normalizePhone(String((data && data.phone) || ""));
    if (!/^\+\d{10,15}$/.test(phone)) return { status: "invalid" };
    if (!(await phoneLookupLimit.allowPhoneLookup(getFirestore(), phone.replace(/\D/g, "")))) {
      throw new functions.https.HttpsError("resource-exhausted", "محاولات كثيرة، جرّب بعد شوي.");
    }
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
