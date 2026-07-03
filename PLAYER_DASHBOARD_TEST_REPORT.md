# تقرير فحص صفحة اللاعب — PlayerDashboardScreen

التاريخ: 2026-07-03 · الملف المفحوص: `lib/src/features/player/presentation/screens/player_dashboard_screen.dart` (1828 سطر)

ملفات الاختبار الجديدة:

- `test/unit/providers/player_dashboard_providers_test.dart` — 15 اختبار unit
- `test/widget/player/player_dashboard_test.dart` — 15 اختبار widget

التشغيل: `flutter test test/unit/providers/player_dashboard_providers_test.dart test/widget/player/player_dashboard_test.dart`

ملاحظة مهمة: الاختبارات داخل مجموعة **"BUGS — assert intended behaviour"** تفحص السلوك الصحيح المفترض، وفشلها **متعمّد** — كل فشل يوثّق خطأ حقيقياً من القائمة أدناه. عند إصلاح الخطأ يتحول الاختبار للنجاح.

## أولاً: الملاحظات الأمنية

### S1 — التحقق من انتهاء الاشتراك يعتمد على ساعة الجهاز (متوسطة)
`userModel.subscriptionEnd!.isBefore(DateTime.now())` — كل منطق الحظر (البانر، AbsorbPointer، الدايالوج) يعمل على وقت جهاز اللاعب. تغيير تاريخ الجهاز للخلف يعيد فتح التطبيق كاملاً. الحل: التحقق عبر Cloud Function أو `FieldValue.serverTimestamp` مرجعياً، أو على الأقل قفل القراءة في قواعد Firestore عند انتهاء الاشتراك.

### S2 — الحظر عند انتهاء الاشتراك واجهة فقط (متوسطة)
`AbsorbPointer` يغطي محتوى التبويب فقط، وشريط التنقل السفلي خارج الحظر وما زال يعمل. طبقة التغطية الرمادية `Container` لا تمتص اللمس أصلاً. البيانات نفسها تبقى محمية بقواعد Firestore، لكن يفضّل حظر الشاشة بالكامل (الراوتر أصلاً فيه `/subscription_expired` — الأفضل الاعتماد عليه فقط).

### S3 — زر الأدمن يظهر لدور coach ثم تطرده الشاشة (منخفضة/تناقض)
الزر يظهر لكل `AppRole.isPrivileged` (يشمل coach)، بينما `AdminDashboardScreen` تسمح فقط بـ admin/owner/gym_admin وتطرد الـ coach فوراً. أيضاً مسار `/admin` في الراوتر محمي بتسجيل الدخول فقط دون فحص دور — الحماية الفعلية داخل الشاشة وفي قواعد Firestore (موجودة)، لكن يستحسن فحص الدور في `redirect`.

### S4 — ملف `firestore.rules` في جذر المشروع فارغ (0 بايت) (تنظيف)
`firebase.json` يشير للملف الصحيح `firebase/firestore.rules` (سليم ومفصّل)، لكن وجود ملف قواعد فارغ بالجذر مضلل وخطر لو استُخدم بالغلط في أي أداة نشر. احذفه.

### S5 — سليم ✓
معرّف المحادثة `${playerUid}_$coachUid` متوقّع، لكن قواعد `chats` تتحقق من `participants` على السيرفر — لا ثغرة. قواعد الرسائل فيها rate-limit ✓.

## ثانياً: الأخطاء (الاختبارات الفاشلة توثّقها)

| # | الخطأ | الموقع | الاختبار |
|---|-------|--------|----------|
| BUG-1 | سعرات بكسور عشرية (1850.5) تسقط لـ 0 بصمت — `as int` يرمي والـ `catch (_) {}` يبتلع | `nutritionTodayProvider` سطر 55 | unit |
| BUG-2 | `RangeError` إذا كانت الخطة أقصر من 7 أيام — `generatedPlan[todayIndex]` بلا فحص طول. نفس المشكلة في `_buildStreakCard` سطر 948 | `todaysRoutineProvider` سطر 82 | unit |
| BUG-3 | خطة تبدأ مستقبلاً تعرض تمرين اليوم 0 اليوم (المؤشر السالب يُصفَّر بدل إرجاع null) | سطر 80 | unit |
| BUG-4 | routineId غير موجود → يعرض `routines.first` — روتين عشوائي غير مخصص لليوم | سطر 100 | unit |
| BUG-5 | اشتراك منتهٍ منذ ساعات يعرض "ينتهي خلال 0 يوم" (برتقالي) مع بانر "منتهي" (أحمر) بنفس الشاشة — `inDays` يقصّ نحو الصفر | سطر 373 و395 | widget |
| BUG-6 | بيانات صحية وهمية ثابتة تُعرض كحقيقية: نبض 148، نوم 7.2 س، +12% — بلا أي جهاز متصل | سطر 1135–1160 | widget |
| BUG-7 | شارة "3 رسائل" ثابتة على بطاقة مدرب AI | سطر 514 | widget |

## ثالثاً: أخطاء إضافية (بدون اختبارات — تحتاج قراراً منك)

