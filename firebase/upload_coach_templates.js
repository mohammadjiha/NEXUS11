/**
 * يرفع قوالب التمرين إلى coachWorkoutTemplates لكوتش بعينه.
 *
 *   node firebase/upload_coach_templates.js            <- عرض فقط
 *   node firebase/upload_coach_templates.js --commit   <- كتابة فعلية
 *
 * لماذا خطوتان؟ لأن الشاشة تستعلم بـ gymId و coachId معاً. لو كان أحدهما
 * خطأ فالمستند يُكتب بنجاح ولا يظهر للكوتش أبداً — فشل صامت لا رسالة له.
 * فالتشغيل الأول يطبع من وجد لتؤكده بعينك قبل الكتابة.
 *
 * معرّفات المستندات مشتقة من اسم القالب، فإعادة التشغيل تحدّث نفس القوالب
 * بدل أن تنشئ نسخاً مكرّرة في قائمة الكوتش.
 */
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const collection = "coachWorkoutTemplates";
const COMMIT = process.argv.includes("--commit");

// من يملك هذه القوالب. الأسماء تُكتب بأكثر من صورة، فنطابق عدة صور.
// النادي مسجّل باسم "قاما" بالقاف (GYM-2847). نطابق الصورتين لأن
// الاسم يُكتب بالجيم وبالقاف في الكلام.
const GYM_PATTERN = /قاما|قاما|gama|qama|jama/i;
const COACH_PATTERN = /قتيب|qutaib|qtaib|kutaib/i;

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

function fsValue(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(fsValue) } };
  if (typeof v === "boolean") return { booleanValue: v };
  if (typeof v === "number")
    return Number.isInteger(v) ? { integerValue: v } : { doubleValue: v };
  if (typeof v === "string") return { stringValue: v };
  if (typeof v === "object")
    return {
      mapValue: {
        fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, fsValue(x)])),
      },
    };
  throw new Error(`قيمة غير مدعومة: ${v}`);
}

// معرّف ثابت مشتق من اسم القالب. الأسماء عربية، فنأخذ بصمة قصيرة منها
// بدل محاولة تحويلها إلى لاتيني.
function idFor(coachId, name) {
  let h = 0;
  for (let i = 0; i < name.length; i++) h = (h * 31 + name.charCodeAt(i)) >>> 0;
  return `${coachId.slice(0, 8)}_${h.toString(36)}`;
}

const templates = JSON.parse(
  fs.readFileSync(path.resolve(__dirname, "..", "tools", "qutaiba_templates.json"), "utf8")
);

const docsUrl = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents`;

(async () => {
  const token = await getCliAccessToken();
  const headers = { Authorization: `Bearer ${token}`, "Content-Type": "application/json" };

  const get = async (p) => {
    const r = await fetch(`${docsUrl}/${p}`, { headers });
    if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
    return r.json();
  };
  const str = (d, f) => d.fields?.[f]?.stringValue || "";

  // ── النادي ──────────────────────────────────────────────────────────────
  const gyms = (await get("gyms?pageSize=300")).documents || [];
  const gymHits = gyms.filter((d) =>
    GYM_PATTERN.test(`${str(d, "name")} ${str(d, "nameAr")}`)
  );
  if (gymHits.length !== 1) {
    console.log(`\n✗ طابق ${gymHits.length} نادٍ بدل واحد. الأندية:`);
    gyms.forEach((d) =>
      console.log(`   ${d.name.split("/").pop()}  ${str(d, "nameAr") || str(d, "name")}`)
    );
    return;
  }
  const gymId = gymHits[0].name.split("/").pop();
  console.log(`\nالنادي:  ${str(gymHits[0], "nameAr") || str(gymHits[0], "name")}`);
  console.log(`gymId:   ${gymId}`);

  // ── الكوتش ──────────────────────────────────────────────────────────────
  const users = (await get("users?pageSize=1000")).documents || [];
  const coaches = users.filter(
    (d) => str(d, "gymId") === gymId && str(d, "role") === "coach"
  );
  const hits = coaches.filter((d) =>
    COACH_PATTERN.test(`${str(d, "firstName")} ${str(d, "lastName")} ${str(d, "email")}`)
  );

  if (hits.length !== 1) {
    console.log(`\n✗ طابق ${hits.length} كوتش بدل واحد. مدرّبو النادي:`);
    coaches.forEach((d) =>
      console.log(
        `   ${d.name.split("/").pop()}  ${str(d, "firstName")} ${str(d, "lastName")}  ${str(d, "email")}`
      )
    );
    return;
  }
  const coachId = hits[0].name.split("/").pop();
  console.log(`\nالكوتش:  ${str(hits[0], "firstName")} ${str(hits[0], "lastName")}`);
  console.log(`coachId: ${coachId}`);

  // ── ما سيُكتب ───────────────────────────────────────────────────────────
  const ORDER = ["SAT", "SUN", "MON", "TUE", "WED", "THU", "FRI"];
  console.log(`\nالقوالب (${templates.length}):`);
  for (const t of templates) {
    const n = Object.values(t.days).reduce((a, d) => a + d.exercises.length, 0);
    console.log(`\n  ▸ ${t.name}   [${idFor(coachId, t.name)}]`);
    for (const day of ORDER) {
      const r = t.days[day];
      if (!r) continue;
      console.log(`      ${day}  ${r.routineName}  (${r.exercises.length})`);
      r.exercises.forEach((e) =>
        console.log(`            ${e.sets}×${e.reps}  ${e.note}`)
      );
    }
    console.log(`      المجموع: ${n} تمرين`);
  }

  if (!COMMIT) {
    console.log("\n── عرض فقط. ما انكتب إشي. ──");
    console.log("للرفع:  node firebase/upload_coach_templates.js --commit\n");
    return;
  }

  const writes = templates.map((t) => ({
    update: {
      name: `projects/${projectId}/databases/(default)/documents/${collection}/${idFor(coachId, t.name)}`,
      fields: Object.fromEntries(
        Object.entries({
          name: t.name,
          gymId,
          coachId,
          days: t.days,
        }).map(([k, v]) => [k, fsValue(v)])
      ),
    },
  }));

  const res = await fetch(`${docsUrl}:commit`, {
    method: "POST",
    headers,
    body: JSON.stringify({ writes }),
  });
  if (!res.ok) throw new Error(`${res.status} ${await res.text()}`);
  console.log(`\n✅ انرفع ${templates.length} قوالب للكوتش.\n`);
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
