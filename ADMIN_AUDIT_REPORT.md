# تقرير فحص صفحة الأدمن (Gym Admin)

**التاريخ:** 2026-07-04
**النطاق المفحوص:**
- `lib/src/features/admin/data/admin_repository.dart` (2228 سطر)
- `lib/src/features/admin/providers/admin_provider.dart`
- `lib/src/features/admin/presentation/screens/` (dashboard, import_players, archived_players)
- `lib/src/features/admin/presentation/views/` (overview, players, finance, notifications, checkin, subscription_plans, more)
- `lib/src/features/admin/presentation/widgets/gym_members_sheet.dart`
- `firebase/firestore.rules` (فروع canAdminGym / canManageGym / الكاتش-أول)

**الملخص التنفيذي:** البنية الأمنية لصفحة الأدمن **قوية عموماً** — عزل الصلاحيات بالسيرفر (`canAdminGym` / `canManageGym`)، حراسة اختطاف رقم الهاتف في `accountRecovery`، إنشاء حسابات Auth عبر تطبيق ثانوي، وكلمات مرور CSPRNG كلها مضبوطة. لكن يوجد **باجّان بمستوى عالٍ (feature-breaking)**، وأربعة متوسطة، وعدة صغيرة.

أخطر باج: **ميزة المصروفات (Expenses) لا تعمل إطلاقاً** لأن قواعد Firestore ترفض القراءة والكتابة عليها.

---

## ✅ نقاط سليمة (تم التحقق منها)

- **حراسة الدور مزدوجة:** `admin_dashboard_screen.dart` يعيد التوجيه لغير الأدمن/المالك/gymAdmin، والسيرفر يفرض `canAdminGym()` (يستثني الكوتش) و`canManageGym()` — مع دعم الصيغتين `SuperAdmin` و`super_admin`.
- **حراسة اختطاف الهاتف:** `updatePlayerFields` و`updateCoachInfo` و`importPlayer` كلها تفحص `accountRecovery/{phoneKey}` قبل الكتابة وترفض سرقة تعيين رقم يخص حساباً آخر.
- **إنشاء حساب Auth عبر تطبيق ثانوي** (`AddCoachApp_…` / `ImportPlayer_…`) حتى لا تُسجَّل خروج جلسة الأدمن — صحيح، مع `secondaryApp.delete()` في `finally`.
- **كلمة مرور CSV آمنة:** `importPlayer` يستخدم `Random.secure()` بدل مولّد قائم على الوقت (تم إصلاحه سابقاً).
- **منطق دفعة الدفع (delta):** `updatePlayerSubscription` يسجّل دفعة فقط عند وجود مبلغ جديد فعلي (`paidDelta > 0`) — يمنع دفعات وهمية.
- **قراءة دفاعية:** `getPlayerPaymentsStream` يحلّل كل وثيقة داخل `try/catch` فلا تُسقط وثيقة تالفة القائمة كاملة.
- **عزل كلمة المرور المؤقتة:** تُكتب في `users/{uid}/credentials/current` (مقيّدة بالقواعد) وليس على وثيقة المستخدم العامة.
- **allow-list في القواعد** يمنع اللاعب من تعديل `subscriptionEnd/isActive/role/…` بنفسه.

---

## 🔴 عالي (Feature-breaking)

### A1. ميزة «المصروفات» مرفوضة بالكامل من قواعد Firestore
**الملفات:** `admin_repository.dart` سطر 737–781 (`getExpensesStream` / `addExpense` / `deleteExpense`) + `firebase/firestore.rules`.

**المشكلة:** الكود يقرأ ويكتب على `gyms/{gymId}/expenses/{expenseId}`، لكن:
1. **لا يوجد بلوك قاعدة مخصّص** لـ `expenses` تحت `match /gyms/{gymId}` (يوجد لـ memberEmails, members, checkins, plans, admin_notifications… لكن ليس expenses).
2. قواعد `allow write` الموجودة على وثيقة `gyms/{gymId}` **لا تتوارث** إلى المجموعات الفرعية (لا يوجد `{document=**}`).
3. الوحيد الذي يغطّي المسار هو الكاتش-أول التكراري في الأسفل:
   ```
   match /{collection}/{document}/{rest=**} {
     allow read, update, delete: if ... isSameGym(resource.data.gymId);
     allow create: if ... isSameGym(request.resource.data.gymId);
   }
   ```
   وهذا يشترط أن تحمل الوثيقة حقل `gymId`.
