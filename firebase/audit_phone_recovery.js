/**
 * يمسح كل الحسابات ويقول: كم واحد منهم لو ضغط «نسيت كلمة المرور» اليوم،
 * لوصل إلى رسالة خطأ. قراءة فقط — لا يكتب شيئاً في أي مكان.
 *
 *   node firebase/audit_phone_recovery.js
 *
 * يقيس التصميم الحالي
 * ───────────────────
 * resetPasswordViaPhone تستعلم users حيث phoneKey == مفتاح الرقم المُتحقَّق
 * منه، ثم:
 *
 *   صفر أصحاب  ⇒ "لا حساب مرتبط بهذا الرقم"
 *   صاحب واحد  ⇒ تُعيد تعيينه
 *   أكثر       ⇒ ترفض وتعيد المرشّحين ليختار صاحب الرقم حسابه
 *
 * فالأعطال الحقيقية اثنان فقط: رقمٌ صالح بلا phoneKey (لم يصله الباكفيل،
 * وسيُقرأ كـ"لا حساب مرتبط")، ومفتاحٌ مشوّه لن يطابق أبداً ما يصل من مزوّد
 * الـ OTP. أمّا الرقم المشترك فليس عطلاً — هو الحالة التي صُمِّم السؤال لها.
 *
 * النسخة الأولى من هذا الملف كانت تفحص accountRecovery وتعدّ 72 عطلاً. تلك
 * المجموعة لم تعد تُقرأ من مسار الاسترداد إطلاقاً، فكان المقياس يدقّق على
 * فهرس بلا معنى — أرقامٌ صحيحة عن شيء لم يعد يحدث.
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
    "phone", "phoneKey", "role", "email", "firstName", "lastName", "isDeleted",
  ]);
  const live = users.filter((d) => bool(d, "isDeleted") !== true);

  // يقيس ما تفعله resetPasswordViaPhone اليوم: استعلام users حيث phoneKey.
  // النسخة الأولى من هذا الملف كانت تفحص accountRecovery — وهي مجموعة لم
  // تعد الدالة تقرأها إطلاقاً بعد إعادة التصميم، فكان السكربت يدقّق على
  // فهرس بلا معنى ويبلّغ عن 72 عطلاً لم يعد أيٌّ منها موجوداً.
  const noPhone = [], noKey = [], malformed = [];
  const byKey = new Map();

  for (const u of live) {
    const uid = idOf(u);
    const raw = str(u, "phone");
    const key = str(u, "phoneKey");

    if (!isUsable(raw)) { noPhone.push({ uid, u, raw }); continue; }
    if (!key) { noKey.push({ uid, u, raw }); continue; }

    // رقم أردني صحيح: 962 + تسعة أرقام = 12 خانة. ما زاد أو نقص رقمٌ
    // أُدخل خطأً — يمرّ من الفحوص لأنه "رقم"، ولن يطابق أبداً ما يصل من
    // آبل أو جوجل بعد التحقّق، فصاحبه لن يسترد حسابه ولن يعرف لماذا.
    if (key.length !== 12) malformed.push({ uid, u, key });

    if (!byKey.has(key)) byKey.set(key, []);
    byKey.get(key).push({ uid, u });
  }

  const alone = [...byKey.values()].filter((g) => g.length === 1);
  const shared = [...byKey.entries()].filter(([, g]) => g.length > 1);
  const sharedAccounts = shared.reduce((n, [, g]) => n + g.length, 0);

  const name = (u) =>
    (str(u, "firstName") + " " + str(u, "lastName")).trim() || str(u, "email") || "—";

  const L = "═".repeat(70);
  console.log(`\n${L}\nاسترداد كلمة المرور بالهاتف — التصميم الحالي\n${L}`);
  console.log(`   حسابات حيّة              ${live.length}\n`);
  console.log(`   ✅ يسترد مباشرة           ${alone.length}   ← رقمه له وحده`);
  console.log(`   🔵 يُسأل أي حساب          ${sharedAccounts}   ← ${shared.length} رقماً مشتركاً، وهذا هو السلوك الصحيح`);
  console.log(`   ⚪ بلا رقم صالح           ${noPhone.length}   ← لا مسار له`);
  console.log(`   🔴 رقم بلا مفتاح          ${noKey.length}   ← "لا حساب مرتبط" — شغّل backfill_phone_keys`);
  console.log(`   🟠 مفتاح مشوّه            ${malformed.length}   ← رقم مُدخل خطأً، لن يطابق أبداً`);

  if (shared.length) {
    console.log(`\n${"─".repeat(70)}\n🔵 أرقام مشتركة — كلٌّ منهم سيختار حسابه:`);
    shared.slice(0, 12).forEach(([k, g]) =>
      console.log(`   ${k}  →  ${g.map((x) => name(x.u)).join("  |  ")}`)
    );
    if (shared.length > 12) console.log(`   … و${shared.length - 12} رقماً`);
  }

  const show = (list, title, fmt) => {
    if (!list.length) return;
    console.log(`\n${"─".repeat(70)}\n${title}`);
    list.slice(0, 12).forEach((x) => console.log("   " + fmt(x)));
    if (list.length > 12) console.log(`   … و${list.length - 12} غيرهم`);
  };
  show(noKey, "🔴 رقم بلا مفتاح:", (x) => `${name(x.u).padEnd(26).slice(0, 26)} ${x.raw}`);
  show(malformed, "🟠 مفتاح مشوّه (ليس 12 خانة):",
    (x) => `${name(x.u).padEnd(26).slice(0, 26)} ${x.key}  (${x.key.length} خانة)`);

  console.log(`\n${L}`);
  const broken = noKey.length;
  if (broken === 0) {
    console.log(`   🟢 لا حساب مكسور. المشتركون يُسألون، ولا أحد يُعاد تعيين حسابه بالخطأ.`);
  } else {
    console.log(`   🔴 ${broken} حساباً بلا مفتاح.  node firebase/backfill_phone_keys.js --apply`);
  }
  if (malformed.length) {
    console.log(`   🟠 ${malformed.length} رقماً مشوّهاً — يُصحَّح يدوياً من لوحة الإدارة، لا بسكربت:`);
    console.log(`      لا أحد يعرف الرقم الصحيح غير صاحبه.`);
  }
  console.log(`\n   accountRecovery لم تعد تُقرأ من مسار الاسترداد. تُركت كما هي`);
  console.log(`   لأن مسارات أخرى (فحص تفرّد الرقم عند الإضافة) ما زالت تكتبها.`);
  console.log(`\n   وهذا يقيس البيانات فقط. الـ OTP نفسه يحتاج بصمة SHA`);
  console.log(`   مسجَّلة لأندرويد — وهي غير مسجَّلة حتى الآن.\n`);
})().catch((e) => {
  console.error("\n✖", e.message, "\n");
  process.exit(1);
});
