/**
 * فحص روابط اللاعب بالكوتش قبل نشر قواعد السجلات الصحية. قراءة فقط.
 *
 *   node firebase/coach_link_audit.js                 (المشروع الحقيقي، بصلاحيات gcloud)
 *   FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 node firebase/coach_link_audit.js --project demo-x
 *
 * لماذا
 * ─────
 * القاعدة الجديدة canReadPlayerHealth (firestore.rules) تسمح لأحد الطاقم
 * بقراءة workoutHistory وweeklyReviews للاعب فقط إذا كان assignedCoachUid
 * للاعب هو نفسه: كوتش، أو مالك أو أدمن يدرّب اللاعب بنفسه. أي لاعب بلا
 * assignedCoachUid، أو مربوط بحساب ليس من الطاقم، أو بحساب من نادٍ آخر،
 * سيختفي سجله عن كل الطاقم بعد النشر (اللاعب وحده يراه).
 *
 * يطبع هذا السكربت هذه الحالات بالأعداد والمعرّفات فقط: لا أسماء، لا بريد،
 * ولا أي بيانات صحية. لا يكتب شيئًا.
 */
const path = require("path");

/**
 * The links that would break under canReadPlayerHealth.
 * @param {Array<{id: string, role?: string, gymId?: string, assignedCoachUid?: string}>} users
 */
const STAFF = new Set(["coach", "owner", "admin"]);

function auditCoachLinks(users) {
  const byId = new Map(users.map((u) => [u.id, u]));
  const players = users.filter((u) => (u.role || "").toLowerCase() === "player" && u.gymId);
  const out = {
    players: players.length,
    linked: 0,
    noCoach: [],
    coachMissing: [],
    notACoach: [],
    otherGym: [],
    coachesWithoutPlayers: [],
  };
  const coached = new Set();
  for (const p of players) {
    const c = typeof p.assignedCoachUid === "string" ? p.assignedCoachUid.trim() : "";
    if (!c) { out.noCoach.push(p.id); continue; }
    const coach = byId.get(c);
    if (!coach) { out.coachMissing.push(p.id); continue; }
    // canReadPlayerHealth accepts whoever the player is assigned to, as long
    // as they are staff: a coach, or an owner/admin coaching the player.
    if (!STAFF.has((coach.role || "").toLowerCase())) { out.notACoach.push(p.id); continue; }
    if (coach.gymId !== p.gymId) { out.otherGym.push(p.id); continue; }
    out.linked++;
    coached.add(c);
  }
  for (const u of users) {
    if ((u.role || "").toLowerCase() === "coach" && u.gymId && !coached.has(u.id)) {
      out.coachesWithoutPlayers.push(u.id);
    }
  }
  out.ready = out.noCoach.length + out.coachMissing.length + out.notACoach.length + out.otherGym.length === 0;
  return out;
}

async function main() {
  const i = process.argv.indexOf("--project");
  const projectId = i >= 0 ? process.argv[i + 1] : "nexus-90e55";
  const admin = require(path.join(__dirname, "../functions/node_modules/firebase-admin"));
  admin.initializeApp({ projectId });
  const snap = await admin.firestore().collection("users").select("role", "gymId", "assignedCoachUid").get();
  const users = snap.docs.map((d) => ({ id: d.id, ...d.data() }));
  const r = auditCoachLinks(users);
  const list = (ids) => (ids.length ? ids.join(", ") : "—");
  console.log(`اللاعبون في نوادٍ: ${r.players}`);
  console.log(`مربوطون بكوتش صحيح من نفس النادي: ${r.linked}`);
  console.log(`بلا كوتش (لن يرى أي كوتش سجلهم): ${r.noCoach.length}  ${list(r.noCoach)}`);
  console.log(`الكوتش المسند غير موجود: ${r.coachMissing.length}  ${list(r.coachMissing)}`);
  console.log(`المسند ليس من الطاقم (لا كوتش ولا مالك ولا أدمن): ${r.notACoach.length}  ${list(r.notACoach)}`);
  console.log(`الكوتش من نادٍ آخر: ${r.otherGym.length}  ${list(r.otherGym)}`);
  console.log(`كوتشات بلا لاعبين: ${r.coachesWithoutPlayers.length}`);
  console.log(r.ready ? "النتيجة: لا روابط مكسورة." : "النتيجة: أصلح الروابط أعلاه قبل النشر، أو اقبل ألا يراها أي كوتش.");
  process.exitCode = r.ready ? 0 : 2;
}

if (require.main === module) {
  main().catch((e) => { console.error(e.message); process.exitCode = 1; });
}

module.exports = { auditCoachLinks };
