/**
 * يكتب users/{uid}.phoneKey للحسابات الموجودة.
 *
 *   node firebase/backfill_phone_keys.js            ← عرض فقط، لا يكتب
 *   node firebase/backfill_phone_keys.js --apply    ← يكتب
 *
 * لماذا هذا الملف ضروري قبل النشر
 * ───────────────────────────────
 * resetPasswordViaPhone صارت تستعلم users حيث phoneKey == المفتاح. التريغر
 * syncPhoneKey يملأ الحقل عند أي كتابة على المستند — لكن مستنداً لم يُكتب
 * عليه منذ النشر لن يحمل الحقل، واستعلام لا يجد شيئاً يعني "لا حساب مرتبط
 * بهذا الرقم" لكل من لم يُعدَّل حسابه مؤخراً.
 *
 * أي أنّ نشر الدالة دون تشغيل هذا يكسر الاسترداد للجميع بدل أن يصلحه.
 *
 * الترتيب الصحيح:
 *   ١. انشر التريغر والدالة
 *   ٢. شغّل هذا بـ --apply
 *   ٣. شغّل audit_phone_recovery.js للتأكّد
 */
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const APPLY = process.argv.includes("--apply");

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
const idOf = (d) => d.name.split("/").pop();

// منقول حرفياً عن functions/shared.js، المنقول بدوره عن phone_utils.dart.
function foldDigits(s) {
  let out = "";
  for (const ch of String(s || "")) {
    const c = ch.codePointAt(0);
    if (c >= 0x0660 && c <= 0x0669) out += String.fromCharCode(0x30 + (c - 0x0660));
    else if (c >= 0x06f0 && c <= 0x06f9) out += String.fromCharCode(0x30 + (c - 0x06f0));
    else out += ch;
  }
  return out;
}
const SEP = /[\s()\-. ​-‏‪-‮⁦-⁩]/g;
function normalizePhone(input) {
  let v = foldDigits(input).replace(SEP, "").trim();
  if (!v) return "";
  if (v.startsWith("00")) v = "+" + v.slice(2);
  if (v.startsWith("+")) return v;
  if (v.startsWith("962")) return "+" + v;
  if (v.startsWith("0")) return "+962" + v.slice(1);
  return "+962" + v;
}
function phoneKeyOf(input) {
  const k = normalizePhone(input).replace(/[^0-9]/g, "");
  return k.length >= 11 && k !== "962" ? k : "";
}

(async () => {
  const headers = { Authorization: `Bearer ${await token()}` };

  const docs = [];
  let pageToken = "";
  do {
    const p = new URLSearchParams({ pageSize: "300" });
    if (pageToken) p.set("pageToken", pageToken);
    for (const f of ["phone", "phoneKey", "firstName", "lastName", "isDeleted"]) {
      p.append("mask.fieldPaths", f);
    }
    const r = await fetch(`${FS}/users?${p}`, { headers });
    if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
    const b = await r.json();
    (b.documents || []).forEach((d) => docs.push(d));
    pageToken = b.nextPageToken || "";
  } while (pageToken);

  const writes = [];
  let already = 0, noPhone = 0;
  const byKey = new Map();

  for (const d of docs) {
    const want = phoneKeyOf(str(d, "phone"));
    const have = str(d, "phoneKey");
    if (!want) { noPhone++; continue; }
    if (want) byKey.set(want, (byKey.get(want) || 0) + 1);
    if (want === have) { already++; continue; }
    writes.push({ uid: idOf(d), want, have, d });
  }

  const shared = [...byKey.entries()].filter(([, n]) => n > 1);

  console.log(`\n${"═".repeat(66)}`);
  console.log(`   مستندات            ${docs.length}`);
  console.log(`   بلا رقم صالح       ${noPhone}`);
  console.log(`   المفتاح صحيح أصلاً ${already}`);
  console.log(`   سيُكتب              ${writes.length}`);
  console.log(`   أرقام مشتركة       ${shared.length}  ← هؤلاء سيُسألون أي حساب لهم`);
  console.log("═".repeat(66));

  writes.slice(0, 10).forEach((w) =>
    console.log(`   ${(str(w.d, "firstName") + " " + str(w.d, "lastName")).trim().padEnd(26).slice(0, 26)} → ${w.want}`)
  );
  if (writes.length > 10) console.log(`   … و${writes.length - 10} غيرهم`);

  if (!APPLY) {
    console.log(`\n   عرض فقط. للتنفيذ:  node firebase/backfill_phone_keys.js --apply\n`);
    return;
  }

  // :commit يأخذ اسم المورد كاملاً بادئته projects/ — لا رابط https.
  const DOCROOT = `projects/${projectId}/databases/(default)/documents`;
  let done = 0;
  for (let i = 0; i < writes.length; i += 200) {
    const chunk = writes.slice(i, i + 200);
    const body = {
      writes: chunk.map((w) => ({
        update: {
          name: `${DOCROOT}/users/${w.uid}`,
          fields: { phoneKey: { stringValue: w.want } },
        },
        updateMask: { fieldPaths: ["phoneKey"] },
      })),
    };
    const r = await fetch(
      `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents:commit`,
      { method: "POST", headers: { ...headers, "Content-Type": "application/json" }, body: JSON.stringify(body) }
    );
    if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
    done += chunk.length;
    console.log(`   كُتب ${done}/${writes.length}`);
  }
  console.log(`\n   ✅ تم. شغّل الآن:  node firebase/audit_phone_recovery.js\n`);
})().catch((e) => {
  console.error("\n✖", e.message, "\n");
  process.exit(1);
});
