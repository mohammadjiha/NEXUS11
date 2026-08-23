# مكتبة Resources — كيف تنشر مادة

تبويب **المكتبة** بجانب المجتمع. مكتبة **عامّة واحدة** لكل الأندية، تنشرها أنت وحدك، ويقرأها كل مستخدم مسجّل.

---

## لماذا لا يوجد زرّ نشر داخل التطبيق

القواعد تسمح بالكتابة لـ`isSuperAdmin()` فقط. وشاشة نشر داخل تطبيق اللاعب لن تعمل لأي أحد غيرك، فوجودها تشويش لا فائدة.

النشر من **وحدة تحكّم Firebase** مباشرة. وإن أردت لوحة نشر داخل التطبيق لاحقاً فمكانها لوحة الأدمن لا شاشة اللاعب.

---

## المجموعة

```
resources/{مُعرّف تلقائي}
```

---

## شكل المستند

| الحقل | النوع | مطلوب | ملاحظات |
|---|---|---|---|
| `type` | string | ✅ | `article` أو `workshop` أو `tip` أو `video` أو `course` — **بهذه الأحرف بالضبط** |
| `title` | string | ✅ | |
| `excerpt` | string | ✅ | سطر أو سطران للبطاقة. منفصل عن `body` كي لا تُنزَّل عشرون مقالة كاملة لعرض عشرين بطاقة |
| `body` | string | ✅ | نصّ عادي. **الفقرات تُفصل بسطر فارغ** |
| `coverUrl` | string | — | رابط صورة. فارغ ⇒ لوحة برتقالية بأيقونة النوع |
| `authorName` | string | — | |
| `authorTitle` | string | — | مثل «أخصائي تغذية» |
| `authorPhotoUrl` | string | — | |
| `tags` | array&lt;string&gt; | — | تظهر كشرائح: `["Wellness", "Healthcare"]` |
| `readMinutes` | number | — | ٠ ⇒ لا يظهر |
| `isFeatured` | bool | — | `true` ⇒ يظهر كبيراً في الأعلى. الأحدث يفوز إن تعدّدت |
| `isPublished` | bool | — | `false` ⇒ مسوّدة لا تظهر. **غيابه يعني منشور** |
| `createdAt` | timestamp | ✅ | الترتيب من الأحدث |
| `likesCount` | number | — | ابدأ بـ`0` |
| `likedBy` | array | — | ابدأ بـ`[]` |

### مثال

```json
{
  "type": "article",
  "title": "A Revolution in AI Wellness",
  "excerpt": "How AI is reshaping personalized fitness plans.",
  "body": "In an era where innovation shapes every facet of our lives...\n\nArtificial Intelligence has emerged as a game-changer...",
  "coverUrl": "https://.../cover.jpg",
  "authorName": "Dr. Hannibal Lector",
  "authorTitle": "Professional Nutritionist",
  "authorPhotoUrl": "",
  "tags": ["Wellness", "Healthcare"],
  "readMinutes": 6,
  "isFeatured": true,
  "isPublished": true,
  "createdAt": "<timestamp>",
  "likesCount": 0,
  "likedBy": []
}
```

---

## قواعد الأمان

أضفتُ كتلة `match /resources/{resourceId}` في `firebase/firestore.rules`:

- **قراءة:** أي مستخدم مسجّل
- **إنشاء وحذف:** `isSuperAdmin()` فقط
- **تعديل:** أنت — أو أي مستخدم **لتبديل إعجابه هو فقط**

الشرط الأخير مُقيَّد بـ`affectedKeys().hasOnly(['likedBy','likesCount'])`، فأي تعديل يلمس حقلاً آخر يُرفض. بدون هذا القيد كان زرّ الإعجاب يفتح صلاحية إعادة كتابة نصّ المقال.

وشرط إضافي يُلزم الحقلين بالاتّساق: تُضيف نفسك والعدّاد يزيد، أو تحذف نفسك والعدّاد ينقص. وإلّا لأمكن تضخيم العدّاد بلا ظهور في القائمة.

**انشرها:**

```bash
firebase deploy --only firestore:rules
```

---

## ما لم أبنِه، ولماذا

المرجع الذي أرسلتَه يعرض ثلاثة أشياء لا بيانات لها في التطبيق. لم أرسم أياً منها لأن البديل كان رقماً مخترعاً يتكرّر في كل بطاقة:

| في المرجع | لماذا لا |
|---|---|
| **Go Pro / Unlock Full Article** | لا يوجد اشتراك Pro. `subscriptionEnd` هو **انتهاء عضوية النادي** لا شراء داخل التطبيق |
| **⭐ 4.5 و 200K مشاهدة** | لا تقييمات ولا عدّاد مشاهدات. والعدّاد يعني كتابة في Firestore عند كل فتح — كلفة حقيقية |
| **زرّ Follow** | المتابعة تحتاج مجموعة علاقات وعدّاداً، **وتحتاج أولاً معنى**: ماذا يحدث حين أتابع؟ |
| **«58%» في الملفّ الشخصي** | نسبة إلى ماذا؟ |

كلٌّ منها قرار قبل أن يكون شاشة. قل لي ماذا يعني كل رقم وأبنيه.

---

## الخطوة التالية

- **محرّر المنشورات** (Poll / Video / Gallery + «إخفاء من المجتمع») على `communityPosts` الموجودة
- **لوحة نشر** داخل لوحة الأدمن بدل وحدة تحكّم Firebase
- إعادة تصميم شاشة المجتمع نفسها (٢٣٨٠ سطراً لا تزال على الثيم القديم)
