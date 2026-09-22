/**
 * يعيد إنشاء حساب Firebase Auth لمستند مستخدم فقد حسابه.
 *
 *   node firebase/restore_auth_account.js <uid>            <- عرض فقط
 *   node firebase/restore_auth_account.js <uid> --commit   <- تنفيذ
 *
 * لماذا بالمعرّف نفسه
 * ──────────────────
 * كل ما يملكه اللاعب مفهرس بـ uid: الخطة، سجلّ التمارين، القياسات،
 * الاشتراك، المدفوعات، accountRecovery. إنشاء حساب جديد بمعرّف آخر يعني
 * ترك كل ذلك خلفه ونقله يدوياً. واجهة Identity Toolkit الإدارية تقبل
 * localId صريحاً، فيعود الحساب بمعرّفه الأصلي ويلتقي بكل ما ينتظره.
 *
 * كيف يضيع الحساب أصلاً
 * ─────────────────────
 * لا يفعلها أيّ مسار في التطبيق: addPlayer ينشئ المصادقة قبل المستند،
 * وdeletePlayerAccount يمسح المستند قبل المصادقة — كلاهما يفشل نحو
 * الاتجاه المعاكس. يحدث هذا حين يُحذف الحساب يدوياً من Firebase Console،
 * الذي لا يعرف شيئاً عن Firestore.
 *
 * كلمة المرور
 * ───────────
 * تُقرأ من users/{uid}.temporaryPassword إن كانت موجودة — وهي نفسها التي
 * تعرضها لوحة المدرّب، فتبقى اللوحة صادقة بعد الإصلاح. وإلا مرّر
 * --password. لا تُطبع في أي حال.
 *
 * بعد نجاح الإصلاح يجد اللاعب temporaryPasswordSet: true كما هي، فيطلب
 * منه التطبيق تغييرها عند أول دخول — وهو السلوك الصحيح.
 */
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const uid = process.argv[2];
const COMMIT = process.argv.includes("--commit");
const pwArg = (() => {
  const i = process.argv.indexOf("--password");
  return i >= 0 ? process.argv[i + 1] : null;
})();

if (!uid || uid.startsWith("--")) {
  console.error("\nالاستعمال:  node firebase/restore_auth_account.js <uid> [--password X] [--commit]\n");
  process.exit(1);
}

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
const str = (d, f) => d?.fields?.[f]?.stringValue ?? "";
const mask = (s) => (s ? `${s.length} محرف` : "—");

