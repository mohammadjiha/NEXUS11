/**
 * يمسح كل الحسابات ويقول: كم واحد منهم لو ضغط «نسيت كلمة المرور» اليوم،
 * لوصل إلى رسالة خطأ. قراءة فقط — لا يكتب شيئاً في أي مكان.
 *
 *   node firebase/audit_phone_recovery.js
 *
 * لماذا هذا الملف
 * ───────────────
 * diagnose_phone_recovery.js يفحص رقماً واحداً — نافع بعد شكوى، عديم النفع
 * قبلها. وقراءة الكود تُظهر أن كل منافذ الإنشاء تلمس accountRecovery، لكنها
 * لا تُظهر إن كانت قد لمستها بالمفتاح الصحيح، ولا ماذا حلّ بالحسابات
 * المُنشأة قبل توحيد المطبّع.
 *
 * السؤال الوحيد الذي يُجاب بالعدّ لا بالقراءة: كم حساباً اليوم مكسور؟
 *
 * الأعطال الأربعة التي يعدّها — بالترتيب نفسه الذي تفشل به الدالة:
 *
 *   ١. لاعب بلا رقم أصلاً        ⇒ لا مسار استرداد له، وهذا ليس عطلاً
 *   ٢. رقم لا مستند استرداد له   ⇒ "لا حساب مرتبط بهذا الرقم"
 *   ٣. مستند استرداد يشير لغيره  ⇒ يعيد كلمة مرور شخص آخر (الأخطر)
 *   ٤. مستند بلا uid             ⇒ "خطأ داخلي"
 *
 * والحالة الخامسة — uid موجود في Firestore وغائب عن Auth — لا تُفحص هنا:
 * تحتاج Admin SDK، وهذا السكربت يعمل بصلاحيات firebase login فقط.
 * restore_auth_account.js هو مكانها.
 */
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";

function requireFirebaseTools(m) {
  const npmRoot =
    process.platform === "win32"
      ? execFileSync("cmd.exe", ["/c", "npm", "root", "-g"], { encoding: "utf8" }).trim()
      : execFileSync("npm", ["root", "-g"], { encoding: "utf8" }).trim();
  return require(path.join(npmRoot, "firebase-tools", "lib", m));
}

async function token() {
  const auth = requireFirebaseTools("auth.js");
  const { requireAuth } = requireFirebaseTools("requireAuth.js");
  const apiv2 = requireFirebaseTools("apiv2.js");
  const acc = auth.getGlobalDefaultAccount();
  if (!acc?.user) throw new Error("شغّل `firebase login` أولاً.");
  await requireAuth({ user: acc.user, tokens: acc.tokens, project: projectId });
  return apiv2.getAccessToken();
}

