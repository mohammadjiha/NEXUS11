/**
 * يسأل محرّك القواعد نفسه: هل يُسمح لهذا اللاعب بقراءة ملف ذاك؟
 *
 *   node firebase/test_rules.js <uid-اللاعب> <uid-لاعب-آخر>
 *
 * لماذا هذا وليس القراءة الحقيقية
 * ───────────────────────────────
 * سكربت probe_player_read_access.js يسجّل الدخول ويقرأ عبر Firestore REST،
 * ونجاحه لا يفصل في شيء: «نجحت القراءة» تُفسَّر بأن القواعد سمحت، وتُفسَّر
 * تماماً بأن القواعد لم تُطبَّق على ذلك المسار أصلاً. المشاهدة واحدة
 * والسببان مختلفان، وقد بُني عليها إنذاران في هذه الجلسة.
 *
 * Rules API تحسم: تُعطى الملفَّ ووصفَ طلبٍ، فتُرجع ALLOW أو DENY ومعها رقمَ
 * السطر الذي حسم. لا شبكة إلى قاعدة البيانات، ولا كاش، ولا احتمال أن يكون
 * المسار غير محكوم — المحرّك نفسه يجيب.
 *
 * قراءة فقط: لا ينشر شيئاً ولا يعدّل الملف.
 */
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const [, , meUid, otherUid] = process.argv;
if (!meUid || !otherUid) {
  console.error(
    "\nالاستعمال:  node firebase/test_rules.js <uid-اللاعب> <uid-لاعب-آخر>\n"
  );
  process.exit(1);
}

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

// المسار في Rules API نسبيّ لقاعدة البيانات، لا يحمل اسم المشروع. تمريره
// كاملاً هو ما ردّته الواجهة بـ INVALID_ARGUMENT.
const D = `/databases/(default)/documents`;

