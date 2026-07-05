# فحص ما قبل النشر الشامل — NEXUS (Veltrion)

**التطبيق:** `nexus` v`1.0.0+1` — appId `com.veltrionnexus.core` — Firebase `nexus-90e55`
**المنصّات المستهدفة:** Google Play (Android) + Apple App Store (iOS)
**تاريخ الفحص:** 2026-07-05

---

## الحكم العام

النضج البرمجي والأمني **عالٍ** والتطبيق مُدقَّق مسبقاً. بعد إصلاحات هذه الجلسة، **بقي حاجزان يتطلبان إجراءً منك** (توقيع + سياسة خصوصية) قبل النشر. الكود نفسه ليس عائقاً.

| المحور | الحالة |
|---|---|
| اتساق البيانات عبر الأدوار | 🟢 مُصلَح (A/M/L) |
| الأمان (Rules/Functions/Secrets/App Check) | 🟢 قوي |
| حذف الحساب داخل التطبيق | 🟢 **أُضيف هذه الجلسة** |
| توقيع إصدار أندرويد | 🟡 اتُّصِّل الإعداد — يحتاج keystore منك |
| توقيع/بروفيجننغ iOS | 🔴 يحتاج ضبطك |
| سياسة الخصوصية (رابط) | 🔴 يحتاج استضافتها منك |
| أذونات أندرويد (موقع غير مستخدم) | 🟠 يُنصح بإزالتها |
| مراقبة الإنتاج (Crashlytics/Force-update) | 🟢 موجودة |
| الاختبارات / المحلّل | 🟡 0 errors، شغّل `flutter test` |

---

## ✅ ما أُصلِح في هذه الجلسة

**اتساق البيانات والأمان (جولات سابقة):** A1 (قاعدة expenses)، A2 (إيرادات غير محدودة)، A3/A4 (حذف لاعب ذرّي عبر Cloud Function)، A5 (توحيد AdminRepository)، M1 (مزامنة نسخة members)، M2 (تنظيف ارتباط الكوتش)، M3 (مزامنة دور memberEmails)، L1 (بث ذرّي)، L2 (فلترة الكوتش المحذوف).

**توقيع إصدار أندرويد (B1):** `build.gradle.kts` صار يقرأ `key.properties` ويستعمل `signingConfigs.release` (مع fallback لـ debug محلياً فقط). أُضيف `android/key.properties.template` و حُمِيت الملفات الحسّاسة في `.gitignore` (`key.properties`, `*.jks`, `*.keystore`).

**حذف الحساب داخل التطبيق (متطلب Play + Apple):**
- Cloud Function `deleteMyAccount` — يحذف حساب المستخدم الحالي كاملاً server-side (بياناته + عضويته + accountRecovery + حساب Auth)، ويشتغل بدون إعادة تسجيل دخول.
- `AuthRepository.deleteMyAccount()` تنادي الـ CF وتُنهي الجلسة محلياً.
- زر **"حذف الحساب"** في شاشة الإعدادات (تحت تسجيل الخروج) مع تأكيد تحذيري + مفاتيح ترجمة (عربي/إنجليزي).

---

## 🔴 حواجز حرجة متبقّية (إجراء منك — لا يمكن عملها بالكود)

**C1 — أنشئ keystore الإصدار (أندرويد).** الإعداد جاهز؛ ينقصك فقط:
```bash
keytool -genkey -v -keystore nexus-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias nexus
```
ثم انسخ `android/key.properties.template` إلى `android/key.properties` واملأ القيم. احفظ الـ `.jks` بأمان (فقدانه = فقدان القدرة على تحديث التطبيق).

**C2 — توقيع/بروفيجننغ iOS للتوزيع.** من Xcode/App Store Connect: Distribution certificate + provisioning profile + رفع الـ IPA.

**C3 — سياسة خصوصية (رابط عام).** المتجران يرفضان بدونها. استضِف صفحة سياسة خصوصية (تذكر: جمع الإيميل/الهاتف/بيانات الصحة/الدفع)، وأدخِل رابطها في Play Console و App Store Connect، ويُفضّل ربطها داخل التطبيق (شاشة الإعدادات/التسجيل).

---

## 🟠 مهم (يُفضَّل بشدة قبل النشر)

**H1 — أذونات موقع غير مستخدمة (أندرويد).** الـ manifest يطلب `ACCESS_FINE_LOCATION` و `ACCESS_COARSE_LOCATION` بينما **لا يوجد أي كود يستخدم الموقع** (لا geolocator ولا BLE scan). هذا يعقّد نموذج **Data Safety** ويستدعي تبريراً. التوصية: احذف السطرين من `android/app/src/main/AndroidManifest.xml` (14–15). راجع أيضاً `BLUETOOTH/BLUETOOTH_ADMIN` — لم أجد كود BLE (الصحة عبر Health Connect لا تحتاجها). *(لم أحذفها تلقائياً لأنها تحتاج بناء + اختبار wearables على جهاز.)*

