/**
 * يقيس حجم سجلّ التمارين فعلياً. قراءة فقط — لا يكتب ولا يحذف شيئاً.
 *
 *   node firebase/measure_workout_history.js
 *   node firebase/measure_workout_history.js --days 30
 *
 * لماذا نقيس قبل أن نقرّر
 * ──────────────────────
 * الاقتراح المطروح هو تجريد `exercisesLog` من الجلسات الأقدم من شهر مع
 * إبقاء الجلسة نفسها، لأن عدّاد «تمارين مدى الحياة» مشتقّ من عدّ مستندات
 * هذه المجموعة نفسها — فحذف المستندات يسحب شارات الإنجاز من أصحابها.
 *
 * لكن «التفاصيل هي معظم الحجم» تقدير، لا قياس. هذا السكربت يقرأ المجموعات
 * الحقيقية ويقول: كم جلسة، كم بايت، وكم يوفّر التجريد فعلاً — قبل أن
 * يُكتب أي سكربت يحذف.
 *
 * البايتات محسوبة من JSON المُسلسَل. ليست فاتورة Firestore بالضبط (لها
 * حسابها الخاص لأسماء الحقول والفهارس)، لكنها النسبة الصحيحة بين ما
 * يُحتفظ به وما يُجرَّد، وهي ما يهم القرار.
 */
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const daysArg = (() => {
  const i = process.argv.indexOf("--days");
  return i >= 0 ? parseInt(process.argv[i + 1], 10) : 30;
})();

function requireFirebaseTools(m) {
  const npmRoot =
    process.platform === "win32"
      ? execFileSync("cmd.exe", ["/c", "npm", "root", "-g"], { encoding: "utf8" }).trim()
      : execFileSync("npm", ["root", "-g"], { encoding: "utf8" }).trim();
  return require(path.join(npmRoot, "firebase-tools", "lib", m));
}
async function getToken() {
  const auth = requireFirebaseTools("auth.js");
  const { requireAuth } = requireFirebaseTools("requireAuth.js");
  const apiv2 = requireFirebaseTools("apiv2.js");
  const acc = auth.getGlobalDefaultAccount();
  if (!acc?.user) throw new Error("شغّل `firebase login` أولاً.");
  await requireAuth({ user: acc.user, tokens: acc.tokens, project: projectId });
  return apiv2.getAccessToken();
}

