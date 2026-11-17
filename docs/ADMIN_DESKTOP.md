# برنامج إدارة النادي على الكمبيوتر (NEXUS Admin لويندوز)

برنامج يتنصّب على كمبيوتر النادي، فيه بس شاشات الإدارة: الملخص، اللاعبين، المالية،
الإشعارات، وصفحة «المزيد». نفس الشاشات اللي بتطلع لمالك النادي/الإدارة بتطبيق الموبايل،
وبتشتغل على نفس البيانات (Firebase) — أي تعديل من الكمبيوتر بيبين على الموبايل فوراً والعكس.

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
- تصميم كمبيوتر: قائمة جانبية ثابتة، وصفحات مبنية للكمبيوتر: **الملخص** (بطاقات أرقام + جدول الاشتراكات اللي قربت تخلص + آخر الدفعات)، **اللاعبين** (جدول فيه بحث وفلترة حسب الحالة وترتيب، والضغط على لاعب بيفتح نفس شاشة اللاعب تبعت الموبايل)، **المالية** (اختيار الشهر، إيرادات/مصاريف/صافي، جدول دفعات وجدول مصاريف مع إضافة وحذف). الإشعارات و«المزيد» لسا شاشات الموبايل بإطار بعرض 640.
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
