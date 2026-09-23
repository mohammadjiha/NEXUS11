/**
 * ينزّل قواعد فايرستور المنشورة فعلياً ويقارنها بالملف. قراءة فقط.
 *
 *   node firebase/diff_live_rules.js
 *
 * لماذا
 * ─────
 * حساب لاعب — دوره player، مؤكَّد — يقرأ ملفات بقية أعضاء ناديه: الهاتف
 * والبريد والوزن والطول والاشتراك والمبالغ. وملف القواعد في المستودع لا
 * يحوي قاعدة واحدة تسمح بذلك: خمس قواعد قراءة على users/{userId}، كلّها
 * إمّا للسوبر أدمن، أو لصاحب الملف، أو للطاقم، أو للمدرّب على ملف طاقم
 * آخر. قُرئت الكتلة كاملةً ثم استُخرجت آلياً، والنتيجة واحدة.
 *
 * وfirebase deploy يقول "already up to date" — أي أن المنشور يطابق الملف.
 *
 * هذان لا يجتمعان. أحدهما كاذب، ولا سبيل لمعرفة أيّهما بقراءة الملف مرّة
 * سادسة. هذا السكربت يجلب النصّ المنشور من Rules API ويقارنه بالبايت،
 * فينتهي الجدل.
 */
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const LOCAL = path.resolve(__dirname, "firestore.rules");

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

(async () => {
  const headers = { Authorization: `Bearer ${await getToken()}` };
  const API = "https://firebaserules.googleapis.com/v1";

  // الإصدار المنشور حالياً على cloud.firestore
  const relRes = await fetch(
    `${API}/projects/${projectId}/releases?pageSize=50`, { headers });
  if (!relRes.ok) throw new Error(`releases: ${relRes.status} ${await relRes.text()}`);
  const releases = (await relRes.json()).releases || [];

  console.log(`\nالإصدارات المنشورة (${releases.length}):`);
  releases.forEach((r) =>
    console.log(`  ${r.name.split("/").pop().padEnd(28)} ${r.updateTime}`));

  const fsRel = releases.find((r) => r.name.endsWith("/cloud.firestore"));
  if (!fsRel) throw new Error("ما في إصدار منشور لـ cloud.firestore");

  const rulesetId = fsRel.rulesetName.split("/").pop();
  console.log(`\nالمنشور على cloud.firestore: ${rulesetId}`);
  console.log(`  آخر تحديث: ${fsRel.updateTime}`);

  const rsRes = await fetch(
    `${API}/projects/${projectId}/rulesets/${rulesetId}`, { headers });
  if (!rsRes.ok) throw new Error(`ruleset: ${rsRes.status} ${await rsRes.text()}`);
  const rs = await rsRes.json();
  const files = rs.source?.files || [];
  const live = files.map((f) => f.content).join("\n");

  const local = fs.readFileSync(LOCAL, "utf8");
  const norm = (s) => s.replace(/\r\n/g, "\n").trimEnd();

  console.log(`\n  المنشور: ${live.split("\n").length} سطر`);
  console.log(`  الملف   : ${local.split("\n").length} سطر`);

  if (norm(live) === norm(local)) {
    console.log("\n✅ متطابقان بالبايت.");
    console.log("   فالمنشور هو هذا الملف، ولا قاعدة فيه تسمح للاعب بقراءة");
    console.log("   ملف لاعب آخر — ومع ذلك القراءة تنجح. الخلل إذن ليس في");
    console.log("   النصّ: راجع إن كان للمشروع أكثر من قاعدة بيانات، أو إن");
    console.log("   كان التطبيق يقرأ عبر مسار لا تحكمه هذه القواعد.\n");
    // ما هي قواعد القراءة على users في المنشور؟ نطبعها من النصّ الحيّ.
  } else {
    console.log("\n🚨 مختلفان — المنشور ليس هذا الملف.\n");
    fs.writeFileSync("/tmp/live.rules", live);
    console.log("   حُفظ المنشور في /tmp/live.rules");
    console.log("   قارنهما:  diff /tmp/live.rules firebase/firestore.rules\n");
  }

  // في الحالتين: اطبع قواعد القراءة على users كما هي في المنشور.
  const L = live.split("\n");
  const start = L.findIndex((l) => l.includes("match /users/{userId}"));
  if (start < 0) {
    console.log("⚠️ ما في match /users/{userId} بالمنشور إطلاقاً!\n");
    return;
  }
  let depth = 0, end = start;
  for (let i = start; i < L.length; i++) {
    const c = L[i].replace(/\/\/.*$/, "");
    depth += (c.match(/\{/g) || []).length - (c.match(/\}/g) || []).length;
    if (depth === 0 && i > start) { end = i; break; }
  }
  console.log("قواعد القراءة على users/{userId} في المنشور (المستوى الأول):\n");
  let d = 0;
  for (let i = start; i <= end; i++) {
    const c = L[i].replace(/\/\/.*$/, "");
    const before = d;
    d += (c.match(/\{/g) || []).length - (c.match(/\}/g) || []).length;
    if (before === 1 && /allow[^:]*\bread\b/.test(c)) {
      let stmt = L[i].trim(), j = i;
      while (!stmt.includes(";") && j < end) stmt += " " + L[++j].trim();
      console.log(`  ${String(i + 1).padStart(5)}  ${stmt.replace(/\s+/g, " ").slice(0, 160)}`);
    }
  }
  console.log();
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