const BASE = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents`;
const kb = (n) => (n / 1024).toFixed(0) + " KB";
const mb = (n) => (n / 1048576).toFixed(2) + " MB";

/// يسرد مستندات مسار ما، صفحة صفحة.
///
/// listDocuments لا runQuery: استعلام المجموعة يحتاج فهرس COLLECTION_GROUP
/// على الحقل الذي يرتّب به، وبناء فهرس دائم من أجل قياس يُجرى مرّة واحدة
/// ثمنٌ لا داعي له. السرد يمشي على معرّفات المستندات، وهي مفهرسة دائماً.
async function listAll(headers, collectionPath) {
  const out = [];
  let pageToken = "";
  do {
    const p = new URLSearchParams({ pageSize: "300" });
    if (pageToken) p.set("pageToken", pageToken);
    const res = await fetch(`${BASE}/${collectionPath}?${p}`, { headers });
    if (res.status === 404) return out;          // لا سجلّ لهذا المستخدم
    if (!res.ok) throw new Error(`${collectionPath}: ${res.status} ${await res.text()}`);
    const b = await res.json();
    (b.documents || []).forEach((d) => out.push(d));
    pageToken = b.nextPageToken || "";
  } while (pageToken);
  return out;
}

(async () => {
  const headers = {
    Authorization: `Bearer ${await getToken()}`,
    "Content-Type": "application/json",
  };

  console.log("\nقراءة المستخدمين …");
  const users = await listAll(headers, "users");
  console.log(`  ${users.length} مستخدم`);

  console.log("قراءة سجلّ التمارين لكل واحد …");
  const all = [];
  for (let i = 0; i < users.length; i++) {
    const uid = users[i].name.split("/").pop();
    const rows = await listAll(headers, `users/${uid}/workoutHistory`);
    rows.forEach((d) => all.push(d));
    if (i % 10 === 0 || i === users.length - 1) {
      process.stdout.write(`\r  ${i + 1}/${users.length} مستخدم · ${all.length} جلسة   `);
    }
  }
  console.log(`\n`);

  if (!all.length) {
    console.log("ما في جلسات — ولا شي نقيسه.\n");
    return;
  }

  const cutoff = new Date(Date.now() - daysArg * 86400000).toISOString();
  let totalBytes = 0, logBytes = 0, oldBytes = 0, oldLogBytes = 0;
  let oldCount = 0, withLog = 0;
  const perUser = new Map();

  for (const d of all) {
    const uid = d.name.split("/users/")[1].split("/")[0];
    const json = JSON.stringify(d.fields || {});
    const log = d.fields?.exercisesLog
      ? JSON.stringify(d.fields.exercisesLog)
      : "";
    const ts = d.fields?.timestampIso?.stringValue || "";
    const isOld = ts && ts < cutoff;

    totalBytes += json.length;
    logBytes += log.length;
    if (log) withLog++;
    if (isOld) { oldCount++; oldBytes += json.length; oldLogBytes += log.length; }

    const u = perUser.get(uid) || { n: 0, bytes: 0 };
    u.n++; u.bytes += json.length;
    perUser.set(uid, u);
  }

  console.log("═".repeat(62));
  console.log("الحجم الحالي");
  console.log(`  الجلسات        : ${all.length}`);
  console.log(`  المستخدمون     : ${perUser.size}`);
  console.log(`  الحجم الكلّي    : ${mb(totalBytes)}`);
  console.log(`  منها exercisesLog: ${mb(logBytes)}  (${Math.round(logBytes/totalBytes*100)}%)`);
  console.log(`  فيها تفاصيل     : ${withLog}/${all.length} جلسة`);
  console.log(`  متوسط الجلسة    : ${(totalBytes/all.length/1024).toFixed(1)} KB`);

  console.log(`\nأقدم من ${daysArg} يوماً`);
  console.log(`  الجلسات        : ${oldCount}  (${Math.round(oldCount/all.length*100)}%)`);
  console.log(`  حجمها          : ${mb(oldBytes)}`);
  console.log(`  منها تفاصيل     : ${mb(oldLogBytes)}`);

  console.log("\n" + "═".repeat(62));
  console.log("الخياران");
  console.log(`\n  أ. تجريد التفاصيل من الأقدم من ${daysArg} يوماً`);
  console.log(`     يوفّر    : ${mb(oldLogBytes)}  (${Math.round(oldLogBytes/totalBytes*100)}% من الكل)`);
  console.log(`     يبقى    : ${mb(totalBytes - oldLogBytes)}`);
  console.log(`     يخسر    : تفاصيل الجولات لـ${oldCount} جلسة`);
  console.log(`     يحفظ    : عدّ مدى الحياة، الإنجازات، السلاسل، أسماء وتواريخ الجلسات`);
  console.log(`\n  ب. حذف الجلسات الأقدم كاملة`);
  console.log(`     يوفّر    : ${mb(oldBytes)}  (${Math.round(oldBytes/totalBytes*100)}% من الكل)`);
  console.log(`     يخسر    : ${oldCount} جلسة نهائياً`);
  console.log(`     ويكسر   : عدّاد «مدى الحياة» مشتقّ من عدّ هذه المستندات —`);
  console.log(`               كل شارة إنجاز تقرأ منه، والسلاسل تُحسب من التواريخ.`);
  const diff = oldBytes - oldLogBytes;
  console.log(`\n  الفرق بينهما: ${mb(diff)} فقط — وهو ثمن كل ما يخسره (ب).`);

  // أثقل المستخدمين: هل المشكلة عامة أم عند قلّة؟
  const top = [...perUser.entries()].sort((a,b) => b[1].bytes - a[1].bytes).slice(0,5);
  console.log("\nأثقل ٥ حسابات:");
  top.forEach(([uid,u]) =>
    console.log(`  ${uid}  ${u.n} جلسة  ${kb(u.bytes)}`));

  // النموّ — محسوباً من حجم الجلسة، لا من المتوسّط الحالي.
  //
  // «متوسّط لكل حساب» يضلّل هنا: معظم الحسابات بلا جلسة واحدة، فالمتوسّط
  // يقيس مدى عدم استعمال التطبيق بعد، لا ما سيكلّفه حين يُستعمل. الرقم
  // الذي يهمّ هو حجم الجلسة مضروباً في عدد الجلسات التي يتوقّع أن يسجّلها
  // لاعب نشط في سنة.
  const perSession = totalBytes / all.length;
  const perActiveYear = perSession * 4 * 52;     // أربع جلسات أسبوعياً
  console.log(`\nالنموّ`);
  console.log(`  الجلسة الواحدة        : ${(perSession/1024).toFixed(1)} KB`);
  console.log(`  لاعب نشط (٤ جلسات/أسبوع): ${mb(perActiveYear)} بالسنة`);
  for (const n of [100, 500, 1000]) {
    const y = perActiveYear * n;
    const pct = Math.round(y / 1073741824 * 100);
    console.log(`  ${String(n).padStart(4)} لاعب نشط         : ${mb(y)} بالسنة  (${pct}% من الحصة المجانية)`);
  }
  console.log(`  الحصة المجانية: 1 GB.`);
  console.log(`\n  اليوم: ${mb(totalBytes)} — أي ${(1073741824/totalBytes).toFixed(0)}× أقل من الحصة.\n`);
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
