/**
 * يشخّص فشل استرداد كلمة المرور برقم هاتف واحد. قراءة فقط — لا يكتب شيئاً.
 *
 *   node firebase/diagnose_phone_recovery.js +962790370846
 *
 * لماذا
 * ─────
 * resetPasswordViaPhone ترمي "internal" (الرسالة: خطأ داخلي، تواصل مع
 * المدرب) في حالتين فقط، ولا يمكن تمييزهما من التطبيق:
 *
 *   1. accountRecovery/{key} موجود لكن بلا حقل uid.
 *   2. admin.auth().updateUser(uid) رمت خطأ — غالباً لأن الـ uid موجود في
 *      Firestore ولكنه غير موجود في Firebase Auth أصلاً. الخطأ غير ملتقط
 *      داخل الدالة، وأي خطأ غير ملتقط في onCall يصل العميل كـ INTERNAL،
 *      فيضيع السبب الحقيقي.
 *
 * هذا السكربت يفحص السلسلة كاملة بالترتيب نفسه الذي تفحصه الدالة:
 * الرقم ← المفتاح ← مستند الاسترداد ← مستند المستخدم ← حساب المصادقة.
 */
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const input = process.argv[2];

if (!input) {
  console.error("\nالاستعمال:  node firebase/diagnose_phone_recovery.js +962790370846\n");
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

// الدالة تشتقّ مفتاحها من رقم E.164 الموجود على التوكن: أرقام فقط.
const phoneKey = (p) => String(p).replace(/\D/g, "");

const BASE = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents`;
const str = (d, f) => d?.fields?.[f]?.stringValue ?? null;
const bool = (d, f) => d?.fields?.[f]?.booleanValue ?? null;

(async () => {
  const token = await getCliAccessToken();
  const headers = { Authorization: `Bearer ${token}` };
  const key = phoneKey(input);

  console.log(`\nالرقم    : ${input}`);
  console.log(`المفتاح  : ${key}\n`);

  // 1. مستند الاسترداد
  const recRes = await fetch(`${BASE}/accountRecovery/${key}`, { headers });
  if (recRes.status === 404) {
    console.log("✗ accountRecovery/" + key + " غير موجود.");
    console.log("  الدالة كانت سترمي not-found («لا يوجد حساب لهذا الرقم»)");
    console.log("  لا «خطأ داخلي» — فالمشكلة التي تراها ليست هنا.\n");
    // ابحث عن الرقم بصيغ أخرى — ربما كُتب بمفتاح قديم
    const alt = ["0" + key.slice(3), key.slice(3), "00" + key];
    console.log("  البحث عن صيغ بديلة لنفس الرقم:");
    for (const a of alt) {
      const r = await fetch(`${BASE}/accountRecovery/${a}`, { headers });
      console.log(`     ${a.padEnd(16)} ${r.status === 404 ? "—" : "✓ موجود!"}`);
    }
    console.log();
    return;
  }
  if (!recRes.ok) throw new Error(`accountRecovery: ${recRes.status} ${await recRes.text()}`);
  const rec = await recRes.json();

  console.log("✓ accountRecovery/" + key + " موجود");
  console.log("  الحقول: " + Object.keys(rec.fields || {}).join(", "));
  const uid = str(rec, "uid");
  console.log(`  uid   : ${uid ?? "(مفقود!)"}`);
  console.log(`  email : ${str(rec, "email") ?? "—"}`);
  console.log(`  phone : ${str(rec, "phone") ?? "—"}\n`);

  if (!uid) {
    console.log("🚨 السبب: المستند بلا uid.");
    console.log("   الدالة ترمي internal («خطأ داخلي») عند هذه النقطة بالضبط.");
    console.log("   الإصلاح: node firebase/repair_account_recovery.js --commit\n");
    return;
  }

  // 2. مستند المستخدم
  const uRes = await fetch(`${BASE}/users/${uid}`, { headers });
  if (uRes.status === 404) {
    console.log(`🚨 users/${uid} غير موجود — المستند يشير إلى حساب محذوف.`);
    console.log("   الإصلاح: node firebase/repair_account_recovery.js --commit\n");
  } else {
    const u = await uRes.json();
    console.log(`✓ users/${uid} موجود`);
    console.log(`  email  : ${str(u, "email") ?? "—"}`);
    console.log(`  phone  : ${str(u, "phone") ?? "—"}`);
    console.log(`  role   : ${str(u, "role") ?? "—"}`);
    console.log(`  tempPasswordSet: ${bool(u, "temporaryPasswordSet")}`);
    const storedKey = phoneKey(str(u, "phone") || "");
    if (storedKey !== key) {
      console.log(`  ⚠️ رقم المستخدم يعطي مفتاحاً مختلفاً: ${storedKey}`);
      console.log("     المستند مُفهرَس برقم لم يعد رقم صاحبه.");
    }
    console.log();
  }

  // 3. حساب المصادقة — هذا ما تحتاجه updateUser فعلاً
  const authRes = await fetch(
    `https://identitytoolkit.googleapis.com/v1/projects/${projectId}/accounts:lookup`,
    {
      method: "POST",
      headers: { ...headers, "Content-Type": "application/json" },
      body: JSON.stringify({ localId: [uid] }),
    }
  );
  const authBody = await authRes.json();
  const found = authBody.users && authBody.users.length > 0;

  if (!found) {
    console.log(`🚨 السبب: لا يوجد حساب في Firebase Auth بالمعرّف ${uid}.`);
    console.log("   admin.auth().updateUser ترمي user-not-found، والخطأ غير");
    console.log("   ملتقط داخل الدالة، فيصل التطبيق كـ INTERNAL («خطأ داخلي»).");
    console.log("   أي: مستند مستخدم في Firestore بلا حساب مصادقة خلفه.\n");
    return;
  }

  const au = authBody.users[0];
  console.log("✓ حساب المصادقة موجود");
  console.log(`  email    : ${au.email ?? "—"}`);
  console.log(`  phone    : ${au.phoneNumber ?? "—"}`);
  console.log(`  disabled : ${au.disabled === true}`);
  console.log(`  providers: ${(au.providerUserInfo || []).map((p) => p.providerId).join(", ") || "—"}`);

  if (au.disabled) {
    console.log("\n🚨 السبب: الحساب معطّل (disabled).");
    console.log("   updateUser على حساب معطّل ترمي خطأ يصل كـ INTERNAL.\n");
    return;
  }

  console.log("\n✓ السلسلة كاملة سليمة.");
  console.log("  إن كان «خطأ داخلي» ما زال يظهر، فالسبب داخل updateUser نفسها —");
  console.log("  شغّل:  firebase functions:log --only resetPasswordViaPhone\n");
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
