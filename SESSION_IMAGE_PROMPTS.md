# صور رأس شاشة التمرين — البرومتات

الصورة التي تملأ أعلى الشاشة أثناء التمرين، وفوقها اسم الروتين والمؤقّت وزر
«شاهد الأداء».

---

## لماذا تسع صور فقط

مكتبتك فيها **١١٨٩ حركة** — مستحيل صورة لكل واحدة. لكنها موزّعة على **تسع
مجموعات عضلية فقط**، وكل حركة تحمل `targetMuscleGroup`:

| المجموعة | عدد الحركات تقريباً |
|---|---|
| Chest · Back · Shoulders · Legs | الأكبر |
| Traps · Triceps · Biceps · Abs · Forearms | الأصغر |

فالربط يتمّ بالمجموعة لا بالحركة، وتسع صور تغطّي المكتبة كاملة — وأي حركة
تُضاف مستقبلاً تجد صورتها جاهزة.

---

## قواعد ثابتة لكل الصور

الصق هذا في **نهاية** كل برومت:

```
Cinematic gym photography, dark moody scene, deep shadows, strong warm
orange rim light (#F97316) from behind the subject, high contrast,
shallow depth of field, photorealistic, 35mm, f/2.
The subject sits in the RIGHT HALF of the frame. The LEFT HALF is near-black
negative space. The BOTTOM-LEFT corner must stay clear and dark.
No text, no logos, no watermarks. Aspect ratio 3:2, 1200x800px.
```

### لماذا هذه القيود بالذات

| القيد | السبب |
|---|---|
| النصف الأيسر شبه أسود | اسم الروتين ووسم الخطة يُكتبان هناك بالأبيض |
| الزاوية السفلية اليسرى نظيفة | زر «شاهد الأداء» البرتقالي يجلس فيها |
| مشهد داكن | فوق الصورة تدرّج أسود من ٣٠٪ إلى ٨٥٪؛ صورة فاتحة تجعل النص شاحباً |
| ضوء برتقالي خلفي | يربطها بلون العلامة بدل أن تبدو صورة مستوردة |
| 3:2 | البطاقة تقتصّها إلى ما يقارب 2:1، فتبقى مساحة أمان أعلى وأسفل |

**الاتجاه:** الصورة لا تنعكس مع الواجهة العربية. النص يبقى على اليسار في
اللغتين، فاترك النصف الأيسر فارغاً دائماً.

**اللباس:** كتبتها بلباس رياضي كامل، كما فعلنا في صور التمارين. للأسلوب
المرجعي احذف `wearing a fitted athletic top` واكتب `bare torso`.

---

## الملفات

```
assets/images/muscles/
```

الاسم **مطابق حرفياً** لما تحت — بحروف صغيرة، `.webp`. حرف مختلف = صورة لا تظهر.

---

## 1. `chest.webp`

```
A muscular athlete mid-rep on a flat barbell bench press, chest under
tension, bar just above the sternum, seen from a low side angle,
wearing a fitted athletic top.
```

## 2. `back.webp`

```
An athlete mid-pull on a seated cable row, back muscles spread and defined,
seen from directly behind, cable taut, wearing a fitted athletic top.
```

## 3. `shoulders.webp`

```
An athlete pressing two dumbbells overhead, arms near lockout, deltoids
sharply lit from behind, seen from a low front angle,
wearing a fitted athletic top.
```

## 4. `legs.webp`

```
An athlete at the bottom of a heavy barbell back squat inside a rack,
thighs parallel to the floor, weight plates catching the rim light,
wearing fitted athletic shorts.
```

## 5. `traps.webp`

```
A close crop of an athlete performing heavy barbell shrugs, traps and neck
fully contracted, shoulders raised, seen from the front,
wearing a fitted athletic top.
```

## 6. `triceps.webp`

```
An athlete at the bottom of a cable rope pushdown, triceps fully extended
and defined, rope split apart, seen from a side angle,
wearing a fitted athletic top.
```

## 7. `biceps.webp`

```
A close crop of an athlete at the peak of a dumbbell curl, biceps
contracted, forearm veins visible, seen from a low side angle,
wearing a fitted athletic top.
```

## 8. `abs.webp`

```
An athlete holding a hanging leg raise on a pull-up bar, core braced,
abdominal muscles defined, seen from a side angle,
wearing a fitted athletic top.
```

## 9. `forearms.webp`

```
A close crop of an athlete gripping a loaded barbell in a farmer's carry,
forearms flexed with visible definition, hands and wrists filling the right
of the frame, wearing a fitted athletic top.
```

## 10. `default.webp` — احتياطية

لأي مجموعة لا تطابق ما سبق. **لا تتخطَّها.**

```
A dark gym interior at night, a loaded barbell resting on the floor in the
foreground, racks and plates fading into blackness behind it,
no people in the frame.
```

---

## ترتيب الاحتياط في الكود

1. **صورتك** حسب المجموعة العضلية
2. مصغّرة يوتيوب — إن لم تُوجد صورتك
3. لوحة داكنة — إن فشل الاثنان

فالشاشة تعمل الآن، وتتحسّن كلما أضفت صورة.

---

## بعد ما تنتهي

قل «جاهزة» وسأتحقّق من الأسماء ومن الحزم.

> **تذكير:** كل مجلد فرعي يحتاج سطره الخاص في `pubspec.yaml`. هذا ما عطّل صور
> الأون‑بوردنق والتمارين والوجبات ثلاث مرات.
