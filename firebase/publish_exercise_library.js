/**
 * يبني مكتبة التمارين ملفاً جافاسكربت بجانب صفحة السوبر أدمن.
 *
 *   node firebase/publish_exercise_library.js            <- عرض فقط
 *   node firebase/publish_exercise_library.js --commit   <- كتابة الملف
 *
 * الناتج: nexus_admin_exercises.js بجذر المشروع، تحمّله الصفحة بوسم
 * <script>. شغّله من جديد كلما تغيّرت المكتبة.
 *
 * لماذا ملف محلي ولا Storage ولا Firestore
 * ────────────────────────────────────────
 * جُرّب الرفع إلى Storage أولاً، فسقط على «Failed to fetch»: صفحة تُفتح من
 * القرص أصلها `null`، وطلب fetch إلى نطاق آخر يخضع لـCORS ولإعدادات
 * الحاوية ولقواعد التخزين — ثلاثة أشياء تقف بين زرّ وبيانات ثابتة لا
 * تتغيّر. أما وسم <script> فلا يخضع لـCORS إطلاقاً، ويعمل من القرص ومن
 * أي استضافة وبلا إنترنت.
 *
 * ومجموعة `exercises` في Firestore ليست مكاناً لها: التطبيق يدمج كل ما
 * يجده فيها فوق نسخته المرفقة، فرفع المكتبة إليها يعني أن كل لاعب ينزّل
 * 1,189 مستنداً في كل تشغيل — خارج الحصة المجانية عند نحو 42 مستخدماً
 * يومياً.
 *
 * ولماذا لا تُكتب الأسماء يدوياً: اسم التمرين هو المفتاح الذي يُطابَق عليه
 * الفيديو والمفضّلة والسجلّ. حرف واحد مختلف ووصل اللاعب تمرين بلا فيديو،
 * بلا أي خطأ يُعلِن ذلك. الصفحة تختار من المكتبة نفسها، فالاسم مطابق حكماً.
 */
const fs = require("fs");
const path = require("path");

const COMMIT = process.argv.includes("--commit");
const dest = path.resolve(__dirname, "..", "nexus_admin_exercises.js");

(async () => {
  const src = path.resolve(__dirname, "..", "assets", "data", "all_exercises.json");
  const raw = fs.readFileSync(src, "utf8");
  const data = JSON.parse(raw);

  // Only what the page needs. The asset carries warnings, mechanics, force
  // type and more per exercise — none of which the builder shows, and all of
  // which would triple what the browser downloads.
  const slim = [];
  const walk = (node, group) => {
    if (Array.isArray(node)) return node.forEach((x) => walk(x, group));
    if (!node || typeof node !== "object") return;
    if (typeof node.Name === "string" || typeof node.name === "string") {
      const name = node.Name || node.name;
      slim.push({
        name,
        nameAr: node.NameAr || node.nameAr || "",
        muscle: node.TargetMuscleGroup || node.targetMuscleGroup || group || "",
        level: node.ExperienceLevel || node.experienceLevel || "",
        equipment: node.EquipmentRequired || node.equipmentRequired || "",
        video: node.VideoLink || node.videoLink || "",
      });
      return;
    }
    for (const [k, v] of Object.entries(node)) walk(v, group || k);
  };
  walk(data, "");

  const out = JSON.stringify({ version: 1, count: slim.length, exercises: slim });
  const kb = (n) => `${Math.round(n / 1024)} KB`;

  console.log(`\nالمصدر : ${path.relative(process.cwd(), src)}  (${kb(raw.length)})`);
  console.log(`التمارين: ${slim.length}`);
  console.log(`الناتج  : ${kb(out.length)}  →  ${path.relative(process.cwd(), dest)}`);

  const withVideo = slim.filter((e) => e.video && e.video !== "None").length;
  const withAr = slim.filter((e) => e.nameAr).length;
  console.log(`\n  فيديو    : ${withVideo}/${slim.length}`);
  console.log(`  اسم عربي : ${withAr}/${slim.length}`);
  const groups = [...new Set(slim.map((e) => e.muscle).filter(Boolean))];
  console.log(`  مجموعات  : ${groups.length}  (${groups.slice(0, 6).join("، ")}…)`);

  console.log("\n  عيّنة:");
  slim.slice(0, 3).forEach((e) =>
    console.log(`     ${e.name}  [${e.muscle}]  ${e.video ? "🎬" : "  "}`)
  );

  if (slim.length < 1000) {
    throw new Error(
      `لم يُستخرج إلا ${slim.length} تمريناً — بنية الملف غير متوقّعة. توقّف قبل الرفع.`
    );
  }

  if (!COMMIT) {
    console.log("\n── عرض فقط. ما انكتب إشي. ──");
    console.log("للكتابة:  node firebase/publish_exercise_library.js --commit\n");
    return;
  }

  // متغيّر عام لا وحدة: الصفحة تحمّله بوسم <script> عادي، والوسوم العادية
  // تُنفَّذ قبل وحدات type="module"، فالمكتبة جاهزة قبل أن يعمل أي شيء.
  const js =
    "// مولّد — لا تعدّله بالإيد.\n" +
    "// أعِد توليده:  node firebase/publish_exercise_library.js --commit\n" +
    `// ${slim.length} تمريناً من assets/data/all_exercises.json\n` +
    `window.EXERCISE_LIBRARY = ${out};\n`;

  fs.writeFileSync(dest, js, "utf8");
  console.log(`\n✅ انكتب: ${path.relative(process.cwd(), dest)}  (${kb(js.length)})`);
  console.log("   الصفحة بتحمّله بوسم <script> — بلا شبكة وبلا CORS.\n");
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