**H2 — نشر الباك-إند** بعد الدمج:
```bash
firebase deploy --only firestore:rules
firebase deploy --only functions:deletePlayerAccount,functions:broadcastGymNotification,functions:deleteMyAccount
```

**H3 — نموذج الدفع (Apple 3.1.1).** يُستخدم Stripe للاشتراكات/المتجر. Apple يسمح بالدفع الخارجي **فقط** للخدمات الواقعية والسلع المادية (عضوية جيم فعلية = خدمة واقعية ✔، منتجات المتجر المادية ✔). **تأكّد ألا يُباع أي محتوى رقمي بحت (ميزة داخل التطبيق) عبر Stripe** — وإلا Apple يفرض In-App Purchase. عضوية الجيم غالباً معفاة، لكن راجعها.

**H4 — إعلانات المتجر للأذونات + Data Safety / Privacy Labels:** الصحة (قلب/خطوات/نوم/سعرات)، الإشعارات، `SCHEDULE_EXACT_ALARM`, الكاميرا/المايك/الصور، البلوتوث. جهّز التبريرات في Play Data Safety و Apple Privacy Nutrition Labels.

**H5 — `targetSdk`.** يعتمد على قيمة Flutter الافتراضية — تأكّد ≥ 34 (شرط Play الحالي). مع Dart 3.10 غالباً مضبوط.

---

## 🟡 متوسط

- **App Check غير مفروض** على دوال Gemini (`enforceAppCheck:false`) — محميّة بالمصادقة + rate-limit، تفعيله تحصين إضافي.
- **~50 بلوك `catch (_) {}`** — أغلبها best-effort مقصود (مزامنة/تنظيف)، لكن راجع عيّنة منها كي لا تُخفى أخطاء حقيقية.
- **iOS Info.plist:** موجودة أوصاف الكاميرا/المايك/الصور/الصحة/البلوتوث. لا يوجد وصف موقع (متسق لأن الموقع غير مستخدم). لو أضفت أي ميزة موقع لاحقاً، أضف `NSLocationWhenInUseUsageDescription`.
- **R8/تصغير** غير مفعّل — اختياري، فعّله بعد اختبار release build كامل (Firebase/reflection يحتاج keep rules).
- **المحلّل:** 0 errors، ~40 warning (كود ميّت موروث) — لا تمنع النشر، تنظيف لاحق.

---

## 🟢 نقاط قوة (مؤكَّدة بالفحص)

- الأسرار الحقيقية (Stripe secret، Gemini) على السيرفر فقط؛ العميل يحمل مفاتيح عامة فقط.
- App Check مُفعّل بالإنتاج (Play Integrity / App Attest).
- Crashlytics موصول (كل أخطاء Flutter تُوجَّه إليه).
- بوابة تحديث إجباري عبر Remote Config.
- قواعد Firestore + Storage مبنية على الأدوار، gym-scoped، ومحصّنة (rate-limit، IDOR، brute-force).
- Cloud Functions فيها حرّاس مصادقة + أسرار + عمليات ذرّية.
- اعتماديات حديثة جداً، لا `print()` في الإنتاج، 25 ملف اختبار، كثافة TODO منخفضة (9).

---

## قائمة ما قبل النشر (بالترتيب)

1. **[C1]** أنشئ keystore + `key.properties`.
2. **[C2]** اضبط توقيع iOS للتوزيع.
3. **[C3]** استضِف سياسة الخصوصية وأدخِل رابطها في المتجرين.
4. **[H1]** احذف أذونات الموقع غير المستخدمة (واختبر wearables).
5. `flutter analyze` (0 errors) و `flutter test` (كل الاختبارات خضراء).
6. **[H5]** أكّد `targetSdk ≥ 34`.
7. **[H2]** انشر rules + functions (شامل `deleteMyAccount`).
8. **[H4]** املأ Data Safety / Privacy Labels + إعلانات الأذونات.
9. **[H3]** راجع أن مدفوعات Stripe كلها لخدمات واقعية/سلع مادية.
10. ابنِ `flutter build appbundle --release` و `flutter build ipa`، وجرّب على مسار اختبار داخلي أولاً.
11. **اختبر يدوياً حذف الحساب** (لاعب/كوتش) — تأكّد أن الحساب والبيانات تُحذف والجلسة تُنهى.
12. راقب Crashlytics في الاختبار الداخلي قبل الطرح العام.

> ملاحظة منهجية: الفحص مبني على قراءة فعلية للكود/الإعدادات (pubspec, build.gradle, manifest, Info.plist, rules, functions, main.dart, الإعدادات). لم أشغّل build/test/deploy داخل هذه البيئة — البنود 5/10/11 تأكّد منها بجهازك. تعديلات Dart تحتاج إعادة بناء التطبيق، وتعديلات القواعد/الوظائف تحتاج `firebase deploy`.
