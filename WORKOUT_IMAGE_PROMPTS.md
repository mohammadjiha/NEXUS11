# صور بطاقة تمرين اليوم — البرومتات

بطاقة تمرين اليوم ستصبح صورة داكنة بملء العرض، فوقها شرائح بيضاء (المدة، السعرات)
والعنوان وزر تشغيل برتقالي — كالتصميم المرجعي.

---

## قواعد ثابتة لكل الصور

انسخ هذا المقطع وألصقه في **نهاية** كل برومت:

```
Cinematic gym photography, very dark moody scene, deep black background,
strong warm orange rim light (#F97316) outlining the body from behind,
single key light, high contrast, shallow depth of field.
The subject occupies the RIGHT side of the frame; the LEFT third is almost
pure black empty space. No text, no logos, no watermarks.
Photorealistic, 35mm, f/1.8. Aspect ratio 3:2, 1200x800px.
```

### لماذا هذه القيود

| القيد | السبب |
|---|---|
| خلفية شديدة السواد | النص أبيض فوق الصورة مباشرة. صورة فاتحة = نص غير مقروء |
| الثلث الأيسر فارغ | العنوان والشرائح توضع هناك. الوجه أو العضلات تحته تُشوّش القراءة |
| ضوء برتقالي خلفي | يربط الصورة بلون العلامة بدل أن تبدو صورة مستوردة |
| نسبة 3:2 | البطاقة تقتصّها إلى ما يقارب 2:1، فتبقى مساحة أمان |

**ملاحظة:** الثلث الأيسر فارغ حتى في الواجهة العربية. الصورة لا تنعكس مع RTL،
لذا سأضع النص على اليسار في الحالتين.

### اللباس

كتبتُ البرومتات بلباس رياضي كامل (لا عارٍ الصدر كالتصميم المرجعي)، لأنه أنسب
لجمهور النادي عندك. إن أردت الأسلوب المرجعي حرفياً، احذف
`wearing a fitted athletic top` واكتب `bare torso` بدلاً منها.

---

## الملفات

ضعها كلها في:

```
assets/images/workouts/
```

الاسم مطابق تماماً لما هو مكتوب أدناه — بحروف صغيرة، بشرطة سفلية، بامتداد `.webp`.
إن اختلف حرف واحد لن تظهر الصورة.

---

## 1. `upper_body.webp`

```
A muscular athlete performing a dumbbell shoulder press, seen from a low
three-quarter angle, arms extended overhead, back and shoulder muscles
engaged, wearing a fitted athletic top.
```

## 2. `lower_body.webp`

```
An athlete at the bottom of a heavy barbell back squat inside a squat rack,
thighs parallel to the floor, weight plates catching the light,
wearing fitted athletic shorts and a training top.
```

## 3. `full_body.webp`

```
An athlete mid-burpee jump, both feet off the ground, arms overhead,
motion blur at the edges of the limbs, chalk dust in the air,
wearing a fitted athletic top.
```

## 4. `push.webp`

```
An athlete at the top of a barbell bench press, arms locked out,
chest and triceps engaged, spotter bar visible in the dark background,
wearing a fitted athletic top.
```

## 5. `pull.webp`

```
An athlete hanging from a pull-up bar at the top of the movement,
chin above the bar, lat muscles spread wide, seen from behind,
wearing a fitted athletic top.
```

## 6. `chest.webp`

```
An athlete performing a cable chest fly, both arms drawn together in front
of the torso, cables and pulleys visible in the dark, chest fully contracted,
wearing a fitted athletic top.
```

## 7. `back.webp`

```
An athlete performing a bent-over barbell row, back muscles fully visible
and defined, seen from behind at a low angle, barbell mid-pull,
wearing a fitted athletic top.
```

## 8. `legs.webp`

```
An athlete driving a heavy leg press sled upward, legs extended,
weight plates stacked on both sides catching the orange rim light,
wearing fitted athletic shorts.
```

## 9. `shoulders.webp`

```
An athlete performing a lateral dumbbell raise, both arms extended
horizontally at shoulder height, deltoids sharply defined,
seen from the front, wearing a fitted athletic top.
```

## 10. `arms.webp`

```
A close crop of an athlete performing a barbell biceps curl, forearms and
biceps filling the right of the frame, veins and definition visible,
wearing a fitted athletic top.
```

## 11. `core.webp`

```
An athlete holding a forearm plank on a gym floor, body in a straight line,
seen from a low side angle, abdominal muscles engaged,
wearing a fitted athletic top.
```

## 12. `cardio.webp`

```
An athlete sprinting on a treadmill, motion blur on the legs and the belt,
sweat visible, seen from a low side angle, wearing a fitted athletic top.
```

## 13. `rest.webp`

هذه مختلفة عمداً — يوم الراحة يجب ألا يبدو كيوم تمرين.

```
An empty, quiet gym at night, a folded towel and a water bottle resting on a
weight bench, no people in the frame, soft warm light from a single window.
```

## 14. `default.webp` — احتياطية

تُستخدم لأي تصنيف لا يطابق ما سبق. لا تتخطَّ هذه.

```
A dark gym interior at night, a loaded barbell resting on the floor in the
foreground, racks and plates fading into blackness behind it,
no people in the frame.
```

---

## بعد ما تنتهي

قل لي "جاهزة" وسأضيف مدخل `assets/images/workouts/` في `pubspec.yaml`
وأربط كل تصنيف بصورته.

> **تذكير من مشكلة سابقة:** المجلدات الفرعية لا يغطيها مدخل المجلد الأب في
> `pubspec.yaml` — كل مجلد يحتاج سطره الخاص. هذا ما جعل صور الأون‑بوردنق لا
> تظهر أول مرة.
