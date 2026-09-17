# -*- coding: utf-8 -*-
"""يبني مستندات مجموعة `exercises` لتمارين نادي قاما الـ23.

المستند يستبدل نظيره في ملف الأصول بالكامل (المفتاح: الاسم الإنجليزي).
لذلك يجب أن يحمل كل حقول الأصل - VideoLink و Steps و Warnings - وإلا
ضاع الفيديو والخطوات. نضيف NameAr فقط فوقها.

لماذا "قاما" في NameAr لا في Name؟
  Name هو مفتاح المطابقة: exerciseByNameProvider يجده به ليجلب الفيديو،
  والمفضلات والروتينات المحفوظة كلها مرتبطة به. تغييره يقطع كل ذلك.
  والبحث في matchesSearch يشمل nameAr، فكتابة "قاما" فيه تكفي ليجدها الكوتش.
"""
import json

# النادي مسجّل في فايرستور باسم "قاما" بالقاف. اللاحقة هي ما يكتبه
# الكوتش في البحث، فلا بد أن تطابق الاسم الذي يعرفه.
SUFFIX = " - قاما"

# (الاسم الإنجليزي في المكتبة، الاسم العربي، رقم الجهاز أو None)
GAMA = [
 ("Barbell Bench Press",                         "بنش مستقيم بار",   16),
 ("Hammer Strength Machine Incline Bench Press", "ماكينة صدر علوي",   4),
 ("Decline Smith Machine Bench Press",           "صدر سفلي سميث",    17),
 ("Pec Deck",                                    "تجميع فلاي",        5),
 # "سحب ظهر علوي" = wide/neutral grip. The first pass searched for
 # "pulldown" as one word and missed the library's "Lat Pull Down",
 # settling for a CLOSE-GRIP variant — a different exercise.
 ("Wide Grip Lat Pull Down",                     "جهاز سحب ظهر علوي", 8),
 ("Seated Cable Row",                            "سحب أفقي",          7),
 ("Hyperextension",                              "أسفل الظهر",        6),
 ("Dumbbell Shrug",                              "ترابيس",         None),
 ("Seated Neutral Grip Dumbbell Shoulder Press", "بنش كتف ٩٠ درجة",   3),
 ("Standing Dumbbell Front Raise",               "رفرفة أمامي",    None),
 ("Dumbbell Lateral Raise",                      "رفرفة جانبي",    None),
 ("Incline Rear Delt Fly",                       "فلاي خلفي",         5),
 ("Standing Barbell Curl",                       "باي بار",        None),
 ("Standing Hammer Curl",                        "باي همر",        None),
 ("Machine Bicep Curl",                          "ماكينة باي",        1),
 ("Seated Dumbbell Tricep Extension",            "داميل خلف الرأس",None),
 ("Machine Tricep Extension",                    "ماكينة تراي",       2),
 ("Rope Tricep Extension",                       "حبل تراي",       None),
 ("Leg Extension",                               "فخذ أمامي",        11),
 ("Leg Curl",                                    "فخذ خلفي",         13),
 ("Standing Machine Calf Raise",                 "بطات",             12),
 # ─── دفعة ٢: من فويسات الكبتن (البرنامج الخماسي + PPL) ───
 ("Incline Dumbbell Bench Press",                "بنش علوي دامبل", None),
 ("Chest Dip",                                   "دبس صدر",        None),
 ("Standing Cable Fly",                          "كابل كروس",      None),
 ("Pull Up",                                     "عقلة",           None),
 ("Machine Shoulder Press",                      "ماكينة كتف أمامي", 3),
 ("Weight Plate Front Raise",                    "أقراص",          None),
 ("Machine Reverse Fly",                         "فلاي خلفي ماشين",None),
 ("Seated Barbell Shoulder Press",               "بنش كتف بار",    None),
 ("EZ Bar Curl",                                 "باي بار مسكة وسط",None),
 ("Reverse Grip Barbell Curl",                   "باي عكسي",       None),
 ("EZ Bar Skullcrusher",                         "سكل كراشر",      None),
 ("Cable Tricep Extension With V-Bar",           "تراي مثلث",      None),
 ("Barbell Back Squat",                          "سكوات",          None),
 ("Bodyweight Wall Squat",                       "ثبات على الحيط", None),
 ("Ab Crunch",                                   "ماكينة بطن",     None),
 ("Hanging Knee Raise",                          "رفع ركب - دبس",  None),
 ("Plank",                                       "بلانك",          None),
]