const FS = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents`;
const str = (d, f) => d?.fields?.[f]?.stringValue ?? "";
const bool = (d, f) => d?.fields?.[f]?.booleanValue;
const idOf = (d) => d.name.split("/").pop();

// ── منقول حرفياً عن lib/src/core/utils/phone_utils.dart ────────────────────
//
// مطبّعان متباعدان ينجرفان. النقل هنا مقصود ومُعلَّم: لو تغيّر ذاك ولم يتغيّر
// هذا، صار السكربت يقيس شيئاً آخر غير ما يفعله التطبيق — وهو أسوأ من ألا
// يقيس شيئاً، لأنه يطمئنك.
function foldDigits(s) {
  let out = "";
  for (const ch of s) {
    const c = ch.codePointAt(0);
    if (c >= 0x0660 && c <= 0x0669) out += String.fromCharCode(0x30 + (c - 0x0660));
    else if (c >= 0x06f0 && c <= 0x06f9) out += String.fromCharCode(0x30 + (c - 0x06f0));
    else out += ch;
  }
  return out;
}
const SEPARATORS = /[\s()\-. ​-‏‪-‮⁦-⁩]/g;

function normalizePhone(input) {
  let v = foldDigits(String(input || "")).replace(SEPARATORS, "").trim();
  if (!v) return "";
  if (v.startsWith("00")) v = "+" + v.slice(2);
  if (v.startsWith("+")) return v;
  if (v.startsWith("962")) return "+" + v;
  if (v.startsWith("0")) return "+962" + v.slice(1);
  return "+962" + v;
}
const phoneKey = (input) => normalizePhone(input).replace(/[^0-9]/g, "");

// رقم لا يمكنه تمييز حساب واحد: رمز دولة وحده، أو كسر رقم.
const isUsable = (input) => {
  const k = phoneKey(input);
  return k.length >= 11 && k !== "962";
};

async function listAll(headers, collection, fields) {
  const out = [];
  let pageToken = "";
  do {
    const p = new URLSearchParams({ pageSize: "300" });
    if (pageToken) p.set("pageToken", pageToken);
    for (const f of fields) p.append("mask.fieldPaths", f);
    const r = await fetch(`${FS}/${collection}?${p}`, { headers });
    if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
    const b = await r.json();
    (b.documents || []).forEach((d) => out.push(d));
    pageToken = b.nextPageToken || "";
  } while (pageToken);
  return out;
}

(async () => {
  const headers = { Authorization: `Bearer ${await token()}` };

  const users = await listAll(headers, "users", [
    "phone", "role", "email", "firstName", "lastName", "isDeleted",
  ]);
  const recs = await listAll(headers, "accountRecovery", ["uid", "phone", "email"]);

  const recByKey = new Map(recs.map((d) => [idOf(d), d]));
  const live = users.filter((d) => bool(d, "isDeleted") !== true);

  const noPhone = [], noRecord = [], wrongUid = [], noUid = [], ok = [];

  for (const u of live) {
    const uid = idOf(u);
    const raw = str(u, "phone");
    if (!isUsable(raw)) { noPhone.push({ uid, u, raw }); continue; }

    const key = phoneKey(raw);
    const rec = recByKey.get(key);
    if (!rec) { noRecord.push({ uid, u, key, raw }); continue; }

    const target = str(rec, "uid");
    if (!target) { noUid.push({ uid, u, key }); continue; }
    if (target !== uid) { wrongUid.push({ uid, u, key, target }); continue; }
    ok.push(uid);
  }

  // مفاتيح استرداد لا يقابلها أي مستخدم حيّ — بقايا حذف أو تغيير رقم.
  const liveUids = new Set(live.map(idOf));
  const orphanRecs = recs.filter((r) => {
    const t = str(r, "uid");
    return t && !liveUids.has(t);
  });

  const name = (u) =>
    (str(u, "firstName") + " " + str(u, "lastName")).trim() ||
    str(u, "email") || "—";

  const L = "═".repeat(70);
  console.log(`\n${L}\nاسترداد كلمة المرور بالهاتف — مسح شامل\n${L}`);
  console.log(`   حسابات حيّة            ${live.length}`);
  console.log(`   مستندات استرداد        ${recs.length}\n`);

  console.log(`   ✅ يعمل                 ${ok.length}`);
  console.log(`   ⚪ بلا رقم صالح         ${noPhone.length}   ← لا مسار له، وهذا ليس عطلاً`);
  console.log(`   🔴 بلا مستند استرداد    ${noRecord.length}   ← "لا حساب مرتبط بهذا الرقم"`);
  console.log(`   🔴 مستند بلا uid        ${noUid.length}   ← "خطأ داخلي"`);
  console.log(`   🚨 يشير لحساب آخر       ${wrongUid.length}   ← يعيد كلمة مرور شخص غيره`);
  console.log(`   ⚪ مستندات يتيمة        ${orphanRecs.length}`);

  const show = (list, title, fmt) => {
    if (!list.length) return;
    console.log(`\n${"─".repeat(70)}\n${title}`);
    list.slice(0, 15).forEach((x) => console.log("   " + fmt(x)));
    if (list.length > 15) console.log(`   … و${list.length - 15} غيرهم`);
  };

  show(wrongUid, "🚨 خطر — مفتاح يشير إلى حساب آخر:",
    (x) => `${name(x.u).padEnd(26).slice(0, 26)} key=${x.key}  →  ${x.target}`);
  show(noRecord, "🔴 بلا مستند استرداد:",
    (x) => `${name(x.u).padEnd(26).slice(0, 26)} ${x.raw}  key=${x.key}`);
  show(noUid, "🔴 مستند بلا uid:",
    (x) => `${name(x.u).padEnd(26).slice(0, 26)} key=${x.key}`);

  const broken = noRecord.length + noUid.length + wrongUid.length;
  console.log(`\n${L}`);
  if (broken === 0) {
    console.log(`   🟢 ولا حساب مكسور. المسار سليم لكل من يملك رقماً.`);
  } else {
    console.log(`   🔴 ${broken} حساباً سيفشل استرداده اليوم.`);
    console.log(`      الإصلاح: node firebase/repair_account_recovery.js`);
  }
  // يُقال دائماً، لأنه لا يظهر في أي عدّ هنا: المسار كله يبدأ برسالة SMS،
  // وعلى أندرويد لا تصل ما لم تُسجَّل بصمة SHA في Firebase.
  console.log(`\n   ملاحظة: هذا يقيس البيانات فقط. إرسال الـ OTP نفسه يحتاج`);
  console.log(`   بصمة SHA مسجَّلة لتطبيق أندرويد — وهي غير مسجَّلة حتى الآن.\n`);
})().catch((e) => {
  console.error("\n✖", e.message, "\n");
  process.exit(1);
});