(async () => {
  const headers = {
    Authorization: `Bearer ${await getToken()}`,
    "Content-Type": "application/json",
  };
  const source = {
    files: [{
      name: "firestore.rules",
      content: fs.readFileSync(path.resolve(__dirname, "firestore.rules"), "utf8"),
    }],
  };

  // المحرّك لا يقرأ قاعدة البيانات، فكل get() داخل القواعد يحتاج مستنداً
  // مُعطى هنا. هذه هي الحالة التي نختبرها: لاعبان في النادي نفسه.
  // صيغة المورد في Rules API: __name__ و data. مررت أول مرة name/createTime
  // على شكل مستند Firestore، وهو شكل واجهة أخرى.
  const doc = (uid, data) => ({ __name__: `${D}/users/${uid}`, data });
  const me = doc(meUid, {
    role: "player", gymId: "GYM-2847", isActive: true,
  });
  const other = doc(otherUid, {
    role: "player", gymId: "GYM-2847", isActive: true,
    phone: "+962…", email: "x@y.z", weight: 50,
  });

  // سوبر أدمن يعتمد على المسار الاحتياطي: دوره في المستند SuperAdmin، وبلا
  // ادّعاء على التوكن. التعليق في القواعد يقول إن هذا "يعمل قبل ضبط الادّعاء".
  const sa = doc("SA_UID", { role: "SuperAdmin", gymId: "GYM-2847" });

  // المجموعات الفرعية وaccountRecovery — القاعدة الشاملة السفلى تصل إليهما
  // أيضاً، والاكتفاء باختبار مستند الملف كان سيترك الأخطر بلا فحص.
  const otherHistory = {
    __name__: `${D}/users/${otherUid}/workoutHistory/S1`,
    data: { routineName: "x", gymId: "GYM-2847" },
  };
  const otherCreds = {
    __name__: `${D}/users/${otherUid}/credentials/current`,
    data: { password: "secret", gymId: "GYM-2847" },
  };
  const recovery = {
    __name__: `${D}/accountRecovery/962790000000`,
    data: { uid: otherUid, gymId: "GYM-2847", phone: "+962790000000" },
  };

  const testCases = [
    {
      expectation: "DENY",
      request: {
        auth: { uid: meUid, token: { email_verified: true } },
        path: `${D}/users/${otherUid}`,
        method: "get",
        time: new Date().toISOString(),
      },
      functionMocks: [],
    },
    {
      expectation: "DENY",
      request: {
        auth: { uid: meUid, token: { email_verified: true } },
        path: `${D}/users/${otherUid}`,
        method: "list",
        time: new Date().toISOString(),
      },
      functionMocks: [],
    },
    {
      expectation: "ALLOW",
      request: {
        auth: { uid: meUid, token: { email_verified: true } },
        path: `${D}/users/${meUid}`,
        method: "get",
        time: new Date().toISOString(),
      },
      functionMocks: [],
    },
    {
      expectation: "ALLOW",
      request: {
        auth: { uid: "SA_UID", token: { email_verified: true } },
        path: `${D}/users/${otherUid}`,
        method: "get",
        time: new Date().toISOString(),
      },
      functionMocks: [],
    },
    {
      expectation: "DENY",
      request: {
        auth: { uid: meUid, token: { email_verified: true } },
        path: otherHistory.__name__, method: "get",
        time: new Date().toISOString(),
      },
    },
    {
      expectation: "DENY",
      request: {
        auth: { uid: meUid, token: { email_verified: true } },
        path: otherCreds.__name__, method: "get",
        time: new Date().toISOString(),
      },
    },
    {
      expectation: "DENY",
      request: {
        auth: { uid: meUid, token: { email_verified: true } },
        path: recovery.__name__, method: "update",
        time: new Date().toISOString(),
      },
    },
  ];

  // المحاكي لا يلمس قاعدة البيانات، فكل get() داخل القواعد يجب أن يُزوَّد
  // بنتيجته هنا. بدونها ترمي الدالة، والقاعدة التي ترمي ترفض — فيخرج الحكم
  // DENY لسببٍ هو نقصُ الإعداد لا نصُّ القاعدة. هذا ما جعل أول تشغيل يبدو
  // حاسماً وهو ليس كذلك.
  const mockGet = (d) => ({
    function: "get",
    args: [{ exactValue: d.__name__ }],
    result: { value: d },
  });
  const mocks = [mockGet(me), mockGet(other), mockGet(sa)];

  const body = {
    source,
    testSuite: {
      testCases: testCases.map((t) => ({
        expectation: t.expectation,
        request: t.request,
        resource: t.request.path.endsWith(meUid) ? me
          : t.request.path.includes("/workoutHistory/") ? otherHistory
          : t.request.path.includes("/credentials/") ? otherCreds
          : t.request.path.includes("/accountRecovery/") ? recovery
          : other,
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
    // الواجهة تضع سبب الرفض الحقيقي في details، لا في message.
    console.error(`\n✗ ${res.status} ${out.error?.message || ""}`);
    (out.error?.details || []).forEach((d) =>
      console.error("   " + JSON.stringify(d).slice(0, 400)));
    if (!out.error?.details?.length) console.error("   " + JSON.stringify(out).slice(0, 600));
    process.exit(1);
  }

  if (out.issues?.length) {
    console.log("\n⚠️ مشاكل في تصريف القواعد:");
    out.issues.forEach((i) =>
      console.log(`   ${i.severity} سطر ${i.sourcePosition?.line}: ${i.description}`));
  }

  const labels = [
    `لاعب يقرأ ملف لاعب آخر  (get)`,
    `لاعب يستعلم عن users    (list)`,
    `لاعب يقرأ ملفه هو       (get)`,
    `سوبر أدمن بلا ادّعاء    (get)`,
    `لاعب يقرأ سجلّ تمارين غيره`,
    `لاعب يقرأ كلمة مرور غيره`,
    `لاعب يعدّل accountRecovery`,
  ];

  console.log("\n" + "═".repeat(62));
  console.log("نتيجة محرّك القواعد — لا قراءة فعلية، حكمٌ مباشر\n");

  (out.testResults || []).forEach((r, i) => {
    const want = testCases[i].expectation;
    const got = r.state; // SUCCESS = طابق التوقّع
    const verdict = got === "SUCCESS" ? want : (want === "DENY" ? "ALLOW" : "DENY");
    const ok = got === "SUCCESS";
    const icon = verdict === "ALLOW" ? (want === "ALLOW" ? "✅" : "🚨") : (want === "DENY" ? "✅" : "🚨");
    console.log(`  ${icon} ${labels[i].padEnd(28)} → ${verdict}`);
    (r.debugMessages || []).slice(0, 3).forEach((m) =>
      console.log(`       ${String(m).slice(0, 140)}`));
    if (!ok && r.visitedExpressions?.length) {
      const hit = r.visitedExpressions.filter((e) => e.value === true).slice(-3);
      hit.forEach((e) =>
        console.log(`       سمحت عند السطر ${e.sourcePosition?.line}`));
    }
    console.log();
  });

  const saR = (out.testResults || [])[3];
  if (saR && saR.state !== "SUCCESS") {
    console.log("🚨 المسار الاحتياطي في isSuperAdmin() لا يعمل.");
    console.log("   دورٌ SuperAdmin في المستند بلا ادّعاء على التوكن → مرفوض،");
    console.log("   لأن قراءة request.auth.token.superAdmin ترمي خطأً حين لا");
    console.log("   يوجد الادّعاء، والقاعدة التي ترمي ترفض. التعليق فوقها");
    console.log("   يَعِد بعكس ذلك: «يعمل قبل ضبط الادّعاء».\n");
  }

  const anyErr = (out.testResults || []).some((r) =>
    (r.debugMessages || []).some((m) => String(m).includes("Error:")));
  console.log("═".repeat(62));
  if (anyErr) {
    console.log("\n⚠️ ما زال في أخطاء تنفيذ داخل القواعد أثناء الاختبار.");
    console.log("   أي حكم أعلاه لا يُعتمد: القاعدة التي ترمي ترفض، فالرفض");
    console.log("   قد يكون من نقص الإعداد لا من نصّ القاعدة. صلّح الخطأ أولاً.\n");
    return;
  }
  const denied = (out.testResults || []).every((r) => r.state === "SUCCESS");
  if (denied) {
    console.log("\n✅ القواعد ترفض — المحرّك نفسه يقول ذلك.");
    console.log("   فنجاح القراءة في الفاحص الآخر لا يعني أن القواعد تسمح،");
    console.log("   بل أن ذلك المسار لا تُطبَّق عليه القواعد: واجهة Firestore");
    console.log("   REST بتوكن مستخدم ليست هي مسار الـSDK الذي يخضع لها.");
    console.log("\n   الاختبار الحقيقي الوحيد: افتح التطبيق بحساب لاعب وانظر");
    console.log("   إن كانت قائمة المتصدّرين تمتلئ أم تفرغ.\n");
  } else {
    console.log("\n🚨 القواعد تسمح فعلاً. السطر المذكور أعلاه هو الذي يسمح.\n");
  }
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
