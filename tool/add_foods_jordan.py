#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Jordan / Levant food pack for tool/foods_db.json.

What it adds on top of add_foods.py
-----------------------------------
1. Everyday foods the database was missing, each as its OWN entry so the
   numbers don't mislead: raw vs cooked, boiled vs cooked with oil/ghee,
   grilled vs fried, saj vs pita shawarma, and so on.
2. `variantGroup` on look-alike foods (every rice, every chicken breast, every
   shawarma...). Tapping one of them in the meal picker shows the others so
   the player picks the exact one they ate.
3. `recipe` on home dishes (mansaf, maqluba, musakhan, mujadara, makmoura,
   shawarma). The dish's macros are COMPUTED from the ingredients below, and
   the player can change any ingredient's grams before logging their plate.
4. `portions` on plated dishes (small / medium / large plate, 1 or 3 rolls...).

Values are per the serving noted, from USDA FoodData Central (SR Legacy /
Foundation) for single foods, with home dishes built from those ingredients.
Branded supplements use the maker's label. Re-running is safe: entries are
upserted by id, so fixing a number here and running again updates it.

Run:  python3 tool/add_foods_jordan.py
Then: node firebase/upload_foods_v2.js nexus-90e55 --no-wipe
"""
import json
import os

from add_foods import build

HERE = os.path.dirname(__file__)
DB = os.path.join(HERE, 'foods_db.json')


# ── Ingredients for home recipes (per 100 g as eaten) ───────────────────────
# (name, nameAr, kcal, protein, carbs, fat, fiber)
ING = {
    'rice_ghee': ('Rice cooked with ghee/oil', 'رز مطبوخ بالسمنة أو الزيت', 170, 2.6, 27.5, 5.0, 0.4),
    'rice_plain': ('White rice, boiled', 'رز أبيض مسلوق', 130, 2.7, 28.2, 0.3, 0.4),
    'lamb_boiled': ('Lamb, boiled (lean + fat)', 'لحم خروف مسلوق', 300, 30.0, 0.0, 20.0, 0.0),
    'chicken_stewed': ('Chicken with skin, boiled', 'دجاج مسلوق مع الجلد', 220, 25.0, 0.0, 13.0, 0.0),
    'chicken_roast': ('Chicken with skin, roasted', 'دجاج مشوي مع الجلد', 239, 27.3, 0.0, 13.6, 0.0),
    'chicken_breast': ('Chicken breast, shredded', 'صدر دجاج مفتت', 165, 31.0, 0.0, 3.6, 0.0),
    'jameed_sauce': ('Jameed sauce (with broth)', 'مرقة جميد', 90, 6.0, 4.0, 5.5, 0.0),
    'shrak': ('Shrak bread', 'خبز شراك', 270, 8.5, 55.4, 1.2, 2.3),
    'pita': ('Arabic pita bread', 'خبز عربي', 275, 9.2, 55.0, 1.2, 2.2),
    'taboon': ('Taboon bread', 'خبز طابون', 275, 9.0, 55.0, 1.5, 2.5),
    'dough_baked': ('Baked dough layers', 'عجين مخبوز', 290, 8.5, 52.0, 5.5, 2.0),
    'nuts_toasted': ('Toasted almonds & pine nuts', 'لوز وصنوبر محمص', 620, 18.0, 12.0, 56.0, 8.0),
    'olive_oil': ('Olive oil', 'زيت زيتون', 884, 0.0, 0.0, 100.0, 0.0),
    'eggplant_fried': ('Eggplant, fried', 'باذنجان مقلي', 190, 1.5, 9.0, 16.5, 3.0),
    'cauliflower_fried': ('Cauliflower, fried', 'زهرة (قرنبيط) مقلية', 140, 2.0, 6.0, 12.0, 2.0),
    'onion_oil': ('Onion cooked in olive oil', 'بصل مطبوخ بزيت الزيتون', 130, 1.2, 9.0, 10.0, 1.5),
    'onion_fried': ('Crispy fried onion', 'بصل مقلي مقرمش', 367, 3.3, 40.0, 21.7, 4.0),
    'lentils': ('Brown lentils, cooked', 'عدس بني مطبوخ', 116, 9.0, 20.1, 0.4, 7.9),
    'bulgur': ('Bulgur, cooked', 'برغل مطبوخ', 83, 3.1, 18.6, 0.2, 4.5),
    'shawarma_chicken': ('Chicken shawarma meat', 'لحم شاورما دجاج', 190, 24.0, 3.0, 9.0, 0.0),
    'toum': ('Garlic sauce (toum)', 'ثومية', 517, 1.0, 6.7, 55.0, 0.3),
    'fries': ('French fries', 'بطاطا مقلية', 312, 3.4, 41.0, 14.5, 3.8),
    'pickles': ('Pickles', 'مخلل', 13, 0.7, 2.5, 0.2, 1.2),
    'tomato': ('Tomato', 'بندورة', 18, 0.9, 3.9, 0.2, 1.2),
}


def ing(key, grams):
    name, name_ar, kcal, p, c, f, fib = ING[key]
    return {'name': name, 'nameAr': name_ar, 'grams': float(grams),
            'calories': float(kcal), 'protein': float(p), 'carbs': float(c),
            'fat': float(f), 'fiber': float(fib)}


def portion(label, label_ar, grams):
    return {'label': label, 'labelAr': label_ar, 'grams': float(grams)}


def plates(base):
    """Small / medium / large plate around the recipe's own weight."""
    return [
        portion('Small plate', 'صحن صغير', round(base * 0.7 / 10) * 10),
        portion('Medium plate', 'صحن وسط', base),
        portion('Large plate', 'صحن كبير', round(base * 1.4 / 10) * 10),
    ]


