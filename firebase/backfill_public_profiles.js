/**
 * يعبّئ publicProfiles للأعضاء الموجودين.
 *
 *   node firebase/backfill_public_profiles.js            <- عرض فقط
 *   node firebase/backfill_public_profiles.js --commit   <- كتابة
 *
 * لماذا يلزم
 * ──────────
 * syncPublicProfile تعمل عند الكتابة على users/{uid}، فهي لا ترى من كان
 * موجوداً قبل نشرها. بدون هذه التعبئة تبقى قائمة المتصدّرين فارغة حتى
 * يعدّل كل لاعب شيئاً في ملفه — أي أنها تمتلئ بالصدفة وعلى أشهر.
 *
 * تكتب الحقول نفسها التي تكتبها الدالة، بالمنطق نفسه: الاسم من
 * firstName/lastName ثم name ثم displayName، وmaxWeight أثقلُ رقم في
 * personalRecords. أي اختلاف هنا يعني أن اللاعب يظهر بشكل اليوم ثم يتبدّل
 * شكله أول مرة يلمس فيها ملفه.
 *
 * يستثني ما تستثنيه: المحذوفين ومن ليس دوره player.
 */
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const COMMIT = process.argv.includes("--commit");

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
// اسم المستند في :commit هو مسار مورد، لا رابط. تمرير BASE كما هو ردّته
// الواجهة بـ«lacks projects at index 0» — الرابط يبدأ بـhttps لا بـprojects.
const DOC = `projects/${projectId}/databases/(default)/documents`;

const S = (d, f) => d.fields?.[f]?.stringValue ?? "";
const N = (d, f) => {
  const v = d.fields?.[f];
  if (!v) return 0;
  const n = Number(v.integerValue ?? v.doubleValue ?? 0);
  return Number.isFinite(n) ? n : 0;
};
const B = (d, f) => d.fields?.[f]?.booleanValue === true;

function fv(v) {
  if (v && typeof v === "object" && !Array.isArray(v)) {
    return {
      mapValue: {
        fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, fv(x)])),
      },
    };
  }
  if (typeof v === "boolean") return { booleanValue: v };
  if (typeof v === "number")
    return Number.isInteger(v) ? { integerValue: v } : { doubleValue: v };
  return { stringValue: String(v ?? "") };
}

(async () => {
  const headers = {
    Authorization: `Bearer ${await getToken()}`,
    "Content-Type": "application/json",
  };

  console.log("\nقراءة users …");
  const users = [];
  let pageToken = "";
  do {
    const p = new URLSearchParams({ pageSize: "300" });
    if (pageToken) p.set("pageToken", pageToken);
    const r = await fetch(`${BASE}/users?${p}`, { headers });
    if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
    const b = await r.json();
    (b.documents || []).forEach((d) => users.push(d));
    pageToken = b.nextPageToken || "";
  } while (pageToken);
  console.log(`  ${users.length} مستخدم`);

  const rows = [];
  let skippedRole = 0, skippedDeleted = 0, noGym = 0;

  for (const d of users) {
    const uid = d.name.split("/").pop();
    if (B(d, "deleted")) { skippedDeleted++; continue; }
    if (S(d, "role") !== "player") { skippedRole++; continue; }
    const gymId = S(d, "gymId");
    if (!gymId) { noGym++; continue; }

    const name =
      [S(d, "firstName"), S(d, "lastName")].filter(Boolean).join(" ").trim() ||
      S(d, "name") || S(d, "displayName") || "";

    // الأرقام القياسية: أثقل خمسة بالاسم، وأثقلها رقماً مفرداً.
    // نفس منطق topRecords في الدالة — أي اختلاف هنا يعني أن اللاعب يظهر
    // بشكلٍ اليوم ويتبدّل شكله أول مرة يلمس فيها ملفه.
    const prRaw = d.fields?.personalRecords?.mapValue?.fields || {};
    const prs = Object.entries(prRaw)
      .map(([k, v]) => [k, Number(v.doubleValue ?? v.integerValue ?? 0)])
      .filter(([, v]) => Number.isFinite(v) && v > 0)
      .sort((a, b) => b[1] - a[1]);
    const personalRecords = Object.fromEntries(prs.slice(0, 5));
    const maxWeight = prs.length ? prs[0][1] : 0;

    rows.push({
      uid, gymId, name,
      photoUrl: S(d, "photoUrl"),
      avatarId: S(d, "avatarId"),
      trophies: N(d, "trophies") || N(d, "cups"),
      strengthPoints: N(d, "strengthPoints"),
      maxWeight,
      personalRecords,
      currentStreak: N(d, "currentStreak"),
      totalWorkouts: N(d, "totalSessionsCompleted"),
      joinedAt: d.fields?.createdAt?.timestampValue || "",
    });
  }

  console.log(`\nسيُكتب : ${rows.length}`);
  console.log(`  تُخطّي : ${skippedRole} (ليسوا لاعبين) · ${skippedDeleted} (محذوفون) · ${noGym} (بلا نادٍ)`);

  const byGym = {};
  rows.forEach((r) => (byGym[r.gymId] = (byGym[r.gymId] || 0) + 1));
  console.log("\n  حسب النادي:");
  Object.entries(byGym).sort((a, b) => b[1] - a[1]).forEach(([g, n]) =>
    console.log(`     ${g.padEnd(14)} ${n}`));

  const noName = rows.filter((r) => !r.name).length;
  const withPic = rows.filter((r) => r.photoUrl || r.avatarId).length;
  console.log(`\n  بلا اسم   : ${noName}${noName ? "  ← سيظهرون فارغين في القائمة" : ""}`);
  console.log(`  لهم صورة  : ${withPic}/${rows.length}`);

  const withPR = rows.filter((r) => Object.keys(r.personalRecords).length).length;
  console.log(`  لهم أرقام قياسية: ${withPR}/${rows.length}`);

  console.log("\n  أعلى ٥ بالكؤوس:");
  [...rows].sort((a, b) => b.trophies - a.trophies).slice(0, 5).forEach((r, i) => {
    const n = Object.keys(r.personalRecords).length;
    console.log(`     ${i + 1}. ${(r.name || "(بلا اسم)").padEnd(28)} ${r.trophies} 🏆  ` +
      `${r.maxWeight || "—"} kg · ${n} رقم · ${r.totalWorkouts} تمرين`);
  });

  if (!COMMIT) {
    console.log("\n── عرض فقط. ما انكتب إشي. ──");
    console.log("للكتابة:  node firebase/backfill_public_profiles.js --commit\n");
    return;
  }

  for (let i = 0; i < rows.length; i += 400) {
    const chunk = rows.slice(i, i + 400);
    const writes = chunk.map((r) => ({
      update: {
        name: `${DOC}/publicProfiles/${r.uid}`,
        fields: Object.fromEntries(
          Object.entries(r).map(([k, v]) => [k, fv(v)])
        ),
      },
    }));
    const res = await fetch(`${BASE}:commit`, {
      method: "POST", headers, body: JSON.stringify({ writes }),
    });
    if (!res.ok) throw new Error(`${res.status} ${await res.text()}`);
    console.log(`  دفعة ${Math.floor(i / 400) + 1}: ${chunk.length} ✓`);
  }
  console.log(`\n✅ انكتب ${rows.length} ملف عام.\n`);
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
