/**
 * تحت أي تسجيل يعمل تطبيق الآيفون فعلاً؟ قراءة فقط — لا يرنّ جهاز أحد.
 *
 *   node firebase/probe_ios_registration.js
 *
 * لماذا هذا السؤال
 * ────────────────
 * بمشروع nexus-90e55 تطبيقا iOS اثنان: `com.veltrionnexus.core` وعليه مفتاح
 * APNs، و`com.example.nexus` (البندل الافتراضي يلي بيجي مع فلاتر) بلا مفتاح.
 *
 * وiOS بيتحقّق من التطبيق بإشعار **صامت** قبل ما يبعت الـOTP. فلو التطبيق
 * مسجّل تحت التسجيل يلي بلا مفتاح، فايربيس ما بيقدر يخاطب آبل، فبينزل لخطة
 * بديلة: صفحة reCAPTCHA بالمتصفّح — وهي بالضبط يلي بتظهر على الآيفون.
 *
 * كيف يثبت بدل ما يخمّن
 * ─────────────────────
 * ثلاث خطوات، كل وحدة تقرأ من مصدر مختلف، والثلاثة لازم يتقاطعوا:
 *
 *   ١. lib/firebase_options.dart — الـappId يلي **الكود** بيمرّره فعلاً لـ
 *      Firebase.initializeApp. هذا هو الحاكم: options تتجاوز
 *      GoogleService-Info.plist بالكامل.
 *   ٢. Firebase Management API — أي بندل يقابل ذاك الـappId عند جوجل.
 *   ٣. ios/Runner/GoogleService-Info.plist — الملف يلي المفروض يُستعمل، عشان
 *      نشوف الفجوة بعينها.
 *
 * وإذا لقي توكِن iOS مخزّناً، بيجرّب validate_only عليه: لو رجع
 * THIRD_PARTY_AUTH_ERROR فهذا اعتراف فايربيس نفسه إنّه ما بيقدر يصادق آبل
 * لهذا التطبيق. validate_only بتتحقّق ثم تُسقط الرسالة — الجهاز ما بيستقبل شي.
 */
const path = require("path");
const fs = require("fs");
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

const MGMT = `https://firebase.googleapis.com/v1beta1/projects/${projectId}`;
const FS = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents`;
const FCM = `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`;

const repo = path.join(__dirname, "..");
const L = "═".repeat(74);

// ── ١. ما يمرّره الكود فعلاً ────────────────────────────────────────────────
function fromCode() {
  const p = path.join(repo, "lib", "firebase_options.dart");
  const s = fs.readFileSync(p, "utf8");
  // كتلة iOS وحدها — الأندرويد والويب لهم appIds مختلفة ولا علاقة لهم.
  const block = s.match(/static const FirebaseOptions ios = FirebaseOptions\(([\s\S]*?)\);/);
  if (!block) throw new Error("ما لقيت كتلة iOS في firebase_options.dart");
  const get = (k) => (block[1].match(new RegExp(`${k}:\\s*'([^']*)'`)) || [])[1] || "";
  return { appId: get("appId"), bundle: get("iosBundleId"), clientId: get("iosClientId") };
}

// ── ٣. ما يقوله الملف المُنزَّل من الكونسول ─────────────────────────────────
function fromPlist() {
  const p = path.join(repo, "ios", "Runner", "GoogleService-Info.plist");
  const s = fs.readFileSync(p, "utf8");
  const get = (k) => {
    const m = s.match(new RegExp(`<key>${k}</key>\\s*<string>([^<]*)</string>`));
    return m ? m[1] : "";
  };
  return { appId: get("GOOGLE_APP_ID"), bundle: get("BUNDLE_ID"), clientId: get("CLIENT_ID") };
}

