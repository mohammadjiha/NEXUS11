# برنامج إدارة النادي على الكمبيوتر (NEXUS Admin لويندوز)

برنامج يتنصّب على كمبيوتر النادي، فيه بس شاشات الإدارة: الملخص، اللاعبين، المالية،
الإشعارات، و«النادي والإعدادات» (اللي هي «المزيد» بالموبايل). مصمّمة للكمبيوتر،
وبتشتغل على نفس البيانات (Firebase) — أي تعديل من الكمبيوتر بيبين على الموبايل فوراً والعكس.

## الأسهل: رابط بالمتصفح (بدون تنصيب)
نفس البرنامج كصفحة ويب: النادي بيفتح الرابط بـ Chrome على أي كمبيوتر، بيدخل بإيميل وكلمة سر المالك/الإدارة، وأي تحديث بيوصلهم لحاله.

مرة وحدة، من جهازك بمجلد المشروع (بعد `git pull`):
```
firebase hosting:sites:create nexus-club-admin
firebase deploy --only hosting:admin
```
- الأمر الأول بيعمل موقع منفصل اسمه `nexus-club-admin` (ما بيلمس أي إشي تاني بالمشروع).
- الثاني بيبني الصفحة لحاله (`flutter build web -t lib/main_admin.dart`) وبيرفعها.
- الرابط: **https://nexus-club-admin.web.app** — هاد اللي بتبعته للنادي.

إذا الاسم `nexus-club-admin` محجوز: اختار اسم ثاني بالأمر الأول، وبعدها
`firebase target:apply hosting admin <الاسم-الجديد>` (بيعدّل `.firebaserc`)، وارفع.

للتحديث بعدين: `git pull` ثم `firebase deploy --only hosting:admin` بس.

## كيف أجيب ملف التنصيب
1. على GitHub: **Actions → Build NEXUS Admin (Windows) → Run workflow**.
2. بعد ~15–25 دقيقة افتح التشغيل ونزّل الملف **NEXUS-Admin-Windows** (zip).
3. جوّاه:
   - `NEXUS-Admin-Setup-<الإصدار>.exe` ← دبل كليك على كمبيوتر النادي ويتنصّب (ما بده صلاحيات أدمن للويندوز)، وبيعمل اختصار على سطح المكتب.
   - `NEXUS-Admin-portable.zip` ← نفس البرنامج بدون تنصيب: فك الضغط وشغّل `NEXUS_Admin.exe`.

ويندوز ممكن يطلّع «Windows protected your PC» لأن الملف مش موقّع: اضغط **More info → Run anyway**.

## الدخول
- بالإيميل وكلمة السر لحساب **مالك النادي أو الإدارة** فقط. اللاعب والمدرب بيترفضوا.
- ما في دخول بجوجل/أبل، وما في كود SMS: مكتبة Firebase على ويندوز ما بتدعمهم.
  الحساب اللي مفعّل عليه تحقق بخطوتين من Firebase (MFA) ما رح يقدر يدخل من الكمبيوتر.

## ملاحظات تقنية
- المدخل: `lib/main_admin.dart`. ما بيشغّل إعلانات، Stripe، إشعارات، عدّاد خطوات، App Check ولا Crashlytics.
- تصميم كمبيوتر: قائمة جانبية ثابتة، وكل الصفحات مبنية للكمبيوتر:
  - **الملخص**: بطاقات أرقام (الضغط على «منتهي» مثلاً بيفتح جدول اللاعبين مفلتر عليهم) + الاشتراكات اللي قربت تخلص + آخر الدفعات.
  - **اللاعبين**: جدول فيه بحث (Ctrl+F)، فلترة حسب الحالة، ترتيب بالضغط على رأس أي عمود، إضافة لاعب (Ctrl+N). التواريخ الغلط (سنة مثل 0226) بتبين «تاريخ غلط» مع تنبيه فوق الجدول.
  - **المالية**: اختيار الشهر، إيرادات/مصاريف/صافي، جدول دفعات وجدول مصاريف مع إضافة وحذف.
  - **الإشعارات**: كتابة الرسالة جنب معاينة حيّة، اختيار المستلمين مع العدد، بحث عن أشخاص محددين، تأكيد قبل الإرسال، وجدول المرسلة وجدول رسائل NEXUS.
  - **النادي والإعدادات**: بطاقات (بيانات النادي، الخطط، الحضور، دوام الكوتشات، الموقع، الأجهزة، التمارين، التمارين الناقصة)، جدول الكوتشات مع دعوة كوتش، والحساب (اللغة، التواصل، الخصوصية، الشروط، تسجيل خروج). حذف الحساب مش موجود بالكمبيوتر عن قصد — من الموبايل بس.
  - تفاصيل لاعب أو كوتش وأي نموذج بيفتحوا **بلوحة جانبية** بتطلع من طرف الشاشة (`desktop_panel.dart`) بدل النوافذ اللي بتطلع من تحت. Esc أو الضغط برا اللوحة بيسكّرها.
- المستودع ما فيه مجلد `windows/`: الـ workflow بيولّده وقت البناء ويضبط اسم البرنامج والأيقونة وحجم الشباك.
- بناء محلي على جهاز ويندوز فيه Flutter و Visual Studio (Desktop development with C++)، ومن Individual components علّم كمان على **C++ ATL for latest build tools** (مكتبات الإشعارات والتخزين الآمن بدها atlbase.h):
  ```
  flutter create --platforms=windows --project-name nexus --org com.nexus .
  flutter build windows --release -t lib/main_admin.dart
  ```
  الناتج: `build\windows\x64\runner\Release\`.
- لازم يكون **NuGet** على الـ PATH (مكتبة WebView بتحتاجه)، و**Developer Mode** مفعّل بالويندوز.
- مع Visual Studio الجديد (MSVC 14.4x أو أحدث، مثل VS 18 Build Tools) بيطلع خطأ STL1011 من مكتبات WebView والإشعارات. الطريقة اللي اشتغلت فعلياً: مرة وحدة بالـ CMD/PowerShell
  ```
  setx CL /D_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS
  ```
  ثم سكّر الشباك وافتح واحد جديد، و`flutter clean` وابنِ من جديد.
  (بديل: ضيف `add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)` بعد سطر `cmake_policy(...)` بـ `windows\CMakeLists.txt`؛ الـ workflow بيعمل هيك.)
- مجرّبة: Windows 10 + VS Build Tools 2026 (MSVC 14.51) بنت `build\windows\x64\runner\Release\nexus.exe` بنجاح بعد ATL (`Microsoft.VisualStudio.Component.VC.ATL`) و NuGet و `setx CL ...`.
  بالبناء المحلي اسم البرنامج `nexus.exe` (الـ workflow بيسمّيه `NEXUS_Admin.exe`). لنقله لكمبيوتر النادي: انسخ مجلد `Release` كامل، وحط جنبه `msvcp140.dll` و `vcruntime140.dll` و `vcruntime140_1.dll` من `C:\Windows\System32`.