(async () => {
  const token = await getCliAccessToken();
  const headers = { Authorization: `Bearer ${token}`, "Content-Type": "application/json" };

  // 1. المستند
  const uRes = await fetch(`${FS}/users/${uid}`, { headers });
  if (uRes.status === 404) throw new Error(`users/${uid} غير موجود — لا شيء نعيده إليه.`);
  if (!uRes.ok) throw new Error(`users: ${uRes.status} ${await uRes.text()}`);
  const doc = await uRes.json();

  const email = str(doc, "email").trim().toLowerCase();
  const phone = str(doc, "phone").trim();
  const name =
    str(doc, "name") || `${str(doc, "firstName")} ${str(doc, "lastName")}`.trim();

  console.log(`\nالمستند : users/${uid}`);
  console.log(`  الاسم  : ${name || "—"}`);
  console.log(`  البريد : ${email || "—"}`);
  console.log(`  الهاتف : ${phone || "—"}`);
  console.log(`  الدور  : ${str(doc, "role") || "—"}`);

  if (!email) throw new Error("المستند بلا بريد — لا يمكن إنشاء حساب بريد/كلمة مرور.");

  // 2. تأكّد أن الحساب غائب فعلاً، وأن البريد غير مأخوذ بمعرّف آخر
  const lookup = async (body) => {
    const r = await fetch(`${IDP}/accounts:lookup`, {
      method: "POST",
      headers,
      body: JSON.stringify(body),
    });
    return (await r.json()).users || [];
  };

  if ((await lookup({ localId: [uid] })).length) {
    console.log("\n✓ الحساب موجود أصلاً بهذا المعرّف — لا حاجة لشيء.\n");
    return;
  }
  const byEmail = await lookup({ email: [email] });
  if (byEmail.length) {
    console.log(`\n🚨 البريد مأخوذ بمعرّف آخر: ${byEmail[0].localId}`);
    console.log("   لا يمكن إنشاء حسابين بالبريد نفسه. القرار هنا نقل بيانات،");
    console.log("   لا إعادة إنشاء — وهو ليس ما يفعله هذا السكربت.\n");
    return;
  }

  // 3. كلمة المرور — من مكانين، لأنها تُكتب في مكانين
  //
  // users/{uid}.temporaryPassword هو الحقل القديم. الأحدث هو مستند معزول
  // في users/{uid}/credentials/current بحقل password، تحكمه قاعدة منفصلة
  // تمنح صاحبه حقّ الحذف وحده. حسابٌ أُنشئ بعد ذلك التغيير لا يحمل الحقل
  // القديم إطلاقاً — وهو حال هذا الحساب.
  let stored = str(doc, "temporaryPassword");
  let source = "users/{uid}.temporaryPassword";
  if (!stored) {
    const cRes = await fetch(`${FS}/users/${uid}/credentials/current`, { headers });
    if (cRes.ok) {
      stored = str(await cRes.json(), "password");
      source = "users/{uid}/credentials/current";
    }
  }

  const password = pwArg || stored;
  if (!password) {
    console.log("\n✗ لا كلمة مرور مخزّنة في أيٍّ من الموضعين:");
    console.log("    users/" + uid + ".temporaryPassword");
    console.log("    users/" + uid + "/credentials/current");
    console.log("\n  مرّر واحدة — ثم أعطِها للاعب، وسيطلب منه التطبيق تغييرها:");
    console.log(`    node firebase/restore_auth_account.js ${uid} --password 'xxxxxxxx' --commit\n`);
    return;
  }
  if (password.length < 6) throw new Error("كلمة المرور أقصر من ٦ محارف — Firebase سيرفضها.");
  console.log(`\n  كلمة المرور: ${pwArg ? "من --password" : source} (${mask(password)})`);
  console.log(`  temporaryPasswordSet: ${doc.fields?.temporaryPasswordSet?.booleanValue}`);
  console.log("  ← تبقى كما هي، فيطلب التطبيق تغييرها عند أول دخول.");

  if (!COMMIT) {
    console.log("\n── عرض فقط. ما انكتب إشي. ──");
    console.log(`للتنفيذ:  node firebase/restore_auth_account.js ${uid} --commit\n`);
    return;
  }

  // 4. إنشاء الحساب بالمعرّف نفسه
  const body = { localId: uid, email, password, emailVerified: false };
  if (name) body.displayName = name;
  // الهاتف يُترك خارج الإنشاء عمداً: قد يحمله حساب هاتفي أنشأه التحقّق
  // بالـOTP، وFirebase يرفض الرقم نفسه لحسابين. الاسترداد لا يحتاجه —
  // الدالة تجد الحساب عبر accountRecovery لا عبر رقم الحساب.

  const res = await fetch(`${IDP}/accounts`, {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`إنشاء الحساب: ${res.status} ${await res.text()}`);

  const check = await lookup({ localId: [uid] });
  if (!check.length) throw new Error("أُنشئ الحساب لكن البحث عنه لم يجده.");

  console.log(`\n✅ أُنشئ الحساب بالمعرّف ${uid}`);
  console.log(`   البريد: ${check[0].email}`);
  console.log("   كل ما يملكه اللاعب مفهرس بهذا المعرّف، فعاد إليه كما هو.");
  console.log("\n   قل له: سجّل دخول بالبريد وكلمة المرور التي عند مدرّبه.\n");
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
