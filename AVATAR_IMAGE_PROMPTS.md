# صور الأفاتار الجاهزة — البرومتات

الثلاثة وعشرون أفاتاراً في شاشة «اختر صورتك»، بديلاً عن رفع صورة شخصية.

---

## مفتاح الأسلوب — الصق هذا في **نهاية** كل برومت

هذا وحده ما يجعل الثلاثة وعشرين طقماً واحداً. لا تغيّر منه حرفاً.

```
Style: flat vector portrait illustration, head and shoulders only, bold
clean shapes, thick confident outlines, limited flat colour palette, no
gradients, no shading, no texture, modern app-avatar look.
Centred in the frame, facing the viewer, shoulders cropped at the bottom
edge. The head occupies about 60% of the frame height with even margins
left and right.
Rendered on a FULLY TRANSPARENT background.
Neutral friendly expression. No text, no logos, no watermarks, no border,
no background shapes, no drop shadow.
Square 1:1, 512x512px, PNG with alpha.
```

### لماذا هذه القيود بالذات

| القيد | السبب |
|---|---|
| **خلفية شفّافة** | التطبيق يرسم الدائرة الملوّنة تحتها. خلفية مدمجة تعني حلقة لون لا تطابق التحديد |
| **الرأس ٦٠٪ والوجه للأمام** | القصّ دائري. وجه مائل أو رأس صغير يبدو مقصوصاً في دائرة |
| **الأكتاف تُقصّ من الحافة السفلية** | وإلّا طفا الرأس في الوسط بفراغ تحته |
| **بلا تدرّج ولا ظلّ** | عند ٤٨ بكسل في شريط الاختيار، التدرّج يصير طيناً |
| **حجم وموضع رأس ثابتان** | أوّل ما يكشف أن الصور من مصادر مختلفة هو اختلاف مقاس الرأس بينها |
| **512×512** | أكبر عرض هو ١٦w ≈ ٦٠ نقطة، أي ١٨٠ بكسل عند ٣×. الباقي هامش أمان |

---

## الملفّات

```
assets/images/avatars/avatar_01.png … avatar_23.png
```

بترقيم بصفر بادئ، حروف صغيرة. الترتيب هو ترتيب ظهورها.

---

## لماذا هذا التوزيع

المستخدمون عرب في الأغلب، ونصفهم تقريباً نساء. طقم أفاتارات بلا حجاب يعني أن نصف اللاعبات لن يجدن ما يشبههن — وهذا سبب استعمال، لا تفصيل تجميلي.

فالتوزيع: **٨ نساء بحجاب، ٤ نساء بلا حجاب، ٩ رجال، ٢ محايدان.** وبشرات متنوّعة عبر الطقم كلّه.

---

## نساء بحجاب

**`avatar_01.png`**
```
A young woman wearing a soft beige hijab, warm light-brown skin, dark
brown eyes.
```

**`avatar_02.png`**
```
A young woman wearing a deep teal hijab, medium olive skin, subtle smile.
```

**`avatar_03.png`**
```
A young woman wearing a dusty rose hijab, deep brown skin, round glasses.
```

**`avatar_04.png`**
```
A young woman wearing a charcoal grey sports hijab and a training top,
fair skin.
```

**`avatar_05.png`**
```
A young woman wearing a mustard yellow hijab, tan skin, freckles.
```

**`avatar_06.png`**
```
A young woman wearing a burgundy hijab, light olive skin, silver hoop
earring visible on one side.
```

**`avatar_07.png`**
```
A young woman wearing an off-white hijab, dark brown skin, confident
expression.
```

**`avatar_08.png`**
```
A young woman wearing a navy sports hijab and a zipped athletic jacket,
medium brown skin.
```

## نساء بلا حجاب

**`avatar_09.png`**
```
A young woman with long dark wavy hair, olive skin.
```

**`avatar_10.png`**
```
A young woman with a high ponytail and a headband, fair skin, red hair.
```

**`avatar_11.png`**
```
A young woman with a short curly afro, deep brown skin, gold hoop
earrings.
```

**`avatar_12.png`**
```
A young woman with a tight bun and thin-framed glasses, medium tan skin.
```

## رجال

**`avatar_13.png`**
```
A young man with short black hair and a trimmed beard, olive skin.
```

**`avatar_14.png`**
```
A young man with a shaved head and a full dark beard, medium brown skin.
```

**`avatar_15.png`**
```
A young man with short curly hair, deep brown skin, wide smile.
```

**`avatar_16.png`**
```
A young man with a fade haircut and a thin moustache, tan skin.
```

**`avatar_17.png`**
```
A young man with light brown hair and square glasses, fair skin.
```

**`avatar_18.png`**
```
A young man wearing a backwards cap, medium olive skin, stubble.
```

**`avatar_19.png`**
```
A young man with long hair tied in a small bun, light skin, thick beard.
```

**`avatar_20.png`**
```
An older man with grey hair at the temples and a grey beard, tan skin.
```

**`avatar_21.png`**
```
A young man wearing a hooded athletic top with the hood down, dark brown
skin, short hair.
```

## محايدان

**`avatar_22.png`**
```
A person with short cropped hair and a neutral athletic t-shirt, medium
skin tone, no strongly gendered features.
```

**`avatar_23.png`**
```
A person wearing a beanie and a plain crew-neck top, light skin tone, no
strongly gendered features.
```

---

## القرار الذي أحتاجه منك

**هل تحلّ محلّ رفع الصورة الشخصية، أم تُضاف بجانبه؟**

توصيتي: **بجانبه.** المرجع نفسه يعرض الاثنين — شبكة الأفاتارات، وتحتها «أو ارفع من ملفّاتك». ورفع الصورة مبنيّ وشغّال عندك (`_pickAndUploadPhoto` مع القصّ والرفع إلى Storage)، فحذفه خسارة بلا مقابل.

## ما سأكتبه بعدها

- شاشة اختيار بشبكة الثلاثة وعشرين + زرّ الرفع المحلّي أسفلها
- حفظ الاختيار في `users/{uid}.avatarId` — **حقل جديد**، لا يلمس `photoUrl`
- دالّة `avatarFor(user)`: صورة مرفوعة ← أفاتار مختار ← الحرف الأول
- سطر `assets/images/avatars/` في `pubspec.yaml`

**تعديل واحد في اللوجك** أحتاج موافقتك عليه صراحةً: إضافة حقل `avatarId` إلى `UserModel` وإلى قواعد Firestore. لا يلمس شيئاً قائماً — لكنه حقل جديد يُكتب في مستند المستخدم.

---

## بعد ما تنتهي

قل «جاهزة» وأتحقّق من الأسماء والمقاسات والشفافية قبل الربط.

> **تذكير:** `assets/images/avatars/` مجلّد فرعي جديد، ويحتاج **سطره الخاص** في `pubspec.yaml`، ثم **إعادة تشغيل كاملة** لا hot reload.