def recipe_dish(item, ingredients, unit='1 plate', with_plates=True):
    """Fills a dish's macros from its ingredients so the two always agree."""
    total = sum(i['grams'] for i in ingredients)

    def tot(k):
        return round(sum(i[k] * i['grams'] / 100 for i in ingredients), 1)

    item.update({
        'servingSize': f'{unit} ({int(total)}g)',
        'calories': round(sum(i['calories'] * i['grams'] / 100 for i in ingredients)),
        'protein': tot('protein'), 'carbs': tot('carbs'),
        'fat': tot('fat'), 'fiber': tot('fiber'),
        'recipe': ingredients,
    })
    if with_plates and 'portions' not in item:
        item['portions'] = plates(int(total))
    return item


def f(id_, name, name_ar, emoji, serving, kcal, p, c, fat, fib, score, tags, group=None):
    item = {'id': id_, 'name': name, 'nameAr': name_ar, 'emoji': emoji,
            'servingSize': serving, 'calories': kcal, 'protein': p,
            'carbs': c, 'fat': fat, 'fiber': fib, 'gymScore': score,
            'tags': tags}
    if group:
        item['variantGroup'] = group
    return item


# ── New single foods ────────────────────────────────────────────────────────
NEW_FOODS = [
    # Rice: raw vs boiled vs cooked with fat
    f('rice_white_cooked_with_oil', 'White Rice (cooked with oil)', 'رز أبيض مطبوخ بالزيت', '🍚',
      '1 cup (160g)', 272, 4.2, 44, 8.0, 0.6, 7.0, ['carbs', 'rice', 'رز', 'ارز', 'زيت'], 'rice'),
    f('rice_white_cooked_with_ghee', 'White Rice (cooked with ghee)', 'رز أبيض مطبوخ بالسمنة', '🍚',
      '1 cup (160g)', 272, 4.2, 44, 8.0, 0.6, 6.5, ['carbs', 'rice', 'رز', 'ارز', 'سمنة'], 'rice'),
    f('basmati_rice_cooked_with_ghee', 'Basmati Rice (cooked with ghee)', 'رز بسمتي مطبوخ بالسمنة', '🍚',
      '1 cup (160g)', 261, 5.4, 40, 7.7, 0.6, 6.5, ['carbs', 'rice', 'رز', 'بسمتي', 'سمنة'], 'rice'),
    f('egyptian_rice_dry', 'Short-grain (Egyptian) Rice (raw)', 'رز مصري (حبة قصيرة) نيء', '🍚',
      '100g dry', 360, 6.5, 79, 0.6, 1.0, 7.0, ['carbs', 'rice', 'رز', 'نيء', 'مصري'], 'rice'),
    f('brown_rice_dry', 'Brown Rice (raw)', 'رز بني نيء', '🍚',
      '100g dry', 367, 7.5, 76, 2.7, 3.5, 8.0, ['carbs', 'rice', 'رز', 'نيء', 'اسمر'], 'rice'),

    # Grains
    f('bulgur_dry', 'Bulgur (raw)', 'برغل نيء', '🌾',
      '100g dry', 342, 12.3, 76, 1.3, 18.3, 8.5, ['carbs', 'bulgur', 'برغل', 'نيء'], 'bulgur'),
    f('bulgur_cooked_with_oil', 'Bulgur (cooked with oil)', 'برغل مطبوخ بالزيت', '🌾',
      '1 cup (180g)', 213, 5.6, 34, 7.4, 8.2, 7.5, ['carbs', 'bulgur', 'برغل', 'زيت'], 'bulgur'),
    f('freekeh_dry', 'Freekeh (raw)', 'فريكة نيئة', '🌾',
      '100g dry', 350, 12.6, 72, 2.5, 16.0, 8.5, ['carbs', 'freekeh', 'فريكة', 'فريكه', 'نيء'], 'freekeh'),
    f('freekeh_cooked_with_ghee', 'Freekeh (cooked with ghee & broth)', 'فريكة مطبوخة بالسمنة والمرقة', '🌾',
      '1 cup (180g)', 245, 7.5, 34, 8.5, 6.5, 7.5, ['carbs', 'freekeh', 'فريكة', 'سمنة'], 'freekeh'),

    # Potato
    f('potato_raw', 'Potato (raw)', 'بطاطا نيئة', '🥔',
      '100g', 77, 2.0, 17.5, 0.1, 2.2, 8.0, ['carbs', 'potato', 'بطاطا', 'بطاطس', 'نيء'], 'potato'),
    f('potato_fried_home', 'Potato (home fried)', 'بطاطا مقلية بيتي', '🍟',
      '100g', 200, 2.5, 26, 9.5, 2.5, 4.0, ['carbs', 'potato', 'بطاطا', 'مقلية', 'بطاطس'], 'potato'),
    f('potato_air_fried', 'Potato (air fried, 1 tsp oil)', 'بطاطا بالقلاية الهوائية', '🍟',
      '100g', 110, 2.3, 20, 2.5, 2.2, 7.5, ['carbs', 'potato', 'بطاطا', 'قلاية', 'هوائية', 'دايت'], 'potato'),

    # Chicken: grilled vs fried, skin vs no skin
    f('chicken_breast_pan_fried', 'Chicken Breast (pan fried in oil, no flour)', 'صدر دجاج مقلي بالزيت بدون طحين', '🍗',
      '100g', 187, 33.4, 0.5, 4.7, 0.0, 8.5, ['protein', 'chicken', 'دجاج', 'صدر', 'مقلي'], 'chicken_breast'),
    f('chicken_breast_roasted_with_skin', 'Chicken Breast (roasted, with skin)', 'صدر دجاج مشوي مع الجلد', '🍗',
      '100g', 197, 29.8, 0.0, 7.8, 0.0, 8.5, ['protein', 'chicken', 'دجاج', 'صدر', 'مشوي', 'جلد'], 'chicken_breast'),
    f('chicken_thigh_fried_with_skin', 'Chicken Thigh (fried, with skin)', 'فخذ دجاج مقلي مع الجلد', '🍗',
      '100g', 262, 27.0, 3.2, 14.9, 0.1, 6.0, ['protein', 'chicken', 'دجاج', 'فخذ', 'مقلي'], 'chicken_thigh'),
    f('whole_chicken_roasted_with_skin', 'Whole Chicken (roasted, with skin)', 'دجاجة كاملة مشوية مع الجلد', '🍗',
      '100g', 239, 27.3, 0.0, 13.6, 0.0, 7.0, ['protein', 'chicken', 'دجاج', 'فروج', 'مشوي', 'جلد'], 'whole_chicken'),

    # Meat & fish
    f('lamb_boiled_mansaf_meat', 'Lamb (boiled, mansaf style)', 'لحم خروف مسلوق (لحمة منسف)', '🍖',
      '100g', 300, 30.0, 0.0, 20.0, 0.0, 6.5, ['protein', 'meat', 'lamb', 'لحمة', 'خروف', 'غنم', 'منسف', 'بلدي'], 'lamb'),
    f('lamb_raw', 'Lamb (raw, lean + fat)', 'لحم خروف نيء', '🍖',
      '100g', 282, 16.6, 0.0, 23.4, 0.0, 6.0, ['protein', 'meat', 'lamb', 'لحمة', 'خروف', 'غنم', 'نيء'], 'lamb'),
    f('beef_boiled_lean', 'Beef (boiled / stewed, lean)', 'لحم بقري مسلوق قليل الدهن', '🥩',
      '100g', 215, 32.0, 0.0, 9.6, 0.0, 8.5, ['protein', 'meat', 'beef', 'لحمة', 'عجل', 'بقر', 'مسلوق'], 'beef'),
    f('fish_fried_whole_floured', 'Fish (fried, lightly floured)', 'سمك مقلي (بلطي/مشط)', '🐟',
      '100g', 200, 23.0, 5.0, 10.0, 0.2, 6.5, ['protein', 'fish', 'سمك', 'بلطي', 'مشط', 'مقلي'], 'fish'),

    # Legumes (dry)
    f('red_lentils_dry', 'Red Lentils (raw)', 'عدس أحمر مجروش نيء', '🫘',
      '100g dry', 358, 24.0, 63, 2.2, 10.7, 8.5, ['protein', 'legumes', 'عدس', 'نيء', 'مجروش'], 'lentils'),
    f('brown_lentils_dry', 'Brown Lentils (raw)', 'عدس بني (حب) نيء', '🫘',
      '100g dry', 352, 24.6, 63, 1.1, 10.7, 8.5, ['protein', 'legumes', 'عدس', 'نيء', 'حب'], 'lentils'),
    f('chickpeas_dry', 'Chickpeas (dry, raw)', 'حمص حب ناشف نيء', '🫘',
      '100g dry', 378, 20.5, 63, 6.0, 12.2, 8.0, ['protein', 'legumes', 'حمص', 'نيء', 'ناشف'], 'chickpeas'),
    f('fava_beans_dry', 'Fava Beans (dry, raw)', 'فول ناشف نيء', '🫘',
      '100g dry', 341, 26.1, 58, 1.5, 25.0, 8.0, ['protein', 'legumes', 'فول', 'نيء', 'ناشف'], 'foul'),

    # Falafel by the piece
    f('falafel_one_piece', 'Falafel (1 piece)', 'قرص فلافل واحد', '🧆',
      '1 piece (17g)', 57, 2.3, 5.4, 3.0, 0.8, 5.5, ['arabic', 'falafel', 'فلافل', 'قرص'], 'falafel'),

    # Breads & pastries
    f('manakish_zaatar_small', "Za'atar Manakish (small, bakery)", 'منقوشة زعتر صغيرة (فرن)', '🫓',
      '1 piece (90g)', 275, 6.3, 34, 12.6, 3.0, 4.5, ['carbs', 'bakery', 'مناقيش', 'منقوشة', 'زعتر', 'فطور'], 'manakish'),
    f('manakish_akkawi_small', 'Cheese Manakish (small, bakery)', 'منقوشة جبنة صغيرة (فرن)', '🫓',
      '1 piece (90g)', 290, 11.0, 30, 14.0, 1.2, 5.0, ['carbs', 'bakery', 'مناقيش', 'منقوشة', 'جبنة', 'عكاوي', 'فطور'], 'manakish'),
    f('qatayef_cheese_fried', 'Qatayef with Cheese (fried, syrup)', 'قطايف بالجبنة مقلية', '🥟',
      '2 pieces (120g)', 396, 10.0, 44, 20.0, 1.0, 1.5, ['dessert', 'sweets', 'قطايف', 'جبنة', 'رمضان', 'حلويات'], 'qatayef'),
    f('kaak_eid_semolina_dates', "Eid Ka'ak with Dates", 'كعك العيد بالتمر', '🍪',
      '1 piece (40g)', 175, 2.4, 24, 8.0, 1.6, 2.0, ['dessert', 'sweets', 'كعك', 'عيد', 'تمر', 'حلويات'], 'kaak'),

    # Coffee, sugar & sweeteners
    f('turkish_coffee_no_sugar', 'Turkish Coffee (no sugar)', 'قهوة تركية سادة', '☕',
      '1 cup (75ml)', 3, 0.1, 0.4, 0.0, 0.0, 6.5, ['drink', 'coffee', 'قهوة', 'تركية', 'سادة'], 'coffee'),
    f('turkish_coffee_sweet', 'Turkish Coffee (sweet / ziyadeh)', 'قهوة تركية حلوة (زيادة)', '☕',
      '1 cup (75ml)', 50, 0.1, 12.5, 0.0, 0.0, 3.0, ['drink', 'coffee', 'قهوة', 'تركية', 'سكر', 'زيادة'], 'coffee'),
    f('sugar_teaspoon', 'Sugar (1 teaspoon)', 'سكر (معلقة صغيرة)', '🍬',
      '1 tsp (4g)', 16, 0.0, 4.0, 0.0, 0.0, 1.0, ['sugar', 'سكر', 'معلقة', 'محليات'], 'sugar'),
    f('sucralose_sweetener_sachet', 'Sucralose Sweetener (sachet)', 'محلي سكرالوز (سبلندا) كيس', '🍬',
      '1 sachet (1g)', 3, 0.0, 0.9, 0.0, 0.0, 6.0, ['sweetener', 'محليات', 'سبلندا', 'سكرالوز', 'دايت'], 'sugar'),
    f('stevia_sweetener', 'Stevia Sweetener (drops / tablet)', 'محلي ستيفيا', '🍬',
      '1 serving', 0, 0.0, 0.0, 0.0, 0.0, 7.0, ['sweetener', 'محليات', 'ستيفيا', 'دايت', 'سكرين'], 'sugar'),

    # Supplements sold locally (maker's label)
    f('on_gold_standard_whey', 'Optimum Nutrition Gold Standard 100% Whey', 'واي جولد ستاندرد (أوبتيموم)', '🥛',
      '1 scoop (30g)', 120, 24.0, 3.0, 1.5, 0.0, 9.5, ['supplement', 'protein', 'whey', 'واي', 'بروتين', 'جولد', 'اوبتيموم'], 'whey'),
    f('dymatize_iso100', 'Dymatize ISO100', 'واي آيزو 100 (دايماتايز)', '🥛',
      '1 scoop (30g)', 110, 25.0, 1.0, 0.5, 0.0, 9.5, ['supplement', 'protein', 'whey', 'واي', 'بروتين', 'ايزو', 'دايماتايز'], 'whey'),
    f('muscletech_nitrotech', 'MuscleTech Nitro-Tech Whey', 'نايترو تك (ماسل تك)', '🥛',
      '1 scoop (46g)', 160, 30.0, 4.0, 2.5, 0.0, 9.0, ['supplement', 'protein', 'whey', 'واي', 'بروتين', 'نايترو'], 'whey'),
    f('bsn_syntha6', 'BSN Syntha-6', 'سينثا 6 (BSN)', '🥛',
      '1 scoop (47g)', 200, 22.0, 15.0, 6.0, 5.0, 7.5, ['supplement', 'protein', 'بروتين', 'سينثا'], 'whey'),
    f('on_serious_mass', 'Optimum Nutrition Serious Mass', 'سيريوس ماس (أوبتيموم)', '🛢️',
      '2 scoops (334g)', 1250, 50.0, 252, 4.5, 3.0, 6.0, ['supplement', 'bulking', 'تضخيم', 'ماس', 'جينر', 'سيريوس'], 'gainer'),
    f('quest_protein_bar', 'Quest Protein Bar', 'بروتين بار كويست', '🍫',
      '1 bar (60g)', 190, 21.0, 22.0, 8.0, 14.0, 8.0, ['supplement', 'snack', 'protein', 'بروتين', 'بار', 'كويست'], None),
]


