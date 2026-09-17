# -*- coding: utf-8 -*-
"""يبني قوالب التمرين الافتراضية لشاشة قوالب الكوتش.

قاعدة الجولات والتكرارات:
  - ما حدّده الكبتن صراحةً يُمشى عليه كما هو.
  - ما لم يحدّده -> 3 جولات × 8-12 تكرار.
  - برنامج قاما استثناء: 20 تكرار لكل جولة، من ملاحظات الـPDF نفسه.

`name` هو الاسم الإنجليزي من المكتبة دائماً، لأن exerciseByNameProvider
يطابق به ليجلب الفيديو. الاسم العربي يذهب إلى `note` مع رقم الجهاز.
"""
import json

REST_DEFAULT = 60
E = lambda en, ar, sets, reps, muscle, rest=REST_DEFAULT, machine=None: {
    "name": en, "sets": sets, "reps": reps, "weight": 0.0,
    "restTime": rest,
    "note": f"{ar} · جهاز رقم {machine}" if machine else ar,
    "muscleGroup": muscle,
}

# ═══ ١. الكبتن - خماسي ═══════════════════════════════════════════════════
# الصدر: حدّد 3×10 للأولين، وجولتين للثلاثة الباقية (التكرار غير محدّد -> 8-12)
# الأكتاف: "كل التمرين جولتين" إلا الخلفي 3
# الباي/التراي: "كل تمرين جولتين"، والبار بمسكة وسط 2×10
# الظهر والأرجل: لم يذكر شيئاً -> 3×8-12
CAPTAIN = {
 "SAT": ("صدر", "Chest", [
   E("Barbell Bench Press",           "بنش مستقيم بار", 3, "10", "Chest"),
   E("Incline Dumbbell Bench Press",  "بنش علوي دامبل", 3, "10", "Chest"),
   E("Chest Dip",                     "دبس - صدر سفلي", 2, "8-12", "Chest"),
   E("Standing Cable Fly",            "كابل كروس",      2, "8-12", "Chest"),
   E("Pec Deck",                      "فلاي ماشين",     2, "8-12", "Chest"),
 ]),
 "SUN": ("ظهر", "Back", [
   E("Pull Up",                  "عقلة",            3, "8-12", "Back"),
   E("Wide Grip Lat Pull Down",  "سحب ظهر من فوق",  3, "8-12", "Back"),
   E("Seated Cable Row",         "سحب أفقي",        3, "8-12", "Back"),
   E("Hyperextension",           "أسفل الظهر",      3, "8-12", "Back"),
 ]),
 "MON": ("أكتاف", "Shoulders", [
   E("Seated Barbell Shoulder Press", "بنش كتف",              2, "8-12", "Shoulders"),
   E("Dumbbell Lateral Raise",        "رفرفة جانبي",          2, "8-12", "Shoulders"),
   E("Machine Shoulder Press",        "ماكينة كتف مسكة أمامية",2, "8-12", "Shoulders", machine=3),
   E("Weight Plate Front Raise",      "أقراص",                2, "8-12", "Shoulders"),
   E("Machine Reverse Fly",           "فلاي خلفي ماشين",      3, "8-12", "Shoulders"),
 ]),
 "TUE": ("باي + تراي", "Biceps", [
   E("EZ Bar Curl",                    "باي بار مسكة وسط", 2, "10",   "Biceps"),
   E("Standing Hammer Curl",           "باي همر",          2, "8-12", "Biceps"),
   E("Machine Bicep Curl",             "ماكينة باي",       2, "8-12", "Biceps"),
   E("Seated Dumbbell Tricep Extension","داميل خلف الرأس", 2, "8-12", "Triceps"),
   E("Cable Tricep Extension With V-Bar","تراي مثلث",      2, "8-12", "Triceps"),
   E("Rope Tricep Extension",          "حبل تراي",         2, "8-12", "Triceps"),
   # البطن: أضافها بفويس منفصل بلا جولات -> الافتراضي
   E("Ab Crunch",          "ماكينة بطن",   3, "8-12", "Abs"),
   E("Hanging Knee Raise", "رفع ركب - دبس",3, "8-12", "Abs"),
   E("Plank",              "بلانك",        3, "30-45 ث", "Abs"),
 ]),
 "WED": ("أرجل", "Legs", [
   E("Barbell Back Squat",        "سكوات",          3, "8-12", "Legs"),
   E("Leg Extension",             "فخذ أمامي",      3, "8-12", "Legs"),
   E("Leg Curl",                  "فخذ خلفي",       3, "8-12", "Legs"),
   E("Hip Adduction Machine",     "داخلي",          3, "8-12", "Legs"),
   E("Hip Abduction Machine",     "خارجي",          3, "8-12", "Legs"),
   E("Standing Machine Calf Raise","بطات",          3, "8-12", "Legs"),
   E("Bodyweight Wall Squat",     "ثبات على الحيط", 3, "30-45 ث", "Legs"),
 ]),
}

