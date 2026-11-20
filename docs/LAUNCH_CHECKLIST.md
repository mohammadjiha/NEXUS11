# قائمة فحص ما قبل الإطلاق (12 بند)

كل بند فيه: الحالة بالكود، ووين موجود، وشو لازم تعمله إنت يدوياً (إذا في).

| # | البند | الحالة |
|---|-------|--------|
| 1 | الـ secret keys على السيرفر بس | ✅ موجود |
| 2 | Row Level Security (قواعد Firestore) على كل collection | ✅ موجود + collections جديدة مقفولة |
| 3 | validation على السيرفر | ✅ اتصلّح بالدفع بهاد الـ PR |
| 4 | التأكد من الـ role بكل request | ✅ موجود |
| 5 | rate limit | ✅ موجود |
| 6 | npm audit | ✅ اتصلّح + صار بالـ CI |
| 7 | التحقق من الـ webhook | ✅ مش مستخدم (التحقق من Stripe مباشرة) |
| 8 | تجربة الدفع بـ test cards | ⚠️ خطوة يدوية |
| 9 | spend limit على الـ AI API | ✅ انضاف بهاد الـ PR |
| 10 | backups وتجربة restore | ✅ انضاف بهاد الـ PR + خطوة إعداد يدوية |
| 11 | error tracking | ✅ موجود (Crashlytics) + تنبيه يدوي مقترح |
| 12 | خطة rollback | ✅ موثّقة تحت |

---

## 1. الـ secret keys
- مفتاح Stripe السري (`STRIPE_SECRET_KEY`) ومفتاح Gemini (`GEMINI_API_KEY`) موجودين بـ Secret Manager، والـ Cloud Functions بس بتقرأهم (`runWith({ secrets: [...] })`).
- التطبيق ما فيه إلا مفاتيح عامة مصممة لتكون بالتطبيق: Firebase `apiKey` و Stripe `pk_live_...` (publishable).
- `.env` و `.env.*` بالـ `.gitignore`.

## 2. قواعد Firestore (الـ RLS تبعنا)
- `firebase/firestore.rules` — كل collection إلها قاعدة، وأي collection مش مذكورة مرفوضة افتراضياً.
- الـ collections الجديدة بهاد الـ PR (`aiUsage`, `backupRuns`, `processedPayments`) مقفولة عن الكتابة من التطبيق.
- الاختبارات: `firebase/isolation_tests` (بتشتغل بالـ CI على الـ emulator).

## 3. validation على السيرفر
- الأسعار والعمولة بتنحسب بالسيرفر (`calcCommission` في `functions/commission.js`) — التطبيق ما بيبعث المبلغ.
- **اتصلّح بهاد الـ PR:** `verifyCommissionPayment` كان ياخذ `creditUsed` وحقول الفاتورة من التطبيق. يعني حدا يقدر يبعث `creditUsed: 0` ويحتفظ برصيده، أو يعيد نفس الدفعة ويطلّع فواتير مكررة. هلأ:
  - كل الحقول المالية بتنقرأ من metadata الـ PaymentIntent اللي كتبها السيرفر.
  - الدفعة لازم تكون لنفس الشخص اللي عم يتحقق.
  - كل دفعة بتتسجّل مرة وحدة بس (`processedPayments/{id}`) بنفس الـ transaction مع الخصم والفواتير.

## 4. الـ roles
- كل callable بتتأكد من `context.auth` ومن صلاحية الشخص (`_assertCanManageGym`, `_assertOwnUid`, …).
- قواعد Firestore بتتأكد من الـ role بكل قراءة وكتابة.

## 5. rate limit
- تسجيل الدخول: `checkLoginLock` / `recordLoginResult` (قفل بعد محاولات فاشلة).
- الذكاء الاصطناعي: 20 طلب بالدقيقة لكل شخص (`_enforceGeminiRateLimit`).

## 6. npm audit
- **بهاد الـ PR:** `npm audit fix` + ترقية `nodemailer` لـ 10 → صفر ثغرات high/critical.
- انضاف job بالـ CI (`functions`) بيشغّل اختبارات الـ functions و `npm audit --omit=dev --audit-level=high` وبيفشل إذا ظهرت ثغرة high أو critical.
- باقي 11 ثغرة moderate حلّها بيحتاج ترقية major لـ `firebase-admin` (14) و `firebase-functions` (7) — شغلة منفصلة لأنها بتغيّر API.

## 7. webhooks
- التطبيق ما بيستخدم Stripe webhooks. بدالها السيرفر بيسأل Stripe مباشرة (`paymentIntents.retrieve`) وبيتأكد إن الحالة `succeeded`، فما في event ممكن ينزوّر.
- إذا ضفت webhook بالمستقبل: لازم `stripe.webhooks.constructEvent(rawBody, sig, STRIPE_WEBHOOK_SECRET)` وترفض أي طلب بدون توقيع.