# ── Home dishes built from ingredients ──────────────────────────────────────
DISHES = [
    # Updates of existing entries: same id, numbers now come from the recipe.
    recipe_dish(f('mansaf_with_lamb_jameed', 'Mansaf (lamb, jameed, rice)', 'منسف باللحمة والجميد', '🍛',
                  '', 0, 0, 0, 0, 0, 6.0, ['arabic', 'meal', 'منسف', 'جميد', 'لحمة', 'اردني'], 'mansaf'),
                [ing('rice_ghee', 220), ing('lamb_boiled', 120), ing('jameed_sauce', 120),
                 ing('shrak', 30), ing('nuts_toasted', 10)]),
    recipe_dish(f('maqluba_chicken', 'Maqluba (chicken & eggplant)', 'مقلوبة دجاج بالباذنجان', '🍛',
                  '', 0, 0, 0, 0, 0, 6.5, ['arabic', 'meal', 'مقلوبة', 'مقلوبه', 'دجاج', 'باذنجان'], 'maqluba'),
                [ing('rice_ghee', 200), ing('chicken_stewed', 115), ing('eggplant_fried', 80),
                 ing('nuts_toasted', 5)]),
    recipe_dish(f('maqluba_lamb', 'Maqluba (lamb & eggplant)', 'مقلوبة لحمة بالباذنجان', '🍛',
                  '', 0, 0, 0, 0, 0, 6.0, ['arabic', 'meal', 'مقلوبة', 'مقلوبه', 'لحمة', 'باذنجان'], 'maqluba'),
                [ing('rice_ghee', 200), ing('lamb_boiled', 100), ing('eggplant_fried', 90),
                 ing('nuts_toasted', 10)]),
    recipe_dish(f('musakhan_chicken_with_onions_sumac', 'Musakhan (taboon, chicken, onion)', 'مسخن دجاج بخبز الطابون', '🫓',
                  '', 0, 0, 0, 0, 0, 6.0, ['arabic', 'meal', 'مسخن', 'دجاج', 'طابون', 'بصل', 'سماق'], 'musakhan'),
                [ing('taboon', 120), ing('chicken_roast', 150), ing('onion_oil', 100),
                 ing('olive_oil', 10), ing('nuts_toasted', 5)],
                unit='1 loaf + quarter chicken', with_plates=False),
    recipe_dish(f('mujadara_lentils_rice', 'Mujadara (lentils & rice)', 'مجدرة عدس ورز', '🍛',
                  '', 0, 0, 0, 0, 0, 7.5, ['protein', 'legumes', 'fiber', 'arabic', 'مجدرة', 'مجدّرة', 'مدردرة', 'عدس'], 'mujadara'),
                [ing('lentils', 130), ing('rice_ghee', 135), ing('onion_fried', 30), ing('olive_oil', 5)]),

    # New dishes
    recipe_dish(f('mansaf_chicken_jameed', 'Mansaf (chicken, jameed, rice)', 'منسف دجاج بالجميد', '🍛',
                  '', 0, 0, 0, 0, 0, 6.5, ['arabic', 'meal', 'منسف', 'جميد', 'دجاج', 'اردني'], 'mansaf'),
                [ing('rice_ghee', 220), ing('chicken_stewed', 150), ing('jameed_sauce', 120),
                 ing('shrak', 30), ing('nuts_toasted', 10)]),
    recipe_dish(f('maqluba_chicken_cauliflower', 'Maqluba (chicken & cauliflower)', 'مقلوبة دجاج بالزهرة', '🍛',
                  '', 0, 0, 0, 0, 0, 6.5, ['arabic', 'meal', 'مقلوبة', 'مقلوبه', 'زهرة', 'قرنبيط', 'دجاج'], 'maqluba'),
                [ing('rice_ghee', 200), ing('chicken_stewed', 115), ing('cauliflower_fried', 80),
                 ing('nuts_toasted', 5)]),
    recipe_dish(f('musakhan_rolls', 'Musakhan Rolls', 'مسخن رولات', '🌯',
                  '', 0, 0, 0, 0, 0, 6.0, ['arabic', 'مسخن', 'رولات', 'شراك', 'دجاج'], 'musakhan'),
                [ing('shrak', 30), ing('chicken_breast', 25), ing('onion_oil', 20), ing('olive_oil', 3)],
                unit='1 roll', with_plates=False),
    recipe_dish(f('mujadara_bulgur', 'Mujadara (lentils & bulgur)', 'مجدرة برغل', '🍛',
                  '', 0, 0, 0, 0, 0, 8.0, ['protein', 'legumes', 'fiber', 'arabic', 'مجدرة', 'مجدّرة', 'برغل', 'عدس'], 'mujadara'),
                [ing('lentils', 130), ing('bulgur', 135), ing('onion_fried', 30), ing('olive_oil', 5)]),
    recipe_dish(f('makmoura_chicken', 'Makmoura (Irbid chicken & onion pie)', 'مكمورة دجاج', '🥘',
                  '', 0, 0, 0, 0, 0, 5.5, ['arabic', 'meal', 'مكمورة', 'مكموره', 'اربد', 'دجاج', 'بصل'], 'makmoura'),
                [ing('dough_baked', 120), ing('chicken_roast', 130), ing('onion_oil', 120),
                 ing('olive_oil', 10), ing('nuts_toasted', 5)]),
    recipe_dish(f('shawarma_chicken_saj_regular', 'Chicken Shawarma Saj (regular)', 'شاورما دجاج صاج عادي', '🌯',
                  '', 0, 0, 0, 0, 0, 5.5, ['arabic', 'fastfood', 'شاورما', 'دجاج', 'صاج', 'شراك', 'عادي'], 'shawarma_chicken'),
                [ing('shrak', 40), ing('shawarma_chicken', 80), ing('toum', 15),
                 ing('pickles', 15), ing('fries', 20)],
                unit='1 sandwich', with_plates=False),
    recipe_dish(f('shawarma_chicken_saj_super', 'Chicken Shawarma Saj (super / double)', 'شاورما دجاج صاج سوبر (دبل)', '🌯',
                  '', 0, 0, 0, 0, 0, 5.0, ['arabic', 'fastfood', 'شاورما', 'دجاج', 'صاج', 'سوبر', 'دبل'], 'shawarma_chicken'),
                [ing('shrak', 60), ing('shawarma_chicken', 130), ing('toum', 25),
                 ing('pickles', 20), ing('fries', 30)],
                unit='1 sandwich', with_plates=False),
    recipe_dish(f('shawarma_chicken_pita_loaded', 'Chicken Shawarma in Pita (with fries & garlic)', 'ساندويش شاورما دجاج بخبز عربي مع البطاطا والثومية', '🌯',
                  '', 0, 0, 0, 0, 0, 5.0, ['arabic', 'fastfood', 'شاورما', 'دجاج', 'خبز', 'عربي', 'كماج'], 'shawarma_chicken'),
                [ing('pita', 60), ing('shawarma_chicken', 100), ing('toum', 20),
                 ing('fries', 40), ing('pickles', 15), ing('tomato', 15)],
                unit='1 sandwich', with_plates=False),
]

