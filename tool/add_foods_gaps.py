#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Coverage-gap pack for tool/foods_db.json.

Fills what the coverage check against a list of ~200 everyday Jordanian foods
found missing:
1. Jordanian dairy by brand (Hammoudeh), bottled water, and the pizza chains
   (Pizza Hut, Domino's).
2. Everyday Jordanian breakfasts: potato with eggs, hummus sandwich, ka'ak with
   falafel or egg, more egg variants.
3. Home dishes and sweets that were missing: zarb, rashouf, muhallabia, kallaj,
   tamriyeh, asabe zainab.
4. Thin shelves: lentils, peas, plant protein, shrak/taboon, ka'ak, corn,
   labneh, liver, turkey.

Values are per the serving noted, from USDA FoodData Central for single foods;
dishes are built from their ingredients. Brand dairy uses the standard values
for its fat level, and the pizza chains use their published per-slice figures,
so both are close but worth checking against the label. Re-running is safe:
entries are upserted by id.

Run:  python3 tool/add_foods_gaps.py && python3 tool/categorize_foods.py
Then: node firebase/upload_foods_v2.js nexus-90e55 --no-wipe
"""
import json

from add_foods import build
from add_foods_jordan import DB, ING, _finish, f, ing, portion, recipe_dish

ING.update({
    'potato_roast': ('Potato, roasted with oil', 'بطاطا محمرة بالزيت', 150, 2.5, 22.0, 6.0, 2.5),
    'veg_roast': ('Onion & carrot, roasted', 'بصل وجزر بالفرن', 60, 1.2, 10.0, 2.0, 2.5),
})

BRANDS = [
    f('hammoudeh_full_fat_milk', 'Hammoudeh Full Fat Milk', 'حليب حمودة كامل الدسم', '🥛',
      '1 cup (240ml)', 149, 8.0, 12.0, 8.0, 0.0, 5.0,
      ['dairy', 'milk', 'حليب', 'حمودة', 'hammoudeh', 'كامل الدسم'], 'milk'),
    f('hammoudeh_low_fat_milk', 'Hammoudeh Low Fat Milk', 'حليب حمودة قليل الدسم', '🥛',
      '1 cup (240ml)', 102, 8.2, 12.2, 2.4, 0.0, 6.5,
      ['dairy', 'milk', 'حليب', 'حمودة', 'hammoudeh', 'لايت', 'دايت'], 'milk'),
    f('hammoudeh_laban_ayran_drink', 'Hammoudeh Laban (drinking yogurt)', 'لبن شنينة حمودة', '🥛',
      '1 bottle (250ml)', 95, 5.5, 8.0, 4.5, 0.0, 6.0,
      ['dairy', 'laban', 'لبن', 'شنينة', 'حمودة', 'hammoudeh']),
    f('hammoudeh_labneh', 'Hammoudeh Labneh', 'لبنة حمودة', '🥣',
      '2 tbsp (50g)', 85, 3.5, 2.3, 7.0, 0.0, 4.5,
      ['dairy', 'labneh', 'لبنة', 'حمودة', 'hammoudeh'], 'labneh'),
    f('hammoudeh_yogurt_full_fat', 'Hammoudeh Yogurt (full fat)', 'لبن رايب حمودة كامل الدسم', '🥣',
      '1 cup (170g)', 104, 5.9, 7.9, 5.5, 0.0, 5.0,
      ['dairy', 'yogurt', 'لبن رايب', 'زبادي', 'حمودة', 'hammoudeh'], 'yogurt'),
    f('bottled_water', 'Bottled Water (Ghadeer, Nestle...)', 'مي معدنية معبأة (غدير، نستله...)', '💧',
      '1 bottle (500ml)', 0, 0.0, 0.0, 0.0, 0.0, 7.5,
      ['drink', 'ماء', 'مي', 'مياه', 'غدير', 'نستله', 'معدنية']),
    f('pizza_hut_cheese_pan_slice', 'Pizza Hut Cheese Pizza (medium pan, 1 slice)', 'بيتزا هت جبنة (وسط بان، شريحة)', '🍕',
      '1 slice (100g)', 250, 11.0, 27.0, 11.0, 1.5, 3.5,
      ['pizza', 'بيتزا', 'بيتزا هت', 'pizza hut', 'جبنة', 'مطعم']),
    f('pizza_hut_pepperoni_pan_slice', 'Pizza Hut Pepperoni Pizza (medium pan, 1 slice)', 'بيتزا هت ببروني (وسط بان، شريحة)', '🍕',
      '1 slice (100g)', 250, 11.0, 26.0, 12.0, 1.5, 3.0,
      ['pizza', 'بيتزا', 'بيتزا هت', 'pizza hut', 'ببروني', 'مطعم']),
    f('dominos_cheese_hand_tossed_slice', "Domino's Cheese Pizza (medium, 1 slice)", 'دومينوز بيتزا جبنة (وسط، شريحة)', '🍕',
      '1 slice (80g)', 200, 8.0, 25.0, 7.5, 1.0, 3.5,
      ['pizza', 'بيتزا', 'دومينوز', 'dominos', 'جبنة', 'مطعم']),
    f('dominos_pepperoni_hand_tossed_slice', "Domino's Pepperoni Pizza (medium, 1 slice)", 'دومينوز بيتزا ببروني (وسط، شريحة)', '🍕',
      '1 slice (85g)', 230, 9.5, 25.0, 10.0, 1.0, 3.0,
      ['pizza', 'بيتزا', 'دومينوز', 'dominos', 'ببروني', 'مطعم']),
]

BREAKFAST = [
    f('potatoes_with_eggs_batata_bi_bayd', 'Potato with Eggs (fried potato cubes, 2 eggs)', 'بطاطا ببيض', '🍳',
      '1 plate (250g)', 420, 15.0, 35.0, 25.0, 3.0, 5.0,
      ['eggs', 'breakfast', 'بطاطا', 'بيض', 'فطور', 'مفركة'], 'eggs'),
    f('scrambled_eggs_with_oil', 'Scrambled Eggs (2 eggs, cooked in oil)', 'بيض مخفوق (عجة بدون خضار)', '🍳',
      '2 eggs (120g)', 220, 13.0, 1.5, 18.0, 0.0, 6.0,
      ['eggs', 'protein', 'بيض', 'مخفوق', 'فطور'], 'eggs'),
    f('fried_eggs_in_ghee', 'Fried Eggs (2 eggs, in ghee/butter)', 'بيض مقلي بالسمنة', '🍳',
      '2 large (110g)', 215, 13.6, 0.9, 17.5, 0.0, 5.0,
      ['eggs', 'protein', 'بيض مقلي', 'سمنة', 'زبدة', 'فطور'], 'eggs'),
    f('eggs_with_sujuk', 'Eggs with Sujuk', 'بيض بسجق', '🍳',
      '1 plate (150g)', 380, 22.0, 2.0, 31.0, 0.0, 5.0,
      ['eggs', 'protein', 'بيض', 'سجق', 'سجق بالبيض', 'فطور'], 'eggs'),
    f('hummus_sandwich_pita', 'Hummus Sandwich (pita)', 'ساندويش حمص', '🥙',
      '1 sandwich (200g)', 420, 13.0, 55.0, 17.0, 9.0, 5.5,
      ['legumes', 'fiber', 'arabic', 'حمص', 'ساندويش حمص', 'فطور']),
    f('kaak_with_falafel', "Ka'ak with Falafel", 'كعك بفلافل', '🥯',
      '1 kaak (220g)', 560, 17.0, 78.0, 20.0, 7.0, 4.0,
      ['legumes', 'arabic', 'كعك', 'فلافل', 'كعك بفلافل', 'فطور']),
    f('kaak_sandwich_egg_cheese', "Ka'ak with Egg & Cheese", 'كعك ببيض وجبنة', '🥯',
      '1 kaak (200g)', 520, 20.0, 62.0, 21.0, 3.0, 4.5,
      ['eggs', 'arabic', 'كعك', 'بيض', 'جبنة', 'كعك ببيض', 'فطور']),
]

DISHES = [
    recipe_dish(f('zarb_bedouin_lamb_chicken', 'Zarb (Bedouin pit-roast, lamb & chicken with rice)', 'زرب (لحمة ودجاج مع رز)', '🍖',
                  '', 0, 0, 0, 0, 0, 6.5, ['arabic', 'meal', 'زرب', 'زرب بدوي', 'لحمة', 'دجاج', 'اردني']),
                [ing('lamb_boiled', 120), ing('chicken_roast', 120), ing('rice_ghee', 150),
                 ing('potato_roast', 60), ing('veg_roast', 40)]),
    f('rashouf_lentil_jameed_soup', 'Rashouf (lentils, bulgur & jameed)', 'رشوف', '🥣',
      '1 bowl (350g)', 310, 17.0, 40.0, 9.0, 9.0, 7.0,
      ['arabic', 'meal', 'soup', 'رشوف', 'جميد', 'عدس', 'برغل', 'اردني']),
    f('adas_bi_hamod_lentils_lemon', 'Adas bi Hamod (lentils with lemon & chard)', 'عدس بحامض', '🍲',
      '1 bowl (300g)', 270, 13.0, 33.0, 9.0, 8.0, 7.5,
      ['legumes', 'fiber', 'arabic', 'عدس', 'عدس بحامض', 'سلق']),
]

SWEETS = [
    f('muhallabia_milk_pudding', 'Muhallabia (milk pudding)', 'مهلبية', '🍮',
      '1 cup (150g)', 180, 5.0, 28.0, 5.0, 0.0, 3.0,
      ['dessert', 'sweets', 'مهلبية', 'مهلبيه', 'حلو']),
    f('kallaj_with_cheese', 'Kallaj (fried, cheese filled, in syrup)', 'كلاج بالجبنة', '🥮',
      '1 piece (120g)', 380, 7.0, 45.0, 19.0, 1.0, 2.0,
      ['dessert', 'sweets', 'كلاج', 'رمضان', 'حلو']),
    f('tamriyeh_semolina_fried', 'Tamriyeh (fried semolina pastry)', 'تمرية', '🥮',
      '1 piece (80g)', 300, 4.0, 40.0, 14.0, 1.0, 2.0,
      ['dessert', 'sweets', 'تمرية', 'حلاوة سميد', 'حلو']),
    f('asabe_zainab_fried_fingers', 'Asabe Zainab (fried dough fingers in syrup)', 'أصابع زينب', '🥮',
      '3 pieces (60g)', 270, 3.0, 33.0, 14.0, 1.0, 2.0,
      ['dessert', 'sweets', 'اصابع زينب', 'أصابع زينب', 'حلو']),
]

SHELVES = [
    # Lentils
    f('red_lentils_cooked', 'Red Lentils (cooked)', 'عدس أحمر مسلوق', '🫘',
      '1 cup (200g)', 232, 18.0, 40.0, 0.8, 15.8, 8.5,
      ['protein', 'legumes', 'fiber', 'عدس', 'عدس احمر', 'مجروش'], 'lentils'),
    # Peas
    f('green_peas_frozen', 'Green Peas (frozen, cooked)', 'بازيلاء مجمدة مسلوقة', '🫛',
      '1 cup (160g)', 125, 8.2, 22.8, 0.4, 7.0, 8.0,
      ['vegetable', 'legumes', 'fiber', 'بازيلاء', 'بازيلا', 'مجمدة']),
    f('green_peas_canned', 'Green Peas (canned, drained)', 'بازيلاء معلبة', '🫛',
      '1 cup (160g)', 110, 7.0, 20.2, 0.6, 6.6, 7.5,
      ['vegetable', 'legumes', 'fiber', 'بازيلاء', 'بازيلا', 'معلب']),
    # Plant protein
    f('soy_chunks_dry', 'Soy Chunks (dry)', 'قطع صويا (نيئة)', '🌱',
      '50g dry', 173, 26.0, 16.5, 0.3, 6.5, 8.5,
      ['protein', 'vegan', 'صويا', 'بروتين نباتي', 'نباتي']),
    f('edamame_shelled', 'Edamame (shelled, cooked)', 'إدامامي (فول صويا أخضر)', '🌱',
      '100g', 121, 11.9, 8.9, 5.2, 5.2, 8.0,
      ['protein', 'vegan', 'صويا', 'ادامامي', 'بروتين نباتي']),
    # Shrak & taboon
    f('taboon_with_zaatar_oil', 'Taboon Bread with Zaatar & Olive Oil', 'طابون بزيت وزعتر', '🫓',
      '1 piece (120g)', 420, 10.0, 55.0, 18.0, 4.0, 3.5,
      ['bread', 'breakfast', 'طابون', 'زعتر', 'زيت زيتون', 'فطور']),
    f('tannour_bread', 'Tannour Bread', 'خبز تنور', '🫓',
      '1 loaf (100g)', 275, 9.0, 55.0, 1.5, 2.5, 4.5,
      ['bread', 'carbs', 'خبز', 'تنور', 'تنّور']),
    # Ka'ak
    f('kaak_with_zaatar', "Ka'ak with Zaatar", 'كعك بزعتر', '🥯',
      '1 kaak (90g)', 300, 9.0, 48.0, 8.0, 3.0, 4.0,
      ['bread', 'breakfast', 'كعك', 'زعتر', 'كعك القدس'], 'kaak'),
    f('kaak_with_cheese', "Ka'ak with Cheese", 'كعك بجبنة', '🥯',
      '1 kaak (120g)', 380, 15.0, 48.0, 14.0, 2.5, 4.5,
      ['bread', 'breakfast', 'كعك', 'جبنة', 'كعك القدس'], 'kaak'),
    # Corn
    f('corn_cup_buttered', 'Corn Cup (with butter & salt)', 'كاسة ذرة بالزبدة', '🌽',
      '1 cup (150g)', 200, 5.0, 32.0, 8.0, 3.5, 5.0,
      ['carbs', 'snack', 'ذرة', 'كاسة ذرة', 'زبدة']),
    # Labneh
    f('labneh_with_olive_oil', 'Labneh with Olive Oil (plate)', 'صحن لبنة بزيت زيتون', '🥣',
      '3 tbsp + 1 tbsp oil (90g)', 255, 5.3, 3.8, 24.0, 0.0, 4.0,
      ['dairy', 'labneh', 'breakfast', 'لبنة', 'زيت زيتون', 'فطور']),
    # Liver
    f('lamb_liver_fried', 'Lamb Liver (fried)', 'كبدة غنم مقلية', '🍖',
      '100g', 220, 26.0, 4.0, 11.0, 0.0, 7.0,
      ['protein', 'meat', 'كبدة', 'كبده', 'غنم', 'مقلية']),
    f('chicken_liver_pomegranate_molasses', 'Chicken Liver with Pomegranate Molasses', 'كبدة دجاج بدبس الرمان', '🍗',
      '1 plate (150g)', 260, 25.0, 10.0, 13.0, 0.5, 7.0,
      ['protein', 'chicken', 'كبدة', 'كبده', 'دجاج', 'دبس رمان']),
    # Turkey
    f('ground_turkey_cooked', 'Ground Turkey (cooked)', 'حبش مفروم مطبوخ', '🦃',
      '100g', 203, 27.0, 0.0, 10.4, 0.0, 8.0,
      ['protein', 'meat', 'حبش', 'ديك رومي', 'مفروم']),
    f('turkey_thigh_roasted', 'Turkey Thigh (roasted, no skin)', 'فخذ حبش مشوي بدون جلد', '🦃',
      '100g', 208, 28.0, 0.0, 9.7, 0.0, 8.0,
      ['protein', 'meat', 'حبش', 'ديك رومي', 'فخذ', 'مشوي']),
]

# A few rounded serving choices on the plated breakfasts.
PORTIONS = {
    'potatoes_with_eggs_batata_bi_bayd': [portion('Small plate', 'صحن صغير', 180),
                                          portion('Medium plate', 'صحن وسط', 250),
                                          portion('Large plate', 'صحن كبير', 350)],
    'rashouf_lentil_jameed_soup': [portion('Small bowl', 'زبدية صغيرة', 250),
                                   portion('Medium bowl', 'زبدية وسط', 350),
                                   portion('Large bowl', 'زبدية كبيرة', 480)],
}


def main():
    with open(DB, encoding='utf-8') as fh:
        data = json.load(fh)
    by_id = {x['id']: x for x in data}

    added = updated = 0
    for item in BRANDS + BREAKFAST + DISHES + SWEETS + SHELVES:
        if item['id'] in PORTIONS:
            item['portions'] = PORTIONS[item['id']]
        doc = _finish(build(item), item)
        if doc['id'] in by_id:
            by_id[doc['id']].clear()
            by_id[doc['id']].update(doc)
            updated += 1
        else:
            data.append(doc)
            by_id[doc['id']] = doc
            added += 1

    with open(DB, 'w', encoding='utf-8') as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)

    print(f'added {added} · updated {updated} · total {len(data)}')


if __name__ == '__main__':
    main()
