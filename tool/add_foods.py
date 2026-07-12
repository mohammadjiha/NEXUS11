#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Append new foods to tool/foods_db.json in the EXACT same schema the app search
expects, auto-generating the English + Arabic search-prefix arrays.

How to use
----------
1. Add entries to NEW_FOODS below (name, nameAr, emoji, servingSize, macros,
   gymScore, tags). Only these fields are needed — the id and the two
   namePrefixes arrays are generated for you.
2. Run:  python3 tool/add_foods.py
   It de-duplicates by id AND by Arabic name, so re-running is safe.
3. Upload to Firestore:  cd tool && node upload_foods.js
   (upload_foods.js rewrites the whole `foods` collection from foods_db.json,
   so every existing food is preserved — the new ones are just added.)

gymScore guide (0-10): higher = better for training.
  9-10 lean protein · 7-8 solid whole food · 4-6 ok/occasional · 0-3 junk.
"""
import json
import re
import os

HERE = os.path.dirname(__file__)
DB = os.path.join(HERE, 'foods_db.json')

_EN = re.compile(r'[a-z]+')
_AR = re.compile(r'[؀-ۿ]+')


def _prefixes(words):
    out = set()
    for w in words:
        w = w.strip()
        if len(w) < 2:
            continue
        for i in range(2, len(w) + 1):
            out.add(w[:i])
    return sorted(out)


def _en_prefixes(name, tags):
    words = _EN.findall(name.lower())
    for t in tags:
        words += _EN.findall(t.lower())
    return _prefixes(words)


def _ar_prefixes(name_ar, tags):
    words = _AR.findall(name_ar or '')
    for t in tags:
        words += _AR.findall(t)
    return _prefixes(words)


def _slug(name):
    s = re.sub(r'[^a-z0-9]+', '_', name.lower()).strip('_')
    return s or 'food'


def build(item):
    tags = item.get('tags', [])
    doc = {
        'id': item.get('id') or _slug(item['name']),
        'name': item['name'],
        'nameAr': item['nameAr'],
        'emoji': item.get('emoji', '🍽️'),
        'servingSize': item.get('servingSize', '100g'),
        'calories': float(item['calories']),
        'protein': float(item['protein']),
        'carbs': float(item['carbs']),
        'fat': float(item['fat']),
        'fiber': float(item.get('fiber', 0.0)),
        'gymScore': float(item['gymScore']),
        'tags': tags,
        'namePrefixes': _en_prefixes(item['name'], tags),
        'namePrefixesAr': _ar_prefixes(item['nameAr'], tags),
    }
    return doc


# ── Add your foods here ───────────────────────────────────────────────────────
# Common, widely-available items (per the serving noted). Extend freely.
NEW_FOODS = [
    {'name': 'Mango (fresh)', 'nameAr': 'مانجو طازجة', 'emoji': '🥭',
     'servingSize': '100g', 'calories': 60, 'protein': 0.8, 'carbs': 15, 'fat': 0.4, 'fiber': 1.6,
     'gymScore': 6.5, 'tags': ['fruit', 'فاكهة', 'مانجو', 'دايت', 'snack']},
    {'name': 'Instant Noodles (prepared)', 'nameAr': 'اندومي (محضّر)', 'emoji': '🍜',
     'servingSize': '1 pack (85g)', 'calories': 350, 'protein': 8, 'carbs': 50, 'fat': 13, 'fiber': 2,
     'gymScore': 2.5, 'tags': ['carb', 'snack', 'اندومي', 'نودلز', 'معكرونة سريعة']},
    {'name': 'Ayran (yogurt drink)', 'nameAr': 'آيران (لبن مخيض)', 'emoji': '🥛',
     'servingSize': '1 cup (250ml)', 'calories': 90, 'protein': 5, 'carbs': 7, 'fat': 4, 'fiber': 0,
     'gymScore': 6.5, 'tags': ['dairy', 'drink', 'آيران', 'لبن', 'مشروب']},
    {'name': 'Grilled Halloumi Cheese', 'nameAr': 'جبنة حلوم مشوية', 'emoji': '🧀',
     'servingSize': '100g', 'calories': 320, 'protein': 21, 'carbs': 2.2, 'fat': 25, 'fiber': 0,
     'gymScore': 6, 'tags': ['protein', 'dairy', 'cheese', 'حلوم', 'جبنة']},
    {'name': 'Boiled Corn (cob)', 'nameAr': 'ذرة مسلوقة', 'emoji': '🌽',
     'servingSize': '1 cob (100g)', 'calories': 96, 'protein': 3.4, 'carbs': 21, 'fat': 1.5, 'fiber': 2.4,
     'gymScore': 6.5, 'tags': ['carb', 'vegetable', 'ذرة', 'خضار']},
    {'name': 'Watermelon', 'nameAr': 'بطيخ', 'emoji': '🍉',
     'servingSize': '150g', 'calories': 45, 'protein': 0.9, 'carbs': 11, 'fat': 0.2, 'fiber': 0.6,
     'gymScore': 6, 'tags': ['fruit', 'فاكهة', 'بطيخ', 'دايت', 'صيف']},
    {'name': 'Green Grapes', 'nameAr': 'عنب أخضر', 'emoji': '🍇',
     'servingSize': '100g', 'calories': 69, 'protein': 0.7, 'carbs': 18, 'fat': 0.2, 'fiber': 0.9,
     'gymScore': 6, 'tags': ['fruit', 'فاكهة', 'عنب', 'snack']},
    {'name': 'Fresh Dates (Barhi)', 'nameAr': 'رطب برحي', 'emoji': '🌴',
     'servingSize': '3 pieces (30g)', 'calories': 85, 'protein': 0.6, 'carbs': 22, 'fat': 0.1, 'fiber': 2,
     'gymScore': 6.5, 'tags': ['fruit', 'رطب', 'تمر', 'طاقة', 'pre-workout']},
    {'name': 'Peanut Butter', 'nameAr': 'زبدة الفول السوداني', 'emoji': '🥜',
     'servingSize': '1 tbsp (16g)', 'calories': 94, 'protein': 4, 'carbs': 3, 'fat': 8, 'fiber': 1,
     'gymScore': 7, 'tags': ['fat', 'protein', 'زبدة فول سوداني', 'دهون صحية']},
    {'name': 'Falafel (fried)', 'nameAr': 'فلافل مقلية', 'emoji': '🧆',
     'servingSize': '4 pieces (60g)', 'calories': 200, 'protein': 7, 'carbs': 18, 'fat': 11, 'fiber': 4,
     'gymScore': 5.5, 'tags': ['protein', 'arabic', 'فلافل', 'نباتي', 'فطور']},
    {'name': 'Manakish Zaatar', 'nameAr': 'منقوشة زعتر', 'emoji': '🫓',
     'servingSize': '1 piece (120g)', 'calories': 330, 'protein': 8, 'carbs': 42, 'fat': 15, 'fiber': 3,
     'gymScore': 5, 'tags': ['carb', 'arabic', 'منقوشة', 'زعتر', 'فطور']},
    {'name': 'Shawarma Chicken Sandwich', 'nameAr': 'ساندويش شاورما دجاج', 'emoji': '🌯',
     'servingSize': '1 sandwich (250g)', 'calories': 480, 'protein': 28, 'carbs': 45, 'fat': 20, 'fiber': 3,
     'gymScore': 6, 'tags': ['protein', 'arabic', 'شاورما', 'دجاج', 'وجبة']},
    {'name': 'Kunafa (Nabulsia)', 'nameAr': 'كنافة نابلسية', 'emoji': '🍮',
     'servingSize': '100g', 'calories': 340, 'protein': 6, 'carbs': 42, 'fat': 17, 'fiber': 1,
     'gymScore': 2.5, 'tags': ['dessert', 'حلويات', 'كنافة', 'سكر']},
    {'name': 'Dark Chocolate (70%)', 'nameAr': 'شوكولاتة داكنة ٧٠٪', 'emoji': '🍫',
     'servingSize': '2 squares (20g)', 'calories': 120, 'protein': 1.6, 'carbs': 9, 'fat': 8.5, 'fiber': 2,
     'gymScore': 5.5, 'tags': ['snack', 'شوكولاتة', 'سناك']},
    {'name': 'Popcorn (air-popped)', 'nameAr': 'فشار (بدون زيت)', 'emoji': '🍿',
     'servingSize': '2 cups (16g)', 'calories': 62, 'protein': 2, 'carbs': 12, 'fat': 0.7, 'fiber': 2.3,
     'gymScore': 6.5, 'tags': ['snack', 'فشار', 'دايت', 'snack']},
    {'name': 'Oat Milk', 'nameAr': 'حليب الشوفان', 'emoji': '🥛',
     'servingSize': '1 cup (240ml)', 'calories': 120, 'protein': 3, 'carbs': 16, 'fat': 5, 'fiber': 2,
     'gymScore': 6, 'tags': ['drink', 'dairy-free', 'حليب شوفان', 'مشروب']},
    {'name': 'Cucumber & Yogurt Salad', 'nameAr': 'سلطة خيار بلبن', 'emoji': '🥗',
     'servingSize': '150g', 'calories': 70, 'protein': 4, 'carbs': 7, 'fat': 3, 'fiber': 1,
     'gymScore': 7.5, 'tags': ['salad', 'dairy', 'خيار', 'لبن', 'سلطة', 'دايت']},
    {'name': 'Grilled Chicken Shish Tawook', 'nameAr': 'شيش طاووق مشوي', 'emoji': '🍢',
     'servingSize': '150g', 'calories': 250, 'protein': 34, 'carbs': 3, 'fat': 11, 'fiber': 0,
     'gymScore': 8.5, 'tags': ['protein', 'meat', 'chicken', 'شيش طاووق', 'مشوي', 'تنشيف']},
    {'name': 'Lentil Soup', 'nameAr': 'شوربة عدس', 'emoji': '🍲',
     'servingSize': '1 bowl (250g)', 'calories': 180, 'protein': 11, 'carbs': 28, 'fat': 3, 'fiber': 6,
     'gymScore': 8, 'tags': ['protein', 'carb', 'عدس', 'شوربة', 'نباتي']},
    {'name': 'Orange (fresh)', 'nameAr': 'برتقال طازج', 'emoji': '🍊',
     'servingSize': '1 medium (130g)', 'calories': 62, 'protein': 1.2, 'carbs': 15, 'fat': 0.2, 'fiber': 3,
     'gymScore': 7, 'tags': ['fruit', 'فاكهة', 'برتقال', 'فيتامين سي', 'دايت']},
]


def main():
    with open(DB, encoding='utf-8') as f:
        data = json.load(f)

    existing_ids = {x['id'] for x in data}
    existing_ar = {(x.get('nameAr') or '').strip() for x in data}

    added = 0
    for item in NEW_FOODS:
        doc = build(item)
        if doc['id'] in existing_ids:
            print(f"skip (id exists): {doc['id']}")
            continue
        if doc['nameAr'].strip() in existing_ar:
            print(f"skip (arabic name exists): {doc['nameAr']}")
            continue
        data.append(doc)
        existing_ids.add(doc['id'])
        existing_ar.add(doc['nameAr'].strip())
        added += 1

    with open(DB, 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False, indent=1)

    print(f"\nadded {added} new foods · total now {len(data)}")


if __name__ == '__main__':
    main()