## 8. test cards (يدوي)
1. بـ Remote Config حط `stripe_publishable_key` = مفتاح `pk_test_...`.
2. `firebase functions:secrets:set STRIPE_SECRET_KEY` بمفتاح `sk_test_...` وأعد نشر الـ functions.
3. جرّب: `4242 4242 4242 4242` (نجاح)، `4000 0000 0000 0002` (رفض)، `4000 0025 0000 3155` (3D Secure).
4. تأكد إنه طلعت فاتورة وحدة بس لكل دفعة، وإن الرصيد انخصم صح.
5. رجّع المفاتيح الـ live.

## 9. spend limit على الـ AI
- **بهاد الـ PR** انضاف سقفين يومي فوق حد الدقيقة:
  - لكل شخص: 150 طلب باليوم (افتراضي).
  - للمنصة كلها: 5000 طلب باليوم (افتراضي) — بعدها كل ميزات الـ AI بتوقف لنص الليل (بتوقيت عمّان).
- السوبر أدمن بيغيّرهم من **إعدادات التطبيق** (`config/app.aiDailyPerUser`, `config/app.aiDailyGlobalCap`) بدون نشر.
- العدّاد اليومي بـ `aiUsage/{يوم}`.
- **يدوي ومهم:** حط كمان budget alert بـ Google Cloud Billing (Billing → Budgets & alerts) على المشروع `nexus-90e55`، وإذا بتستخدم AI Studio خلي الرصيد المدفوع مسبقاً محدود.

## 10. backups (إعداد مرة وحدة)
- **بهاد الـ PR:** `scheduledFirestoreBackup` بيعمل export لكل Firestore كل ليلة الساعة 2 بتوقيت عمّان إلى `gs://nexus-90e55-firestore-backups/<التاريخ>`، وبيسجّل النتيجة بـ `backupRuns/{يوم}`.
- قبل أول تشغيل (مرة وحدة):

```bash
PROJECT=nexus-90e55
BUCKET=gs://$PROJECT-firestore-backups
SA=$PROJECT@appspot.gserviceaccount.com   # حساب الـ functions (Gen 1)

gcloud storage buckets create $BUCKET --project=$PROJECT --location=europe-west1
# امسح النسخ الأقدم من 30 يوم
echo '{"rule":[{"action":{"type":"Delete"},"condition":{"age":30}}]}' > lifecycle.json
gcloud storage buckets update $BUCKET --lifecycle-file=lifecycle.json

gcloud projects add-iam-policy-binding $PROJECT \
  --member=serviceAccount:$SA --role=roles/datastore.importExportAdmin
gcloud storage buckets add-iam-policy-binding $BUCKET \
  --member=serviceAccount:$SA --role=roles/storage.admin
```

- **جرّب الـ restore** (على مشروع تجريبي، مش على الـ production):

```bash
gcloud firestore import gs://nexus-90e55-firestore-backups/<YYYY-MM-DD> --project=<مشروع-تجريبي>
```

  الـ import بيكتب فوق المستندات اللي إلها نفس الـ ID وما بيمسح الباقي. على الـ production بس بحالة طوارئ، وبعد ما توقف الكتابة (وضع الصيانة).

## 11. error tracking
- التطبيق: Firebase Crashlytics مربوط بـ `main.dart` (أخطاء Flutter و async).
- الـ functions: الأخطاء بتروح على Cloud Logging / Error Reporting.
- **يدوي مقترح:** فعّل تنبيهات الإيميل بـ Crashlytics (velocity alerts) وبـ Error Reporting للـ functions، عشان تعرف بأي error جديد أول ما يصير.

## 12. خطة rollback
**الـ Cloud Functions:**
```bash
git checkout <آخر tag/commit شغّال>
cd functions && npm ci
firebase deploy --only functions            # أو --only functions:<اسم>
```
**قواعد Firestore:** Firebase Console → Firestore → Rules → History → اختار النسخة القديمة → Publish. أو من git: `firebase deploy --only firestore:rules`.

**التطبيق:**
- Android: Play Console → وقف الـ staged rollout (Halt) للنسخة السيئة.
- iOS: App Store Connect → Pause phased release.
- إذا النسخة السيئة انتشرت: ارفع `minSupportedVersion` من إعدادات التطبيق بعد ما تنشر نسخة مصلّحة، أو شغّل وضع الصيانة مؤقتاً.

**البيانات:** restore من الـ backup (بند 10).

> نصيحة: اعمل git tag لكل نسخة بتنزل (`git tag v1.9.5 && git push --tags`) عشان تعرف لوين ترجع.
