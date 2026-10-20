/**
 * يصلّح بيانات المالية القديمة اللي انكتبت قبل إصلاح الشاشة.
 *
 *   node firebase/repair_finance_ledger.js            ← عرض فقط، لا يكتب
 *   node firebase/repair_finance_ledger.js --apply    ← يكتب
 *
 * يحتاج GOOGLE_APPLICATION_CREDENTIALS (مفتاح حساب خدمة لمشروع nexus-90e55)،
 * أو FIRESTORE_EMULATOR_HOST للتجربة على المحاكي.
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
const admin = require("firebase-admin");

const APPLY = process.argv.includes("--apply");
const PLAN_FALLBACK = "اشتراك";

admin.initializeApp({ projectId: process.env.GCLOUD_PROJECT || "nexus-90e55" });
const db = admin.firestore();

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

async function main() {
  const players = await db.collection("users").where("role", "==", "player").get();
  const writes = [];
  const counts = { gymId: 0, plan: 0, userPlan: 0, mismatch: 0 };

  for (const userDoc of players.docs) {
    const u = userDoc.data();
    const name = `${u.firstName || ""} ${u.lastName || ""}`.trim();
    const gymId = typeof u.gymId === "string" ? u.gymId : "";

    // The account's own plan.
    if (isExcelSerial(u.subscriptionPlan)) {
      counts.userPlan++;
      console.log(`خطة اللاعب  ${userDoc.id} (${name}): ${u.subscriptionPlan} → ${PLAN_FALLBACK}`);
      writes.push([userDoc.ref, { subscriptionPlan: PLAN_FALLBACK }]);
      if (gymId) {
        const member = db.collection("gyms").doc(gymId).collection("members").doc(userDoc.id);
        if ((await member.get()).exists) {
          writes.push([member, { subscriptionPlan: PLAN_FALLBACK }]);
        }
      }
    }

    // Its payments.
    const payments = await userDoc.ref.collection("payments").get();
    for (const p of payments.docs) {
      const d = p.data();
      const patch = {};
      if (!d.gymId && gymId) {
        patch.gymId = gymId;
        counts.gymId++;
      }
      if (!d.playerUid) patch.playerUid = userDoc.id;
      if (!d.playerName && name) patch.playerName = name;
      if (isExcelSerial(d.planName)) {
        patch.planName = PLAN_FALLBACK;
        counts.plan++;
      }
      if (Object.keys(patch).length) {
        console.log(`دفعة ${userDoc.id}/${p.id} (${num(d.amount)} JD): ${JSON.stringify(patch)}`);
        writes.push([p.ref, patch]);
      }
    }

    const stored = num(u.amountRemaining);
    const due = amountDue(u);
    if (Math.abs(stored - due) > 0.001) {
      counts.mismatch++;
      console.log(
        `للمراجعة ${userDoc.id} (${name}): المتبقي ${stored} بس الإجمالي − الخصم − المدفوع = ${due}`);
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
    const batch = db.batch();
    for (const [ref, patch] of writes.slice(i, i + 400)) batch.update(ref, patch);
    await batch.commit();
  }
  console.log(`\nانكتب ${writes.length} تعديل.`);
}

module.exports = { isExcelSerial, amountDue };

if (require.main === module) {
  main().then(() => process.exit(0), (e) => {
    console.error(e);
    process.exit(1);
  });
}
