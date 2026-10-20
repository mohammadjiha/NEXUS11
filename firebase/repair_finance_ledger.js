/**
 * يصلّح بيانات المالية القديمة اللي انكتبت قبل إصلاح الشاشة.
 *
 *   node firebase/repair_finance_ledger.js            ← عرض فقط، لا يكتب
 *   node firebase/repair_finance_ledger.js --apply    ← يكتب
 *
 * بيستعمل `firebase login` تبعك (نفس upload_foods_v2.js) — ما في داعي
 * لمفتاح حساب خدمة. للتجربة على المحاكي: FIRESTORE_EMULATOR_HOST=127.0.0.1:8080
 *
 * شو بيصلّح
 * ─────────
 * ١. دفعات بدون gymId — كانت تنكتب هيك لما صاحب النادي أو الكوتش يضيف لاعب
 *    جديد أو الكوتش يعدّل لاعب. شاشة «المالية» بتجيب الدفعات بشرط gymId،
 *    فهاي الدفعات ما كانت تنحسب بالإيرادات أبداً. بياخذ gymId من حساب
 *    اللاعب، ومعه playerUid و playerName إذا ناقصين.
 *
 * ٢. أسماء خطط هي بالأصل تواريخ إكسل (46215 وأخواتها) — الاستيراد كان
 *    يقرأ عمود «تاريخ الاشتراك» كأنه عمود الخطة. بتصير «اشتراك»، على
 *    الدفعات وعلى حساب اللاعب ونسخته في members.
 *
 * وبيطبع (بدون ما يغيّر) اللاعبين اللي المتبقي عندهم ما بيطابق
 * الإجمالي − الخصم − المدفوع، عشان تراجعهم بإيدك: ما بنغيّر دين حدا
 * أوتوماتيكياً.
 */
const path = require("path");
const { execFileSync } = require("child_process");

const args = process.argv.slice(2);
const APPLY = args.includes("--apply");
const projectId = args.find((a) => !a.startsWith("--")) || "nexus-90e55";
const PLAN_FALLBACK = "اشتراك";

const EMULATOR = process.env.FIRESTORE_EMULATOR_HOST;
const ROOT = `projects/${projectId}/databases/(default)/documents`;
const BASE = EMULATOR ? `http://${EMULATOR}/v1` : "https://firestore.googleapis.com/v1";

function requireFirebaseTools(modulePath) {
  const npmRoot =
    process.platform === "win32"
      ? execFileSync("cmd.exe", ["/c", "npm", "root", "-g"], { encoding: "utf8" }).trim()
      : execFileSync("npm", ["root", "-g"], { encoding: "utf8" }).trim();
  return require(path.join(npmRoot, "firebase-tools", "lib", modulePath));
}

async function getCliAccessToken() {
  if (EMULATOR) return "owner"; // the emulator takes any bearer as admin
  const auth = requireFirebaseTools("auth.js");
  const { requireAuth } = requireFirebaseTools("requireAuth.js");
  const apiv2 = requireFirebaseTools("apiv2.js");
  const account = auth.getGlobalDefaultAccount();
  if (!account?.user || !account?.tokens) {
    throw new Error("Firebase CLI is not logged in. Run `firebase login` first.");
  }
  await requireAuth({ user: account.user, tokens: account.tokens, project: projectId });
  return apiv2.getAccessToken();
}