# Portions for the by-the-piece recipes.
for d in DISHES:
    if d['id'] == 'musakhan_rolls':
        d['portions'] = [portion('1 roll', 'رول واحد', 78), portion('3 rolls', '3 رولات', 234),
                         portion('5 rolls', '5 رولات', 390)]
    if d['id'] == 'musakhan_chicken_with_onions_sumac':
        d['portions'] = [portion('Half loaf, little chicken', 'نص رغيف مع شوية دجاج', 190),
                         portion('1 loaf + quarter chicken', 'رغيف وربع دجاجة', 385),
                         portion('2 loaves + half chicken', 'رغيفين ونص دجاجة', 770)]


# ── Look-alike groups for foods that were already in the database ───────────
EXISTING_GROUPS = {
    'rice': ['white_rice_cooked', 'basmati_rice_cooked', 'brown_rice_cooked', 'egyptian_rice_cooked',
             'rice_with_vermicelli', 'white_rice_dry_uncooked', 'basmati_rice_dry', 'saffron_rice'],
    'bulgur': ['bulgur_cooked'],
    'freekeh': ['freekeh_cooked'],
    'oats': ['oats_dry', 'oatmeal_cooked_with_water', 'oats_100g_dry', 'oatmeal_with_milk_honey'],
    'pasta': ['pasta_cooked', 'whole_wheat_pasta_cooked', 'pasta_dry_uncooked'],
    'potato': ['potato_boiled', 'potato_baked_with_skin', 'mashed_potatoes_with_milk_butter',
               'french_fries_restaurant', 'fried_potato_cubes_batata_harra'],
    'chicken_breast': ['chicken_breast_grilled_skinless', 'chicken_breast_boiled', 'chicken_breast_raw_weight',
                       'chicken_breast_air_fried', 'chicken_fillet_breaded_fried'],
    'chicken_thigh': ['chicken_thigh_roasted_no_skin', 'chicken_thigh_with_skin', 'chicken_thigh_raw_boneless'],
    'whole_chicken': ['whole_chicken_roasted_meat_only', 'grilled_chicken_half_no_skin', 'fried_chicken_broasted_2_pieces'],
    'lamb': ['lamb_leg_roasted_lean', 'lamb_shoulder_roasted', 'lamb_chops_grilled', 'ground_lamb_cooked'],
    'beef': ['lean_beef_95_lean_cooked', 'beef_steak_sirloin_grilled', 'veal_cutlet_cooked'],
    'fish': ['tilapia_grilled', 'grilled_fish_whole_mashwi', 'fried_fish_fillet_breaded'],
    'tuna': ['canned_tuna_in_water_drained', 'canned_tuna_in_oil_drained', 'spicy_tuna_canned_harra'],
    'eggs': ['whole_eggs_boiled', 'fried_eggs_in_oil', 'egg_whites', 'egg_1_large', 'omelette_2_eggs_with_vegetables'],
    'labneh': ['labneh_regular', 'labneh_low_fat', 'labneh_balls_in_oil'],
    'milk': ['milk_whole_3', 'milk_low_fat_1', 'milk_skim_0'],
    'yogurt': ['plain_yogurt_full_fat', 'plain_yogurt_low_fat', 'greek_yogurt_0_fat', 'greek_yogurt_full_fat',
               'laban_rayeb_rob'],
    'lentils': ['lentils_cooked', 'red_lentil_soup'],
    'chickpeas': ['chickpeas_boiled', 'hummus_tahini_dip', 'canned_hummus_plain'],
    'foul': ['foul_medames_fava_beans_plate', 'foul_with_tahini_oil', 'ful_with_olive_oil_plain_plate',
             'canned_fava_plain_drained'],
    'falafel': ['falafel_fried', 'falafel_sandwich', 'falafel_plate_with_hummus_salad'],
    'bread': ['arabic_pita_bread_white', 'arabic_pita_bread_whole_wheat', 'pita_pocket_small', 'taboon_bread',
              'saj_bread_markouk', 'white_toast_bread', 'whole_wheat_toast', 'diet_bread_low_calorie'],
    'manakish': ['manakish_zaatar', 'manakish_cheese', 'manousheh_half_cheese_half_zaatar'],
    'shawarma_chicken': ['chicken_shawarma_meat_no_bread', 'shawarma_chicken_sandwich_arabic_bread',
                         'shawarma_chicken_plate_with_garlic_fries', 'chicken_shawarma_bowl_with_rice'],
    'shawarma_meat': ['beef_shawarma_meat_no_bread', 'shawarma_meat_sandwich_saj'],
    'kunafa': ['knafeh_nabulsi_with_cheese', 'knafeh_khishneh_rough', 'knafeh_with_ashta', 'kunafa_nabulsia'],
    'qatayef': ['qatayef_with_nuts_fried', 'qatayef_asafiri_with_cream_unfried'],
    'maamoul': ['maamoul_date', 'maamoul_pistachio', 'maamoul_walnut'],
    'kaak': ['date_cookies_kaak_asawer', 'kaak_malih_salty_rings', 'kaak_bread_jerusalem_sesame'],
    'coffee': ['arabic_coffee_unsweetened', 'turkish_coffee_medium_sugar', 'black_coffee_american',
               'nescafe_3in1_prepared', 'cappuccino_whole_milk', 'latte_whole_milk'],
    'tea': ['tea_plain_no_sugar', 'tea_with_sugar_2_tsp', 'tea_with_milk'],
    'sugar': ['sugar_white', 'brown_sugar', 'honey'],
    'whey': ['whey_protein_1_scoop_water', 'protein_shake_whey_with_milk'],
    'gainer': ['mass_gainer_1_serving', 'mass_gainer_shake_with_milk'],
    'molokhia': ['molokhia_cooked', 'molokhia_with_chicken', 'mloukhieh_with_rice_chicken'],
    'mahashi': ['grape_leaves_stuffed_warak_enab', 'yalanji_vegetarian_stuffed_grape_leaves',
                'vine_leaves_with_oil_jarred', 'stuffed_zucchini_kousa_mahshi', 'stuffed_cabbage_rolls',
                'kousa_mahshi_warak_mixed_plate', 'dawali_kousa_with_lamb_chops'],
}

