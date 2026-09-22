/**
 * يبحث عن الفجوات بين Firestore و Firebase Auth. قراءة فقط.
 *
 *   node firebase/scan_orphan_users.js
 *   node firebase/scan_orphan_users.js --email mm89098870@gmail.com
 *
 * لماذا
 * ─────
 * حساب اللاعب شيئان: مستند في users/{uid} وحساب في Firebase Auth بالمعرّف
 * نفسه. addPlayer ينشئ المصادقة أولاً ثم يكتب المستند، وdeletePlayerAccount
 * يمسح المستند أولاً ثم المصادقة — فكلاهما يفشل نحو «مصادقة بلا مستند».
 * الاتجاه المعاكس، «مستند بلا مصادقة»، لا ينتجه أيّ مسار في التطبيق: يحدث
 * حين يُحذف الحساب يدوياً من Firebase Console، الذي لا يعرف شيئاً عن
 * Firestore.
 *
 * وهو صامت تماماً. اللاعب يظهر في قائمة المدرّب، وله خطة وسجلّ واشتراك،
 * ولا يستطيع تسجيل الدخول ولا استرجاع كلمة مروره — وكل ما يراه هو «خطأ
 * داخلي». لا شيء في التطبيق يكشف هذا إلا محاولة الدخول.
 *
 * يطبع هذا السكربت الاتجاهين، ويبحث عن بريد بعينه عند تمرير --email
 * (يكشف حالة «حُذف الحساب ثم سجّل صاحبه من جديد»: المستند القديم يبقى
 * يتيماً، ومستند جديد بمعرّف آخر يحمل نفس البريد).
 */
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const emailArg = (() => {
  const i = process.argv.indexOf("--email");
  return i >= 0 ? (process.argv[i + 1] || "").toLowerCase() : null;
})();

function requireFirebaseTools(modulePath) {
  const npmRoot =
    process.platform === "win32"
      ? execFileSync("cmd.exe", ["/c", "npm", "root", "-g"], { encoding: "utf8" }).trim()
      : execFileSync("npm", ["root", "-g"], { encoding: "utf8" }).trim();
  return require(path.join(npmRoot, "firebase-tools", "lib", modulePath));
}

async function getCliAccessToken() {
  const auth = requireFirebaseTools("auth.js");
  const { requireAuth } = requireFirebaseTools("requireAuth.js");
  const apiv2 = requireFirebaseTools("apiv2.js");
  const account = auth.getGlobalDefaultAccount();
  if (!account?.user || !account?.tokens) {
    throw new Error("Firebase CLI غير مسجّل الدخول. شغّل `firebase login` أولاً.");
  }
  await requireAuth({ user: account.user, tokens: account.tokens, project: projectId });
  return apiv2.getAccessToken();
}

const FS = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents`;
const IDP = `https://identitytoolkit.googleapis.com/v1/projects/${projectId}`;
const idOf = (d) => d.name.split("/").pop();
const str = (d, f) => d?.fields?.[f]?.stringValue ?? "";

async function listUsers(headers) {
  const out = [];
  let pageToken = "";
  do {
    const p = new URLSearchParams({ pageSize: "300" });
    if (pageToken) p.set("pageToken", pageToken);
    for (const f of ["email", "name", "firstName", "lastName", "phone", "role", "gymId"]) {
      p.append("mask.fieldPaths", f);
    }
    const res = await fetch(`${FS}/users?${p}`, { headers });
    if (!res.ok) throw new Error(`users: ${res.status} ${await res.text()}`);
    const b = await res.json();
    (b.documents || []).forEach((d) => out.push(d));
    pageToken = b.nextPageToken || "";
  } while (pageToken);
  return out;
}

/** كل حسابات المصادقة. batchGet يرجّع 1000 في المرة. */
async function listAuth(headers) {
  const out = [];
  let nextPageToken = "";
  do {
    const res = await fetch(`${IDP}/accounts:batchGet?maxResults=1000` +
      (nextPageToken ? `&nextPageToken=${encodeURIComponent(nextPageToken)}` : ""), { headers });
    if (!res.ok) throw new Error(`auth: ${res.status} ${await res.text()}`);
    const b = await res.json();
    (b.users || []).forEach((u) => out.push(u));
    nextPageToken = b.nextPageToken || "";
  } while (nextPageToken);
  return out;
}

