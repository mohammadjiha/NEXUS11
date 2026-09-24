/**
 * يثبت أن قواعد المطابخ تصمد. قراءة فقط — لا يكتب شيئاً في أي مكان.
 *
 *   node firebase/test_vendor_rules.js
 *
 * يرسل القواعد المحليّة إلى واجهة firebaserules ويطلب حكماً على حالات
 * محدّدة. هذه هي الجهة الوحيدة الموثوقة: القراءة بالعين تقول ما قُصد،
 * والواجهة تقول ما سيحدث.
 *
 * السؤال الذي يجيب عنه هذا الملف واحد: هل يستطيع المطبخ — وهو طرف خارجي —
 * أن يصل إلى شيء غير الطلبات الموجَّهة إليه؟ عنوانُ لاعبٍ ورقمُه في يد جهة
 * ليست طرفاً في الطلب هو التسريب الذي يجب ألا يقع.
 *
 * ملاحظة أساسية من المرّة الماضية: المحاكي لا يلمس قاعدة البيانات، فكل
 * get() داخل القواعد يجب أن يُزوَّد بنتيجته في functionMocks. بدونها ترمي
 * الدالة، والقاعدة التي ترمي ترفض — فيخرج DENY لسببٍ هو نقص الإعداد لا نصّ
 * القاعدة، ويبدو التقرير حاسماً وهو ليس كذلك. لذلك يرفض هذا السكربت إصدار
 * أي حكم ما دام هناك خطأ تنفيذ واحد.
 */
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const D = `/databases/(default)/documents`;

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