# Clearer names where one entry used to stand for several dishes.
RENAMES = {
    'white_rice_cooked': 'رز أبيض مسلوق (بدون زيت)',
    'basmati_rice_cooked': 'رز بسمتي مسلوق (بدون زيت)',
    'brown_rice_cooked': 'رز بني مسلوق (بدون زيت)',
    'bulgur_cooked': 'برغل مسلوق (بدون زيت)',
    'freekeh_cooked': 'فريكة مسلوقة (بدون زيت)',
    'pasta_cooked': 'معكرونة مسلوقة (بدون صلصة)',
    'saj_bread_markouk': 'خبز شراك / صاج (مرقوق)',
    'arabic_pita_bread_white': 'خبز عربي أبيض (كماج)',
    'grape_leaves_stuffed_warak_enab': 'ورق دوالي محشي رز ولحمة',
}

# Local brands, so a brand search lands on the matching generic food.
BRAND_TAGS = {
    'milk_whole_3': ['حمودة', 'الجنيدي', 'المراعي'],
    'milk_low_fat_1': ['حمودة', 'الجنيدي', 'المراعي'],
    'plain_yogurt_full_fat': ['حمودة', 'الجنيدي', 'رايب'],
    'labneh_regular': ['حمودة', 'الجنيدي', 'المراعي'],
    'laban_ayran_buttermilk_drink': ['حمودة', 'الجنيدي', 'شنينة'],
    'chicken_mortadella': ['سنيورة', 'siniora'],
    'beef_mortadella': ['سنيورة', 'siniora'],
    'evaporated_milk_rainbow': ['رينبو', 'rainbow'],
}

