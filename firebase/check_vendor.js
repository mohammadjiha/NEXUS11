/**
 * فحص قراءة فقط لحسابات المطابخ.
 *
 * لماذا سكربت وليس نظرة على اللوحة
 * ─────────────────────────────────
 * اللوحة تعرض الاسم والحالة والأرقام. وهي لا تعرض الحقول التي تقرر إن كان
 * المطبخ يستطيع الدخول أصلاً: temporaryPasswordSet و termsAccepted و role
 * و vendorId، ووجود حساب Auth مطابق. مطبخ يبدو سليماً تماماً في اللوحة وهو
 * محبوس خلف شاشة شروط، أو بلا حساب دخول، يبدو هنا بالضبط كما يبدو هناك.
 *
 * هذا السكربت لا يكتب شيئاً. شغّله:
 *   node firebase/check_vendor.js
 */

const admin = require('firebase-admin');

if (!admin.apps.length) admin.initializeApp();
const db = admin.firestore();

const tick = (ok) => (ok ? '✅' : '❌');

(async () => {
  const vendors = await db.collection('vendors').get();
  if (vendors.empty) {
    console.log('لا توجد مطابخ.');
    return;
  }

  console.log(`\n${vendors.size} مطبخ\n${'═'.repeat(60)}`);

  for (const v of vendors.docs) {
    const d = v.data();
    console.log(`\n▸ ${d.name || '(بلا اسم)'}   [${v.id}]`);

    // الحالة التي تقررها بوّابة السوق في التطبيق: isActive !== false
    const live = d.isActive !== false;
    console.log(`  ${tick(live)} isActive: ${d.isActive} ${live ? '(يظهر للاعبين)' : '(مخفي عن الجميع)'}`);
    console.log(`     العمولة ${d.commissionPercent ?? 0}% · أقل طلب ${d.minOrderAmount ?? 0} · ` +
                `تقييمات ${d.ratingCount ?? 0}`);

    // عدد الأصناف النشطة. البوّابة تتطلب مطبخاً نشطاً *و* صنفاً نشطاً معاً.
    const prods = await db.collection('vendorProducts')
      .where('vendorId', '==', v.id).get();
    const active = prods.docs.filter((p) => p.data().isActive !== false).length;
    console.log(`  ${tick(active > 0)} أصناف: ${prods.size} منها ${active} نشط`);

    // حساب المالك — هذا ما لا تعرضه اللوحة إطلاقاً.
    if (!d.ownerUid) {
      console.log('  ❌ ownerUid غير موجود — لم يُنشأ بـ createMealVendor، ولا حساب دخول له');
      continue;
    }
    const uSnap = await db.collection('users').doc(d.ownerUid).get();
    if (!uSnap.exists) {
      console.log(`  ❌ users/${d.ownerUid} غير موجود — حساب يتيم`);
      continue;
    }
    const u = uSnap.data();
    console.log(`  ${tick((u.role || '').toLowerCase() === 'vendor')} role: ${u.role}`);
    console.log(`  ${tick(u.vendorId === v.id)} vendorId: ${u.vendorId}`);
    console.log(`  ${tick(!u.gymId)} gymId: ${u.gymId ?? '(لا شيء — صحيح)'}`);
    console.log(`  ${tick(u.termsAccepted === true)} termsAccepted: ${u.termsAccepted}` +
                (u.termsAccepted === true ? '' : '  ← يمر باستثناء vendor في الراوتر'));
    console.log(`  ${tick(u.temporaryPasswordSet === true)} temporaryPasswordSet: ${u.temporaryPasswordSet}` +
                (u.temporaryPasswordSet === true
                  ? '  (سيُجبر على التغيير)'
                  : '  ← أُنشئ قبل التعديل، أو غيّر كلمة المرور فعلاً'));
    console.log(`     البريد: ${u.email}`);

    try {
      const au = await admin.auth().getUser(d.ownerUid);
      console.log(`  ✅ حساب Auth موجود · آخر دخول: ${au.metadata.lastSignInTime || 'لم يدخل بعد'}`);
    } catch (e) {
      console.log(`  ❌ لا يوجد حساب Auth لهذا الـ uid (${e.code})`);
    }
  }

  console.log(`\n${'═'.repeat(60)}`);
  const anyLive = vendors.docs.some((v) => v.data().isActive !== false);
  console.log(anyLive
    ? '✅ يوجد مطبخ نشط واحد على الأقل'
    : '❌ كل المطابخ موقوفة — مدخل الوجبات مخفي عن كل اللاعبين');
})().catch((e) => {
  console.error('فشل:', e.message);
  process.exit(1);
});