# ═══ ٢. مستوى أول - أربعة جداول · 3×8-12 ════════════════════════════════
L1 = {
 "SAT": ("صدر + باي", "Chest", [
   E("Barbell Bench Press",              "بنش مستقيم بار",     3,"8-12","Chest"),
   E("Smith Machine Incline Bench Press","بنش مائل علوي",      3,"8-12","Chest"),
   E("Decline Smith Machine Bench Press","بنش مائل سفلي سميث", 3,"8-12","Chest"),
   E("Cable Chest Press",                "جهاز صدر",           3,"8-12","Chest"),
   E("Pec Deck",                         "جهاز تجميع الصدر",   3,"8-12","Chest"),
   E("Alternating Standing Dumbbell Curl","دامبلز تبادلي",     3,"8-12","Biceps"),
   E("Machine Bicep Curl",               "جهاز باي",           3,"8-12","Biceps"),
   E("Reverse Grip Barbell Curl (EZ Bar)","بار أعوج عكسي",     3,"8-12","Forearms"),
 ]),
 "SUN": ("ظهر + تراي", "Back", [
   E("Wide Grip Lat Pull Down",          "سحب ظهر علوي",    3,"8-12","Back"),
   E("Seated Cable Row",                 "جهاز سحب صرة",    3,"8-12","Back"),
   E("Hyperextension",                   "جهاز أسفل الظهر", 3,"8-12","Back"),
   E("Bent Over Dumbbell Row",           "منشارية",         3,"8-12","Back"),
   E("Dumbbell Shrug",                   "مثلثات دامبل",    3,"8-12","Traps"),
   E("Straight Bar Tricep Extension",    "سحب مستقيم تراي", 3,"8-12","Triceps"),
   E("Seated Dumbbell Tricep Extension", "دامبلز خلف الرأس",3,"8-12","Triceps"),
   E("Machine Tricep Extension",         "جهاز تراي",       3,"8-12","Triceps"),
 ]),
 "MON": ("أكتاف + بطن", "Shoulders", [
   E("Dumbbell Lateral Raise",       "دامبل جانبي",     3,"8-12","Shoulders"),
   E("Standing Dumbbell Front Raise","دامبل أمامي",     3,"8-12","Shoulders"),
   E("Machine Reverse Fly",          "جهاز أكتاف خلفي", 3,"8-12","Shoulders"),
   E("Lateral Raise Machine",        "جهاز الأكتاف",    3,"8-12","Shoulders"),
   E("Ab Crunch",                    "جهاز البطن",      3,"8-12","Abs"),
   E("Plank",                        "بلانك",           3,"30-45 ث","Abs"),
 ]),
 "TUE": ("أرجل", "Legs", [
   E("Dumbbell Lunge",            "طعن أمامي دامبل",    3,"8-12","Legs"),
   E("Leg Extension",             "جهاز فخذ أمامي",     3,"8-12","Legs"),
   E("Leg Curl",                  "جهاز خلفي",          3,"8-12","Legs"),
   E("Hip Adduction Machine",     "جهاز فخذ داخلي",     3,"8-12","Legs"),
   E("Hip Abduction Machine",     "جهاز فخذ خارجي",     3,"8-12","Legs"),
   E("Seated Calf Raise",         "بنش بطات",           3,"8-12","Legs"),
   E("Bodyweight Wall Squat",     "قرفصاء على الحائط",  3,"30-45 ث","Legs"),
 ]),
}

# ═══ ٣. PPL - يومان فقط، الثالث لم يُرسل ════════════════════════════════
PPL = {
 "SAT": ("Push", "Chest", [
   E("Barbell Bench Press",          "بنش مستقيم بار",3,"8-12","Chest"),
   E("Standing Cable Fly",           "كابل كروس",     3,"8-12","Chest"),
   E("Seated Barbell Shoulder Press","بنش كتف",       3,"8-12","Shoulders"),
   E("Dumbbell Lateral Raise",       "رفرفة جانبي",   3,"8-12","Shoulders"),
   E("EZ Bar Skullcrusher",          "سكل كراشر",     3,"8-12","Triceps"),
   E("Reverse Grip Barbell Curl",    "باي عكسي",      3,"8-12","Forearms"),
 ]),
 # اليوم الثاني هو الوحيد الذي وصل بجولاته كاملة
 "SUN": ("Pull", "Back", [
   E("Lat Pull Down",         "جهاز سحب ظهر",      3,"10","Back"),
   E("Close Grip Lat Pull Down","سحب مسكة ضيّقة",  3,"10","Back"),
   E("Hyperextension",        "جهاز أسفل الظهر",   3,"10","Back"),
   E("Standing Barbell Curl", "باي بار",           3,"10","Biceps"),
   E("Machine Bicep Curl",    "ماكينة باي",        3,"15","Biceps"),
   E("Machine Reverse Fly",   "جهاز الكتف الخلفي", 3,"15","Shoulders"),
 ]),
}

def build(name, days):
    out = {}
    for code,(ar,cat,exs) in days.items():
        out[code] = {"id": f"tpl_{name}_{code.lower()}", "category": cat,
                     "routineName": ar, "description": "", "exercises": exs}
    return {"name": name, "days": out}

templates = [
  build("الكبتن - برنامج خماسي", CAPTAIN),
  build("مستوى أول - أربعة أيام", L1),
  build("Push Pull Legs", PPL),
]
json.dump(templates, open('tools/default_templates.json','w',encoding='utf-8'),
          ensure_ascii=False, indent=2)
for t in templates:
    n=sum(len(d['exercises']) for d in t['days'].values())
    print(f"  {t['name']:<26} {len(t['days'])} أيام · {n} تمرين")