# Plated dishes without a recipe still get small / medium / large.
PLATE_GROUPS = {'kabsa_chicken', 'kabsa_lamb', 'mandi_chicken', 'mandi_lamb', 'chicken_biryani',
                'molokhia_with_chicken', 'mloukhieh_with_rice_chicken', 'freekeh_with_chicken',
                'bamia_with_rice', 'fasolia_with_rice', 'kousa_mahshi_warak_mixed_plate',
                'fatteh_hummus', 'fatteh_djaj_chicken_fatteh', 'sayadieh_fish_with_rice',
                'qidreh_hebron_rice_meat', 'ouzi_rice_with_meat_nuts', 'shish_barak_dumplings_in_yogurt',
                'kibbeh_labanieh', 'shakriyeh_yogurt_lamb_stew', 'makloubeh_vegetarian',
                'maftoul_palestinian_couscous_with_chicken', 'okra_stew_with_meat',
                'white_bean_stew_fasolia_with_meat', 'peas_carrot_stew_with_meat',
                'green_bean_stew_with_meat', 'rice_with_chicken_simple_plate'}


def _grams(serving):
    import re
    m = re.search(r'(\d+(?:\.\d+)?)\s*g', serving)
    return float(m.group(1)) if m else None


def _finish(doc, item):
    for k in ('variantGroup', 'portions', 'recipe'):
        if k in item:
            doc[k] = item[k]
    return doc


