/**
 * يجاوب سؤالاً واحداً: لمّا يتحقّق أحد من رقمه بالـOTP، على أي حساب بيدخل؟
 *
 *   node firebase/probe_phone_identity.js +962790370846
 *   node firebase/probe_phone_identity.js +962790370846 oKZHZG9ZxxUksDn7b1ZFhGtng4p1
 *
 * قراءة فقط — لا يكتب ولا يحذف ولا ينشئ شيئاً.
 *
 * لماذا هذا السؤال مهم
 * ────────────────────
 * forgot_phone_screen.dart بتنادي signInWithCredential بكرِدِنشال الـSMS. هذا
 * ما «بيتحقّق من الرقم» وبس — بيسجّل الدخول فعلياً بحساب الـAuth **صاحب**
 * الرقم. وفايربيس بيقرّر أي حساب هذا:
 *
 *   • الرقم مربوط بحساب موجود  ⇒ تدخل على ذاك الحساب
 *   • الرقم غير مربوط بشي      ⇒ فايربيس ينشئ حساب هاتف جديد، بلا إيميل
 *                                 وبلا مستند في users
 *
 * الحالة الثانية هي يلي ظهرت باللوج: uid = oKZHZG9Zxx… بلا مستند. وطالما ما
 * في مستند:
 *   - قراءة users/{uid} ترجع «غير موجود»
 *   - أي كتابة عليه تُحسب create، والـcreate بتشترط إيميلاً موثَّقاً فتُرفض
 *   - accountUsable() بتنادي get() على مستند مفقود فترمي، والقاعدة يلي ترمي
 *     تمنع — وهذا سبب PERMISSION_DENIED على workoutHistory
 *
 * هذا السكربت يفصل الحالتين بدل الاستنتاج من اللوج.
 */
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const argPhone = process.argv[2];
const argUid = process.argv[3];

if (!argPhone) {
  console.error("\n  استعمال:  node firebase/probe_phone_identity.js +962790370846 [uid]\n");
  process.exit(1);
}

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
const IDP = `https://identitytoolkit.googleapis.com/v1/projects/${projectId}`;

// منقول عن phone_utils.dart — نفس السبب المشروح في audit_phone_recovery.js.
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
const SEP = /[\s()\-.​-‏‪-‮⁦-⁩]/g;
function normalizePhone(input) {
  let v = foldDigits(input).replace(SEP, "").trim();
  if (!v) return "";
  if (v.startsWith("00")) v = "+" + v.slice(2);
  if (v.startsWith("+")) return v;
  if (v.startsWith("962")) return "+" + v;
  if (v.startsWith("0")) return "+962" + v.slice(1);
  return "+962" + v;
}
const keyOf = (s) => normalizePhone(s).replace(/[^0-9]/g, "");

const str = (d, f) => d?.fields?.[f]?.stringValue ?? "";
const idOf = (d) => d.name.split("/").pop();
const mask = (e) => {
  if (!e || !e.includes("@")) return e || "—";
  const [u, dom] = e.split("@");
  return `${u.slice(0, 2)}${"•".repeat(Math.max(1, u.length - 2))}@${dom}`;
};

