/**
 * يزرع مطبخاً تجريبياً واحداً بثلاثة أصناف، ليظهر مدخل «وجبات جاهزة» عند اللاعب.
 *
 *   node firebase/seed_test_vendor.js            ← يزرع
 *   node firebase/seed_test_vendor.js --remove   ← يمسح كل ما زرعه
 *
 * ⚠️ هذا يكتب على فايرستور الحقيقي.
 *
 * والمطبخ يخدم كل الأندية — هيك اتّفقنا عليه لمّا بنيناه. يعني هذا المطبخ
 * التجريبي سيظهر لـ**كل لاعب في كل نادٍ**، لا لك وحدك. امسحه بـ--remove أول
 * ما تخلص، ولا تتركه ليلة كاملة.
 *
 * لماذا لا يستعمل createMealVendor
 * ────────────────────────────────
 * تلك الدالة تنشئ حساب Auth للمطبخ كي يسجّل دخوله ويدير طلباته، وهي غير
 * منشورة بعد. لكن ظهور المدخل عند اللاعب لا يحتاج حساباً إطلاقاً — يحتاج
 * مستندَي vendors وvendorProducts فقط، وهما ما يكتبه هذا السكربت.
 *
 * فما يثبته هذا: جهة اللاعب (البوّابة، المدخل، الترتيب حسب السعرات، شاشة
 * السوق). وما لا يثبته: لوحة المطبخ نفسها، لأنّ لا أحد يستطيع الدخول إليها
 * بعد. تلك تنتظر نشر الدالة.
 *
 * المعرّفات ثابتة ومبدوءة بـnexus_test_ كي يعرف --remove ما يمسحه بالضبط،
 * وكي لا يتكاثر المطبخ التجريبي مع كل تشغيل.
 */
const path = require("path");
const { execFileSync } = require("child_process");

const projectId = "nexus-90e55";
const REMOVE = process.argv.includes("--remove");
// يقرأ ما على السيرفر الآن ولا يكتب شيئاً.
//
// موجود لأنّ «المدخل لم يظهر» سؤالان لا سؤال: هل المستندات موجودة، وهل
// التطبيق يقرؤها؟ خلطهما يعني تشغيل التطبيق مرّة بعد مرّة بحثاً عن جواب
// نصفُه في مكان آخر تماماً.
const CHECK = process.argv.includes("--check");

const VENDOR_ID = "nexus_test_kitchen";
const PRODUCT_IDS = [
  "nexus_test_meal_1",
  "nexus_test_meal_2",
  "nexus_test_meal_3",
];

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
// :commit يأخذ اسم المورد كاملاً ببادئة projects/ — لا رابط https.
const DOCROOT = `projects/${projectId}/databases/(default)/documents`;

// ── تحويل قيم جافاسكربت إلى تمثيل فايرستور ────────────────────────────────
//
// مكتوب يدوياً لأنّ REST لا تقبل JSON عادياً: كل قيمة تحمل نوعها. والأنواع
// هنا ليست تجميلاً — الموديل يقرأ calories بـ`as num?` وprice بـ_d()، فرقمٌ
// أُرسل كنصّ يُقرأ صفراً ويختفي من الترتيب بلا خطأ.
const S = (v) => ({ stringValue: v });
const B = (v) => ({ booleanValue: v });
const I = (v) => ({ integerValue: String(v) });
const D = (v) => ({ doubleValue: v });
const A = (arr) => ({ arrayValue: { values: arr.map(S) } });
const NOW = () => ({ timestampValue: new Date().toISOString() });

const vendor = {
  name: S("مطبخ تجريبي — احذفني"),
  // What a player reads under the name. It used to name this script
  // ("أُنشئ بـseed_test_vendor.js"), which leaked a file name into the app.
  description: S("مطبخ تجريبي لتجربة سوق الوجبات"),
  logoUrl: S(""),
  phone: S("+962790370846"),
  areas: A(["عمّان — الاختبار"]),
  isActive: B(true),
  commissionPercent: D(10),
  minOrderAmount: D(0),
  createdAt: NOW(),
  // ليست في الموديل، ولا يقرأها التطبيق. موجودة لتعرفَ لاحقاً من أين جاء هذا
  // المستند لو نسيتَ --remove، بدل أن تخمّن.
  seededByScript: B(true),
};

// ثلاثة أصناف بسعرات متباعدة عمداً: السوق يرتّب حسب قرب السعرات من هدف
// اللاعب، وصنفٌ واحد لا يُظهر أنّ الترتيب يعمل أصلاً.
const products = [
  {
    id: PRODUCT_IDS[0],
    fields: {
      vendorId: S(VENDOR_ID),
      name: S("صدر دجاج مشوي مع أرز"),
      description: S("صنف اختبار"),
      images: A([]),
      kind: S("single_meal"),
      price: D(4.5),
      durationDays: I(1),
      mealsPerDay: I(1),
      calories: I(650),
      protein: D(45),
      carbs: D(60),
      fat: D(18),
      ingredients: S("دجاج، أرز، خضار"),
      allergens: A([]),
      isActive: B(true),
      createdAt: NOW(),
      seededByScript: B(true),
    },
  },
  {
    id: PRODUCT_IDS[1],
    fields: {
      vendorId: S(VENDOR_ID),
      name: S("باقة يوم كامل — ٣ وجبات"),
      description: S("صنف اختبار"),
      images: A([]),
      kind: S("day_package"),
      price: D(12),
      durationDays: I(1),
      mealsPerDay: I(3),
      calories: I(2100),
      protein: D(140),
      carbs: D(210),
      fat: D(60),
      ingredients: S("متنوّع"),
      allergens: A(["مكسرات"]),
      isActive: B(true),
      createdAt: NOW(),
      seededByScript: B(true),
    },
  },
  {
    id: PRODUCT_IDS[2],
    fields: {
      vendorId: S(VENDOR_ID),
      name: S("اشتراك أسبوعي — وجبتان يومياً"),
      description: S("صنف اختبار"),
      images: A([]),
      kind: S("weekly"),
      price: D(70),
      durationDays: I(7),
      mealsPerDay: I(2),
      calories: I(1500),
      protein: D(100),
      carbs: D(150),
      fat: D(45),
      ingredients: S("متنوّع"),
      allergens: A([]),
      isActive: B(true),
      createdAt: NOW(),
      seededByScript: B(true),
    },
  },
];

