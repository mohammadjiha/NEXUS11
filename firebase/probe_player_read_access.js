/**
 * يسأل السؤال الوحيد الذي يهمّ: هل يستطيع لاعبٌ قراءة ملف لاعبٍ آخر؟
 *
 *   node firebase/probe_player_read_access.js <بريد-لاعب> <كلمة-مروره>
 *
 * قراءة فقط، ولا يكتب شيئاً. يسجّل الدخول بحساب لاعب حقيقي ويقرأ عبر
 * واجهة العميل — أي أن قواعد الأمان تُطبَّق عليه كما تُطبَّق على التطبيق.
 * سكربتات المشروع الأخرى تستعمل توكن مالك المشروع، وهو يتجاوز القواعد
 * كلّياً، فلا يصلح لهذا السؤال إطلاقاً.
 *
 * لماذا
 * ─────
 * firestore.rules لا يسمح للاعب بقراءة users/{uid} لأحد غيره: نفسه، أو
 * السوبر أدمن، أو طاقم ناديه، أو مدرّبه هو — والأخيرة مشروطة بأن يكون
 * الهدف طاقماً لا لاعباً. ومع ذلك، شاشة المتصدّرين تستعلم مجموعة users
 * كاملةً وتعرض أسماء وصوراً وتعمل.
 *
 * أحدهما خطأ. إمّا أن القواعد المنشورة على الخادم أقدم من الملف الذي في
 * المستودع، وعندها كل لاعب يقرأ اليوم وزن زملائه ونسب دهونهم وهواتفهم
 * وبريدهم وحالة اشتراكهم — وربما كلمة مرور مؤقتة بالنص؛ وإمّا أن
 * الاستعلام يفشل والقائمة تأتي من الكاش، فتبدو تعمل وهي لا تعمل.
 *
 * الشاشة لا تفرّق بين الحالتين. هذا السكربت يفرّق.
 */
const [, , email, password] = process.argv;
if (!email || !password) {
  console.error(
    "\nالاستعمال:  node firebase/probe_player_read_access.js <بريد> <كلمة-مرور>\n\n" +
    "استعمل حساب لاعب تجريبي. إن لم تكن تعرف كلمة مروره، أعد تعيينها\n" +
    "من لوحة المدرّب أولاً.\n"
  );
  process.exit(1);
}

