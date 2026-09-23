/**
 * ينشئ قالب تمرين مشتركاً — للتجريب، قبل أن تُبنى واجهة السوبر أدمن.
 *
 *   node firebase/make_shared_template.js                      <- عرض فقط
 *   node firebase/make_shared_template.js --commit             <- لكل النوادي
 *   node firebase/make_shared_template.js --gym GYM-2847 --commit
 *   node firebase/make_shared_template.js --list               <- ماذا يوجد
 *   node firebase/make_shared_template.js --remove <id> --commit
 *
 * يكتب نفس الشكل الذي ستكتبه الصفحة لاحقاً:
 *
 *   visibleToGyms: ['*']          كل النوادي
 *   visibleToGyms: ['GYM-2847']   نادٍ واحد
 *   createdByRole: 'super_admin'  ← يجعله للقراءة عند المدرّب
 *
 * الغاية أن تتأكد من الأساس قبل بناء الواجهة فوقه: افتح حساب مدرّب بعد
 * التنفيذ، ويجب أن ترى القالب في «قوالبي» بشارة «من الإدارة»، بقائمة
 * تعرض الإرسال والنسخ فقط.
 */
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const COMMIT = process.argv.includes("--commit");
const LIST = process.argv.includes("--list");
const arg = (name) => {
  const i = process.argv.indexOf(name);
  return i >= 0 ? process.argv[i + 1] : null;
};
const gymArg = arg("--gym");
const removeId = arg("--remove");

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

function fv(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(fv) } };
  if (typeof v === "boolean") return { booleanValue: v };
  if (typeof v === "number")
    return Number.isInteger(v) ? { integerValue: v } : { doubleValue: v };
  if (typeof v === "string") return { stringValue: v };
  if (typeof v === "object")
    return {
      mapValue: {
        fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, fv(x)])),
      },
    };
  throw new Error(`قيمة غير مدعومة: ${v}`);
}

// Slot keys, Saturday first — CoachWorkoutTemplate.slotOrder. They are
// storage keys, not a schedule; the player's week is a pool.
const ex = (name, muscle, sets, reps) => ({
  name, muscleGroup: muscle, sets, reps, restTime: 75, weight: 0,
});
const DEMO = {
  SAT: {
    id: "coach_sat", category: "Chest", routineName: "دفع — صدر وكتف وتراي",
    description: "من الإدارة",
    exercises: [
      ex("Barbell Bench Press Video Exercise Guide", "Chest", 4, "6-8"),
      ex("Incline Dumbbell Bench Press Video Exercise Guide", "Chest", 3, "8-12"),
      ex("Dumbbell Shoulder Press Video Exercise Guide", "Shoulders", 3, "8-12"),
      ex("Triceps Pushdown Video Exercise Guide", "Triceps", 3, "10-15"),
    ],
  },
  SUN: {
    id: "coach_sun", category: "Back", routineName: "سحب — ظهر وباي",
    description: "من الإدارة",
    exercises: [
      ex("Lat Pull Down Video Exercise Guide", "Back", 4, "8-12"),
      ex("Seated Cable Row Video Exercise Guide", "Back", 3, "8-12"),
      ex("Barbell Curl Video Exercise Guide", "Biceps", 3, "10-12"),
    ],
  },
  MON: {
    id: "coach_mon", category: "Legs", routineName: "أرجل",
    description: "من الإدارة",
    exercises: [
      ex("Barbell Squat Video Exercise Guide", "Quadriceps", 4, "6-10"),
      ex("Romanian Deadlift Video Exercise Guide", "Hamstrings", 3, "8-12"),
      ex("Leg Press Video Exercise Guide", "Quadriceps", 3, "10-15"),
    ],
  },
};

(async () => {
  const headers = {
    Authorization: `Bearer ${await getToken()}`,
    "Content-Type": "application/json",
  };

  if (LIST) {
    const r = await fetch(`${BASE}/coachWorkoutTemplates?pageSize=300`, { headers });
    const b = await r.json();
    const docs = b.documents || [];
    const shared = docs.filter((d) => d.fields?.visibleToGyms);
    console.log(`\n${docs.length} قالب، منها ${shared.length} مشترك\n`);
    shared.forEach((d) => {
      const to = (d.fields.visibleToGyms.arrayValue.values || [])
        .map((v) => v.stringValue).join(", ");
      console.log(`  ${d.name.split("/").pop()}`);
      console.log(`     ${d.fields.name?.stringValue}`);
      console.log(`     → ${to === "*" ? "كل النوادي" : to}\n`);
    });
    return;
  }

  if (removeId) {
    console.log(`\nسيُحذف القالب: ${removeId}`);
    if (!COMMIT) {
      console.log("\n── عرض فقط. أضف --commit للتنفيذ. ──\n");
      return;
    }
    const r = await fetch(`${BASE}/coachWorkoutTemplates/${removeId}`, {
      method: "DELETE", headers,
    });
    if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
    console.log("✅ انحذف.\n");
    return;
  }

  const visibleTo = gymArg ? [gymArg] : ["*"];
  const name = gymArg ? `برنامج الإدارة — ${gymArg}` : "برنامج الإدارة — ٣ أيام";

  console.log(`\nالقالب  : ${name}`);
  console.log(`مرئي لـ : ${gymArg || "كل النوادي (*)"}`);
  console.log(`التمارين: ${Object.keys(DEMO).length} تمارين بالأسبوع`);
  Object.entries(DEMO).forEach(([slot, r]) =>
    console.log(`   ${slot}  ${r.routineName}  (${r.exercises.length} تمرين)`)
  );
  console.log(
    "\nعند المدرّب: يظهر في «قوالبي» بشارة «من الإدارة»،\n" +
    "وقائمته تعرض «إرسال لمجموعة» و«نسخ لقوالبي» فقط."
  );

  if (!COMMIT) {
    console.log("\n── عرض فقط. ما انكتب إشي. ──");
    console.log("للتنفيذ:  node firebase/make_shared_template.js --commit\n");
    return;
  }

  const body = {
    fields: Object.fromEntries(
      Object.entries({
        name,
        // gymId فارغ للقالب العام: ليس ملكاً لنادٍ بعينه، والرؤية تأتي من
        // visibleToGyms لا منه. قاعدة القراءة الأولى (gymId == ناديك) لن
        // تطابقه، والثانية (visibleToGyms) هي التي تسمح به.
        gymId: gymArg || "",
        // معرّف لا يملكه أي مدرّب، فقاعدة update/delete ترفض الجميع.
        coachId: "__super_admin__",
        createdByRole: "super_admin",
        visibleToGyms: visibleTo,
        days: DEMO,
      }).map(([k, v]) => [k, fv(v)])
    ),
  };
  body.fields.createdAt = { timestampValue: new Date().toISOString() };
  body.fields.updatedAt = { timestampValue: new Date().toISOString() };

  const r = await fetch(`${BASE}/coachWorkoutTemplates`, {
    method: "POST", headers, body: JSON.stringify(body),
  });
  if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
  const created = await r.json();
  console.log(`\n✅ انكتب: ${created.name.split("/").pop()}`);
  console.log("   افتح حساب مدرّب ← «قوالبي».\n");
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