(async () => {
  const token = await getCliAccessToken();
  const headers = { Authorization: `Bearer ${token}`, "Content-Type": "application/json" };

  console.log("\nقراءة users من Firestore …");
  const docs = await listUsers(headers);
  console.log(`  ${docs.length} مستند`);

  console.log("قراءة حسابات Firebase Auth …");
  const accounts = await listAuth(headers);
  console.log(`  ${accounts.length} حساب\n`);

  const authByUid = new Map(accounts.map((a) => [a.localId, a]));
  const docByUid = new Map(docs.map((d) => [idOf(d), d]));

  // ── مستند بلا مصادقة: لا يستطيع الدخول، ولا الاسترجاع ─────────────────────
  const orphanDocs = docs.filter((d) => !authByUid.has(idOf(d)));
  // ── مصادقة بلا مستند: يدخل ثم يجد تطبيقاً بلا ملف ────────────────────────
  const orphanAuth = accounts.filter((a) => !docByUid.has(a.localId));
  const disabled = accounts.filter((a) => a.disabled && docByUid.has(a.localId));

  const name = (d) =>
    str(d, "name") || `${str(d, "firstName")} ${str(d, "lastName")}`.trim() || "—";

  console.log("═".repeat(64));
  console.log(`🚨 مستند بلا حساب مصادقة : ${orphanDocs.length}`);
  console.log("   لا يستطيعون الدخول ولا استرجاع كلمة المرور. يرون «خطأ داخلي».");
  orphanDocs.forEach((d) =>
    console.log(`   ${idOf(d)}  ${str(d, "email").padEnd(42)} ${name(d)}  [${str(d, "role")}]`)
  );

  // ── حساب بلا مستند: ليست كلها عطلاً ──────────────────────────────────────
  //
  // signUpWithEmail ينشئ حساب المصادقة ويرسل بريد التفعيل، ولا يُكتب مستند
  // Firestore إلا بعد أن يضغط المستخدم الرابط (syncCurrentUserAfterEmailVerified).
  // فكل من بدأ تسجيلاً ولم يفعّل بريده هو حساب بلا مستند — وهذا هو التصميم،
  // لا خلل فيه. حذفه يحذف شخصاً قد يفعّل غداً.
  //
  // ما يستحق النظر هو العكس: بريد مُفعَّل بلا مستند. هذا شخص أكمل التسجيل
  // كاملاً ثم فشلت كتابة مستنده، فيدخل التطبيق ولا يجد ملفاً — وهو لا يعرف
  // لماذا. لذا يُصنَّف الجدول أدناه بحالة التفعيل والعمر، لا بوجود المستند.
  const DAY = 86400000;
  const now = Date.now();
  const ageDays = (a) => Math.floor((now - Number(a.createdAt || now)) / DAY);
  const kind = (a) => {
    if (!a.email && a.phoneNumber) return "otp";
    if (a.emailVerified) return "verified";
    return ageDays(a) > 30 ? "stale" : "pending";
  };
  const groups = { verified: [], pending: [], stale: [], otp: [] };
  orphanAuth.forEach((a) => groups[kind(a)].push(a));

  const label = {
    verified: "🚨 فعّل بريده ثم لم يُكتب مستنده — دخل التطبيق ولم يجد ملفاً",
    pending: "⏳ تسجيل لم يُفعَّل بعد، أقل من ٣٠ يوماً — طبيعي، اتركه",
    stale: "🧹 تسجيل لم يُفعَّل منذ أكثر من ٣٠ يوماً — مهجور على الأرجح",
    otp: "📱 حساب هاتفي أنشأه تحقّق OTP — لا بريد له ولا مستند",
  };

  console.log(`\nحساب مصادقة بلا مستند : ${orphanAuth.length}`);
  for (const k of ["verified", "pending", "stale", "otp"]) {
    const g = groups[k];
    if (!g.length) continue;
    console.log(`\n  ${label[k]}  (${g.length})`);
    g.slice(0, 25).forEach((a) =>
      console.log(
        `     ${a.localId}  ${(a.email || a.phoneNumber || "—").padEnd(42)} ` +
          `${String(ageDays(a)).padStart(4)} يوم`
      )
    );
    if (g.length > 25) console.log(`     … و${g.length - 25} غيرهم`);
  }

  if (disabled.length) {
    console.log(`\n⚠️ حسابات معطّلة (disabled) لها مستند : ${disabled.length}`);
    disabled.forEach((a) => console.log(`   ${a.localId}  ${a.email || "—"}`));
  }

  // ── بحث ببريد بعينه ───────────────────────────────────────────────────────
  if (emailArg) {
    console.log("\n" + "═".repeat(64));
    console.log(`بحث عن: ${emailArg}\n`);

    const matchDocs = docs.filter((d) => str(d, "email").toLowerCase() === emailArg);
    console.log(`  مستندات users بهذا البريد: ${matchDocs.length}`);
    matchDocs.forEach((d) => {
      const has = authByUid.has(idOf(d));
      console.log(
        `    ${has ? "✓" : "✗"} ${idOf(d)}  ${name(d)}  phone=${str(d, "phone") || "—"}` +
          `  ${has ? "" : "← يتيم"}`
      );
    });

    const matchAuth = accounts.filter((a) => (a.email || "").toLowerCase() === emailArg);
    console.log(`\n  حسابات Auth بهذا البريد: ${matchAuth.length}`);
    matchAuth.forEach((a) =>
      console.log(
        `    ${docByUid.has(a.localId) ? "✓" : "✗"} ${a.localId}  ` +
          `phone=${a.phoneNumber || "—"}  ${docByUid.has(a.localId) ? "" : "← بلا مستند"}`
      )
    );

    if (matchDocs.length && matchAuth.length) {
      const dIds = new Set(matchDocs.map(idOf));
      const aIds = new Set(matchAuth.map((a) => a.localId));
      const same = [...dIds].some((x) => aIds.has(x));
      if (!same) {
        console.log(
          "\n  🚨 المعرّفات لا تتطابق: البريد نفسه، حسابان مختلفان.\n" +
            "     الأرجح أن الحساب حُذف من Console ثم سجّل صاحبه من جديد،\n" +
            "     فبقي المستند القديم يتيماً وaccountRecovery يشير إليه."
        );
      }
    }
  }
  console.log();
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