# ليس لهذين مقابل في المكتبة إطلاقاً -> مستندان جديدان، لا استبدال.
NEW = [
 ("Hip Adduction Machine", "داخلي", 14, "Legs"),
 ("Hip Abduction Machine", "خارجي", 14, "Legs"),
]

GROUP_AR = {"Chest":"صدر","Back":"ظهر","Shoulders":"أكتاف","Legs":"أرجل",
            "Traps":"ترابيس","Triceps":"تراي","Biceps":"باي",
            "Abs":"بطن","Forearms":"سواعد"}

asset = json.load(open('assets/data/all_exercises.json', encoding='utf-8'))
lookup, group_of, group_img = {}, {}, {}
for g in asset:
    group_img[g['MuscleGroup']] = g.get('Image','')
    for e in g.get('Exercises', []):
        n = e['Name'].replace(' Video Exercise Guide','').strip()
        lookup[n] = e
        group_of[n] = g['MuscleGroup']

docs, missing = [], []
i = 0
for en, ar, machine in GAMA:
    src = lookup.get(en)
    if src is None:
        missing.append(en); continue
    grp = group_of[en]
    d = dict(src)                       # كل الحقول الأصلية: فيديو، خطوات، تحذيرات
    d['NameAr'] = ar + SUFFIX
    d['TargetMuscleGroupAr'] = GROUP_AR.get(d.get('TargetMuscleGroup',''), '')
    if machine is not None:
        d['WarningsAr'] = f"جهاز رقم {machine} في نادي قاما"
    d['MuscleGroup']   = grp            # يقرأها المستودع لتجميع المجموعات
    d['MuscleGroupAr'] = GROUP_AR.get(grp, '')
    d['Image']         = group_img.get(grp, '')
    d['sortIndex']     = i              # بدونه يسقط المستند من orderBy بصمت
    docs.append(d); i += 1

for en, ar, machine, grp in NEW:
    docs.append({
        'Name': en, 'NameAr': ar + SUFFIX,
        'TargetMuscleGroup': grp, 'TargetMuscleGroupAr': GROUP_AR[grp],
        'ExerciseType': 'Strength', 'EquipmentRequired': 'Machine',
        'Mechanics': 'Isolation', 'ForceType': 'Push',
        'ExperienceLevel': 'Beginner', 'SecondaryMuscles': 'None',
        'VideoLink': 'None',            # لا يوجد فيديو - صريح لا مخفي
        'Warnings': 'None', 'WarningsAr': f"جهاز رقم {machine} في نادي قاما",
        'Steps': [], 'StepsAr': [],
        'MuscleGroup': grp, 'MuscleGroupAr': GROUP_AR[grp],
        'Image': group_img.get(grp,''), 'sortIndex': i,
    }); i += 1

if missing:
    raise SystemExit("✗ غير موجود بالمكتبة: " + ", ".join(missing))

json.dump(docs, open('tools/gama_exercises.json','w',encoding='utf-8'),
          ensure_ascii=False, indent=2)
print(f"مستندات: {len(docs)}   (استبدال: {len(GAMA)}   جديد: {len(NEW)})")
print(f"يحمل فيديو: {sum(1 for d in docs if d.get('VideoLink') not in ('','None'))}/{len(docs)}")
print(f"يحمل خطوات: {sum(1 for d in docs if d.get('Steps'))}/{len(docs)}")
