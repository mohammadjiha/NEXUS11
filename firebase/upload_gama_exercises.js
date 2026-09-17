/**
 * يرفع تمارين نادي قاما الـ23 إلى مجموعة `exercises`.
 *
 *   node firebase/upload_gama_exercises.js            <- عرض فقط
 *   node firebase/upload_gama_exercises.js --commit   <- كتابة فعلية
 *
 * يستعير توكن الوصول من firebase-tools المثبّت عالمياً - نفس نمط
 * upload_foods.js. لا firebase-admin ولا مفتاح حساب خدمة ولا ADC:
 * `firebase login` الموجود أصلاً يكفي.
 *
 * معرّف المستند مشتق من الاسم الإنجليزي لا عشوائي، فإعادة التشغيل
 * تحدّث نفس المستندات بدل أن تُنشئ نسخاً مكرّرة.
 */
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const collection = "exercises";
const COMMIT = process.argv.includes("--commit");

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

function firestoreValue(value) {
  if (value === null || value === undefined) return { nullValue: null };
  if (Array.isArray(value)) return { arrayValue: { values: value.map(firestoreValue) } };
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number") {
    return Number.isInteger(value) ? { integerValue: value } : { doubleValue: value };
  }
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "object") {
    return {
      mapValue: {
        fields: Object.fromEntries(
          Object.entries(value).map(([k, v]) => [k, firestoreValue(v)])
        ),
      },
    };
  }
  throw new Error(`قيمة غير مدعومة: ${value}`);
}

const idOf = (name) =>
  name.toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "");

const docs = JSON.parse(
  fs.readFileSync(path.resolve(__dirname, "..", "tools", "gama_exercises.json"), "utf8")
);

(async () => {
  const token = await getCliAccessToken();
  const headers = {
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
  };

  // ما الموجود الآن؟ المجموعة يُفترض أنها فارغة.
  const listUrl =
    `https://firestore.googleapis.com/v1/projects/${projectId}` +
    `/databases/(default)/documents/${collection}?pageSize=300`;
  const listRes = await fetch(listUrl, { headers });
  const listBody = await listRes.json();
  const existing = listBody.documents || [];
  console.log(`\nمستندات موجودة في ${collection}: ${existing.length}`);
  if (existing.length) {
    console.log("  ⚠️ المجموعة ليست فارغة - راجعها قبل المتابعة:");
    existing.slice(0, 10).forEach((d) => {
      const id = d.name.split("/").pop();
      const ar = d.fields?.NameAr?.stringValue || d.fields?.Name?.stringValue || "";
      console.log(`     ${id}  ${ar}`);
    });
  }

  console.log(`\nسيُكتب ${docs.length} مستند:`);
  docs.forEach((d) => {
    const vid = d.VideoLink && d.VideoLink !== "None" ? "🎬" : "  ";
    console.log(`  ${vid} ${String(d.sortIndex).padStart(2)}  ${d.NameAr}`);
  });

  if (!COMMIT) {
    console.log("\n── عرض فقط. ما انكتب إشي. ──");
    console.log("للرفع:  node firebase/upload_gama_exercises.js --commit\n");
    return;
  }

  const writes = docs.map((d) => ({
    update: {
      name:
        `projects/${projectId}/databases/(default)/documents/` +
        `${collection}/${idOf(d.Name)}`,
      fields: Object.fromEntries(
        Object.entries(d).map(([k, v]) => [k, firestoreValue(v)])
      ),
    },
  }));

  const res = await fetch(
    `https://firestore.googleapis.com/v1/projects/${projectId}` +
      `/databases/(default)/documents:commit`,
    { method: "POST", headers, body: JSON.stringify({ writes }) }
  );
  if (!res.ok) throw new Error(`${res.status} ${await res.text()}`);
  console.log(`\n✅ انرفع ${docs.length} مستند.\n`);
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