async function commit(headers, writes) {
  const r = await fetch(`${FS}:commit`, {
    method: "POST",
    headers: { ...headers, "Content-Type": "application/json" },
    body: JSON.stringify({ writes }),
  });
  if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
  return r.json();
}

(async () => {
  const headers = { Authorization: `Bearer ${await token()}` };
  const L = "═".repeat(70);

  if (CHECK) {
    const list = async (col) => {
      const r = await fetch(`${FS}/${col}?pageSize=50`, { headers });
      if (!r.ok) throw new Error(`${col}: ${r.status} ${await r.text()}`);
      return (await r.json()).documents || [];
    };
    const str = (d, f) => d?.fields?.[f]?.stringValue ?? "";
    const bool = (d, f) => d?.fields?.[f]?.booleanValue;
    const id = (d) => d.name.split("/").pop();

    const vendors = await list("vendors");
    const prods = await list("vendorProducts");

    console.log(`\n${L}\nما هو موجود على السيرفر الآن\n${L}`);
    console.log(`\n  vendors: ${vendors.length}`);
    vendors.forEach((d) =>
      console.log(
        `     ${id(d).padEnd(24)} isActive=${bool(d, "isActive")}  ${str(d, "name")}`
      )
    );
    console.log(`\n  vendorProducts: ${prods.length}`);
    prods.forEach((d) =>
      console.log(
        `     ${id(d).padEnd(24)} isActive=${bool(d, "isActive")}  vendorId=${str(d, "vendorId")}  ${str(d, "name")}`
      )
    );

    // ما تحتاجه البوّابة بالضبط، محسوباً هنا بنفس الشرط الذي في الويدجت.
    const anyVendor = vendors.some((d) => bool(d, "isActive") !== false);
    const anyProduct = prods.some((d) => bool(d, "isActive") === true);
    console.log(`\n${"─".repeat(70)}\n  البوّابة تحتاج: مورّد نشط + صنف نشط`);
    console.log(`     مورّد نشط   ${anyVendor ? "✅" : "🔴 لا"}`);
    console.log(`     صنف نشط     ${anyProduct ? "✅" : "🔴 لا"}`);
    console.log(
      `\n  ${anyVendor && anyProduct
        ? "🟢 البيانات سليمة. فإذا لم يظهر المدخل، فالمشكلة في القراءة:\n     قواعد غير منشورة، أو جهاز لا يصل إلى فايرستور — لا في البيانات."
        : "🔴 البيانات ناقصة. المدخل مخفيٌّ بحقّ، والويدجت تعمل كما صُمّمت."}`
    );
    console.log(`\n${L}\n  قراءة فقط. ما تغيّر شي.\n`);
    return;
  }

  if (REMOVE) {
    await commit(
      headers,
      [
        { delete: `${DOCROOT}/vendors/${VENDOR_ID}` },
        ...PRODUCT_IDS.map((id) => ({ delete: `${DOCROOT}/vendorProducts/${id}` })),
      ]
    );
    console.log(`\n${L}\n  🧹 انمسح المطبخ التجريبي وأصنافه الثلاثة.`);
    console.log(`     المدخل رح يختفي عند اللاعبين خلال ثوانٍ — البوّابة`);
    console.log(`     مستمع حيّ، مش قراءة لمرّة واحدة.\n${L}\n`);
    return;
  }

  await commit(headers, [
    { update: { name: `${DOCROOT}/vendors/${VENDOR_ID}`, fields: vendor } },
    ...products.map((p) => ({
      update: { name: `${DOCROOT}/vendorProducts/${p.id}`, fields: p.fields },
    })),
  ]);

  console.log(`\n${L}\n  ✅ انزرع مطبخ تجريبي واحد + ٣ أصناف\n${L}`);
  console.log(`     vendors/${VENDOR_ID}`);
  products.forEach((p) => console.log(`     vendorProducts/${p.id}`));
  console.log(`\n  الأصناف وسعراتها (السوق بيرتّبها حسب قربها من هدفك):`);
  console.log(`     ٦٥٠    صدر دجاج مشوي مع أرز            ٤.٥ د.أ`);
  console.log(`     ١٥٠٠   اشتراك أسبوعي — وجبتان يومياً    ٧٠ د.أ`);
  console.log(`     ٢١٠٠   باقة يوم كامل — ٣ وجبات         ١٢ د.أ`);
  console.log(`\n  افتح التطبيق بحساب لاعب. البطاقة البرتقالية لازم تظهر`);
  console.log(`  بالشاشة الرئيسية تحت «التغذية»، وبتبويب التغذية.`);
  console.log(`\n  ⚠️  المطبخ بيخدم كل الأندية، فهو ظاهر الآن لكل لاعب`);
  console.log(`      بالتطبيق — مش لك وحدك. لمّا تخلص:`);
  console.log(`\n      node firebase/seed_test_vendor.js --remove\n${L}\n`);
})().catch((e) => {
  console.error("\n✖", e.message, "\n");
  process.exit(1);
});
