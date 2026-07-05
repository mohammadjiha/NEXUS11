# تقرير فحص شامل — صفحات الكوتش (Coach Feature)

**التاريخ:** 2026-07-04
**النطاق:** `lib/src/features/coach/` (~14,500 سطر، 20 ملف) + قواعد Firestore + Cloud Functions المرتبطة + التستات

---

## ملخص تنفيذي

| التصنيف | حرج 🔴 | عالي 🟠 | متوسط 🟡 | منخفض ⚪ |
|---|---|---|---|---|
| أمان | 2 | 3 | 2 | 1 |
| باجز | 1 | 3 | 4 | 3 |
| تستات | — | 1 | — | — |

قواعد Firestore بشكل عام **ممتازة** (allow-list للحقول، rate limiting، عزل الجيمات) — لكن في ثغرتين حقيقيتين خارج القواعد: وحدة بـ Cloud Function ووحدة بقاعدة `accountRecovery`.

---

## 🔴 حرج — أمان

### S1. الكوتش يقدر يعيد تعيين كلمة سر الأدمن/المالك (تصعيد صلاحيات كامل)
**الملف:** `functions/index.js` — `updatePlayerPassword` (سطر ~1029)

الفنكشن تتحقق أن المستدعي **مش لاعب** وأن الهدف **بنفس الجيم**، لكنها **لا تتحقق أبداً أن الهدف لاعب**:

```js
if (callerRole === 'player') { throw ... }          // ✓ يمنع اللاعب
if (targetDoc.data().gymId !== callerData.gymId)    // ✓ نفس الجيم
// ✗ لا يوجد أي فحص لدور الهدف!
```

**الاستغلال:** كوتش عادي يستدعي الفنكشن بـ `targetUid` = حساب المالك أو الأدمن بنفس الجيم → يغيّر كلمة سره → يسجّل دخول كمالك ويسيطر على الجيم بالكامل (مالياً وإدارياً).

**الحل:** أضف بعد فحص الجيم:
```js
const targetRole = (targetDoc.data().role || '').toLowerCase();
if (callerRole === 'coach' && targetRole !== 'player') {
  throw new functions.https.HttpsError("permission-denied", "Coaches can only reset player passwords");
}
```

### S2. نفس الفنكشن ترجّع كلمة السر بنص صريح على وثيقة المستخدم الرئيسية
**الملف:** `functions/index.js` — `updatePlayerPassword` (سطر ~1080)

```js
await db.collection("users").doc(targetUid).update({
  temporaryPassword: newPassword,   // ← نص صريح على الوثيقة الرئيسية!
```

المشروع تعمّد عزل كلمة السر المؤقتة بـ `users/{uid}/credentials/current` (بقواعد وصول مشددة) بالضبط عشان ما تظهر بالاستعلامات الجماعية لقائمة اللاعبين — وهاي الفنكشن **تنقض العزل** وترجعها للوثيقة الرئيسية المقروءة من كل الطاقم بكل استعلام. وكمان **لا تحدّث** `credentials/current`، فشاشة تفاصيل اللاعب عند الكوتش تعرض كلمة سر قديمة بعد إعادة التعيين (باج مرتبط).

**الحل:** بدّل الكتابة لـ `credentials/current` واحذف `temporaryPassword` من الوثيقة الرئيسية:
```js
await db.collection("users").doc(targetUid)
  .collection("credentials").doc("current")
  .set({ password: newPassword, setAt: FieldValue.serverTimestamp(), setBy: context.auth.uid });
await db.collection("users").doc(targetUid).update({
  temporaryPassword: FieldValue.delete(),
  temporaryPasswordSet: isTemporary, ...
});
```

---

## 🟠 عالي — أمان

### S3. توليد كلمة سر قابلة للتنبؤ عند إعادة التعيين
**الملف:** `coach_player_detail_screen.dart` سطر 983-986

```dart
final seed = DateTime.now().microsecondsSinceEpoch;
final newPw = List.generate(8, (i) => chars[(seed + i * 7919) % chars.length]).join();
```

هذا **مش عشوائي**: كل الأحرف الثمانية مشتقة حتمياً من timestamp واحد. من يعرف وقت إعادة التعيين تقريباً (ثانية واحدة = مليون احتمال فقط) يستنتج كلمة السر بالكامل بهجوم بسيط.

**الحل:**
```dart
final rnd = Random.secure();
final newPw = List.generate(10, (_) => chars[rnd.nextInt(chars.length)]).join();
```

### S4. كلمة سر افتراضية موحّدة `Nexus2026!` لكل اللاعبين الجدد
**الملف:** `members_management_screen.dart` سطر 411

```dart
final _passwordCtrl = TextEditingController(text: 'Nexus2026!');
```

عملياً أغلب الكوتشات ما رح يغيّروها → نسبة كبيرة من حسابات اللاعبين بكل الجيمات بنفس كلمة السر المعروفة والمكتوبة بالسورس كود. أي شخص يعرف إيميل أي لاعب جديد يدخل على حسابه.

