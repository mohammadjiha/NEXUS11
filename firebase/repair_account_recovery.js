/**
 * يصلح مجموعة `accountRecovery` بعد توحيد تطبيع أرقام الهاتف.
 *
 *   node firebase/repair_account_recovery.js            <- عرض فقط
 *   node firebase/repair_account_recovery.js --commit   <- كتابة فعلية
 *
 * لماذا هذا السكربت موجود
 * ───────────────────────
 * `accountRecovery/{phoneKey}` هي الطريقة الوحيدة التي تجد بها دالة
 * resetPasswordViaPhone حساباً انطلاقاً من رقم تحقّق منه فايربيس. المفتاح
 * كان يُشتقّ من ثماني نسخ مكتوبة باليد من دالة التطبيع، وقد تباعدت:
 *
 *   • الأرقام العربية (٠١٢٣) ليست \d في Dart، فكانت تُمحى بالكامل.
 *     كل حساب كُتب رقمه هكذا هبط على المستند نفسه: "962".
 *   • رقم فارغ كان يعطي "+962" → المفتاح "962" أيضاً.
 *   • نسخة السوبر أدمن كانت تزيل الفواصل قبل فحص بادئة "00"، فتنتج
 *     مفاتيح مثل "9620962…" لا يبحث عنها أحد أبداً.
 *
 * التطبيع صار موحّداً في lib/src/core/utils/phone_utils.dart، لكن ذلك
 * يحمي الكتابات الجديدة فقط. المستندات المكسورة الموجودة تبقى مكسورة،
 * والمشترك منها ("962") يحمل حساباً واحداً فقط بينما يظنّ الباقون أن
 * الاسترداد يعمل لديهم.
 *
 * ماذا يفعل
 * ─────────
 * مصدر الحقيقة هو users/{uid}.phone، لا accountRecovery. يقرأ السكربت كل
 * مستخدم، يعيد اشتقاق المفتاح بالقواعد الجديدة نفسها، ثم:
 *
 *   • يكتب accountRecovery/{المفتاح الصحيح} لكل مستخدم له رقم صالح
 *   • يحذف كل مستند مفتاحه غير صالح (أقصر من 11 رقماً، أو لا يطابق
 *     أي مستخدم)
 *
 * لا يُحذف مستند يشير إلى uid لم يُفحص، حتى لا يُفقد شيء بسبب صفحة
 * ناقصة. ويُطبع كل قرار قبل تنفيذه.
 *
 * يستعير توكن الوصول من firebase-tools — لا firebase-admin ولا مفتاح
 * حساب خدمة. نفس نمط upload_gama_exercises.js.
 */
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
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

// ── نفس منطق phone_utils.dart بالضبط ────────────────────────────────────────
// أي اختلاف هنا يعيد إنتاج العطل الذي يصلحه هذا السكربت، لذا القواعد
// مكتوبة بالترتيب نفسه وبالحدود نفسها.
function foldDigits(s) {
  let out = "";
  for (const ch of s) {
    const c = ch.codePointAt(0);
    if (c >= 0x0660 && c <= 0x0669) out += String.fromCharCode(0x30 + (c - 0x0660));
    else if (c >= 0x06f0 && c <= 0x06f9) out += String.fromCharCode(0x30 + (c - 0x06f0));
    else out += ch;
  }
  return out;
}
// نفس مجموعة phone_utils.dart. مكتوبة بالترميز لا بالمحارف نفسها: أغلبها
// غير مرئي، ولو كُتب كما هو لصار هذا سطراً لا أحد يستطيع مراجعته.
const SEPARATORS =
  /[\s()\-.\u00A0\u200B-\u200F\u202A-\u202E\u2066-\u2069]/g;

function normalizePhone(input) {
  let v = foldDigits(String(input || "")).replace(SEPARATORS, "").trim();
  if (!v) return "";
  if (v.startsWith("00")) v = "+" + v.slice(2);
  if (v.startsWith("+")) return v;
  if (v.startsWith("962")) return "+" + v;
  if (v.startsWith("0")) return "+962" + v.slice(1);
  return "+962" + v;
}
const phoneKey = (input) => normalizePhone(input).replace(/[^0-9]/g, "");
const isUsablePhone = (input) => {
  const k = phoneKey(input);
  return k.length >= 11 && k.length <= 15;
};