4. لكن `addExpense` (سطر 749–769) **لا يكتب حقل `gymId` إطلاقاً** — يكتب فقط category/description/amount/date/addedBy/createdAt.

**النتيجة:** `isSameGym(request.resource.data.gymId)` تفشل (الحقل غير موجود) → **إضافة أي مصروف تُرفض بـ permission-denied**. وبالمثل القراءة/الحذف: وثائق المصروفات بلا `gymId` → **تبويب المصروفات كله يفشل**. الميزة موصولة بالكامل في `admin_finance_view.dart` (watch على `adminExpensesProvider` سطر 117، زر الإضافة سطر 2492، الحذف سطر 1650) فالمستخدم سيصطدم بالخطأ مباشرة.

**الإصلاح (خياران):**
- الأنظف: أضف بلوك قاعدة صريح:
  ```
  match /expenses/{expenseId} {
    allow read, write: if isSuperAdmin();
    allow read, write: if canAdminGym() && gymId == currentUserGymId();
  }
  ```
  داخل `match /gyms/{gymId} { … }`.
- وبأي حال، اجعل `addExpense` يكتب `'gymId': gymId` (اتساقاً مع بقية الوثائق وحتى يعمل الكاتش-أول التكراري).

---

### A2. إجمالي الإيرادات مقصوص عند 500 دفعة
**الملف:** `admin_repository.dart` سطر 503–512 (`getPaymentsStream`).

```dart
.collectionGroup('payments')
.where('gymId', isEqualTo: gymId)
.orderBy('createdAt', descending: true)
.limit(500)   // ← السقف
```

كل حسابات المالية في `admin_finance_view.dart` تُبنى على هذا الستريم عبر `fold`:
- الإيراد الكلي/المفلتر (سطر 136, 1869, 2343…)،
- تقسيم الإيراد حسب الخطة (`planMap`, سطر 581, 652)،
- تصدير CSV (سطر ~1890).

**النتيجة:** أي جيم تجاوز **500 سجل دفع تراكمي** سيعرض إيراداً **أقل من الحقيقي بصمت**، وتقارير «كل الفترات» تسقط أقدم الدفعات (لأن `descending` يُبقي الأحدث 500 فقط). خطأ تراكمي يكبر مع الوقت ويؤثر على قرارات مالية.

**الإصلاح:** إمّا رفع/إزالة `limit` للحسابات الإجمالية (مع الانتباه للتكلفة)، أو حساب الإجماليات عبر مجاميع مُخزّنة (aggregation counters) بدل السحب الكامل، أو استخدام `count()` / حقل `revenueTotal` يُحدّث عند كل دفعة.

---

## 🟠 متوسط

### A3. `deletePlayer` يترك بيانات يتيمة + يكسر استرجاع الهاتف مستقبلاً
**الملف:** `admin_repository.dart` سطر 789–828.

عند حذف لاعب لا يتم:
- حذف المجموعات الفرعية `users/{uid}/payments` و`/credentials` و`/notifications` → تبقى يتيمة (ودفعات اللاعب المحذوف تظل تُحتسب في إيراد الجيم عبر collectionGroup).
- حذف `accountRecovery/{phoneKey}` → يبقى تعيين الهاتف يشير إلى UID محذوف. ولاحقاً عند إعادة استخدام نفس الرقم، حارس التعارض في `importPlayer` (سطر 1329) يرى `existing.uid != newUid` **ويتخطّى بصمت** فلا يحصل اللاعب الجديد على استرجاع بالهاتف.
- حذف حساب Firebase Auth (قيد SDK العميل — يتطلب Cloud Function بـ Admin SDK). الإيميل يبقى محجوزاً في Auth.

**الإصلاح:** أضف حذف `accountRecovery` ضمن نفس الـ batch، ونظّف المجموعات الفرعية (أو أعلمها كـ deleted)، واستدعِ Cloud Function لحذف حساب Auth.

### A4. `deletePlayer` غير ذرّي
**الملف:** `admin_repository.dart` سطر 794–827.

يُنفّذ `batch.commit()` (soft-delete + إزالة memberEmails + members) ثم **بعده** `await userRef.delete()` منفصلاً. لو رمى الحذف النهائي استثناءً، يبقى الحساب نصف-محذوف (`deleted:true` لكن الوثيقة موجودة)، والعضوية أُزيلت أصلاً → حالة غير متسقة. يُفضّل دمج الحذف النهائي في نفس الـ batch أو معالجة الفشل.