**الحل:** ولّد كلمة سر عشوائية (بـ `Random.secure()`) لكل لاعب بدل قيمة ثابتة، أو على الأقل اترك الحقل فارغاً وأجبِر الإدخال.

### S5. قاعدة `accountRecovery` مفتوحة عبر كل الجيمات
**الملف:** `firebase/firestore.rules` سطر 275-282

```
match /accountRecovery/{phoneKey} {
  allow read: if canManageGym();
  allow write: if canManageGym();
}
```

`canManageGym()` تتحقق من الدور فقط، **بدون أي ربط بالجيم**. أي كوتش بأي جيم يقدر: (أ) يقرأ ربط رقم الهاتف→الإيميل/uid لأي لاعب بأي جيم منافس (تسريب PII)، (ب) **يحذف أو يعدّل** وثائق recovery للاعبي جيمات ثانية → يكسر استرجاع حساباتهم أو يحرر رقماً محجوزاً.

**الحل:** قيّد الكتابة والقراءة بحقل gymId داخل الوثيقة:
```
allow read, write: if canManageGym() && resource.data.gymId == currentUserGymId();
allow create: if canManageGym() && request.resource.data.gymId == currentUserGymId();
```

---

## 🟡 متوسط — أمان

### S6. بوابة العمولة (Commission) تُفرض على الكلاينت فقط
**الملف:** `members_management_screen.dart` سطر 1068 — `showCommissionPaymentDialog` يشترط الدفع قبل `addPlayer`، لكن ما في أي قاعدة Firestore أو Cloud Function تفرضه. كلاينت معدّل يستدعي `addPlayer` مباشرة ويتجاوز العمولة كلياً. الحل الجذري: نقل إنشاء اللاعب لـ Cloud Function تتحقق من العمولة.

### S7. عرض كلمة السر بنص مكشوف
حقل كلمة السر بنموذج الإضافة بدون `obscureText`، والـ SnackBar بعد التسجيل وبعد إعادة التعيين يطبع كلمة السر على الشاشة لثوانٍ (سطر 1031 و1001). مقبول كسيناريو عمل (الكوتش يسلّمها للاعب) لكن يُفضّل زر "نسخ" بدل العرض المفتوح.

### ⚪ S8. رقم الجيم الافتراضي `'1001'` ثابت بالكود (سطر 415) — يعمل فقط لجيم واحد؛ اجلبه من بيانات الكوتش الحالي.

---

## 🔴 حرج — باجز

### B1. `addPlayer` يترك حسابات Auth يتيمة عند أي فشل
**الملف:** `coach_repository.dart` سطر 245-431

التسلسل: إنشاء مستخدم بـ Firebase Auth (via secondary app) → ثم `batch.commit()` لكل وثائق Firestore. إذا فشل الـ batch (قواعد، انقطاع نت، جيم غير مطابق):

* يبقى حساب Auth موجوداً **بدون أي وثيقة** بـ Firestore
* الإيميل يصير محجوزاً للأبد — أي محاولة إعادة تسجيل تفشل بـ "email already in use" بدون طريقة إصلاح من التطبيق
* ما في rollback ولا cleanup

**الحل:**
```dart
try {
  await batch.commit();
} catch (e) {
  try { await userCredential.user!.delete(); } catch (_) {}
  rethrow;
}
```

---

## 🟠 عالي — باجز

### B2. `getMembers` بدون gymId = استعلام عالمي محكوم بالفشل
**الملف:** `coach_repository.dart` سطر 131-167. لما يكون `gymId` فارغاً، الاستعلام يصير `users.where(role=='player')` **عبر كل الجيمات** — قواعد Firestore سترفضه بالكامل (permission-denied) لأن القاعدة تشترط نفس الجيم، فتنهار قائمة اللاعبين كلها بدل الفلترة المحلية المكتوبة تحتها (اللي ما رح تُنفّذ أصلاً). الحل: بهذه الحالة استعلم بـ `where('assignedCoachUid', isEqualTo: uid)` أو `where('registeredBy', isEqualTo: uid)`.

### B3. تجاوز حد الـ batch (500 عملية) بالإشعارات الجماعية
**الملف:** `coach_repository.dart` — `sendQuickNotification` يكتب عمليتين لكل لاعب + 1. عند اختيار أكثر من **249 لاعباً** يرمي `commit()` استثناء ويفشل الإرسال كلياً. الحل: قسّم على دفعات ≤ 200 لاعب.

### B4. حساب نهاية الاشتراك ينزلق آخر الشهر
**الملف:** `coach_repository.dart` سطر 262-266 و465-469:
```dart
DateTime(start.year, start.month + durationMonths, start.day)
```
اشتراك يبدأ 31 يناير + شهر → `DateTime(2026, 2, 31)` = **3 مارس** (يومان مجانيان). ويتراكم مع كل تجديد. الحل: دالة add-months تُثبّت اليوم على آخر يوم بالشهر الهدف.

