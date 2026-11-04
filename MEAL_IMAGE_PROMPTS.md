# صور بطاقات الوجبات — البرومتات

---

## لماذا سبع صور فقط

فحصتُ `assets/90_detailed_diet_plans.json`: تسعون خطة، وفيها **سبعة أسماء وجبات
لا غير**.

| الاسم | كم مرة يتكرر |
|---|---|
| Breakfast | ٩٠ |
| Meal 2 | ٩٠ |
| Meal 3 | ٦٦ |
| Dinner | ٦٠ |
| Meal 4 | ٣٠ |
| Pre-bed Snack | ٣٠ |
| Meal 5 | ١١ |

مجموعة مغلقة، فالربط بالاسم يعمل دائماً — بخلاف خطط الكوتش، وهذه لها حلّ آخر
شرحته في الأسفل.

**«Meal 2/3/4/5» أسماء بلا مضمون.** لا تصف طبقاً بعينه، فوضع صورة سمك تحت
«Meal 3» ادّعاء بأن الخطة تطلب سمكاً. لذلك تأخذ الأربعة **ثلاث صور محايدة**
تتناوب بالترتيب — أطباق متوازنة لا تدّعي شيئاً، ولا تتكرر البطاقتان المتجاورتان
بالصورة نفسها.

---

## قواعد ثابتة لكل الصور

الصق هذا في **نهاية** كل برومت:

```
Overhead food photography, single plate centred on a plain light background,
soft diffused daylight from the left, gentle natural shadow, shallow depth of
field. Fresh, clean, appetising, no hands, no cutlery in frame, no text,
no logos, no watermarks. Square 1:1, 900x900px.
```

### لماذا هذه القيود

| القيد | السبب |
|---|---|
| من الأعلى، طبق واحد في الوسط | البطاقة تقتصّ الصورة إلى مستطيل عريض؛ الطبق في الوسط ينجو من القصّ |
| خلفية فاتحة سادة | شرائح الماكروز بيضاء وتطفو فوق الصورة — خلفية مزدحمة تبتلعها |
| بلا أيدٍ ولا شوكة | تفرض حجماً واتجاهاً يتعارض مع تدوير البطاقة |
| مربّعة 1:1 | مساحة أمان للقصّ في أي ارتفاع بطاقة |

**لا تكتب طعاماً بعينه في الصور المحايدة الثلاث.** كلما زاد التحديد زاد احتمال
أن تناقض الصورةُ ما في الخطة فعلاً.

---

## الملفات

```
assets/images/meals/
```

بحروف صغيرة، شرطة سفلية، `.webp`. حرف واحد مختلف يعني صورة لا تظهر.

---

## 1. `breakfast.webp`

```
A breakfast plate: two soft-boiled eggs, a slice of wholegrain toast,
sliced avocado and a few cherry tomatoes, with a small bowl of oats beside it.
```

## 2. `dinner.webp`

```
A dinner plate: grilled chicken breast, steamed broccoli and green beans,
and a portion of brown rice.
```

## 3. `snack.webp`

```
A small light snack: a bowl of plain Greek yoghurt topped with berries,
with a few almonds and walnuts scattered beside the bowl.
```

## 4. `meal_a.webp`

```
A balanced plate: grilled salmon fillet, quinoa, and a mixed green salad
with cucumber and red onion.
```

## 5. `meal_b.webp`

```
A balanced plate: sliced grilled beef, roasted sweet potato wedges,
and steamed asparagus.
```

## 6. `meal_c.webp`

```
A balanced plate: a chickpea and lentil bowl with spinach, roasted peppers
and a wedge of lemon.
```

## 7. `default.webp` — احتياطية

لأي اسم لا يطابق ما سبق. **لا تتخطَّها** — هي ما يظهر لخطط الكوتش ذات الأسماء
الحرّة إن لم يضع الكوتش رمزاً.

```
A neutral healthy meal: a white bowl with mixed grains, leafy greens,
grilled vegetables and a lean protein, arranged simply.
```

---

## خطط الكوتش — لا صور لها

اسم الوجبة عند الكوتش نصّ حرّ («وجبة ما بعد التمرين»، «سناك العصر»)، فلا يمكن
ربطه بصورة. لكن `CoachMeal` يحمل حقلاً اسمه `icon` — **رمزاً تعبيرياً يختاره
الكوتش نفسه**، افتراضه 🍽️.

فالبطاقة تعرض:

1. رمز الكوتش إن وُجد — بياناته هو، لا تخميني
2. وإلا الصورة المطابقة للاسم من القائمة أعلاه
3. وإلا `default.webp`

---

## بعد ما تنتهي

قل «جاهزة» وسأتحقق من الأسماء والحزم.

> **تذكير:** كل مجلد فرعي يحتاج سطره الخاص في `pubspec.yaml`. هذا ما عطّل صور
> الأون‑بوردنق أول مرة، وصور التمارين المرة الماضية.