### A5. تعريف مكرّر لـ `AdminRepository` و`adminRepositoryProvider`
**الملفات:** `data/admin_repository.dart` (سطر 73, 2177) و`providers/admin_provider.dart` (سطر 146, 250).

يوجد **صنفان باسم `AdminRepository`** و**مزوّدان باسم `adminRepositoryProvider`**. حالياً يعمل لأن `gym_members_sheet.dart` وحده يستورد نسخة `providers/`، وبقية الملفات تستورد نسخة `data/`، ولا ملف يستورد الاثنين معاً. لكنه فخّ صريح: أي استيراد للاثنين في ملف واحد = تعارض تصريف، ونسخة `providers/` شبه ميتة/مكرّرة (`inviteMember` مثلاً معرّف في الاثنين). يُنصح بتوحيدهما.

---

## 🟡 صغير / تحسينات

### A6. `checkInPlayer` — فحص التكرار غير ذرّي
**الملف:** سطر 897–931. يقرأ الاستعلام ثم يكتب (read-then-write). نقرتان سريعتان قد تنشئان تسجيلَي حضور لنفس اليوم. الأفضل استخدام doc-id حتمي (مثل `{playerUid}_{dateKey}`) مع `create` شرطي، فيصبح التكرار مستحيلاً بنيوياً.

### A7. `deletePaymentRecord` — `noPaymentsLeft` محسوب خارج المعاملة
**الملف:** سطر 516–558. عدد الدفعات المتبقية يُقرأ قبل الـ transaction؛ لو أُضيفت دفعة بين القراءة والمعاملة، قد يُمسح الاشتراك بالكامل خطأً. (موثّق جزئياً في التعليقات، لكنه يبقى سباقاً محتملاً.)

### A8. توليد الإيميل/اللاحقة ضعيف
**الملف:** `_generatePlayerEmail` سطر 1981–1989. اللاحقة العشوائية مشتقّة من `microsecondsSinceEpoch` (ليست `Random.secure()`) — احتمال تصادم عند إنشاء لاعبين في نفس اللحظة. كذلك الإيميلات المولّدة `@gmail.com` وهمية وقد تتصادم مع Gmail حقيقي أو تفشل في Auth إن كانت مسجّلة مسبقاً.

### A9. `_normalizePhone` يفترض الأردن دائماً
**الملف:** سطر 1991–1998. أي رقم بلا مقدمة دولية يُلحق بـ `+962` — أرقام خارج الأردن تُخزَّن بمقدمة دولة خاطئة.

### A10. `updateCoachInfo` — تحديث اللاعبين غير ذرّي مع الدفعة الرئيسية
**الملف:** سطر 279–284. batches الـ fan-out على اللاعبين تُنفّذ بعد الـ batch الرئيسي بشكل منفصل ومقسّم؛ فشل جزئي يترك بعض اللاعبين باسم كوتش قديم (عدم اتساق مؤقت، غير حرج).

---

## خلاصة الأولويات

| # | الخطورة | الوصف | الإصلاح المقترح |
|---|---------|-------|------------------|
| A1 | 🔴 عالي | المصروفات مرفوضة من القواعد | بلوك قاعدة `expenses` + كتابة `gymId` في `addExpense` |
| A2 | 🔴 عالي | الإيراد مقصوص عند 500 دفعة | إزالة/رفع الحد أو عدّادات مجمّعة |
| A3 | 🟠 متوسط | `deletePlayer` يترك بيانات يتيمة | حذف accountRecovery + المجموعات الفرعية + Cloud Function لـ Auth |
| A4 | 🟠 متوسط | `deletePlayer` غير ذرّي | دمج الحذف في batch واحد |
| A5 | 🟠 متوسط | تكرار `AdminRepository`/`adminRepositoryProvider` | توحيد الصنف والمزوّد |
| A6 | 🟡 صغير | فحص حضور غير ذرّي | doc-id حتمي |
| A7 | 🟡 صغير | سباق في حذف الدفعة | نقل العدّ داخل المعاملة |
| A8 | 🟡 صغير | توليد إيميل/لاحقة ضعيف | `Random.secure()` + فحص تفرّد |
| A9 | 🟡 صغير | افتراض +962 | مقدمة دولة قابلة للضبط |
| A10 | 🟡 صغير | fan-out غير ذرّي | قبول أو تجميع |

**التوصية:** ابدأ بـ **A1** (ميزة مكسورة يصطدم بها المستخدم فوراً) ثم **A2** (نزاهة الأرقام المالية).