(async () => {
  const headers = { Authorization: `Bearer ${await token()}` };
  const jsonHeaders = { ...headers, "Content-Type": "application/json" };

  const code = fromCode();
  const plist = fromPlist();

  // ── ٢. ما تعرفه جوجل ────────────────────────────────────────────────────
  const r = await fetch(`${MGMT}/iosApps?pageSize=100`, { headers });
  if (!r.ok) throw new Error(`iosApps ${r.status} ${await r.text()}`);
  const apps = (await r.json()).apps || [];

  console.log(`\n${L}\nتحت أي تسجيل يعمل تطبيق الآيفون؟\n${L}`);

  console.log(`\n  تطبيقات iOS المسجّلة بالمشروع (${apps.length}):`);
  for (const a of apps) {
    const used = a.appId === code.appId;
    console.log(`\n     ${used ? "◀── يستعمله الكود" : "    "}`);
    console.log(`     bundleId   ${a.bundleId}`);
    console.log(`     appId      ${a.appId}`);
    console.log(`     الاسم       ${a.displayName || "—"}`);
  }

  const used = apps.find((a) => a.appId === code.appId);

  console.log(`\n${"─".repeat(74)}\n  المصادر الثلاثة جنباً إلى جنب:\n`);
  const row = (label, o) =>
    console.log(`     ${label.padEnd(30)} ${(o.bundle || "—").padEnd(26)} ${o.appId || "—"}`);
  console.log(`     ${"المصدر".padEnd(30)} ${"البندل".padEnd(26)} appId`);
  console.log(`     ${"-".repeat(30)} ${"-".repeat(26)} ${"-".repeat(38)}`);
  row("lib/firebase_options.dart", code);
  row("GoogleService-Info.plist", plist);
  if (used) row("جوجل تقول عن appId الكود", { bundle: used.bundleId, appId: used.appId });

  console.log(`\n${L}`);
  if (!used) {
    console.log(`  ⚠ الـappId يلي بالكود مش مسجّل بالمشروع إطلاقاً.`);
  } else if (used.bundleId !== plist.bundle) {
    console.log(`  🔴 مثبَّت: التطبيق بيشتغل تحت تسجيل "${used.bundleId}"،`);
    console.log(`     مش "${plist.bundle}" يلي عليه مفتاح APNs.`);
    console.log(``);
    console.log(`     Firebase.initializeApp(options: …) بـmain.dart بيتجاوز`);
    console.log(`     GoogleService-Info.plist بالكامل — فالملف الصحيح موجود`);
    console.log(`     بالمشروع وما بينقرأ.`);
  } else {
    console.log(`  🟢 التسجيلان متطابقان. السبب الجذري مكان تاني.`);
  }

  // ── فحص حيّ: هل تعترف FCM إنها لا تستطيع مصادقة آبل؟ ────────────────────
  //
  // اختياري لأنّه يحتاج توكِن iOS مخزّناً، وقد لا يوجد — وغيابه نفسه عرَض من
  // أعراض نفس المشكلة، لا دليلٌ ضدّها.
  const q = await fetch(`${FS}:runQuery`, {
    method: "POST",
    headers: jsonHeaders,
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: "users" }],
        where: {
          fieldFilter: {
            field: { fieldPath: "fcmToken" },
            op: "NOT_EQUAL",
            value: { stringValue: "" },
          },
        },
        select: { fields: [{ fieldPath: "fcmToken" }] },
        limit: 10,
      },
    }),
  });

  const tokens = q.ok
    ? (await q.json())
        .filter((x) => x.document)
        .map((x) => x.document.fields?.fcmToken?.stringValue)
        .filter(Boolean)
    : [];

  console.log(`\n${"─".repeat(74)}\n  فحص حيّ (validate_only — لا تسليم): ${tokens.length} توكِن`);
  if (!tokens.length) {
    console.log(`     ما في توكِنات مخزّنة للفحص.`);
  }
  for (const t of tokens.slice(0, 5)) {
    const res = await fetch(FCM, {
      method: "POST",
      headers: jsonHeaders,
      body: JSON.stringify({
        validate_only: true,
        message: { token: t, notification: { title: "فحص", body: "فحص" } },
      }),
    });
    const body = await res.json().catch(() => ({}));
    const status = body?.error?.details?.find((d) => d.errorCode)?.errorCode ||
      body?.error?.status || (res.ok ? "OK" : res.status);
    const note =
      status === "THIRD_PARTY_AUTH_ERROR"
        ? "  ← فايربيس ما بتقدر تصادق آبل لهذا التطبيق"
        : status === "UNREGISTERED"
          ? "  ← توكِن ميّت (تطبيق محذوف/أُعيد تثبيته)"
          : "";
    console.log(`     ${t.slice(0, 22)}…  ${String(status)}${note}`);
  }

  console.log(`\n${L}\n  قراءة فقط. ما تغيّر شي، وما وصل إشعار لأي جهاز.\n`);
})().catch((e) => {
  console.error("\n✖", e.message, "\n");
  process.exit(1);
});
