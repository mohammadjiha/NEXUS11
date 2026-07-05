# تقرير فحص صفحة المالك (Super Admin / Owner)

**التاريخ:** 2026-07-04
**النطاق المفحوص:**
- `lib/src/features/super_admin/data/super_admin_service.dart`
- `lib/src/features/super_admin/presentation/screens/` (create_gym, dashboard, gym_detail, sent_messages, shop_products)
- `lib/src/features/payment/super_admin_invoices_screen.dart`
- `firebase/firestore.rules` (فروع isSuperAdmin)
- `functions/index.js` (broadcastToAllUsers)

**الملخص التنفيذي:** البنية الأمنية لصفحة المالك **قوية وسليمة** — عزل بيانات المالك، قواعد Firestore، والتحقق من الصلاحية بالسيرفر كلها مضبوطة. لكن يوجد **باج حرج واحد** (نفس نمط B1 القديم) وباجّان متوسطان بحاجة إصلاح، وباج broadcast يمنع وصول الإشعار لأغلب المستخدمين.

---

## ✅ نقاط سليمة (تم التحقق منها)

- **عزل PII للمالك:** إيميل المالك يُكتب في `gyms/{id}/private/owner` (super-admin-only) وليس على وثيقة الجيم العامة القابلة للقراءة — ممتاز.
- **إنشاء حساب Auth عبر تطبيق ثانوي** (`nexus_sa_secondary`) حتى لا تُسجَّل خروج جلسة المالك الحالية — صحيح.
- **`broadcastToAllUsers` (Cloud Function):** تتحقق من `role == super_admin` بالسيرفر، وترفض غير المصرّح، وتقسّم على دفعات 400 — سليمة أمنياً.
- **قواعد Firestore:** `isSuperAdmin()` تدعم custom claim + الحقلين `SuperAdmin`/`super_admin`، وكل مسارات super_admin مقيّدة صح.
- **`accountRecovery` للمالك** تُكتب مع `gymId` وrole — متسقة مع إصلاح S5.
- **حذف سجل الدفع** من شاشة المالك يمر عبر `adminRepo.deletePaymentRecord` المُصلَّح (transaction, B5) — آمن.

---

## 🔴 حرج

### O1. `createGym` يترك حساب Auth + جيم نصف-مُنشأ عند أي فشل
**الملف:** `super_admin_service.dart` سطر 90–214.
**نفس نمط B1 القديم بالضبط، لكن أخطر** لأنه 6 كتابات متتالية بلا batch ولا rollback:

1. `_createAuthUser` (ينشئ حساب Auth)
2. وثيقة `gyms/{id}`
3. `gyms/{id}/private/owner`
4. وثيقة `users/{uid}` (دور owner)
5. `gyms/{id}/memberEmails/{email}`
6. `gyms/{id}/members/{uid}`
7. `accountRecovery/{phone}`

لو فشلت أي خطوة بعد #1 (انقطاع نت، قاعدة، صلاحية):
- يبقى **حساب Auth يتيم** والإيميل محجوز للأبد ("email already in use") بلا طريقة إصلاح من التطبيق.
- **أسوأ:** لو نجحت #2 (وثيقة الجيم) وفشلت #5 (`memberEmails`) — الجيم يظهر بالقائمة **لكن المالك لا يقدر يسجّل دخول أبداً** لأن بوابة التسجيل تعتمد على `memberEmails`. جيم "ميت" ظاهرياً موجود.

**الحل المقترح:** لفّ الكتابات بـ try/catch مع rollback لحساب Auth (نفس مبدأ B1)، ويفضّل تجميع كتابات Firestore الست في `WriteBatch` واحد (ذرّي — كلها تنجح أو كلها تفشل):

```dart
final uid = await _createAuthUser(...);
try {
  final batch = _db.batch();
  batch.set(_db.collection('gyms').doc(gymId), {...});
  batch.set(gymRef.collection('private').doc('owner'), {...});
  batch.set(_db.collection('users').doc(uid), {...});
  batch.set(gymRef.collection('memberEmails').doc(email), {...});
  batch.set(gymRef.collection('members').doc(uid), {...});
  if (phone.isNotEmpty) batch.set(recoveryRef, {...});
  await batch.commit();
} catch (e) {
  // نظّف حساب Auth حتى لا يُحجز الإيميل
  try { await _deleteAuthUser(uid); } catch (_) {}
  rethrow;
}
```

(ملاحظة: `_createAuthUser` يسجّل خروج التطبيق الثانوي فوراً، فحذف الحساب لاحقاً يحتاج إعادة تسجيل دخول بالتطبيق الثانوي أو حذفه عبر Cloud Function بالـ Admin SDK — الأنظف فنكشن `deleteAuthUser`.)

---

## 🟠 عالي

### O2. `generateGymId` قابل للتصادم ويُطبِّق `set()` فيدهس جيم موجود
**الملف:** `super_admin_service.dart` سطر 38–42، والكتابة سطر 118.
`generateGymId()` = آخر 6 أرقام من الـ timestamp. لا يوجد **فحص وجود** قبل الإنشاء، والكتابة `_db.collection('gyms').doc(gymId).set({...})` **تدهس** أي جيم موجود بنفس الـ ID.