let headers;
async function call(method, url, body) {
  const r = await fetch(url, {
    method,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await r.text();
  if (!r.ok) throw new Error(`${method} ${url} → ${r.status}: ${text}`);
  return text ? JSON.parse(text) : {};
}

// Firestore REST values → plain JS (only the kinds this script reads).
function plain(v) {
  if (!v) return undefined;
  if ("stringValue" in v) return v.stringValue;
  if ("integerValue" in v) return Number(v.integerValue);
  if ("doubleValue" in v) return Number(v.doubleValue);
  if ("booleanValue" in v) return v.booleanValue;
  if ("nullValue" in v) return null;
  return undefined;
}
const field = (doc, f) => plain(doc?.fields?.[f]);
const idOf = (doc) => doc.name.split("/").pop();
const rel = (doc) => doc.name.slice(doc.name.indexOf("/documents/") + "/documents/".length);

/// Excel's day number for a date between 1954 and 2119, as text.
function isExcelSerial(v) {
  if (typeof v !== "string" && typeof v !== "number") return false;
  const s = String(v).trim();
  if (!/^\d{5}(\.\d+)?$/.test(s)) return false;
  const n = Number(s);
  return n > 20000 && n < 80000;
}

const num = (v) => (typeof v === "number" ? v : Number(v) || 0);

function amountDue(u) {
  const due = num(u.totalAmount) - num(u.discountAmount) - num(u.amountPaid);
  return due < 0 ? 0 : due;
}

async function listPlayers() {
  const out = [];
  let pageToken = "";
  do {
    const p = new URLSearchParams({ pageSize: "300" });
    if (pageToken) p.set("pageToken", pageToken);
    const b = await call("GET", `${BASE}/${ROOT}/users?${p}`);
    for (const d of b.documents || []) if (field(d, "role") === "player") out.push(d);
    pageToken = b.nextPageToken || "";
  } while (pageToken);
  return out;
}

async function listPayments(uid) {
  const out = [];
  let pageToken = "";
  do {
    const p = new URLSearchParams({ pageSize: "300" });
    if (pageToken) p.set("pageToken", pageToken);
    const b = await call("GET", `${BASE}/${ROOT}/users/${uid}/payments?${p}`);
    out.push(...(b.documents || []));
    pageToken = b.nextPageToken || "";
  } while (pageToken);
  return out;
}

async function exists(relPath) {
  try {
    await call("GET", `${BASE}/${ROOT}/${relPath}`);
    return true;
  } catch (e) {
    if (String(e.message).includes("→ 404")) return false;
    throw e;
  }
}

// One update that changes only [patch]'s string fields of an existing doc.
function updateWrite(relPath, patch) {
  return {
    update: {
      name: `${ROOT}/${relPath}`,
      fields: Object.fromEntries(
        Object.entries(patch).map(([k, v]) => [k, { stringValue: String(v) }])),
    },
    updateMask: { fieldPaths: Object.keys(patch) },
    currentDocument: { exists: true },
  };
}

async function main() {
  headers = {
    Authorization: `Bearer ${await getCliAccessToken()}`,
    "Content-Type": "application/json",
  };
  const players = await listPlayers();
  const writes = [];
  const counts = { gymId: 0, plan: 0, userPlan: 0, mismatch: 0 };

  for (const userDoc of players) {
    const uid = idOf(userDoc);
    const u = Object.fromEntries(
      Object.keys(userDoc.fields || {}).map((k) => [k, field(userDoc, k)]));
    const name = `${u.firstName || ""} ${u.lastName || ""}`.trim();
    const gymId = typeof u.gymId === "string" ? u.gymId : "";

    // The account's own plan.
    if (isExcelSerial(u.subscriptionPlan)) {
      counts.userPlan++;
      console.log(`خطة اللاعب  ${uid} (${name}): ${u.subscriptionPlan} → ${PLAN_FALLBACK}`);
      writes.push(updateWrite(`users/${uid}`, { subscriptionPlan: PLAN_FALLBACK }));
      const member = `gyms/${gymId}/members/${uid}`;
      if (gymId && (await exists(member))) {
        writes.push(updateWrite(member, { subscriptionPlan: PLAN_FALLBACK }));
      }
    }

    // Its payments.
    for (const p of await listPayments(uid)) {
      const patch = {};
      if (!field(p, "gymId") && gymId) {
        patch.gymId = gymId;
        counts.gymId++;
      }
      if (!field(p, "playerUid")) patch.playerUid = uid;
      if (!field(p, "playerName") && name) patch.playerName = name;
      if (isExcelSerial(field(p, "planName"))) {
        patch.planName = PLAN_FALLBACK;
        counts.plan++;
      }
      if (Object.keys(patch).length) {
        console.log(`دفعة ${uid}/${idOf(p)} (${num(field(p, "amount"))} JD): ${JSON.stringify(patch)}`);
        writes.push(updateWrite(rel(p), patch));
      }
    }

    const stored = num(u.amountRemaining);
    const due = amountDue(u);
    if (Math.abs(stored - due) > 0.001) {
      counts.mismatch++;
      console.log(
        `للمراجعة ${uid} (${name}): المتبقي ${stored} بس الإجمالي − الخصم − المدفوع = ${due}`);
    }
  }

  console.log(
    `\nدفعات بدون gymId: ${counts.gymId} · خطط دفعات رقمية: ${counts.plan} · ` +
    `خطط لاعبين رقمية: ${counts.userPlan} · متبقي للمراجعة: ${counts.mismatch}`);

  if (!APPLY) {
    console.log(`\n${writes.length} تعديل — ما انكتب إشي. شغّله بـ --apply للكتابة.`);
    return;
  }
  for (let i = 0; i < writes.length; i += 400) {
    await call("POST", `${BASE}/${ROOT}:commit`, { writes: writes.slice(i, i + 400) });
  }
  console.log(`\nانكتب ${writes.length} تعديل.`);
}

main().then(() => process.exit(0), (e) => {
  console.error(e.message || e);
  process.exit(1);
});