1. **تنقّل خاطئ في بطاقات الإحصائيات**: بطاقة الوزن `setIndex(4)` والتعليق يقول Profile لكن 4 = Community؛ بطاقة السعرات `setIndex(2)` والتعليق يقول Nutrition لكن 2 = Hub والتغذية = 3. (سطر 1113 و1129)
2. **`DateTime.parse(session.timestampIso!)` بلا try/catch** داخل build (سطر 924) — سجل تمرين واحد بتاريخ فاسد يفقع الداشبورد كاملة.
3. **`_logoutExpiredUser`**: دايالوج التحميل لا يُغلق أبداً، ولو فشل `signOut()` يعلق المستخدم للأبد على دايالوج غير قابل للإغلاق (لا يوجد try/finally). (سطر 118)
4. زر "details" في قسم إحصائيات اليوم `onTap: () {}` — لا يعمل. (سطر 473)
5. عداد "الأيام النشطة" يحسب أيام العضوية منذ بداية الاشتراك، ليس أيام النشاط الفعلي — التسمية مضللة. (سطر 789)
6. `withOpacity` مهجورة (سطر 122) — الباقي محوّل لـ `withValues`.
7. `context.go('/account_suspended')` داخل `ref.listen` قد يُستدعى بكل انبعاث للـ stream — يفضّل حارس مثل `_hasShownExpiredAlert`.

## النتائج المتوقعة عند التشغيل

- **23 اختباراً تنجح** (السلوك السليم مثبّت ضد الانحدار)
- **7 اختبارات تفشل عمداً** (BUG-1 → BUG-7) — كل واحد يوثق خطأً من الجدول أعلاه

## تحديث 2026-07-03: الإصلاحات المطبّقة ✅

جرى إصلاح BUG-1 حتى BUG-7 كلها في `player_dashboard_screen.dart`، إضافة إلى:

- نفس حارس الطول أضيف لتقويم الأسبوع في `_buildStreakCard` (نفس نمط BUG-2)
- `DateTime.parse` → `DateTime.tryParse` في حلقة تاريخ الجلسات (منع الانهيار رقم 2 من القسم الثالث)
- تصحيح وجهات التنقل: بطاقة الوزن تفتح ProfileScreen (كانت تروح Community)، وبطاقة السعرات تفتح التغذية tab 3 (كانت تروح Hub)
- `_logoutExpiredUser`: دايالوج التحميل يُغلق دائماً الآن حتى لو فشل `signOut()` (try/catch + pop)

بعد هذه الإصلاحات المتوقع: **30 اختباراً ناجحاً و0 فاشل**.

## تحديث 2026-07-03 (لاحق): S1–S4 انصلحوا ✅

- **S1**: أضيفت `subscriptionActive(uid)` بقواعد Firestore، تتحقق من `request.time`
  (وقت السيرفر) بدل ساعة الجهاز — مطبّقة على عملية "إنشاء" جديد فقط بـ
  `workoutHistory`، `daily_nutrition`، `routines`، `exerciseHistory`،
  `supplements_history`.
- **S2**: حُذفت كتلة الحظر المكررة (الدايالوج + `AbsorbPointer` + البانر
  الأحمر) بالكامل من `player_dashboard_screen.dart` — الاعتماد الآن فقط على
  إعادة توجيه الراوتر لـ `/subscription_expired`.
- **S3**: أضيفت `AppRole.isAdminLevel()` (admin/owner/gym_admin بدون coach)
  واستُخدمت لزر اختصار الأدمن بالداشبورد ولحارس جديد بمسار `/admin` بالراوتر.
- **S4**: حُذف ملف `firestore.rules` الفارغ بجذر المشروع.

تحديث `test/widget/player/player_dashboard_test.dart` ليطابق هذه الإصلاحات:
اختبار "admin shortcut visible for coach role" انقلب لـ "no admin shortcut for
coach role" (+ اختبار جديد لدور owner)، واختباري الحظر المحلي عند انتهاء
الاشتراك أصبحا يتحققان من عدم وجود دايالوج/AbsorbPointer محلي إطلاقاً (بدل
التحقق من ظهورهم)، واختبار BUG-5 عدّل من `findsWidgets` لـ `findsOneWidget`
(البانر المكرر صار محذوف).

Critical #4 (rate limiting على `geminiGenerate`/`geminiChat`) انصلح أيضاً —
أضيفت `_enforceGeminiRateLimit` بـ `functions/index.js` (20 نداء/دقيقة لكل
مستخدم). `enforceAppCheck: false` نفسه لسا متروك — يحتاج قرارك (تسجيل App
Check debug token بـ Firebase Console أولاً).

ما زال بلا إصلاح (يحتاج قرارك): زر "details" الفارغ، تسمية عداد "الأيام
النشطة"، تكرار `context.go` داخل `ref.listen`.

⚠️ لم يتسنَّ تشغيل `flutter test` فعلياً بهذه البيئة (sandbox بلا Flutter SDK)
— النتائج أعلاه متوقعة بناءً على مطابقة الكود يدوياً، لكن يفضّل تشغيلها على
جهازك للتأكيد.