const API_KEY = "AIzaSyBcVcL560bl4OwjTjRPrRNUL-EEHT05Eqg"; // مفتاح الويب العام
const projectId = "nexus-90e55";
const FS = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents`;

const SENSITIVE = [
  "phone", "email", "weight", "bodyFat", "muscleMass", "height",
  "dateOfBirth", "subscriptionEnd", "amountRemaining", "totalAmount",
  "temporaryPassword", "boundDeviceId", "assignedCoachUid",
];

async function signIn() {
  const r = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${API_KEY}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    }
  );
  const b = await r.json();
  if (!r.ok) throw new Error(b.error?.message || `فشل الدخول (${r.status})`);
  return { idToken: b.idToken, uid: b.localId };
}

(async () => {
  console.log("\nتسجيل الدخول كلاعب …");
  const { idToken, uid } = await signIn();

  // الادّعاءات المخصّصة على التوكن — لا على المستند.
  //
  // isSuperAdmin() في القواعد تبدأ بـ request.auth.token.superAdmin == true،
  // وهذا سطر لا يقرأ فايرستور إطلاقاً. فحصُ الدور في users/{uid} لا يراه،
  // ومع ذلك يمنح وحده read و write و delete على كل مستندات users.
  //
  // الحساب قد يكون دوره player في المستند ويحمل الادّعاء على توكنه — وعندها
  // كل قاعدة قرأناها تبدو صحيحة، وهي صحيحة، والتسريب من مكان آخر تماماً.
  const claims = JSON.parse(
    Buffer.from(idToken.split(".")[1], "base64").toString("utf8")
  );
  const custom = Object.fromEntries(
    Object.entries(claims).filter(([k]) =>
      !["iss","aud","auth_time","user_id","sub","iat","exp","email",
        "email_verified","firebase"].includes(k))
  );
  const keys = Object.keys(custom);
  console.log(`  الادّعاءات المخصّصة على التوكن: ${keys.length ? keys.join(", ") : "لا شيء"}`);
  if (custom.superAdmin === true) {
    console.log("\n  🚨 هذا الحساب يحمل superAdmin: true على توكنه.");
    console.log("     isSuperAdmin() في القواعد تمرّ عليه فوراً، فيقرأ ويكتب");
    console.log("     ويحذف أي مستند في المشروع — مهما كان دوره في users.");
    console.log("     القواعد سليمة؛ الادّعاء هو الخطأ.\n");
  }
  const headers = {
    Authorization: `Bearer ${idToken}`,
    "Content-Type": "application/json",
  };
  console.log(`  ✓ ${email}  (${uid})`);

  // 1. ملفه هو — يجب أن ينجح دائماً، وهو ما يثبت أن الفحص نفسه يعمل.
  const meRes = await fetch(`${FS}/users/${uid}`, { headers });
  const me = await meRes.json();
  if (!meRes.ok) throw new Error(`حتى ملفه هو مرفوض: ${meRes.status} — الفحص نفسه معطّل`);
  const gymId = me.fields?.gymId?.stringValue || "";
  const role = me.fields?.role?.stringValue || "(بلا دور)";
  console.log(`  ✓ قرأ ملفه هو — النادي: ${gymId || "—"}  الدور: ${role}`);

  // الدور هو نصف الجواب، وقد أُغفل في أول نسخة من هذا السكربت.
  //
  // canManageGym() تشمل المدرّب، وcanAdminGym() تشمل المالك والأدمن. فإن
  // كان الحساب طاقماً، فقراءته لملفات النادي هي القاعدة تعمل كما كُتبت —
  // لا ثغرة. ومن دون طباعة الدور، تبدو النتيجتان متطابقتين على الشاشة:
  // «نجح» تعني تسريباً إن كان الحساب لاعباً، وتعني سلامة إن كان مدرّباً.
  const STAFF = ["coach", "admin", "owner", "gym_admin", "super_admin", "SuperAdmin"];
  const isStaff = STAFF.includes(role);
  if (isStaff) {
    console.log(`\n  ⚠️ هذا الحساب من الطاقم (${role}) — لا يصلح للفحص.`);
    console.log("     قواعد النادي تسمح للطاقم بقراءة ملفات أعضائه عمداً،");
    console.log("     فأي «نجاح» تحته يثبت أن القاعدة تعمل، لا أنها مكسورة.");
    console.log("     أعد التشغيل بحساب دوره player.\n");
  } else {
    console.log("");
  }

  console.log("═".repeat(62));

  // 2. الاستعلام الذي تشغّله شاشة المتصدّرين، حرفياً.
  console.log("\n١· استعلام المتصدّرين (كل users في ناديه)");
  const q = {
    structuredQuery: {
      from: [{ collectionId: "users" }],
      where: {
        fieldFilter: {
          field: { fieldPath: "gymId" },
          op: "EQUAL",
          value: { stringValue: gymId },
        },
      },
      limit: 50,
    },
  };
  const qr = await fetch(`${FS}:runQuery`, {
    method: "POST", headers, body: JSON.stringify(q),
  });
  const qb = await qr.json();

  if (!qr.ok) {
    const msg = qb.error?.message || JSON.stringify(qb);
    console.log(`   ✅ مرفوض — ${qr.status}`);
    console.log(`      ${msg.slice(0, 120)}`);
    console.log("\n   معناها: القواعد المنشورة تطابق الملف، والمتصدّرون");
    console.log("   الذين تراهم يأتون من كاش العميل لا من الخادم. الشاشة");
    console.log("   تبدو تعمل وهي لا تعمل — وستفرغ على جهاز جديد.");
  } else {
    const docs = (qb || []).filter((r) => r.document);
    const others = docs.filter((d) => !d.document.name.endsWith(`/${uid}`));
    console.log(`   🚨 نجح — قرأ ${docs.length} مستند، منها ${others.length} لغيره`);
    if (others.length) {
      const f = others[0].document.fields || {};
      const leaked = SENSITIVE.filter((k) => k in f);
      console.log(`\n   عيّنة من مستند لاعب آخر (${others[0].document.name.split("/").pop()}):`);
      console.log(`      الحقول المقروءة: ${Object.keys(f).length}`);
      if (leaked.length) {
        console.log(`\n   🚨 حقول حسّاسة مكشوفة لكل عضو في النادي:`);
        leaked.forEach((k) => {
          const v = f[k];
          const s = v.stringValue ?? v.integerValue ?? v.doubleValue ?? v.timestampValue ?? "(قيمة)";
          const shown = k === "temporaryPassword" ? `${String(s).length} محرف` : s;
          console.log(`      ${k.padEnd(20)} ${shown}`);
        });
      } else {
        console.log("   (لا حقل من قائمة الحسّاس في هذا المستند)");
      }
    }
  }

  // 3. قراءة مباشرة لمستند لاعب بعينه — الاستعلام قد يُرفض والقراءة
  //    المباشرة تمرّ، فهما قاعدتان مختلفتان (list مقابل get).
  console.log("\n٢· قراءة مباشرة لمستند لاعب آخر");
  let target = null;
  if (qr.ok) {
    const others = (qb || []).filter((r) => r.document && !r.document.name.endsWith(`/${uid}`));
    if (others.length) target = others[0].document.name.split("/").pop();
  }
  if (!target) {
    console.log("   (لم نحصل على معرّف لاعب آخر من الخطوة السابقة — تخطٍّ)");
  } else {
    const dr = await fetch(`${FS}/users/${target}`, { headers });
    if (dr.ok) {
      const f = (await dr.json()).fields || {};
      console.log(`   🚨 نجح — ${Object.keys(f).length} حقل من ملف ${target}`);
    } else {
      console.log(`   ✅ مرفوض — ${dr.status}`);
    }
  }

  console.log("\n" + "═".repeat(62));
  console.log("\nالخلاصة");
  if (isStaff) {
    console.log(`  لا خلاصة — الحساب دوره ${role}، والنتيجة أعلاه تصف`);
    console.log("  صلاحيات الطاقم لا صلاحيات اللاعب. أعد التشغيل بحساب player.");
    console.log();
    return;
  }
  if (!qr.ok) {
    console.log("  القواعد تحمي. والمتصدّرون بحاجة مصدر بيانات مسموح —");
    console.log("  مجموعة ملفّات عامة مختصرة، لا مجموعة users.");
  } else {
    console.log("  🚨 القواعد المنشورة أوسع من الملف في المستودع.");
    console.log("     انشرها الآن:  firebase deploy --only firestore:rules");
    console.log("     ثم أعد تشغيل هذا السكربت — يجب أن يصير مرفوضاً.");
  }
  console.log();
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
