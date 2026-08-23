# صور الأطعمة — البرومتات

الصورة التي تحلّ محلّ الإيموجي في رأس صفحة الطعام، وفي بطاقات نتائج البحث.

---

## لماذا اثنتا عشرة صورة، لا صورة لكل صنف

جدول `foods` في Firestore، ويُضاف إليه من ماسح الباركود ومن رفعك أنت. لا عدد ثابت له — بالآلاف، ويكبر. صورة لكل صنف مستحيلة.

الحلّ نفسه الذي استعملناه مع ١١٨٩ حركة: **الربط بالفئة لا بالصنف**.

والمفتاح موجود أصلاً في بياناتك: **الإيموجي**. كل صنف يحمل واحداً، والحقل مطلوب لا اختياري. 🥬 و🥦 و🥕 كلّها خضار؛ 🍗 و🍖 كلّها دواجن ولحم. فالإيموجي يصنّف الصنف من غير أن تكتب شيئاً.

> لماذا لا نستعمل `tags`؟ لأنه **نصّ حرّ**. في لقطتك يحمل صنف السلق وسمَي `vegetable` و`سلق` معاً — إنجليزي وعربي في قائمة واحدة. لا قائمة مغلقة أبني عليها.

اثنتا عشرة صورة تغطّي المكتبة كلّها، وأي صنف يُضاف مستقبلاً يجد صورته جاهزة.

---

## مفتاح الأسلوب — الصق هذا في **نهاية** كل برومت

هذا هو ما يجعلها موحّدة. لا تغيّر منه حرفاً بين صورة وأخرى.

```
Style: single centred 3D-rendered food object, glossy clay-render look,
soft rounded forms, gentle studio lighting from the upper left, soft
contact shadow directly underneath, no harsh reflections.
Rendered on a FULLY TRANSPARENT background. The object fills about 80% of
the frame and is centred both horizontally and vertically, with even
margins on all four sides.
Slightly warm colour grade so the object sits naturally on an orange panel.
No plate, no bowl, no cutlery, no table, no hands, no packaging, no text,
no logos, no watermarks, no drop shadow on the background.
Square 1:1, 1024x1024px, PNG with alpha.
```

### لماذا هذه القيود بالذات

| القيد | السبب |
|---|---|
| **خلفية شفّافة PNG** | تجلس على القرص البرتقالي في الرأس، وعلى مربّع أبيض في بطاقة البحث — خلفيتان مختلفتان لنفس الملفّ |
| **مركزية بهوامش متساوية** | القرص دائري؛ أي انحراف يبدو مائلاً |
| **٨٠٪ من الإطار** | يترك مجالاً للتنفّس داخل القرص |
| **إضاءة من أعلى اليسار في كلّها** | مصدر ضوء واحد عبر الاثنتي عشرة = طقم واحد. اختلاف الإضاءة هو أول ما يكشف أن الصور من مصادر مختلفة |
| **بلا صحن ولا شوكة** | المرجع الذي أرسلتَه فيه صحن؛ لكن الصحن في صورة ٦٤ بكسل داخل بطاقة بحث يصير بقعة رمادية |
| **مربّعة 1:1** | القرص والمربّع كلاهما مربّع |

**الاتجاه:** الصور لا تنعكس مع الواجهة العربية. اجعل الجسم متوازناً لا مائلاً لجهة.

---

## الملفّات

```
assets/images/food/
```

الأسماء **مطابقة حرفياً** لما تحت — حروف صغيرة، `.png`. حرف مختلف = صورة لا تظهر.

---

## 1. `vegetables.png`

يغطّي: 🥬 🥦 🥕 🌽 🍅 🥒 🫑 🍆 🧅 🧄 🍄

```
A small arrangement of fresh vegetables — a leafy green head, a broccoli
floret and a carrot — grouped tightly together as one object.
```

## 2. `fruit.png`

يغطّي: 🍎 🍌 🍊 🍓 🍇 🥝 🍉 🥭 🍑 🍐

```
A small arrangement of fresh fruit — a red apple, a banana and a few
strawberries — grouped tightly together as one object.
```

## 3. `red_meat.png`

يغطّي: 🥩 🍖 🥓

```
A thick raw beef steak with visible marbling, seen at a three-quarter
angle, resting on nothing.
```

## 4. `poultry.png`

يغطّي: 🍗 🐔 🦃

```
A grilled skinless chicken breast with light grill marks, seen at a
three-quarter angle.
```

## 5. `seafood.png`

يغطّي: 🐟 🍣 🍤 🦐 🦑 🐠

```
A raw salmon fillet with visible pink flesh and a thin silver skin edge,
seen at a three-quarter angle.
```

## 6. `dairy_eggs.png`

يغطّي: 🥛 🧀 🥚 🍳 🧈 🍶

```
A glass of milk beside a wedge of pale cheese and one whole white egg,
grouped tightly together as one object.
```

## 7. `grains.png`

يغطّي: 🍚 🍞 🥖 🥐 🍝 🌾 🥯 🫓

```
A short stack of whole-grain bread slices beside a small mound of cooked
rice, grouped tightly together as one object.
```

## 8. `legumes_nuts.png`

يغطّي: 🫘 🥜 🌰 🫛

```
A small mound of mixed nuts and dried beans — almonds, walnuts and
chickpeas — grouped tightly together as one object.
```

## 9. `supplements.png`

يغطّي: 💊 🥤 ⚡ 🧪

```
A white scoop heaped with pale protein powder, beside two capsules,
grouped tightly together as one object.
```

## 10. `sweets.png`

يغطّي: 🍫 🍪 🍰 🍩 🍬 🧁 🍦 🥧

```
A piece of dark chocolate beside a single round cookie, grouped tightly
together as one object.
```

## 11. `drinks.png`

يغطّي: ☕ 🍵 🧃 🥤 🫖 💧

```
A tall clear glass of amber liquid with a few ice cubes, seen straight on.
```

## 12. `default.png` — احتياطية

لأي إيموجي لا يطابق ما سبق. **لا تتخطَّها** — الأصناف المُضافة بالباركود تحمل إيموجي عشوائية.

```
A simple closed cardboard food container with a plain unlabelled front,
seen at a three-quarter angle.
```

---

## ترتيب الاحتياط في الكود

1. **صورتك** حسب فئة الإيموجي
2. **الإيموجي نفسه** — إن لم توجد صورتها
3. القرص البرتقالي وحده — إن فشل الاثنان

فالشاشة تعمل الآن، وتتحسّن كلما أضفت صورة. ولستَ مضطراً لتوليد الاثنتي عشرة دفعة واحدة.

---

## ما سأكتبه أنا

دالّة `foodImageFor(String emoji)` تشبه `exerciseImageFor` تماماً: جدول ثابت من الإيموجي إلى اسم الملفّ، ثم `Image.asset` بـ`errorBuilder` يعود إلى الإيموجي.

**تعديل واحد في اللوجك** — قل لي أوكي أو لا: بطاقة نتائج البحث سترسم الصورة بدل الإيموجي. لا تغيّر في البيانات ولا في الاستعلامات، فقط ما يُرسم داخل المربّع الأبيض.

---

## بعد ما تنتهي

قل «جاهزة» وأتحقّق من الأسماء ومن الحزم قبل الربط.

> **تذكير:** `assets/images/food/` مجلّد فرعي جديد، ويحتاج **سطره الخاص** في `pubspec.yaml`، ثم **إعادة تشغيل كاملة** لا hot reload. هذا ما عطّل صور الأون‑بوردنق والتمارين والوجبات ثلاث مرات.