// ── REST ────────────────────────────────────────────────────────────────────
const BASE = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents`;

async function listAll(headers, collection, mask) {
  const out = [];
  let pageToken = "";
  do {
    const params = new URLSearchParams({ pageSize: "300" });
    if (pageToken) params.set("pageToken", pageToken);
    if (mask) for (const f of mask) params.append("mask.fieldPaths", f);
    const res = await fetch(`${BASE}/${collection}?${params}`, { headers });
    if (!res.ok) throw new Error(`${collection}: ${res.status} ${await res.text()}`);
    const body = await res.json();
    (body.documents || []).forEach((d) => out.push(d));
    pageToken = body.nextPageToken || "";
  } while (pageToken);
  return out;
}

const idOf = (d) => d.name.split("/").pop();
const str = (d, f) => d.fields?.[f]?.stringValue || "";

(async () => {
  const token = await getCliAccessToken();
  const headers = { Authorization: `Bearer ${token}`, "Content-Type": "application/json" };

  console.log("\nقراءة users …");
  const users = await listAll(headers, "users", ["phone", "email", "name", "gymId"]);
  console.log(`  ${users.length} مستخدم`);

  console.log("قراءة accountRecovery …");
  const recovery = await listAll(headers, "accountRecovery");
  console.log(`  ${recovery.length} مستند\n`);

  // 1. ما ينبغي أن يكون: مفتاح واحد لكل مستخدم له رقم صالح.
  const wanted = new Map(); // key -> {uid, email, name, phone}
  const collisions = new Map(); // key -> [uid…]  رقم واحد لأكثر من حساب
  const noPhone = [];
  for (const u of users) {
    const uid = idOf(u);
    const phone = str(u, "phone");
    if (!isUsablePhone(phone)) {
      if (phone.trim()) noPhone.push({ uid, phone, name: str(u, "name") });
      continue;
    }
    const k = phoneKey(phone);
    if (wanted.has(k)) {
      collisions.set(k, [...(collisions.get(k) || [wanted.get(k).uid]), uid]);
    }
    wanted.set(k, {
      uid,
      email: str(u, "email"),
      name: str(u, "name"),
      gymId: str(u, "gymId"),
      phone: normalizePhone(phone),
    });
  }

  // 2. ما هو موجود الآن.
  const have = new Map(recovery.map((d) => [idOf(d), str(d, "uid")]));
  const knownUids = new Set(users.map(idOf));

  const toWrite = [];
  const skipped = [];
  for (const [k, info] of wanted) {
    // رقم يملكه أكثر من حساب لا يمكن أن يسترجع حساباً بعينه. الكتابة هنا
    // تعني اختيار واحد منهم عشوائياً (آخر من يُقرأ)، فيصبح من يتحقّق من
    // الرقم قادراً على تغيير كلمة مرور حساب ليس بالضرورة حسابه.
    // نتركه كما هو ونُبلغ: القرار يحتاج إنساناً يعرف مَن صاحب الرقم.
    if (collisions.has(k)) {
      skipped.push([k, collisions.get(k)]);
      continue;
    }
    if (have.get(k) !== info.uid) toWrite.push([k, info, have.has(k) ? "تصحيح" : "جديد"]);
  }

  const toDelete = [];
  for (const [k, uid] of have) {
    if (wanted.has(k) && !collisions.has(k)) continue; // سيُعاد كتابته أعلاه
    if (collisions.has(k)) continue; // لم نلمسه، فلا نحذفه
    // مفتاح بصيغة محلية (0796592789) ليس رقماً مستحيلاً — إنه رقم صحيح
    // بمفتاح خاطئ. كُتب قبل أن يوجد التطبيع، والدالة تبحث دائماً بصيغة
    // E.164 المستمدّة من التوكن (962796592789)، فهذه المستندات لم تُقرأ
    // ولا مرة واحدة منذ كُتبت. حذفها لا يفقد أحداً شيئاً يملكه فعلاً.
    const local = /^0\d{8,9}$/.test(k);
    const reason = local
      ? "صيغة محلية — لم تُقرأ قط"
      : k.length < 11
        ? "مفتاح ناقص"
        : !uid
          ? "بلا uid"
          : !knownUids.has(uid)
            ? "uid محذوف"
            : null;
    if (reason) toDelete.push([k, uid, reason]);
  }

  // ── التقرير ───────────────────────────────────────────────────────────────
  console.log(`سيُكتب  : ${toWrite.length}`);
  toWrite.slice(0, 40).forEach(([k, i, why]) =>
    console.log(`   ${why === "جديد" ? "＋" : "✎"} ${k}  →  ${i.uid}  ${i.name || i.email}`)
  );
  if (toWrite.length > 40) console.log(`   … و${toWrite.length - 40} غيرها`);

  console.log(`\nسيُحذف  : ${toDelete.length}`);
  toDelete.forEach(([k, uid, why]) => console.log(`   ✗ ${k}  (${why})  uid=${uid || "—"}`));

  if (noPhone.length) {
    console.log(`\n⚠️ ${noPhone.length} مستخدم رقمه موجود لكنه غير صالح — لا استرداد لهم:`);
    noPhone.slice(0, 20).forEach((u) => console.log(`   ${u.uid}  «${u.phone}»  ${u.name}`));
    console.log("   صحّح أرقامهم من لوحة الأدمن ثم أعد تشغيل السكربت.");
  }

  if (skipped.length) {
    console.log(
      `\n🚨 ${skipped.length} رقم يملكه أكثر من حساب — لم يُلمس أيّ منها:`
    );
    for (const [k, uids] of skipped) {
      console.log(`   ${k}  (${uids.length} حسابات)`);
      uids.forEach((u) => {
        const info = users.find((x) => idOf(x) === u);
        console.log(`       ${u}  ${info ? str(info, "email") : "—"}`);
      });
    }
    console.log(
      "\n   استرداد كلمة المرور بالهاتف لا يعمل لأيٍّ منها، ولا يمكن أن يعمل:\n" +
        "   الرقم لا يحدّد حساباً بعينه. الحلّ تصحيح الأرقام من لوحة الأدمن\n" +
        "   (رقم حقيقي لكل حساب) ثم إعادة تشغيل هذا السكربت."
    );
  }

  if (!COMMIT) {
    console.log("\n── عرض فقط. ما انكتب إشي. ──");
    console.log("للتنفيذ:  node firebase/repair_account_recovery.js --commit\n");
    return;
  }

  const writes = [
    ...toWrite.map(([k, i]) => ({
      update: {
        name: `${BASE}/accountRecovery/${k}`,
        fields: {
          uid: { stringValue: i.uid },
          email: { stringValue: i.email },
          phone: { stringValue: i.phone },
          ...(i.gymId ? { gymId: { stringValue: i.gymId } } : {}),
        },
      },
      updateMask: {
        fieldPaths: ["uid", "email", "phone", ...(i.gymId ? ["gymId"] : [])],
      },
    })),
    ...toDelete.map(([k]) => ({ delete: `${BASE}/accountRecovery/${k}` })),
  ];

  if (!writes.length) {
    console.log("\n✅ ما في إشي يتصلّح.\n");
    return;
  }

  // Firestore يقبل 500 عملية في الدفعة الواحدة.
  for (let i = 0; i < writes.length; i += 400) {
    const chunk = writes.slice(i, i + 400);
    const res = await fetch(`${BASE}:commit`, {
      method: "POST",
      headers,
      body: JSON.stringify({ writes: chunk }),
    });
    if (!res.ok) throw new Error(`${res.status} ${await res.text()}`);
    console.log(`  دفعة ${i / 400 + 1}: ${chunk.length} عملية ✓`);
  }
  console.log(`\n✅ ${toWrite.length} كتابة و${toDelete.length} حذف.\n`);
})().catch((e) => {
  console.error("\n✗ فشل:", e.message, "\n");
  process.exit(1);
});