def main():
    with open(DB, encoding='utf-8') as fh:
        data = json.load(fh)
    by_id = {x['id']: x for x in data}

    added = updated = 0
    for item in NEW_FOODS + DISHES:
        doc = _finish(build(item), item)
        if doc['id'] in by_id:
            by_id[doc['id']].clear()
            by_id[doc['id']].update(doc)
            updated += 1
        else:
            data.append(doc)
            by_id[doc['id']] = doc
            added += 1

    for group, ids in EXISTING_GROUPS.items():
        for i in ids:
            if i not in by_id:
                raise SystemExit(f'unknown id in EXISTING_GROUPS: {i}')
            by_id[i]['variantGroup'] = group

    def rebuild(i, **changes):
        x = by_id[i]
        x.update(changes)
        fresh = _finish(build(x), x)
        x.clear()
        x.update(fresh)

    for i, ar in RENAMES.items():
        rebuild(i, nameAr=ar)
    for i, brands in BRAND_TAGS.items():
        tags = by_id[i]['tags']
        rebuild(i, tags=tags + [b for b in brands if b not in tags])
    for i in PLATE_GROUPS:
        g = _grams(by_id[i]['servingSize'])
        if g and 'portions' not in by_id[i]:
            by_id[i]['portions'] = plates(int(g))

    with open(DB, 'w', encoding='utf-8') as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)

    print(f'added {added} · updated {updated} · total {len(data)}')


if __name__ == '__main__':
    main()
