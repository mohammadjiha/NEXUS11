/**
 * يرفع خطة نادي جاما إلى coachWorkoutTemplates.
 *
 * التشغيل من جذر المشروع:
 *   node tools/upload_gama_plan.js            <- عرض فقط، لا يكتب شيئاً
 *   node tools/upload_gama_plan.js --commit   <- يكتب فعلياً
 *
 * لماذا خطوتان؟ لأن coachWorkoutTemplates يُستعلم عنه بـ gymId + coachId معاً.
 * لو كان أيّهما خطأ، يُكتب المستند بنجاح ولا يظهر للمدرّب أبداً - فشل صامت.
 * فالتشغيل الأول يطبع ما وجده لتؤكّده بعينك قبل الكتابة.
 */
const admin = require("firebase-admin");
const fs = require("fs");
const path = require("path");

admin.initializeApp({ projectId: "nexus-90e55" });
const db = admin.firestore();

const COMMIT = process.argv.includes("--commit");
const plan = JSON.parse(
  fs.readFileSync(path.join(__dirname, "gama_plan.json"), "utf8")
);

(async () => {
  // ── النادي ────────────────────────────────────────────────────────────────
  const gyms = await db.collection("gyms").get();
  const matches = gyms.docs.filter((d) => {
    const n = `${d.data().name || ""} ${d.data().nameAr || ""}`;
    return /جاما|gama|jama/i.test(n);
  });

  if (matches.length === 0) {
    console.log("\n✗ ما لقيت نادي اسمه جاما. الأندية الموجودة:");
    gyms.docs.forEach((d) =>
      console.log(`   ${d.id}  ${d.data().nameAr || d.data().name || "(بلا اسم)"}`)
    );
    return;
  }
  if (matches.length > 1) {
    console.log("\n✗ أكثر من نادٍ طابق:");
    matches.forEach((d) => console.log(`   ${d.id}  ${d.data().nameAr || d.data().name}`));
    return;
  }

  const gym = matches[0];
  console.log(`\nالنادي:  ${gym.data().nameAr || gym.data().name}`);
  console.log(`gymId:   ${gym.id}`);

  // ── المدرّب ───────────────────────────────────────────────────────────────
  const coaches = await db
    .collection("users")
    .where("gymId", "==", gym.id)
    .where("role", "==", "coach")
    .get();

  if (coaches.empty) {
    console.log("\n✗ ما في مدرّب مسجّل بهالنادي. القالب لازم coachId موجود.");
    return;
  }
  console.log(`\nالمدرّبون (${coaches.size}):`);
  coaches.docs.forEach((d, i) =>
    console.log(`   ${i === 0 ? "→" : " "} ${d.id}  ${d.data().name || d.data().email || ""}`)
  );

  const coach = coaches.docs[0];
  if (coaches.size > 1) {
    console.log("\n   ⚠️ أكثر من مدرّب - رح أستعمل الأول (←). عدّله إذا بدك غيره.");
  }

  // ── ملخّص ─────────────────────────────────────────────────────────────────
  console.log(`\nالقالب: ${plan.name}`);
  for (const [day, r] of Object.entries(plan.days)) {
    console.log(`   ${day}  ${r.routineName}`);
    r.exercises.forEach((e) =>
      console.log(`         ${String(e.sets)}×${e.reps}  ${e.name}  (${e.note})`)
    );
  }

  if (!COMMIT) {
    console.log("\n── عرض فقط. ما انكتب إشي. ──");
    console.log("للرفع الفعلي:  node tools/upload_gama_plan.js --commit\n");
    return;
  }

  const ref = db.collection("coachWorkoutTemplates").doc();
  await ref.set({
    name: plan.name,
    gymId: gym.id,
    coachId: coach.id,
    days: plan.days,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  console.log(`\n✅ انرفع. معرّف القالب: ${ref.id}\n`);
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
