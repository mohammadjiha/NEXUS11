/**
 * هل يصل التنبيه خارج التطبيق فعلاً؟ قراءة فقط — لا يرنّ جهاز أحد.
 *
 *   node firebase/probe_push_delivery.js
 *
 * الكود من الطرفين سليم: broadcastToAllUsers يكتب مستنداً لكل مستخدم،
 * onNotificationCreated يلتقط الكتابة ويستدعي sendFcmToUser، والحمولة تحمل
 * كتلة `notification` (هي ما يجعل النظام يرسم الإشعار والتطبيق مقفول) وقناة
 * أندرويد عالية الأهمية وصوتاً على الـ APNs. والتطبيق يرسم الإشعار بنفسه في
 * المقدّمة عبر onMessage.
 *
 * يبقى شيئان لا يظهران في الكود إطلاقاً، وكلاهما يُسقط الإشعار بصمت:
 *
 *   ١) لا توكن. sendFcmToUser يخرج فوراً إن كان users/{uid}.fcmToken فارغاً.
 *      يُحصى هنا.
 *
 *   ٢) مفتاح APNs غير مرفوع على Firebase. حينها لا تستطيع FCM مخاطبة آبل
 *      أصلاً، فيفشل الإرسال لكل أجهزة iOS — وNEXUS منشور على App Store فقط.
 *      يُفحص هنا بـ validate_only.
 *
 * validate_only=true تجعل FCM تتحقق من الرسالة ومن مصادقة آبل كاملةً ثم
 * ترميها قبل التسليم. الجهاز لا يستقبل شيئاً. هذه هي الطريقة الوحيدة لفحص
 * ربط APNs دون إزعاج مستخدم حقيقي.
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
const FCM = `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`;
const str = (d, f) => d?.fields?.[f]?.stringValue ?? "";
const bool = (d, f) => d?.fields?.[f]?.booleanValue;

(async () => {
  const headers = { Authorization: `Bearer ${await token()}` };

  // ── ١) كم مستخدماً يملك توكناً أصلاً ──────────────────────────────────────
  const docs = [];
  let pageToken = "";
  do {
    const p = new URLSearchParams({ pageSize: "300" });
    if (pageToken) p.set("pageToken", pageToken);
    for (const f of [
      "fcmToken", "role", "email", "name", "isDeleted", "platform",
      // يفصل "ما فتح التطبيق أبداً" عن "فتحه والتوكن لم يُكتب".
      // الأول ليس عطلاً؛ الثاني عطل. وعلاجهما متعاكس.
      "lastLogin", "createdAt",
    ]) {
      p.append("mask.fieldPaths", f);
    }
    const r = await fetch(`${FS}/users?${p}`, { headers });
    if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
    const b = await r.json();
    (b.documents || []).forEach((d) => docs.push(d));
    pageToken = b.nextPageToken || "";
  } while (pageToken);

  const live = docs.filter((d) => bool(d, "isDeleted") !== true);
  const withTok = live.filter((d) => str(d, "fcmToken").length > 20);

  console.log(`\n${"═".repeat(68)}`);
  console.log("١ ــ التوكنات");
  console.log("═".repeat(68));
  console.log(`   مستخدم غير محذوف      ${live.length}`);
  console.log(`   يملك fcmToken         ${withTok.length}`);
  console.log(`   بلا توكن              ${live.length - withTok.length}   ← هؤلاء لا يصلهم شيء، بصمت`);

  const byRole = {};
  withTok.forEach((d) => {
    const r = (str(d, "role") || "(بلا دور)").toLowerCase();
    byRole[r] = (byRole[r] || 0) + 1;
  });
  console.log(`   ممّن يملك توكناً:`, JSON.stringify(byRole));

  // ── مَن مِن أصحاب "بلا توكن" فتح التطبيق فعلاً؟ ───────────────────────────
  //
  // حساب أُنشئ من لوحة الأدمن ولم يسجّل صاحبه الدخول قطّ لا يملك توكناً،
  // وهذا هو السلوك الصحيح لا عطلاً: التوكن يولد على الجهاز. أمّا من سجّل
  // دخوله ومع ذلك لا توكن له، فذاك عطل حقيقي — إمّا رفض الصلاحية أو فشلت
  // كتابة الحقل.
  const ts = (d, f) => d?.fields?.[f]?.timestampValue || "";
  const noTok = live.filter((d) => str(d, "fcmToken").length <= 20);
  const neverIn = noTok.filter((d) => !ts(d, "lastLogin"));
  const loggedIn = noTok.filter((d) => ts(d, "lastLogin"));

  console.log(`\n   من الـ${noTok.length} بلا توكن:`);
  console.log(`      ${neverIn.length}  لم يسجّلوا الدخول قطّ  ← متوقَّع، التوكن يولد على الجهاز`);
  console.log(`      ${loggedIn.length}  سجّلوا الدخول ولا توكن لهم  ← هذا وحده عطل`);

  if (loggedIn.length) {
    const byRole2 = {};
    loggedIn.forEach((d) => {
      const r = (str(d, "role") || "(بلا دور)").toLowerCase();
      byRole2[r] = (byRole2[r] || 0) + 1;
    });
    console.log(`      حسب الدور:`, JSON.stringify(byRole2));
    console.log(`      أحدث خمسة دخولاً:`);
    loggedIn
      .sort((a, b) => (ts(b, "lastLogin") > ts(a, "lastLogin") ? 1 : -1))
      .slice(0, 5)
      .forEach((d) =>
        console.log(
          `         ${(str(d, "email") || str(d, "name")).padEnd(38).slice(0, 38)} ` +
          `${(str(d, "role") || "?").padEnd(12)} آخر دخول ${ts(d, "lastLogin").slice(0, 10)}`
        )
      );
  }

  if (withTok.length === 0) {
    console.log(`\n   لا يوجد ولا توكن واحد. ما من إشعار يغادر الخادم أصلاً.`);
    console.log(`   السبب غالباً أنّ التطبيق لا يسجّل التوكن — أو أنّ الصلاحية مرفوضة على الجهاز.\n`);
    return;
  }

  // ── ٢) هل تستطيع FCM مخاطبة آبل؟ ─────────────────────────────────────────
  // validate_only: تتحقّق FCM من الرسالة ومن مصادقة APNs ثم تُسقطها.
  // لا جهاز يستقبل، ولا إشعار يُرسم، ولا صوت.
  console.log(`\n${"═".repeat(68)}`);
  console.log("٢ ــ مسار التسليم (فحص جاف — لا يصل أحداً)");
  console.log("═".repeat(68));

  let apnsOk = 0, apnsFail = 0, dead = 0, other = 0;
  const seen = new Set();
  const sample = withTok.slice(0, 8);

  for (const d of sample) {
    const tok = str(d, "fcmToken");
    const who = (str(d, "name") || str(d, "email") || d.name.split("/").pop()).slice(0, 28);

    const body = {
      validate_only: true,
      message: {
        token: tok,
        notification: { title: "فحص", body: "فحص" },
        android: {
          priority: "high",
          notification: { channel_id: "nexus_push_channel", sound: "default" },
        },
        apns: {
          headers: { "apns-priority": "10" },
          payload: { aps: { sound: "default" } },
        },
      },
    };

    const r = await fetch(FCM, {
      method: "POST",
      headers: { ...headers, "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });

    if (r.ok) {
      apnsOk++;
      console.log(`   ✅ ${who.padEnd(30)} المسار سالك`);
      continue;
    }

    const txt = await r.text();
    let code = "";
    try {
      const j = JSON.parse(txt);
      code =
        (j.error?.details || []).find((x) => x.errorCode)?.errorCode ||
        j.error?.status ||
        "";
    } catch { /* نصّ غير JSON */ }
    seen.add(code);

    if (code === "THIRD_PARTY_AUTH_ERROR") {
      apnsFail++;
      console.log(`   ❌ ${who.padEnd(30)} APNs يرفض — المفتاح غير مرفوع/خاطئ`);
    } else if (code === "UNREGISTERED" || code === "INVALID_ARGUMENT") {
      dead++;
      console.log(`   ⚪ ${who.padEnd(30)} توكن ميّت (${code}) — التطبيق يستبدله وحده`);
    } else {
      other++;
      console.log(`   ⚠️  ${who.padEnd(30)} ${code || r.status}  ${txt.slice(0, 110)}`);
    }
  }

  console.log(`\n${"═".repeat(68)}`);
  console.log("الخلاصة");
  console.log("═".repeat(68));
  if (apnsFail > 0) {
    console.log(`   🔴 APNs غير مربوط. ${apnsFail} من ${sample.length} رُفضوا بـ THIRD_PARTY_AUTH_ERROR.`);
    console.log(`      لا يصل أيّ إشعار خارجي على iOS — لا والتطبيق مفتوح ولا مقفول.`);
    console.log(`      الحل: Firebase Console ← Project settings ← Cloud Messaging ←`);
    console.log(`      APNs Authentication Key ← ارفع ملف ‎.p8‎ مع Key ID وTeam ID.`);
  } else if (apnsOk > 0) {
    console.log(`   🟢 المسار سالك على ${apnsOk} من ${sample.length}.`);
    console.log(`      الخادم يستطيع التسليم؛ ما بقي يقرّره الجهاز (الصلاحية، وضع التركيز، توفير الطاقة).`);
  }
  if (dead) console.log(`   ⚪ ${dead} توكن ميّت — طبيعي، ويُنظَّف تلقائياً عند أول إرسال حقيقي.`);
  if (other) console.log(`   ⚠️  ${other} خطأ آخر: ${[...seen].join(", ")}`);
  console.log("");
})().catch((e) => {
  console.error("\n✖", e.message, "\n");
  process.exit(1);
});