---

## 🟡 متوسط — باجز

### B5. `deletePaymentRecord` غير transactional
قراءة ثم حذف ثم `increment(-amount)` بدون transaction — حذفان متزامنان (كوتش + أدمن) يخلّون `amountPaid` سالباً أو خاطئاً. استخدم `runTransaction`.

### B6. وثيقة workoutHistory واحدة تالفة تقتل شاشة المراقبة كلها
**الملف:** `coach_monitoring_provider.dart` سطر 24 — `CompletedSession.fromJson(doc.data())` بدون try/catch لكل وثيقة (بعكس `getMembers` المحمي). أي وثيقة قديمة بحقل ناقص → الـ stream كله يرمي خطأ وتظهر شاشة فارغة. غلّف بـ try/catch وتجاهل الوثيقة التالفة.

### B7. تغذية اليوم تتجمد عند منتصف الليل
`playerNutritionHistoryProvider` يثبّت `dateStr` وقت الاشتراك — الشاشة المفتوحة بعد 12 ليلاً تظل تعرض أمس. اربط التاريخ بالـ stream أو أعد بناء الـ provider يومياً.

### B8. عرض كلمة سر قديمة بعد إعادة التعيين
`coach_player_detail_screen.dart` سطر 920 يقرأ `credentials/current` بينما الفنكشن تكتب بمكان آخر (انظر S2) — بعد إصلاح S2 تنحل تلقائياً.

### ⚪ باجز منخفضة
* ملفات `.bak` داخل `lib/` (`coach_monitoring_screen.dart.bak`, `coach_player_detail_screen.dart.bak`) — احذفها من السورس.
* `renewSubscription` لا يحدّث `paymentMethod` على وثيقة المستخدم بعكس `editSubscription` — عدم اتساق.
* `coachPaymentsProvider` عائلة StreamProvider غير `autoDispose` وتستخدم `ref.read` — تسريب اشتراكات مع تعدد اللاعبين المفتوحين.

---

## ✅ نقاط قوة (تستاهل الذكر)

* قواعد Firestore ناضجة جداً: allow-list صريح للحقول الذاتية، cooldowns ضد الفلود، عزل الجيمات، عزل كلمات السر المؤقتة، وتعليقات توثيقية ممتازة.
* التحقق بـ OTP لهاتف اللاعب الجديد يتم عبر **secondary Firebase app** فلا يُسقط جلسة الكوتش — تصميم صحيح.
* `updatePlayer` يتحقق أن اللاعب فعلاً بجيم الكوتش قبل التعديل.
* معالجة أخطاء OTP مفصّلة برسائل مترجمة لكل كود.

---

## 🧪 التستات — الوضع الحالي

الموجود: ملف واحد (`test/widget/coach/coach_dashboard_test.dart`) بـ **3 تستات فقط** لتنقّل الداشبورد — مقابل ~14,500 سطر. لا يوجد أي unit tests لـ `CoachRepository` (المنطق المالي!) ولا rules tests.

**المطلوب (بالأولوية):**

1. **Unit tests لـ `CoachRepository`** بـ `fake_cloud_firestore`: حساب `amountRemaining`، دلتا الدفعات (لا سجل وهمي عند تعديل بدون دفع)، حالة B1 (فشل batch)، وB4 (نهاية الشهر).
2. **Rules tests** بـ `@firebase/rules-unit-testing`: كوتش لا يقرأ لاعبي جيم آخر، لا يعدّل admin doc، لاعب لا يمدّد اشتراكه، وثغرة S5 بعد إصلاحها.
3. **Widget tests** لنموذج إضافة اللاعب: التحقق من الحقول، عدم التفعيل قبل توثيق الهاتف، مسار الخطأ.
4. **Function tests** لـ S1 بعد الإصلاح: كوتش→أدمن مرفوض، كوتش→لاعب بجيم آخر مرفوض.

**أوامر التشغيل محلياً (البيئة هنا بدون Flutter SDK):**
```
flutter analyze lib/src/features/coach
flutter test test/widget/coach
cd functions && npm test
```

---

## خطة الإصلاح المقترحة (بالترتيب)

| # | الإصلاح | الملف | الجهد |
|---|---|---|---|
| 1 | S1: فحص دور الهدف بالفنكشن | functions/index.js | 5 دقائق + deploy |
| 2 | S2+B8: كتابة كلمة السر بـ credentials/current | functions/index.js | 10 دقائق + deploy |
| 3 | S5: تقييد accountRecovery بالجيم | firestore.rules | 10 دقائق + deploy |
| 4 | S3: Random.secure() | coach_player_detail_screen.dart | 3 دقائق |
| 5 | S4: إلغاء الكلمة الافتراضية الثابتة | members_management_screen.dart | 10 دقائق |
| 6 | B1: rollback لحساب Auth اليتيم | coach_repository.dart | 10 دقائق |
| 7 | B2-B7 | متعدد | ~ساعة |
| 8 | التستات | test/ | ~يوم |