(async () => {
  const headers = { Authorization: `Bearer ${await token()}` };
  const jsonHeaders = { ...headers, "Content-Type": "application/json" };

  const phone = normalizePhone(argPhone);
  const key = keyOf(argPhone);
  const L = "═".repeat(72);

  console.log(`\n${L}\nمن يملك ${phone}؟\n${L}`);

  // ── ١. حساب الـAuth صاحب الرقم ───────────────────────────────────────────
  // هذا بالضبط ما بيلاقيه signInWithCredential: حساب واحد على الأكثر،
  // لأنّ فايربيس ما بيسمح لرقم واحد يكون على حسابَين.
  const lookup = await fetch(`${IDP}/accounts:lookup`, {
    method: "POST",
    headers: jsonHeaders,
    body: JSON.stringify({ phoneNumber: [phone] }),
  });
  if (!lookup.ok) throw new Error(`accounts:lookup ${lookup.status} ${await lookup.text()}`);
  const found = (await lookup.json()).users || [];

  if (found.length === 0) {
    console.log(`\n  🟡 لا حساب Auth مربوط بهذا الرقم الآن.`);
    console.log(`     يعني أول ما حدا يتحقّق منه، فايربيس ينشئ حساباً جديداً`);
    console.log(`     بلا إيميل وبلا مستند في users — وهذا هو مصدر كل`);
    console.log(`     PERMISSION_DENIED باللوج.`);
  }
  for (const u of found) {
    console.log(`\n  حساب Auth`);
    console.log(`     uid              ${u.localId}`);
    console.log(`     إيميل            ${mask(u.email)}${u.emailVerified ? " (موثَّق)" : u.email ? " (غير موثَّق)" : ""}`);
    console.log(`     مزوّدون          ${(u.providerUserInfo || []).map((p) => p.providerId).join(", ") || "phone فقط"}`);
    console.log(`     آخر دخول         ${u.lastLoginAt ? new Date(+u.lastLoginAt).toISOString().slice(0, 16) : "—"}`);

    // ── ٢. هل عنده مستند في users؟ ─────────────────────────────────────────
    const r = await fetch(`${FS}/users/${u.localId}`, { headers });
    if (r.status === 404) {
      console.log(`     users/${u.localId}`);
      console.log(`        🔴 غير موجود  ← هذا يثبّت التشخيص:`);
      console.log(`           set(merge) كان يخلق مستنداً وهمياً محلياً بلا uid`);
      console.log(`           فينكسر UserModel.fromMap، والسيرفر يرفض الكتابة.`);
    } else if (!r.ok) {
      console.log(`     users/${u.localId}  ⚠ ${r.status}`);
    } else {
      const d = await r.json();
      const hasUid = !!d.fields?.uid;
      console.log(`     users/${u.localId}`);
      console.log(`        موجود. حقل uid ${hasUid ? "✅ موجود" : "🔴 مفقود"}${hasUid ? "" : "  ← fromMap كان يرمي عليه"}`);
      console.log(`        الاسم         ${(str(d, "firstName") + " " + str(d, "lastName")).trim() || "—"}`);
      console.log(`        الدور         ${str(d, "role") || "—"}`);
      console.log(`        phoneKey      ${str(d, "phoneKey") || "🔴 فارغ"}`);
      console.log(`        fcmToken      ${str(d, "fcmToken") ? "مكتوب" : "—"}`);
    }
  }

  // ── ٣. من تعتبره الدالة صاحبَ الرقم ──────────────────────────────────────
  // resetPasswordViaPhone ما بتستعمل uid الداخل إطلاقاً — بتقرأ رقم الهاتف من
  // التوكِن وبتستعلم users حيث phoneKey. فقد يكون «مين دخل» و«مين رح يُعاد
  // تعيين كلمة مروره» حسابَين مختلفَين تماماً، وهذا مقصود.
  const q = await fetch(`${FS}:runQuery`, {
    method: "POST",
    headers: jsonHeaders,
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: "users" }],
        where: {
          fieldFilter: {
            field: { fieldPath: "phoneKey" },
            op: "EQUAL",
            value: { stringValue: key },
          },
        },
        limit: 25,
      },
    }),
  });
  if (!q.ok) throw new Error(`runQuery ${q.status} ${await q.text()}`);
  const owners = (await q.json()).filter((r) => r.document).map((r) => r.document);

  console.log(`\n${"─".repeat(72)}`);
  console.log(`  users حيث phoneKey == ${key}  →  ${owners.length}`);
  console.log(`  (هذا ما تقرأه resetPasswordViaPhone فعلاً — مش uid الداخل)`);
  for (const d of owners) {
    const nm = (str(d, "firstName") + " " + str(d, "lastName")).trim() || "—";
    console.log(`     ${idOf(d).padEnd(30)} ${nm.padEnd(24).slice(0, 24)} ${str(d, "role") || "—"}  ${mask(str(d, "email"))}`);
  }
  if (owners.length === 0) {
    console.log(`     🔴 صفر ⇒ الدالة ترجع not-found ⇒ اللاعب يشوف`);
    console.log(`        "لا حساب مرتبط بهذا الرقم" مهما كان الكود صحيحاً.`);
  } else if (owners.length > 1) {
    console.log(`     🔵 أكثر من واحد ⇒ الدالة ترفض وتطلب اختيار الحساب.`);
    console.log(`        شاشة الاختيار لسا غير مبنيّة، فالنتيجة رفض واضح.`);
  }

  // ── ٤. إذا انطيناها uid بعينه ────────────────────────────────────────────
  if (argUid) {
    console.log(`\n${"─".repeat(72)}\n  الـuid المطلوب: ${argUid}`);
    const r = await fetch(`${FS}/users/${argUid}`, { headers });
    if (r.status === 404) {
      console.log(`     🔴 users/${argUid} غير موجود.`);
    } else if (r.ok) {
      const d = await r.json();
      console.log(`     موجود. حقل uid ${d.fields?.uid ? "موجود" : "🔴 مفقود"}`);
      console.log(`     الاسم ${(str(d, "firstName") + " " + str(d, "lastName")).trim() || "—"} / الدور ${str(d, "role") || "—"}`);
    } else {
      console.log(`     ⚠ ${r.status}`);
    }
    const one = await fetch(`${IDP}/accounts:lookup`, {
      method: "POST",
      headers: jsonHeaders,
      body: JSON.stringify({ localId: [argUid] }),
    });
    if (one.ok) {
      const u = ((await one.json()).users || [])[0];
      if (!u) console.log(`     🔴 ما في حساب Auth بهذا الـuid.`);
      else {
        console.log(`     Auth: إيميل ${mask(u.email)} / مزوّدون ${(u.providerUserInfo || []).map((p) => p.providerId).join(", ") || "phone فقط"}`);
        console.log(`           هاتف ${u.phoneNumber || "—"}`);
      }
    }
  }

  console.log(`\n${L}\n  قراءة فقط. ما تغيّر شي.\n`);
})().catch((e) => {
  console.error("\n✖", e.message, "\n");
  process.exit(1);
});
