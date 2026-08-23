# خلفية رأس صفحة الطعام — البرومتات

اللوحة البرتقالية أعلى `food_detail_screen`، التي يجلس الإيموجي في قرصها.

---

## صورة واحدة، لا صورة لكل صنف

سألتَ عن شيء «يصلح لكل الأطعمة». هذا هو القرار الصحيح، ولسبب في البيانات لا في التصميم:

قاعدة الأطعمة في Firestore، وحقل `tags` **نصّ حرّ**. في اللقطة التي أرسلتَها يحمل نفس الصنف وسمَي `vegetable` و`سلق` — إنجليزي وعربي في قائمة واحدة. لا توجد قائمة فئات مغلقة أربط بها صورة لكل فئة، فأي محاولة لذلك ستُصيب بعض الأصناف وتترك الباقي على صورة افتراضية.

فصورة واحدة، تعمل خلف **أي** إيموجي.

---

## القيود التي تفرضها الشاشة

| القيد | السبب |
|---|---|
| **الوسط السفلي يبقى هادئاً** | القرص الشفّاف والإيموجي يجلسان هناك |
| **الزاويتان العلويتان نظيفتان** | زرّا الرجوع والمفضّلة، دائرتان بيضاوان شفّافتان |
| **الثلث العلوي داكن قليلاً** | شريط الحالة يرسم فوقه بالأبيض — ساعة وشبكة وبطارية |
| **برتقالي `#F97316` فقط** | لو دخل لون آخر، تصادم مع الأخضر والأزرق أسفل الصفحة |
| **بلا تفاصيل حادّة** | خلفية لمحرف، لا موضوع بذاتها. أي شيء يُقرأ كـ«صورة طعام» سينافس الإيموجي |
| **بلا نصّ ولا شعارات** | اسم الصنف يُكتب تحت اللوحة لا فوقها |

**المقاس:** ‎1200×900 (نسبة 4:3). اللوحة تُقصّ من الأسفل بزوايا مستديرة، فاترك هامش أمان ٨٪ حول الحواف.

**الاتجاه:** الصورة لا تنعكس مع الواجهة العربية. اجعلها **متماثلة حول المحور الرأسي** فتعمل في الاتجاهين.

---

## الملفّ

```
assets/images/nutrition/food_hero.jpg
```

> **تذكير:** `assets/images/nutrition/` مجلّد فرعي جديد، ويحتاج **سطره الخاص** في `pubspec.yaml`، ثم **إعادة تشغيل كاملة** لا hot reload. هذا ما عطّل صور الأون‑بوردنق والتمارين والوجبات ثلاث مرات.

---

## البرومت الأساسي — موصى به

تجريد ناعم. لا يشبه أي طعام، فلا ينافس أي إيموجي.

```
Abstract soft gradient background in warm orange, from #FB923C at the top
to #F97316 at the bottom. Large blurred organic blobs and gentle circular
light bloom, very low contrast, dreamy and out of focus, like a macro shot
of light through frosted glass.
Perfectly symmetrical about the vertical centre line. The centre-bottom
area is smooth and uncluttered. The top third is slightly darker so white
UI icons stay legible over it.
No objects, no food, no text, no logos, no watermarks.
Aspect ratio 4:3, 1200x900px.
```

---

## بديل ١ — نقش نباتي منقوش

أكثر شخصية. صالح لكل صنف لأن الأوراق زخرفة لا موضوع.

```
Seamless decorative pattern of large leaves and citrus slices, rendered as
flat tone-on-tone silhouettes in two shades of orange only (#F97316 base,
#FB923C shapes), like an embossed paper print. Very low contrast so the
pattern reads as texture, not as illustration.
Symmetrical about the vertical centre line. The centre-bottom area is left
clear of shapes. The top third is slightly darker.
No outlines, no text, no logos, no watermarks.
Aspect ratio 4:3, 1200x900px.
```

---

## بديل ٢ — إضاءة استوديو

الأقرب لمرجع Sandow الذي أرسلتَه سابقاً، بلا طعام فعلي.

```
Warm orange studio backdrop with a soft circular spotlight in the lower
centre, deep vignette at the corners, subtle film grain, photographic
lighting on seamless paper. Colours strictly within the orange family
(#F97316 to #FB923C).
Symmetrical about the vertical centre line. The lit circle sits in the
centre-bottom. The top third falls into shadow.
No objects, no food, no people, no text, no logos, no watermarks.
Aspect ratio 4:3, 1200x900px.
```

---

## ماذا يحدث إن لم تُضِف الصورة

لا شيء يُكسر. الرأس اليوم تدرّج برتقالي مرسوم بالكود، وسيبقى كذلك. الصورة **تُضاف فوقه** كطبقة، والتدرّج يبقى تحتها كاحتياط — تماماً كما تفعل بطاقة التمرين مع صورها.

---

## بعد ما تجهز

قل «جاهزة» وأربطها: سطر `pubspec.yaml`، و`DecorationImage` فوق التدرّج بـ`BoxFit.cover`، وطبقة تعتيم خفيفة أعلى الصورة لضمان قراءة أيقونات شريط الحالة.
