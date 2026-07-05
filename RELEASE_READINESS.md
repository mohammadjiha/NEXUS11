# تقييم جاهزية النشر — NEXUS (Veltrion)

**التطبيق:** `nexus` — الإصدار `1.0.0+1` — appId `com.veltrionnexus.core` — Firebase project `nexus-90e55`
**تاريخ التقييم:** 2026-07-05

---

## الحكم العام

**النضج البرمجي والأمني: عالٍ (≈ 8.5/10).** المشروع مُدقَّق مسبقاً (تقارير admin/coach/owner/pentest/code-review موجودة)، والبنية الأمنية قوية. **لكنه غير جاهز للنشر على المتاجر بعد** — والسبب ليس عيوباً برمجية، بل **إعدادات بناء الإصدار (توقيع التطبيق)** + خطوات Play/App Store القياسية.

الخلاصة: **جاهز للنشر بعد ~يوم عمل** من ضبط التوقيع + إعلانات المتجر + نشر إصلاحات هذه الجولة.

| المحور | التقييم |
|---|---|
| الأمان (Rules / Functions / Secrets) | 🟢 قوي |
| بنية الكود والبيانات | 🟢 قوي (بعد إصلاحات هذه الجولة) |
| مراقبة الإنتاج (Crashlytics / App Check / Force-update) | 🟢 موجودة |
| الاختبارات | 🟡 موجودة (25 ملف) لكن لازم تشغيلها |
| **بناء الإصدار / التوقيع** | 🔴 **حاجز نشر** |
| إعلانات المتجر (أذونات / Data Safety) | 🟡 تحتاج تعبئة |

---

## 🔴 حواجز نشر (لازم قبل الرفع للمتجر)

**B1 — توقيع الإصدار بمفاتيح debug.**
`android/app/build.gradle.kts:40` → `signingConfig = signingConfigs.getByName("debug")`. هذا القالب الافتراضي لم يُغيَّر. **Google Play يرفض أي APK/AAB موقّع بمفتاح debug.**
الحل: أنشئ upload keystore، وملف `android/key.properties` (خارج git)، واربط `signingConfigs.release`، وفعّل التوقيع في buildType release.

**B2 — توقيع iOS للتوزيع.**
نفس النمط يوحي أن توقيع/بروفيجننغ iOS للإصدار (Distribution certificate + provisioning profile) يحتاج ضبطاً في Xcode/App Store Connect. تأكّد منه قبل رفع الـ IPA.

---

## 🟠 مهم (يُفضّل قبل النشر)

**H1 — نشر إصلاحات هذه الجولة.** تعديلات القواعد والوظائف لا تعمل إلا بعد:
`firebase deploy --only firestore:rules` و `firebase deploy --only functions:deletePlayerAccount,functions:broadcastGymNotification`. وتعديلات Dart تحتاج إعادة بناء التطبيق.

**H2 — targetSdk.** يعتمد على قيمة Flutter الافتراضية (`flutter.targetSdkVersion`). تأكّد أنها ≥ 34 (شرط Google Play الحالي). مع Dart 3.10 غالباً 35، لكن أكّدها.

**H3 — تصغير/تعتيم الكود (R8/ProGuard).** buildType release بدون `isMinifyEnabled`/`isShrinkResources`. النتيجة حجم أكبر وبدون obfuscation. فعّلها + جهّز proguard-rules واختبر جيداً (خصوصاً reflection/Firebase).

**H4 — إعلانات أذونات Play.** الأذونات المطلوبة تتضمن `ACCESS_FINE/COARSE_LOCATION`, `SCHEDULE_EXACT_ALARM`/`USE_EXACT_ALARM`, `BLUETOOTH_*`, `ACTIVITY_RECOGNITION`. كلها تتطلب تبريراً في نموذج **Data Safety** وإعلانات الأذونات الحساسة في Play Console. جهّزها مع سياسة الخصوصية.

---

## 🟡 متوسط (تحسينات)

- **M-A — تحذيرات المحلّل:** `flutter analyze` = **0 errors**، لكن ~40 warning (كود/عناصر غير مستخدمة موروثة) + tلميحات info كثيرة. لا تمنع البناء؛ يُستحسن تنظيفها لاحقاً.
- **M-B — App Check غير مفروض على دوال Gemini** (`enforceAppCheck: false`). مقبول لأنها محميّة بالمصادقة + rate-limit، لكن تفعيله تحصين إضافي.
- **M-C — `google-services.json` و `GoogleService-Info.plist` متتبَّعان في git.** مقبول (إعدادات عامة، ليست أسراراً)، لكن تأكّد أنه مقصود.
- **M-D — تشغيل الاختبارات:** يوجد 25 ملف اختبار — شغّل `flutter test` وتأكّد أنها تنجح قبل الإصدار.

---

## 🟢 ما هو جاهز فعلاً (نقاط قوة)

- **إدارة الأسرار صحيحة:** مفتاح Stripe السري ومفتاح Gemini على السيرفر فقط (Cloud Functions secrets / env). العميل يحمل فقط مفاتيح عامة (Firebase apiKey، Stripe **publishable** `pk_live`) — وهي مصمّمة لتكون عامة. لا تسريب أسرار.
- **App Check مُفعّل في الإنتاج** (Play Integrity على أندرويد افتراضياً، App Attest على iOS).
- **Crashlytics موصول** — كل أخطاء Flutter تُوجَّه إليه (مراقبة أعطال جاهزة).
- **بوابة تحديث إجباري** عبر Remote Config (`min_supported_version`).
- **قواعد Firestore + Storage:** مبنيّة على الأدوار، مُقيَّدة بالجيم (gym-scoped)، ومُحصَّنة (rate-limiting، إغلاق IDOR، حماية brute-force للّوجن).
- **Cloud Functions:** حُرّاس مصادقة، أسرار، rate-limit، وعمليات ذرّية server-side.
- **كثافة TODO منخفضة** (9 في lib) — إشارة نضج.
- **فهارس Firestore مُعرّفة** (8 composite indexes).
- **إصلاحات هذه الجولة:** A1–A5, M1–M3, L1–L2 (أمان القواعد، اتساق البيانات عبر الأدوار، ذرّية الحذف، البث الذرّي...) — مطبَّقة، بانتظار النشر.

---

## قائمة ما قبل النشر (بالترتيب)

1. أنشئ upload keystore + `key.properties` واربط توقيع الإصدار (B1). ✅ حاجز
2. اضبط توقيع/بروفيجننغ iOS للتوزيع (B2). ✅ حاجز
3. `flutter analyze` (تأكيد 0 errors) و `flutter test` (كل الاختبارات خضراء).
4. فعّل R8/shrink + جهّز proguard-rules واختبر release build فعلياً على جهاز (H3).
5. تأكّد `targetSdk ≥ 34` (H2).
6. انشر الباك-إند: `firebase deploy --only firestore:rules` ثم `functions:deletePlayerAccount,functions:broadcastGymNotification` (H1).
7. جهّز Play Console: Data Safety + إعلانات الأذونات الحساسة + سياسة خصوصية (H4).
8. ابنِ `flutter build appbundle --release` واختبره (تثبيت internal testing track أولاً).
9. راقب Crashlytics في مسار الاختبار الداخلي قبل الطرح العام.

> ملاحظة منهجية: التقييم مبني على فحص فعلي للكود/الإعدادات (pubspec, build.gradle, rules, functions, main.dart, manifest). لم أتمكّن من تشغيل build/test داخل هذه البيئة، فالبنود 3/4/8 لازم تتأكّد منها بجهازك.