السيناريو: المالك ينشئ جيم بـ ID مولّد (أو يكتبه يدوياً — الحقل قابل للتعديل) يطابق جيم قائم → الجيم القديم **يُستبدل كاملاً** (اسم، مالك، إعدادات) بلا أي تحذير، وكل لاعبيه ومدربيه يصيروا يتامى.

**الحل:** قبل الإنشاء، `get()` على `gyms/{gymId}` وارفض لو `exists`:

```dart
final existing = await _db.collection('gyms').doc(gymId).get();
if (existing.exists) {
  throw Exception('معرّف النادي مستخدم بالفعل — اختر رقماً آخر');
}
```

(أو استخدم `create` بدل `set` داخل transaction ليفشل تلقائياً عند التصادم.)

### O3. `broadcastToAllUsers` يتخطّى كل مستخدم بلا حقل `isDeleted`
**الملف:** `functions/index.js` سطر 2204.
الاستعلام `where("isDeleted", "!=", true)` — بحكم سلوك Firestore، شرط `!=` **يستثني الوثائق التي لا تملك الحقل أصلاً**. أغلب المستخدمين القدامى ليس لديهم حقل `isDeleted` إطلاقاً → **لا يصلهم الإشعار العام**.

المالك يظن أنه أرسل "للجميع" بينما وصل فقط لمن لديهم `isDeleted: false` صراحةً.

**الحل:** اجلب كل المستخدمين وفلتر المحذوفين محلياً:

```js
const usersSnap = await db.collection("users").get();
for (const doc of usersSnap.docs) {
  if (doc.data().isDeleted === true) continue;  // استثنِ المحذوف فقط
  ...
}
```

---

## 🟡 متوسط

### O4. `_SuperAdminEditSubSheet` لا يتحقق أن تاريخ الانتهاء بعد البداية
**الملف:** `super_admin_gym_detail_screen.dart` سطر 924–955.
`_save()` يتحقق من المبالغ السالبة فقط. يمكن حفظ اشتراك تاريخ انتهائه **قبل** بدايته (اشتراك منتهي فوراً) بلا أي تحذير. أضِف: `if (!_endDate.isAfter(_startDate)) { error = 'تاريخ الانتهاء يجب أن يكون بعد البداية'; return; }`.

### O5. `broadcastToAllGyms` حلقة تسلسلية + كود شبه ميت
**الملف:** `super_admin_service.dart` سطر 319–337.
`for (gym in gyms) { await sendMessageToGym(...) }` — كل جيم بجولة شبكة منفصلة (بطيء مع كثرة الأندية، وأي فشل بالمنتصف يترك إرسالاً جزئياً). كما أنه **غير مستخدم فعلياً** — لوحة المالك تستخدم الـ Cloud Function `broadcastToAllUsers` بدلاً منه. إمّا احذفه، أو (لو مطلوب لاحقاً) وازِ الإرسال بـ `Future.wait` بدفعات.

---

## ⚪ منخفض

- **`create_gym_screen.dart`:** بعد نجاح الإنشاء، كلمة المرور تظهر مرة واحدة فقط ("لن تظهر مجدداً"). سليم أمنياً، لكن لا يوجد نسخ احتياطي لو أغلق المالك النافذة بالغلط قبل النسخ — تحذير UX فقط.
- **`broadcastToAllUsers`:** لا يوجد rate-limit عليه؛ super admin يقدر يقصف كل المستخدمين بلا حد. مقبول (المالك موثوق)، لكن يستحسن حد بسيط.
- **`_SuperAdminPaymentSheet`:** يقرأ `p.date` و`p.paymentMethod` بلا حماية من وثيقة دفع تالفة — لو حقل ناقص قد ترمي. نفس نمط B6؛ يستحسن try/catch حول بناء كل سطر (خطر منخفض لأن المصدر مضبوط).

---

## 🧪 التغطية بالاختبارات

**لا يوجد أي اختبار لمسار super_admin إطلاقاً** (`test/` لا يحتوي أي `createGym` أو super_admin). الأولوية لو أردت تغطية:

1. `createGym` — التحقق من إنشاء الوثائق الست + rollback عند الفشل (بعد إصلاح O1).
2. `generateGymId` collision — رفض ID موجود (بعد إصلاح O2).
3. فلترة `broadcastToAllUsers` — أن المستخدم بلا `isDeleted` يستقبل (بعد إصلاح O3).

---

## الأولويات المقترحة

| # | الخطورة | البند | الإصلاح |
|---|---------|-------|---------|
| O1 | 🔴 حرج | rollback عند فشل createGym | batch + حذف حساب Auth |
| O2 | 🟠 عالي | تصادم gymId يدهس جيم | فحص وجود قبل set |
| O3 | 🟠 عالي | broadcast يتخطى مستخدمين | إزالة شرط != من الاستعلام |
| O4 | 🟡 متوسط | تاريخ انتهاء < بداية | تحقّق بسيط |
| O5 | 🟡 متوسط | broadcastToAllGyms بطيء/ميت | حذف أو موازاة |

جميع الإصلاحات المقترحة **إضافية أو تصحيحية** — لا تلمس المسار الطبيعي، بس تسدّ ثغرات الفشل. جاهز أنفّذها بنفس منهجية تقرير الكوتش (آمنة، محفوظة بـ commits) لو أردت.
