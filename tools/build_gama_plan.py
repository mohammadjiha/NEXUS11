# -*- coding: utf-8 -*-
"""يبني مستند coachWorkoutTemplates لبرنامج نادي جاما (٦ أيام).

لماذا الاسم الإنجليزي في `name` والعربي في `note`؟
────────────────────────────────────────────────
exerciseByNameProvider يطابق اسم التمرين نصّياً مع المكتبة الإنجليزية
(١١٨٩ تمرين، صفر ترجمة عربية) ليجلب رابط الفيديو والصورة المصغّرة
والتفاصيل. لو وُضع الاسم العربي في `name` لأرجع null: لا فيديو ولا تفاصيل.
فالاسم الإنجليزي هو المفتاح، و`note` يحمل ما يراه اللاعب من نادي جاما:
الاسم المتداول ورقم الجهاز.
"""
import json

REPS = "20"          # كل جولة ٢٠ تكرار - من ملاحظات البرنامج
REST = 30            # الراحة بين الجولات ٣٠ ثانية - من ملاحظات البرنامج

# (الاسم الإنجليزي للمكتبة، العربي، رقم الجهاز أو None، الجولات، المجموعة)
DAYS = {
 "SAT": ("صدر", "Chest", [
   ("Barbell Bench Press",                        "بنش مستقيم بار", 16, 3, "Chest"),
   ("Hammer Strength Machine Incline Bench Press", "ماكينة صدر علوي",  4, 3, "Chest"),
   ("Decline Smith Machine Bench Press",           "صدر سفلي سميث",   17, 3, "Chest"),
   ("Pec Deck",                                    "تجميع فلاي",       5, 2, "Chest"),
 ]),
 "SUN": ("ظهر", "Back", [
   ("Overhand Close Grip Lateral Pulldown", "جهاز سحب ظهر علوي", 8, 3, "Back"),
   ("Seated Cable Row",                     "Row",                7, 3, "Back"),
   ("Hyperextension",                       "أسفل الظهر",         6, 3, "Back"),
   ("Dumbbell Shrug",                       "ترابيس",          None, 3, "Traps"),
 ]),
 "MON": ("أكتاف", "Shoulders", [
   ("Seated Neutral Grip Dumbbell Shoulder Press", "بنش ٩٠ درجة",  3, 3, "Shoulders"),
   ("Standing Dumbbell Front Raise",               "رفرفة أمامي", None, 2, "Shoulders"),
   ("Dumbbell Lateral Raise",                      "رفرفة جانبي", None, 2, "Shoulders"),
   ("Incline Rear Delt Fly",                       "فلاي خلفي",      5, 2, "Shoulders"),
 ]),
 "TUE": ("باي", "Biceps", [
   ("Standing Barbell Curl", "باي بار",   None, 3, "Biceps"),
   ("Standing Hammer Curl",  "باي همر",   None, 3, "Biceps"),
   ("Machine Bicep Curl",    "ماكينة باي",   1, 2, "Biceps"),
 ]),
 "WED": ("تراي", "Triceps", [
   ("Seated Dumbbell Tricep Extension", "داميل خلف الرأس", None, 3, "Triceps"),
   ("Machine Tricep Extension",         "ماكينة تراي",        2, 3, "Triceps"),
   ("Rope Tricep Extension",            "حبل تراي",        None, 2, "Triceps"),
 ]),
 "THU": ("أرجل", "Legs", [
   ("Leg Extension",              "فخذ أمامي", 11, 4, "Legs"),
   ("Leg Curl",                   "فخذ خلفي",  13, 4, "Legs"),
   # لا يوجد مقابل لهذين في المكتبة إطلاقاً -> لا فيديو. مقصود وموثّق.
   ("Hip Adduction Machine",      "داخلي",     14, 2, "Legs"),
   ("Hip Abduction Machine",      "خارجي",     14, 2, "Legs"),
   ("Standing Machine Calf Raise","بطات",      12, 2, "Legs"),
 ]),
 # FRI غائب عمداً = يوم راحة. الخطة تقرأ الأيام الموجودة فقط.
}

GENERAL = ("كارديو يومياً: ٢٠٠ كالوري قبل التمرين و٢٠٠ بعده · "
           "ممنوع رفع incline جهاز الركض · مقاومة الكروس لا تتجاوز ٥ · "
           "ممنوع الركض السريع، فقط مشي سريع أو هرولة · "
           "راحة دقيقة واحدة بين التمارين · "
           "تمارين بطن مرتين أسبوعياً في الأيام غير المتعبة")

days = {}
for code, (ar_name, category, items) in DAYS.items():
    exercises = []
    for en, ar, machine, sets, muscle in items:
        note = f"{ar} · جهاز رقم {machine}" if machine else ar
        exercises.append({
            "name": en,          # مفتاح المطابقة مع المكتبة - لا يُترجم
            "sets": sets,
            "reps": REPS,
            "weight": 0.0,       # يحدّده اللاعب؛ 60 الافتراضي مضلّل هنا
            "restTime": REST,
            "note": note,
            "muscleGroup": muscle,
        })
    days[code] = {
        "id": f"gama_{code.lower()}",
        "category": category,
        "routineName": f"{ar_name} - نادي جاما",
        "description": GENERAL,
        "exercises": exercises,
    }

doc = {"name": "برنامج التمرين - نادي جاما (٦ أيام)", "days": days}
with open("tools/gama_plan.json", "w", encoding="utf-8") as f:
    json.dump(doc, f, ensure_ascii=False, indent=2)

n = sum(len(d["exercises"]) for d in days.values())
print(f"أيام: {len(days)} (الجمعة راحة)   تمارين: {n}")
for c, d in days.items():
    print(f"  {c}  {d['routineName']:<22} {len(d['exercises'])} تمارين")