(async () => {
  const headers = {
    Authorization: `Bearer ${await token()}`,
    "Content-Type": "application/json",
  };
  const source = {
    files: [
      {
        name: "firestore.rules",
        content: fs.readFileSync("firebase/firestore.rules", "utf8"),
      },
    ],
  };

  // ── الفاعلون ────────────────────────────────────────────────────────────
  const PLAYER = "PLAYER_UID";
  const BUYER = "BUYER_UID";
  const VENDOR = "VENDOR_UID";
  const RIVAL = "RIVAL_VENDOR_UID";
  const VID = "VENDOR_KITCHEN_1";

  const docs = {
    [`${D}/users/${PLAYER}`]: { role: "player", gymId: "GYM-2847" },
    [`${D}/users/${BUYER}`]: { role: "player", gymId: "GYM-2847" },
    // المطبخ: مستخدم عادي عليه vendorId. لا gymId — ليس عضواً في نادٍ.
    [`${D}/users/${VENDOR}`]: { role: "vendor", vendorId: VID },
    [`${D}/users/${RIVAL}`]: { role: "vendor", vendorId: "VENDOR_KITCHEN_2" },
  };

  const order = {
    __name__: `${D}/mealOrders/ORDER_1`,
    data: {
      vendorId: VID,
      uid: BUYER,
      playerName: "لاعب",
      phone: "+962790000000",
      address: "عمان",
      totalAmount: 25,
      status: "placed",
    },
  };
  const product = {
    __name__: `${D}/vendorProducts/PROD_1`,
    data: { vendorId: VID, name: "باقة يوم", price: 25, isActive: true },
  };
  const otherUser = {
    __name__: `${D}/users/${BUYER}`,
    data: docs[`${D}/users/${BUYER}`],
  };

  const now = () => new Date().toISOString();
  const as = (uid) => ({ uid, token: { email_verified: true } });

  const T = [
    // ── ما يجب أن يُسمح به ───────────────────────────────────────────────
    ["ALLOW", "المطبخ يقرأ طلباً موجّهاً إليه",
      { auth: as(VENDOR), path: order.__name__, method: "get", time: now() }, order],
    ["ALLOW", "المشتري يقرأ طلبه هو",
      { auth: as(BUYER), path: order.__name__, method: "get", time: now() }, order],
    ["ALLOW", "لاعب يتصفّح قائمة الطعام",
      { auth: as(PLAYER), path: product.__name__, method: "get", time: now() }, product],

    // الاستعلام الذي تقوم عليه شاشة المطبخ كلّها. `list` ليست `get`:
    // القواعد تُقيَّم على كل مستند يردّه الاستعلام، فإن لم يقيّد العميل
    // استعلامه بـ vendorId رُفض الاستعلام بأكمله — لا أن يُرشَّح صامتاً.
    // اختُبرت هنا لأن رفضها يعني شاشةً لا تعمل، لا ثغرةً أمنية.
    ["ALLOW", "المطبخ يسرد طلباته هو (استعلام مقيَّد)",
      { auth: as(VENDOR), path: order.__name__, method: "list", time: now() }, order],
    ["DENY", "🔒 المطبخ يسرد طلبات مطبخ آخر",
      { auth: as(RIVAL), path: order.__name__, method: "list", time: now() }, order],

    // ── التسريب الذي يجب ألا يقع ─────────────────────────────────────────
    ["DENY", "🔒 مطبخ منافس يقرأ طلب غيره",
      { auth: as(RIVAL), path: order.__name__, method: "get", time: now() }, order],
    ["DENY", "🔒 لاعب من نفس النادي يقرأ طلب زميله (عنوانه وهاتفه)",
      { auth: as(PLAYER), path: order.__name__, method: "get", time: now() }, order],
    ["DENY", "🔒 المطبخ يقرأ مستند مستخدم",
      { auth: as(VENDOR), path: `${D}/users/${BUYER}`, method: "get", time: now() }, otherUser],
    ["DENY", "🔒 المطبخ يسرد كل المستخدمين",
      { auth: as(VENDOR), path: `${D}/users/${BUYER}`, method: "list", time: now() }, otherUser],
    ["DENY", "🔒 مطبخ منافس يعدّل منتج غيره",
      { auth: as(RIVAL), path: product.__name__, method: "update", time: now() }, product],
    ["DENY", "🔒 لاعب يعدّل قائمة طعام مطبخ",
      { auth: as(PLAYER), path: product.__name__, method: "update", time: now() }, product],
  ];

  const mockGet = (name, data) => ({
    function: "get",
    args: [{ exactValue: name }],
    result: { value: { __name__: name, data } },
  });
  const mocks = Object.entries(docs).map(([n, d]) => mockGet(n, d));

  const body = {
    source,
    testSuite: {
      testCases: T.map(([expectation, , request, resource]) => ({
        expectation,
        request,
        resource,
        functionMocks: mocks,
        pathEncoding: "PLAIN",
        expressionReportLevel: "FULL",
      })),
    },
  };

  const res = await fetch(
    `https://firebaserules.googleapis.com/v1/projects/${projectId}:test`,
    { method: "POST", headers, body: JSON.stringify(body) }
  );
  const out = await res.json();
  if (!res.ok) {
    console.error(`\n✖ ${res.status} ${out.error?.message || ""}`);
    console.error(JSON.stringify(out.error?.details || out, null, 2).slice(0, 1500));
    process.exit(1);
  }

  const results = out.testResults || [];
  let errs = 0;
  results.forEach((r) => { if ((r.errorPosition || r.functionCalls === undefined) && r.state === "FAILURE" && r.errorPosition) errs++; });

  console.log(`\n${"═".repeat(68)}`);
  let fails = 0;
  results.forEach((r, i) => {
    const [want, label] = T[i];
    const got = r.state === "SUCCESS" ? want : (want === "ALLOW" ? "DENY" : "ALLOW");
    const ok = r.state === "SUCCESS";
    if (!ok) fails++;
    console.log(`  ${ok ? "✅" : "❌"}  ${label}`);
    if (!ok) console.log(`        متوقَّع ${want} — والنتيجة ${got}`);
    if (r.errorPosition) {
      console.log(`        ⚠️  خطأ تنفيذ: سطر ${r.errorPosition.line} عمود ${r.errorPosition.column}`);
    }
  });

  const anyExecError = results.some((r) => r.errorPosition);
  console.log("═".repeat(68));
  if (anyExecError) {
    // الحكم ممنوع ما دام هناك خطأ تنفيذ: القاعدة التي ترمي ترفض، فكل DENY
    // هنا مشكوك فيه ولا يصلح دليلاً على شيء.
    console.log("  ⚠️  هناك خطأ تنفيذ واحد على الأقل — لا حكم. صحّح المحاكيات أولاً.\n");
    process.exit(1);
  }
  if (fails === 0) {
    console.log(`  🟢 ${results.length}/${results.length} — المطبخ لا يصل إلا لطلباته.\n`);
  } else {
    console.log(`  🔴 ${fails} من ${results.length} فشلت. لا تنشر.\n`);
    process.exit(1);
  }
})().catch((e) => {
  console.error("\n✖", e.message, "\n");
  process.exit(1);
});
