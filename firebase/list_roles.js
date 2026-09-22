/**
 * يسرد حسابات كل دور. قراءة فقط.
 *
 *   node firebase/list_roles.js
 *
 * لاختبار الراوتر بعد توحيد حرّاس الحظر: كل دور يجب أن يهبط على لوحته هو.
 * هذا السكربت يقول بأيّ بريد تسجّل الدخول لتجربة كلٍّ منها.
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

// اللوحة التي يجب أن يهبط عليها كل دور — من homeRouteForCurrentRole في
// app_router.dart. إن هبط أحدهم على غيرها فالراوتر مكسور.
const HOME = {
  super_admin: "/super_admin",
  superadmin: "/super_admin",
  admin: "/admin",
  owner: "/admin",
  gym_admin: "/admin",
  coach: "/coach_dashboard",
  player: "/dashboard",
};

(async () => {
  const headers = { Authorization: `Bearer ${await token()}` };
  const docs = [];
  let pageToken = "";
  do {
    const p = new URLSearchParams({ pageSize: "300" });
    if (pageToken) p.set("pageToken", pageToken);
    for (const f of ["email", "role", "gymId", "isActive", "isFrozen", "subscriptionEnd", "name", "firstName"]) {
      p.append("mask.fieldPaths", f);
    }
    const r = await fetch(`${FS}/users?${p}`, { headers });
    if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
    const b = await r.json();
    (b.documents || []).forEach((d) => docs.push(d));
    pageToken = b.nextPageToken || "";
  } while (pageToken);

  const byRole = {};
  docs.forEach((d) => {
    const role = (str(d, "role") || "(بلا دور)").toLowerCase();
    (byRole[role] ||= []).push(d);
  });

  console.log(`\n${docs.length} مستخدم\n` + "═".repeat(64));
  for (const role of Object.keys(byRole).sort()) {
    const list = byRole[role];
    console.log(`\n${role}  (${list.length})   ← يجب أن يهبط على ${HOME[role] || "؟"}`);
    list.slice(0, 5).forEach((d) =>
      console.log(`   ${str(d, "email").padEnd(44)} ${str(d, "gymId")}`)
    );
    if (list.length > 5) console.log(`   … و${list.length - 5} غيرهم`);
  }

  // حسابات محظورة — لاختبار الحارس الموحّد، وهي التي كانت تدور
  const now = new Date();
  const blocked = docs.filter((d) => {
    const end = str(d, "subscriptionEnd");
    const expired = end && new Date(end) < now;
    return bool(d, "isFrozen") === true || bool(d, "isActive") === false || expired;
  });
  console.log("\n" + "═".repeat(64));
  console.log(`\nحسابات محظورة — لاختبار شاشات الحظر  (${blocked.length})`);
  blocked.slice(0, 10).forEach((d) => {
    const why = [
      bool(d, "isFrozen") === true ? "مجمّد" : null,
      bool(d, "isActive") === false ? "موقوف" : null,
      str(d, "subscriptionEnd") && new Date(str(d, "subscriptionEnd")) < now ? "اشتراك منتهٍ" : null,
    ].filter(Boolean).join(" + ");
    console.log(`   ${str(d, "email").padEnd(44)} ${why}`);
  });
  if (!blocked.length) {
    console.log("   لا يوجد — جمّد حساباً تجريبياً من لوحة الأدمن لاختبار الحارس.");
  }
  console.log();
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
