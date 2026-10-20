#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Gives every food in tool/foods_db.json a place the player can browse by:

  category      one of the 16 main sections (keys in CATEGORIES)
  subcategory   / subcategoryAr  a finer shelf inside it ("Rice" / "رز")
  filterTags    many-per-food filters, each "<kind>:<value>":
                  meal:breakfast|lunch|dinner|snack
                  prep:raw|boiled|grilled|fried|baked
                  trait:high_protein|high_fiber|vegetarian|vegan
                  allergen:dairy|gluten|nuts|egg|fish|shellfish|sesame|soy
                  source:home|restaurant|brand

One main category per food keeps the browse list tidy; everything that can
be true of a food at once (hummus is protein AND carbs AND fat, vegan, has
sesame) lives in filterTags instead.

The rules go by the food's id, which is a descriptive English slug, then its
English name and tags. FIXED pins the foods the rules would misplace. Run it
after add_foods*.py; re-running is safe.

Run:  python3 tool/categorize_foods.py
Then: node firebase/upload_foods_v2.js nexus-90e55 --no-wipe
"""
import json
import os
import re
import sys

HERE = os.path.dirname(__file__)
DB = os.path.join(HERE, 'foods_db.json')

# key: (English, Arabic) — order is the order the app shows them in.
CATEGORIES = {
    'grains': ('Grains & starches', 'الحبوب والنشويات'),
    'bread': ('Bread & bakery', 'الخبز والمخبوزات'),
    'meat': ('Meat & poultry', 'اللحوم والدواجن'),
    'seafood': ('Fish & seafood', 'السمك والمأكولات البحرية'),
    'eggs': ('Eggs', 'البيض'),
    'legumes': ('Legumes & plant protein', 'البقوليات والبروتين النباتي'),
    'dairy': ('Dairy', 'الألبان ومشتقاتها'),
    'vegetables': ('Vegetables', 'الخضار'),
    'fruits': ('Fruits', 'الفواكه'),
    'nuts_fats': ('Nuts, seeds & fats', 'المكسرات والبذور والدهون'),
    'dishes': ('Dishes & meals', 'الأطباق والوجبات المركبة'),
    'fastfood': ('Fast food & restaurants', 'الوجبات السريعة والمطاعم'),
    'sweets': ('Sweets & snacks', 'الحلويات والسناكات'),
    'drinks': ('Drinks', 'المشروبات'),
    'sauces': ('Sauces & extras', 'الصلصات والإضافات'),
    'packaged': ('Packaged & ready', 'الأطعمة المعلّبة والمغلفة'),
}

# (subcategory key, English, Arabic)
SUB = {
    'rice': ('Rice', 'رز'), 'bulgur': ('Bulgur & freekeh', 'برغل وفريكة'),
    'oats': ('Oats', 'شوفان'), 'pasta': ('Pasta & noodles', 'معكرونة ونودلز'),
    'potato': ('Potato', 'بطاطا'), 'corn': ('Corn', 'ذرة'),
    'other_grains': ('Other grains & flour', 'حبوب وطحين'),
    'arabic_bread': ('Arabic bread', 'خبز عربي'), 'shrak_taboon': ('Shrak & taboon', 'شراك وطابون'),
    'toast': ('Toast & loaves', 'توست وخبز إفرنجي'), 'kaak': ("Ka'ak & rusks", 'كعك'),
    'manakish': ('Manakish & pies', 'مناقيش وفطائر'), 'pastry': ('Pastries', 'معجنات'),
    'breakfast_bakes': ('Pancakes & waffles', 'بان كيك ووافل'),
    'chicken': ('Chicken', 'دجاج'), 'turkey': ('Turkey', 'حبش'),
    'beef': ('Beef & veal', 'لحم بقري وعجل'), 'lamb': ('Lamb', 'لحم غنم'),
    'cold_cuts': ('Cold cuts & sausages', 'لحوم باردة ونقانق'), 'offal': ('Liver & offal', 'كبدة ومعلاق'),
    'grills': ('Grills & kebab', 'مشاوي وكباب'),
    'tuna': ('Tuna', 'تونة'), 'sardines': ('Sardines & mackerel', 'سردين وماكريل'),
    'salmon': ('Salmon', 'سلمون'), 'fish': ('Fish', 'سمك'), 'shellfish': ('Shrimp & shellfish', 'روبيان وقشريات'),
    'whole_eggs': ('Whole eggs', 'بيض كامل'), 'egg_whites': ('Egg whites', 'بياض بيض'),
    'egg_dishes': ('Egg dishes', 'أطباق البيض'),
    'lentils': ('Lentils', 'عدس'), 'chickpeas': ('Chickpeas & hummus', 'حمص'),
    'foul': ('Fava beans', 'فول'), 'beans': ('Beans', 'فاصولياء'), 'peas': ('Peas', 'بازيلاء'),
    'plant_protein': ('Plant protein', 'بروتين نباتي'),
    'milk': ('Milk', 'حليب'), 'laban': ('Laban & drinks', 'لبن وشنينة'), 'labneh': ('Labneh', 'لبنة'),
    'yogurt': ('Yogurt', 'زبادي'), 'cheese': ('Cheese', 'أجبان'), 'cream': ('Cream & ghee', 'قشطة وكريمة'),
    'leafy': ('Leafy greens', 'ورقيات'), 'fresh_veg': ('Fresh vegetables', 'خضار طازجة'),
    'cooked_veg': ('Cooked vegetables', 'خضار مطبوخة'), 'pickles': ('Pickles & olives', 'مخللات وزيتون'),
    'fresh_fruit': ('Fresh fruit', 'فواكه طازجة'), 'dried_fruit': ('Dried fruit & dates', 'فواكه مجففة وتمر'),
    'nuts': ('Nuts', 'مكسرات'), 'seeds': ('Seeds', 'بذور'), 'butters': ('Nut butters & tahini', 'زبدة مكسرات وطحينية'),
    'oils': ('Oils & butter', 'زيوت وزبدة'),
    'jordanian': ('Rice dishes', 'أطباق رز'), 'stews': ('Stews', 'طبيخ ويخنات'),
    'mahashi': ('Stuffed (mahashi)', 'محاشي'), 'fatteh': ('Fatteh & breakfast plates', 'فتات وصحون فطور'),
    'soups': ('Soups', 'شوربات'), 'salads': ('Salads & dips', 'سلطات ومقبلات'),
    'sandwiches': ('Sandwiches & wraps', 'ساندويشات'), 'world': ('International dishes', 'أطباق عالمية'),
    'gym_meals': ('Gym meals', 'وجبات رياضية'), 'gulf': ('Gulf & Egyptian dishes', 'أطباق خليجية ومصرية'),
    'shawarma': ('Shawarma', 'شاورما'), 'burgers': ('Burgers', 'برغر'), 'pizza': ('Pizza', 'بيتزا'),
    'fried_chicken': ('Fried chicken', 'دجاج مقلي'), 'fries': ('Fries & sides', 'بطاطا ومقبلات'),
    'chains': ('Restaurant chains', 'مطاعم معروفة'), 'falafel': ('Falafel', 'فلافل'),
    'arabic_sweets': ('Arabic sweets', 'حلويات عربية'), 'cakes': ('Cakes & pastries', 'كيك ومعجنات حلوة'),
    'chocolate': ('Chocolate', 'شوكولاتة'), 'biscuits': ('Biscuits', 'بسكويت'),
    'chips': ('Chips & salty snacks', 'شيبس وتسالي'), 'ice_cream': ('Ice cream', 'بوظة'),
    'puddings': ('Puddings', 'مهلبية وحلويات بالمعلقة'), 'candy': ('Candy', 'سكاكر'),
    'water': ('Water', 'ماء'), 'coffee': ('Coffee', 'قهوة'), 'tea': ('Tea & herbs', 'شاي وأعشاب'),
    'juice': ('Juices', 'عصائر'), 'shakes': ('Smoothies & shakes', 'سموذي وميلك شيك'),
    'soft_drinks': ('Soft & energy drinks', 'غازيات ومشروبات طاقة'),
    'traditional_drinks': ('Traditional drinks', 'مشروبات شعبية'),
    'sauces': ('Sauces & dressings', 'صلصات'), 'sweeteners': ('Sugar & sweeteners', 'سكر ومحليات'),
    'spreads': ('Honey, jam & dibs', 'عسل ومربى ودبس'), 'spices': ('Spices & herbs', 'بهارات'),
    'cooking': ('Cooking basics', 'أساسيات الطبخ'),
    'cereal': ('Breakfast cereal', 'حبوب إفطار'), 'canned': ('Canned food', 'معلبات'),
    'supplements': ('Supplements', 'مكملات'), 'ready': ('Ready products', 'منتجات جاهزة'),
}


def has(s, *words):
    return any(re.search(r'(^|_)' + w, s) for w in words)


# Ordered rules: the first that matches wins. Each is (category, sub, words).
RULES = [
    # Chains & fast food first: their ids mention chicken / burger / fries.
    ('fastfood', 'chains', ['mcdonald', 'kfc', 'burger_king', 'hardee', 'al_baik', 'herfy', 'kudu',
                            'shawarmer', 'pizza_hut', 'dominos', 'subway', 'sub_sandwich', 'dunkin', 'starbucks', 'krispy',
                            'cinnabon', 'baskin']),
    ('packaged', 'supplements', ['whey', 'mass_gainer', 'creatine', 'protein_bar', 'pre_workout', 'bcaa',
                                 'casein', 'omega_3', 'multivitamin', 'vitamin_c', 'on_', 'dymatize',
                                 'muscletech', 'bsn', 'quest', 'protein_milk', 'protein_shake']),
    ('fastfood', 'shawarma', ['shawarma', 'doner']),
    ('fastfood', 'burgers', ['burger', 'cheeseburger', 'big_mac']),
    ('fastfood', 'pizza', ['pizza']),
    ('fastfood', 'fried_chicken', ['broasted', 'fried_chicken', 'chicken_nuggets', 'nuggets', 'chicken_popcorn',
                                   'chicken_fillet_breaded', 'chicken_wings_buffalo', 'zinger', 'chicken_pane']),
    ('fastfood', 'falafel', ['falafel', 'taamiya']),
    ('fastfood', 'fries', ['french_fries', 'potato_wedges', 'loaded_fries', 'onion_rings', 'mozzarella_sticks',
                           'halloumi_fries', 'nachos', 'corn_dog', 'hot_dog_sandwich', 'fish_chips',
                           'sweet_potato_fries', 'spring_rolls', 'samosa', 'dynamite', 'shrimp_tempura',
                           'cheese_rolls', 'sambousek']),
    ('fastfood', 'sandwiches', ['sandwich', 'wrap', 'quesadilla', 'tacos', 'burrito', 'hawawshi', 'arayes']),
    ('drinks', 'water', ['water$', 'sparkling', 'zamzam']),
    ('drinks', 'shakes', ['smoothie', 'milkshake', 'lassi', 'acai']),
    ('drinks', 'soft_drinks', ['coca', 'pepsi', '7up', 'mirinda', 'fanta', 'energy_drink', 'barbican',
                               'lipton', 'rani', 'capri', 'sun_top', 'tang', 'vimto', 'rooh']),
    ('drinks', 'traditional_drinks', ['jallab', 'tamarind', 'qamar_el_din', 'carob_juice', 'licorice',
                                      'sugarcane', 'sahlab', 'sobia', 'doum', 'karkade', 'hibiscus',
                                      'cinnamon_drink', 'ginger_drink']),
    ('drinks', 'juice', ['juice', 'lemonade', 'cocktail_juice']),
    ('drinks', 'coffee', ['coffee', 'espresso', 'cappuccino', 'latte', 'macchiato', 'nescafe', 'mocha',
                          'americano', 'v60', 'frappuccino', 'cold_brew']),
    ('drinks', 'tea', ['tea', 'zhourat', 'anise', 'chamomile', 'sage', 'matcha']),
    ('drinks', 'shakes', ['hot_chocolate', 'chocolate_drink', 'nesquik', 'laban_up', 'yogurt_drink']),
    ('packaged', 'cereal', ['corn_flakes', 'granola', 'muesli', 'cereal', 'coco_pops', 'weetabix', 'cerelac',
                            'fitness']),
    ('sweets', 'chips', ['chips', 'lay_s', 'lays', 'doritos', 'cheetos', 'pringles', 'popcorn', 'crackers',
                         'pretzels', 'corn_nuts', 'qdameh', 'bugles', 'rice_cakes', 'rice_cake']),
    ('sweets', 'ice_cream', ['ice_cream', 'booza', 'frozen_yogurt', 'sorbet', 'magnum', 'mcflurry']),
    ('sweets', 'chocolate', ['chocolate_bar', 'dark_chocolate', 'nutella', 'kitkat', 'snickers', 'galaxy',
                             'mars', 'twix', 'maltesers', 'kinder', 'ferrero', 'toblerone', 'bounty', 'm_m',
                             'wafer', 'loacker']),
    ('sweets', 'biscuits', ['oreo', 'digestive', 'biscuit', 'biscoff', 'lotus', 'barazek', 'ghraybeh',
                            'petit_four', 'cookies', 'shapura', 'kleicha', 'marie']),
    ('sweets', 'candy', ['candy', 'cotton', 'jelly', 'gummy', 'rahat', 'raha', 'mlabbas', 'simsimiyeh',
                         'fustukiyeh', 'turkish_delight']),
    ('sweets', 'puddings', ['mohalabia', 'rice_pudding', 'custard', 'cream_caramel', 'meghli', 'qamhiyeh',
                            'chia_pudding', 'umm_ali', 'om_ali', 'aish_el_saraya', 'layali']),
    ('sweets', 'arabic_sweets', ['knafeh', 'kunafa', 'baklava', 'warbat', 'shaabiyat', 'qatayef', 'basbousa',
                                 'maamoul', 'awameh', 'luqaimat', 'zalabia', 'halawet', 'hareeseh', 'kaak_eid',
                                 'date_cookies', 'osmalieh', 'znoud', 'balah', 'mushabbak', 'namoura', 'sfouf',
                                 'karabij', 'nammoura', 'osh_el', 'halva', 'halawa', 'khanfaroosh', 'balaleet',
                                 'mutabbaq_sweet', 'masoub', 'feteer_with', 'vermicelli_dessert', 'kishta_with']),
    ('sweets', 'cakes', ['cake', 'brownies', 'donut', 'croissant_with_chocolate', 'pain_au', 'muffin',
                         'cupcake', 'crepe', 'waffle_with', 'tiramisu', 'swiss_roll', 'cheesecake', 'barni',
                         '7_days', 'rice_crispy', 'b_ready', 'dates_stuffed', 'date_energy']),
]

FIXED = {
    # grains
    'oats_dry': ('grains', 'oats'), 'oats_100g_dry': ('grains', 'oats'),
    'oatmeal_cooked_with_water': ('grains', 'oats'), 'oatmeal_with_milk_honey': ('grains', 'oats'),
    'overnight_oats_with_fruits': ('grains', 'oats'), 'bulking_oats_bowl_pb_banana_milk': ('dishes', 'gym_meals'),
    'oat_soup': ('dishes', 'soups'),
    'corn_boiled': ('grains', 'corn'), 'sweet_corn_canned': ('packaged', 'canned'), 'canned_corn': ('packaged', 'canned'),
    'corn_on_the_cob_grilled_arnous': ('grains', 'corn'),
    'sweet_potato_baked': ('grains', 'potato'), 'taro_root_qolqas_cooked': ('grains', 'potato'),
    'fried_potato_cubes_batata_harra': ('dishes', 'salads'), 'mashed_potatoes_with_milk_butter': ('grains', 'potato'),
    'potato_salad': ('dishes', 'salads'), 'potato_kibbeh_vegetarian': ('dishes', 'stews'),
    'quinoa_cooked': ('grains', 'other_grains'), 'couscous_cooked': ('grains', 'other_grains'),
    'semolina': ('grains', 'other_grains'), 'white_flour': ('grains', 'other_grains'),
    'whole_wheat_flour': ('grains', 'other_grains'), 'corn_starch': ('sauces', 'cooking'),
    'cauliflower_rice': ('vegetables', 'cooked_veg'), 'zucchini_noodles': ('vegetables', 'cooked_veg'),
    'shirataki_noodles': ('grains', 'pasta'), 'lentil_pasta_cooked': ('grains', 'pasta'),
    'instant_noodles_indomie_prepared': ('packaged', 'ready'), 'instant_noodles_prepared': ('packaged', 'ready'),
    'maggi_chicken_noodle_soup_prepared': ('packaged', 'ready'),
    'spaghetti_with_tomato_sauce': ('dishes', 'world'), 'pasta_alfredo_chicken': ('dishes', 'world'),
    'pasta_arrabiata': ('dishes', 'world'), 'lasagna_beef': ('dishes', 'world'),
    'pasta_bechamel_egyptian_macarona': ('dishes', 'gulf'), 'negresco_pasta': ('dishes', 'world'),
    'mac_and_cheese': ('dishes', 'world'), 'tuna_pasta_bowl': ('dishes', 'gym_meals'),
    'fettuccine_chicken_creamy': ('dishes', 'world'), 'pasta_salad_with_mayo': ('dishes', 'salads'),
    'rice_with_vermicelli': ('grains', 'rice'), 'saffron_rice': ('grains', 'rice'),
    'egg_fried_rice': ('dishes', 'world'), 'chicken_fried_rice_chinese': ('dishes', 'world'),
    'rice_noodles_cooked': ('grains', 'pasta'), 'egg_noodles_cooked': ('grains', 'pasta'),
    'vermicelli_cooked': ('grains', 'pasta'),
    # bread & bakery
    'pita_pocket_small': ('bread', 'arabic_bread'), 'samoon_bread': ('bread', 'arabic_bread'),
    'saj_bread_markouk': ('bread', 'shrak_taboon'), 'taboon_bread': ('bread', 'shrak_taboon'),
    'kaak_bread_jerusalem_sesame': ('bread', 'kaak'), 'kaak_malih_salty_rings': ('bread', 'kaak'),
    'burger_bun': ('bread', 'toast'), 'french_baguette': ('bread', 'toast'), 'bagel_plain': ('bread', 'toast'),
    'oat_bread': ('bread', 'toast'), 'diet_bread_low_calorie': ('bread', 'toast'),
    'garlic_bread': ('bread', 'toast'), 'cheese_garlic_bread': ('bread', 'toast'),
    'croissant_plain': ('bread', 'pastry'), 'cheese_croissant': ('bread', 'pastry'),
    'zaatar_croissant': ('bread', 'pastry'), 'pancakes_plain': ('bread', 'breakfast_bakes'),
    'waffle_plain': ('bread', 'breakfast_bakes'), 'buttermilk_pancakes_with_syrup': ('bread', 'breakfast_bakes'),
    'protein_pancakes': ('bread', 'breakfast_bakes'), 'french_toast': ('bread', 'breakfast_bakes'),
    'chebab_emirati_pancake': ('bread', 'breakfast_bakes'), 'baghrir_with_honey_butter': ('bread', 'breakfast_bakes'),
    'msemen_moroccan_flatbread': ('bread', 'arabic_bread'), 'regag_bread_with_cheese_egg': ('bread', 'arabic_bread'),
    'feteer_meshaltet_plain': ('bread', 'pastry'), 'cheese_borek_turkish': ('bread', 'pastry'),
    'hot_dog_roll_pastry_wrapped': ('bread', 'pastry'), 'pizza_roll_mini': ('bread', 'pastry'),
    'ouzi_pastry_wrapped': ('dishes', 'jordanian'), 'bastilla_moroccan_chicken_pie': ('dishes', 'world'),
    'mutabbaq_savory_meat': ('bread', 'manakish'), 'lahm_bi_ajeen_meat_pie': ('bread', 'manakish'),
    'meat_pastry_sfeeha_baalbakiyeh': ('bread', 'manakish'), 'cheese_zaatar_pie_half_half': ('bread', 'manakish'),
    'fatayer_sabanekh_baked_1_large': ('bread', 'manakish'), 'ruqaq_with_meat_egyptian': ('bread', 'pastry'),
    # meat
    'beef_mortadella': ('meat', 'cold_cuts'), 'chicken_mortadella': ('meat', 'cold_cuts'),
    'beef_salami': ('meat', 'cold_cuts'), 'basterma_cured_beef': ('meat', 'cold_cuts'),
    'turkey_slices_deli': ('meat', 'cold_cuts'), 'smoked_turkey_whole_slice': ('meat', 'cold_cuts'),
    'beef_sausage_grilled': ('meat', 'cold_cuts'), 'chicken_hot_dog': ('meat', 'cold_cuts'),
    'canned_chicken_in_water': ('packaged', 'canned'),
    'kebab_halabi_grilled': ('meat', 'grills'), 'shish_tawook_grilled': ('meat', 'grills'),
    'grilled_chicken_shish_tawook': ('meat', 'grills'), 'kabab_meshwi_skewer': ('meat', 'grills'),
    'tikka_skewer_chicken': ('meat', 'grills'), 'chicken_kofta_grilled': ('meat', 'grills'),
    'beef_kofta_grilled': ('meat', 'grills'), 'chicken_tikka_grilled': ('meat', 'grills'),
    'chicken_musahab_grilled_strips': ('meat', 'grills'), 'mixed_grill_plate_mashawi': ('dishes', 'jordanian'),
    'liver_sandwich_meat_fried_kibda': ('meat', 'offal'), 'mumbar_stuffed_intestines': ('dishes', 'mahashi'),
    'stuffed_pigeon_hamam_mahshi': ('dishes', 'mahashi'),
    'chicken_shawarma_meat_no_bread': ('fastfood', 'shawarma'), 'beef_shawarma_meat_no_bread': ('fastfood', 'shawarma'),
    'turkey_burger_patty_grilled': ('meat', 'turkey'), 'ground_turkey_93_lean_cooked': ('meat', 'turkey'),
    'raw_ground_beef_for_cooking': ('meat', 'beef'),
    # seafood
    'sayadieh_fish_with_rice': ('dishes', 'jordanian'), 'masgouf_fish_iraqi_grilled_carp': ('seafood', 'fish'),
    'sushi_roll_salmon_8_pieces': ('dishes', 'world'), 'sushi_roll_crab_california': ('dishes', 'world'),
    'canned_sardines_in_tomato': ('seafood', 'sardines'), 'canned_mackerel_in_tomato': ('seafood', 'sardines'),
    'sardines_canned_in_oil': ('seafood', 'sardines'), 'mackerel_grilled': ('seafood', 'sardines'),
    'spicy_tuna_canned_harra': ('seafood', 'tuna'), 'tuna_steak_grilled': ('seafood', 'tuna'),
    'tuna_salad_bowl': ('dishes', 'gym_meals'), 'tuna_with_cottage_cheese_bowl': ('dishes', 'gym_meals'),
    'tuna_rice_cake_snack': ('dishes', 'gym_meals'), 'green_salad_with_tuna_corn': ('dishes', 'salads'),
    'fish_fingers_fried': ('seafood', 'fish'), 'fried_fish_fillet_breaded': ('seafood', 'fish'),
    # eggs
    'shakshuka': ('eggs', 'egg_dishes'), 'egg_shakshuka_with_cheese': ('eggs', 'egg_dishes'),
    'eggs_with_tomato_galayet_bandora': ('eggs', 'egg_dishes'), 'omelette_2_eggs_with_vegetables': ('eggs', 'egg_dishes'),
    'cheese_omelette': ('eggs', 'egg_dishes'), 'egg_white_omelette_with_vegetables': ('eggs', 'egg_dishes'),
    'mfaraket_kousa_zucchini_eggs': ('eggs', 'egg_dishes'), 'green_fava_with_eggs_foul_akhdar': ('eggs', 'egg_dishes'),
    'egg_whites': ('eggs', 'egg_whites'), 'liquid_egg_whites_carton': ('eggs', 'egg_whites'),
    'halloum_egg_breakfast_plate': ('dishes', 'fatteh'), 'english_breakfast_eggs_beans_toast': ('dishes', 'fatteh'),
    # legumes
    'hummus_tahini_dip': ('legumes', 'chickpeas'), 'hummus_with_olive_oil_restaurant_plate': ('legumes', 'chickpeas'),
    'hummus_beiruti_spicy': ('legumes', 'chickpeas'), 'hummus_with_meat_hummus_bi_lahmeh': ('legumes', 'chickpeas'),
    'msabbaha_chickpeas_with_tahini': ('legumes', 'chickpeas'), 'balila_warm_chickpeas': ('legumes', 'chickpeas'),
    'canned_hummus_plain': ('legumes', 'chickpeas'), 'green_chickpeas_fresh': ('legumes', 'chickpeas'),
    'hummus_snack_pack_with_crackers': ('packaged', 'ready'), 'chickpea_snack_roasted_qdameh': ('sweets', 'chips'),
    'canned_fava_plain_drained': ('legumes', 'foul'), 'broad_beans_green_cooked': ('legumes', 'foul'),
    'qudsiyeh_foul_hummus_mix': ('legumes', 'foul'), 'ful_with_eggs_mixed_plate': ('legumes', 'foul'),
    'lupini_beans_termos': ('legumes', 'beans'), 'edamame_boiled': ('legumes', 'plant_protein'),
    'tofu_firm': ('legumes', 'plant_protein'), 'soy_milk': ('legumes', 'plant_protein'),
    'green_peas_cooked': ('legumes', 'peas'), 'lentil_salad': ('dishes', 'salads'),
    'red_lentil_soup': ('dishes', 'soups'), 'shorbat_adas_with_lemon_restaurant': ('dishes', 'soups'),
    'mujadara_lentils_rice': ('dishes', 'jordanian'), 'mujadara_bulgur': ('dishes', 'jordanian'),
    'koshari_egyptian': ('dishes', 'gulf'), 'adas_polow_lentil_rice': ('dishes', 'jordanian'),
    'rummaniyeh_lentil_eggplant': ('dishes', 'stews'),
    # dairy
    'jameed_dried_yogurt_reconstituted': ('dairy', 'laban'), 'kishk_powder': ('dairy', 'laban'),
    'qishta_ashta_clotted_cream': ('dairy', 'cream'), 'nestle_cream_canned': ('dairy', 'cream'),
    'sour_cream': ('dairy', 'cream'), 'cooking_cream': ('dairy', 'cream'), 'whipped_cream': ('dairy', 'cream'),
    'condensed_milk_sweetened': ('dairy', 'milk'), 'evaporated_milk_rainbow': ('dairy', 'milk'),
    'powdered_milk_whole': ('dairy', 'milk'), 'laban_ayran_buttermilk_drink': ('dairy', 'laban'),
    'ayran_yogurt_drink': ('dairy', 'laban'), 'laban_rayeb_rob': ('dairy', 'laban'), 'kefir': ('dairy', 'laban'),
    'tzatziki_yogurt_cucumber_dip': ('dishes', 'salads'), 'cucumber_yogurt_salad': ('dishes', 'salads'),
    'fresh_cucumber_yogurt_khyar_bi_laban': ('dishes', 'salads'), 'labneh_balls_in_oil': ('dairy', 'labneh'),
    'almond_milk_unsweetened': ('drinks', 'shakes'), 'oat_milk': ('drinks', 'shakes'),
    'coconut_milk_canned': ('sauces', 'cooking'), 'cheese_snack_babybel': ('dairy', 'cheese'),
    'kiri_cheese': ('dairy', 'cheese'), 'la_vache_qui_rit_laughing_cow': ('dairy', 'cheese'),
    'puck_cream_cheese': ('dairy', 'cheese'), 'puck_cheese_jar_spread': ('dairy', 'cheese'),
    'skyr_yogurt': ('dairy', 'yogurt'), 'fresh_fig_with_cheese_plate': ('fruits', 'fresh_fruit'),
    'watermelon_with_halloumi': ('fruits', 'fresh_fruit'), 'ghee_samneh': ('nuts_fats', 'oils'),
    # vegetables
    'pickled_cucumbers': ('vegetables', 'pickles'), 'turnip_pickled_lift': ('vegetables', 'pickles'),
    'pickled_peppers': ('vegetables', 'pickles'), 'mixed_pickles': ('vegetables', 'pickles'),
    'green_olives': ('vegetables', 'pickles'), 'black_olives': ('vegetables', 'pickles'),
    'olives_stuffed_with_carrots': ('vegetables', 'pickles'), 'makdous_oil_cured_eggplant': ('vegetables', 'pickles'),
    'sun_dried_tomatoes_in_oil': ('vegetables', 'pickles'), 'amba_pickled_mango_sauce': ('sauces', 'sauces'),
    'canned_mixed_vegetables': ('packaged', 'canned'), 'canned_mushrooms': ('packaged', 'canned'),
    'fried_onions': ('vegetables', 'cooked_veg'), 'fried_eggplant': ('vegetables', 'cooked_veg'),
    'fried_cauliflower': ('vegetables', 'cooked_veg'), 'grilled_vegetables_mixed': ('vegetables', 'cooked_veg'),
    'steamed_vegetables_mixed': ('vegetables', 'cooked_veg'), 'dandelion_greens_hindbeh_cooked': ('vegetables', 'cooked_veg'),
    'molokhia_cooked': ('vegetables', 'cooked_veg'), 'mallow_stew_khubbeizeh': ('vegetables', 'cooked_veg'),
    'lubieh_bi_zeit_green_beans_in_oil': ('dishes', 'stews'),
    'tomato_paste': ('sauces', 'cooking'), 'tomato_sauce_canned': ('sauces', 'cooking'),
    # fruits
    'dates_with_tahini': ('fruits', 'dried_fruit'), 'dates_with_milk_bulking_snack': ('dishes', 'gym_meals'),
    'fruit_salad_bowl': ('fruits', 'fresh_fruit'), 'fruit_salad_with_cream_honey': ('sweets', 'puddings'),
    'canned_pineapple_in_syrup': ('packaged', 'canned'), 'canned_fruit_cocktail': ('packaged', 'canned'),
    'banana_chips': ('fruits', 'dried_fruit'), 'dried_coconut_flakes': ('fruits', 'dried_fruit'),
    'coconut_fresh': ('fruits', 'fresh_fruit'), 'avocado': ('fruits', 'fresh_fruit'),
    'avocado_toast': ('dishes', 'fatteh'), 'peanut_butter_toast_with_banana': ('dishes', 'fatteh'),
    'toast_with_labneh_vegetables_diet': ('dishes', 'fatteh'), 'toast_with_cheese_grilled': ('dishes', 'fatteh'),
    'rice_cake_with_peanut_butter': ('dishes', 'gym_meals'), 'trail_mix_nuts_raisins': ('nuts_fats', 'nuts'),
    'fresh_coconut_water': ('drinks', 'juice'),
    # nuts & fats
    'halva_plain': ('sweets', 'arabic_sweets'), 'halva_with_pistachio': ('sweets', 'arabic_sweets'),
    'peanut_butter': ('nuts_fats', 'butters'), 'peanut_butter_natural': ('nuts_fats', 'butters'),
    'almond_butter': ('nuts_fats', 'butters'), 'cashew_butter': ('nuts_fats', 'butters'),
    'tahini_sesame_paste': ('nuts_fats', 'butters'), 'lotus_spread': ('sauces', 'spreads'),
    'mayonnaise': ('sauces', 'sauces'), 'margarine': ('nuts_fats', 'oils'), 'butter': ('nuts_fats', 'oils'),
    'zaatar_mix_with_oil_for_dipping': ('sauces', 'spices'), 'duqqa': ('sauces', 'spices'),
    'zaatar_oil_with_bread_breakfast': ('dishes', 'fatteh'),
    # dishes & extras
    'kibbeh_fried': ('dishes', 'mahashi'), 'kibbeh_bil_saniyeh_baked': ('dishes', 'stews'),
    'kibbeh_nayyeh_raw': ('dishes', 'salads'), 'kibbeh_labanieh': ('dishes', 'stews'),
    'makloubeh_vegetarian': ('dishes', 'jordanian'), 'kofta_bil_saniyeh_with_tahini': ('dishes', 'stews'),
    'kofta_with_tomato_potato': ('dishes', 'stews'), 'daoud_basha_meatballs_in_tomato': ('dishes', 'stews'),
    'grape_leaves_stuffed_warak_enab': ('dishes', 'mahashi'), 'yalanji_vegetarian_stuffed_grape_leaves': ('dishes', 'mahashi'),
    'vine_leaves_with_oil_jarred': ('packaged', 'canned'), 'vegetarian_stuffed_peppers': ('dishes', 'mahashi'),
    'raheb_salad_eggplant': ('dishes', 'salads'), 'baba_ghanoush_mutabbal': ('dishes', 'salads'),
    'muhammara': ('dishes', 'salads'), 'galayet_bandora': ('dishes', 'stews'),
    'mfarakeh_potato_meat': ('dishes', 'stews'), 'chicken_breast_air_fried': ('meat', 'chicken'),
    'mansaf_rice_only_with_jameed_sauce': ('dishes', 'jordanian'),
    'tagine_chicken_with_olives': ('dishes', 'world'), 'couscous_with_lamb_moroccan': ('dishes', 'world'),
    'chicken_curry_with_rice': ('dishes', 'world'), 'butter_chicken_with_rice': ('dishes', 'world'),
    'beef_broccoli_chinese_style': ('dishes', 'world'), 'chicken_noodles_stir_fried': ('dishes', 'world'),
    'sweet_sour_chicken': ('dishes', 'world'), 'steak_with_vegetables': ('dishes', 'gym_meals'),
    'grilled_chicken_salad_meal': ('dishes', 'gym_meals'), 'chicken_rice_diet_meal': ('dishes', 'gym_meals'),
    'chicken_broccoli_diet_plate': ('dishes', 'gym_meals'), 'bulking_rice_chicken_plate_large': ('dishes', 'gym_meals'),
    'rice_with_chicken_simple_plate': ('dishes', 'jordanian'), 'grilled_chicken_half_no_skin': ('meat', 'chicken'),
    'chicken_mashawi_plate_with_rice': ('dishes', 'jordanian'), 'lamb_chops_plate_with_rice': ('dishes', 'jordanian'),
    'broasted_meal_2pc_fries_coleslaw': ('fastfood', 'fried_chicken'), 'coleslaw': ('dishes', 'salads'),
    'falafel_one_piece': ('fastfood', 'falafel'), 'falafel_plate_with_hummus_salad': ('fastfood', 'falafel'),
    'breakfast_plate_hummus_foul_falafel_egg': ('dishes', 'fatteh'),
    # sauces & extras
    'honey': ('sauces', 'spreads'), 'jam_strawberry': ('sauces', 'spreads'), 'apricot_jam': ('sauces', 'spreads'),
    'fig_jam': ('sauces', 'spreads'), 'date_paste_ajwa_maamoul_filling': ('sauces', 'spreads'),
    'zero_calorie_syrup': ('sauces', 'sweeteners'), 'gelatin_unflavored': ('sauces', 'cooking'),
    'baking_powder': ('sauces', 'cooking'), 'cocoa_powder_unsweetened': ('sauces', 'cooking'),
    'instant_coffee_dry': ('drinks', 'coffee'), 'vinegar': ('sauces', 'sauces'),
    'apple_cider_vinegar': ('sauces', 'sauces'), 'soy_sauce': ('sauces', 'sauces'),
    'sugar_free_jelly': ('sweets', 'puddings'), 'jelly_dessert_prepared': ('sweets', 'puddings'),
    'nutella_sandwich': ('dishes', 'sandwiches'),
    'baby_cereal_cerelac_wheat': ('packaged', 'cereal'), 'cerelac_rice_prepared': ('packaged', 'cereal'),
    'energy_oat_bar_granola_bar': ('packaged', 'ready'), 'protein_bar': ('packaged', 'supplements'),
    'ice_cream_sandwich': ('sweets', 'ice_cream'), 'sugar_teaspoon': ('sauces', 'sweeteners'),
    'date_cookies_kaak_asawer': ('sweets', 'arabic_sweets'), 'egyptian_rice_cooked': ('grains', 'rice'),
    'egyptian_rice_dry': ('grains', 'rice'), 'green_beans_cooked': ('vegetables', 'cooked_veg'),
    'flaxseeds_ground': ('nuts_fats', 'seeds'), 'hot_green_pepper': ('vegetables', 'fresh_veg'),
    'crepe_with_nutella': ('sweets', 'cakes'), 'nutella_sandwich': ('dishes', 'sandwiches'),
    'halawa_sandwich_halva_in_pita': ('dishes', 'sandwiches'),
    'labneh_sandwich_with_oil_zaatar': ('dishes', 'sandwiches'),
    'cheese_sandwich_white_cheese_pita': ('dishes', 'sandwiches'),
    'egg_sandwich_boiled_egg_pita': ('dishes', 'sandwiches'),
    'zaatar_sandwich_oil_zaatar_pita': ('dishes', 'sandwiches'),
    'tuna_sandwich_with_mayo': ('dishes', 'sandwiches'),
    'ulker_tea_biscuits': ('sweets', 'biscuits'), 'camel_milk': ('dairy', 'milk'),
    'white_bean_stew_fasolia_with_meat': ('dishes', 'stews'), 'lamb_boiled_mansaf_meat': ('meat', 'lamb'),
    'lemon_olive_oil_dressing': ('sauces', 'sauces'), 'dates_stuffed_with_almonds': ('fruits', 'dried_fruit'),
    'warbat_shaabiyat_with_custard': ('sweets', 'arabic_sweets'),
    # coverage-gap pack (tool/add_foods_gaps.py)
    'hammoudeh_laban_ayran_drink': ('dairy', 'laban'), 'potatoes_with_eggs_batata_bi_bayd': ('eggs', 'egg_dishes'),
    'scrambled_eggs_with_oil': ('eggs', 'egg_dishes'), 'fried_eggs_in_ghee': ('eggs', 'egg_dishes'),
    'eggs_with_sujuk': ('eggs', 'egg_dishes'), 'kaak_sandwich_egg_cheese': ('fastfood', 'sandwiches'),
    'zarb_bedouin_lamb_chicken': ('dishes', 'jordanian'), 'rashouf_lentil_jameed_soup': ('dishes', 'soups'),
    'muhallabia_milk_pudding': ('sweets', 'puddings'), 'kallaj_with_cheese': ('sweets', 'arabic_sweets'),
    'tamriyeh_semolina_fried': ('sweets', 'arabic_sweets'), 'asabe_zainab_fried_fingers': ('sweets', 'arabic_sweets'),
    'green_peas_frozen': ('legumes', 'peas'), 'green_peas_canned': ('legumes', 'peas'),
    'soy_chunks_dry': ('legumes', 'plant_protein'), 'edamame_shelled': ('legumes', 'plant_protein'),
    'taboon_with_zaatar_oil': ('bread', 'shrak_taboon'), 'tannour_bread': ('bread', 'shrak_taboon'),
    'kaak_with_zaatar': ('bread', 'kaak'), 'kaak_with_cheese': ('bread', 'kaak'),
    'corn_cup_buttered': ('grains', 'corn'), 'labneh_with_olive_oil': ('dairy', 'labneh'),
}

# Word lists for the rest (checked against id, then English name).
TAIL = [
    ('drinks', 'shakes', ['milk_chocolate', 'chocolate_milk']),
    ('dishes', 'soups', ['soup', 'shorba', 'shorbet', 'harira']),
    ('dishes', 'salads', ['salad', 'tabbouleh', 'fattoush']),
    ('dishes', 'fatteh', ['fatteh', 'fattet', 'fattah', 'breakfast_plate', 'tashreeb']),
    ('dishes', 'mahashi', ['mahshi', 'stuffed', 'dolma', 'sheikh_el', 'kousa_mahshi', 'dawali', 'mahashi']),
    ('dishes', 'gulf', ['kabsa', 'mandi', 'biryani', 'zurbian', 'machboos', 'saleeg', 'jareesh', 'margoog',
                        'harees', 'madrouba', 'saloona', 'mataziz', 'qursan', 'bukhari', 'kabli', 'madghut',
                        'areeka', 'egyptian', 'moussaka', 'molokhia_egyptian', 'mahshi_kromb', 'kebda', 'taro_stew']),
    ('dishes', 'jordanian', ['mansaf', 'maqluba', 'musakhan', 'mujadara', 'makmoura', 'freekeh_with',
                             'mloukhieh', 'bamia_with', 'fasolia_with', 'maftoul', 'sumaghiyyeh', 'qidreh',
                             'ouzi', 'rice_with_minced', 'sabanekh_with', 'burghul_bi', 'shish_barak']),
    ('dishes', 'stews', ['stew', 'molokhia_with', 'shakriyeh', 'kousa_bi_laban', 'mnazaleh', 'ardishawki', 'kibbeh']),
    ('dishes', 'gym_meals', ['bulking', 'diet_meal', 'diet_plate']),
    ('grains', 'rice', ['rice']),
    ('grains', 'bulgur', ['bulgur', 'freekeh']),
    ('grains', 'pasta', ['pasta', 'spaghetti', 'noodles', 'vermicelli']),
    ('grains', 'potato', ['potato']),
    ('bread', 'manakish', ['manakish', 'manousheh', 'fatayer', 'sfeeha']),
    ('bread', 'toast', ['toast']),
    ('bread', 'arabic_bread', ['bread', 'pita']),
    ('meat', 'offal', ['liver']),
    ('meat', 'turkey', ['turkey']),
    ('meat', 'chicken', ['chicken']),
    ('meat', 'lamb', ['lamb']),
    ('meat', 'beef', ['beef', 'veal', 'steak', 'ribeye', 'camel']),
    ('seafood', 'tuna', ['tuna']),
    ('seafood', 'salmon', ['salmon']),
    ('seafood', 'shellfish', ['shrimp', 'calamari', 'crab', 'octopus']),
    ('seafood', 'fish', ['fish', 'tilapia', 'sea_bass', 'sea_bream', 'hammour', 'cod']),
    ('eggs', 'whole_eggs', ['eggs?(_|$)']),
    ('legumes', 'lentils', ['lentil']),
    ('legumes', 'chickpeas', ['chickpea', 'hummus']),
    ('legumes', 'foul', ['foul', 'ful_', 'fava']),
    ('legumes', 'beans', ['beans']),
    ('dairy', 'labneh', ['labneh']),
    ('dairy', 'yogurt', ['yogurt', 'activia']),
    ('dairy', 'milk', ['milk']),
    ('dairy', 'cheese', ['cheese', 'halloumi', 'akkawi', 'nabulsi', 'feta', 'mozzarella', 'cheddar',
                         'kashkaval', 'shanklish', 'majdoula', 'gouda', 'emmental', 'halloum']),
    ('nuts_fats', 'oils', ['oil']),
    ('nuts_fats', 'seeds', ['seeds', 'sesame']),
    ('nuts_fats', 'nuts', ['almond', 'walnut', 'cashew', 'pistachio', 'peanut', 'hazelnut', 'pine_nuts',
                           'pecans', 'brazil', 'mixed_nuts', 'macadamia', 'nuts']),
    ('fruits', 'dried_fruit', ['dates', 'dried', 'raisins', 'prunes', 'figs_dried']),
    ('sauces', 'sweeteners', ['sugar', 'sweetener', 'stevia', 'sucralose']),
    ('sauces', 'spreads', ['molasses', 'jam']),
    ('sauces', 'sauces', ['sauce', 'ketchup', 'mustard', 'dressing', 'toum', 'tarator', 'shatta']),
    ('sauces', 'spices', ['ground', 'sumac', 'cardamom', 'black_pepper', 'salt', 'ginger_fresh']),
]


def classify(food):
    i = food['id']
    if i in FIXED:
        return FIXED[i]
    tags = set(food['tags'])
    for cat, sub, words in RULES:
        if has(i, *words):
            return cat, sub
    for cat, sub, words in TAIL:
        if has(i, *words):
            return cat, sub
    if 'fruit' in tags:
        return 'fruits', 'fresh_fruit'
    if 'vegetable' in tags:
        cooked = has(i, 'cooked', 'boiled', 'steamed', 'grilled')
        leafy = has(i, 'lettuce', 'spinach', 'kale', 'arugula', 'parsley', 'mint', 'purslane',
                    'chard', 'baby_spinach', 'iceberg')
        return 'vegetables', 'cooked_veg' if cooked else 'leafy' if leafy else 'fresh_veg'
    return None


# ── filter tags ─────────────────────────────────────────────────────────────

MEAT_WORDS = ['broasted', 'cheeseburger', 'quarter_pounder', 'mcroyale', 'strips', 'corn_dog', 'tashreeb',
              'thareed', 'english_breakfast', 'chicken', 'beef', 'lamb', 'veal', 'turkey', 'meat', 'kofta', 'kebab', 'kabab', 'shawarma',
              'tawook', 'mortadella', 'salami', 'sausage', 'hot_dog', 'basterma', 'liver', 'kibbeh', 'burger',
              'mansaf', 'maqluba', 'musakhan', 'makmoura', 'kabsa', 'mandi', 'biryani', 'pigeon', 'mumbar',
              'nuggets', 'zinger', 'wings', 'steak', 'ribeye', 'camel', 'ouzi', 'qidreh', 'machboos',
              'arayes', 'hawawshi', 'doner', 'pepperoni', 'mashawi', 'fish', 'tuna', 'salmon', 'sardine',
              'shrimp', 'calamari', 'crab', 'octopus', 'mackerel', 'tilapia', 'cod', 'hammour', 'sushi',
              'sayadieh', 'big_mac', 'whopper', 'mcchicken', 'twister', 'gelatin', 'mloukhieh_with',
              'molokhia_with', 'freekeh_with', 'saleeg', 'jareesh_with', 'harees', 'madrouba', 'saloona',
              'zurbian', 'margoog', 'mataziz', 'qursan', 'bukhari', 'kabli', 'madghut', 'shish_barak',
              'shakriyeh', 'daoud_basha', 'stew', 'sheikh_el', 'dawali_kousa', 'masgouf', 'bastilla',
              'philadelphia_steak', 'club_sandwich', 'curry', 'butter_chicken', 'lasagna', 'tikka',
              'chicken_tikka', 'tagine', 'couscous_with', 'maftoul', 'fatteh_djaj', 'egyptian_fattah',
              'quesadilla', 'tacos', 'burrito', 'samosa_meat', 'sujuk', 'makanek', 'ruqaq', 'sfeeha',
              'lahm_bi', 'mutabbaq_savory', 'hummus_with_meat', 'rice_with_minced', 'mfarakeh_potato_meat',
              'kousa_bi_laban', 'stuffed_zucchini', 'stuffed_cabbage', 'grape_leaves_stuffed',
              'kousa_mahshi_warak', 'mahshi_kromb', 'dolma', 'ardishawki_mahshi', 'kebda', 'sabanekh_with',
              'bamia_with', 'fasolia_with', 'okra_stew', 'pea', 'green_bean_stew', 'white_bean_stew',
              'chicken_soup', 'harira', 'maggi', 'pizza_chicken', 'subway', 'sub_sandwich', 'fajita',
              'chicken_melt', 'caesar_salad_with', 'zinger_salad', 'dynamite', 'tempura', 'fish_chips',
              'sumaghiyyeh', 'qudsiyeh', 'zarb', 'rice_with_chicken', 'machboos', 'anchov', 'egg_fried_rice_chicken',
              'chicken_fried_rice', 'pasta_alfredo', 'fettuccine_chicken', 'tuna_', 'hummus_bi_lahmeh']
# 'pea' would catch peanut; keep it exact via a separate list.
MEAT_WORDS.remove('pea')

DAIRY_WORDS = ['garlic_bread', 'areeka', 'milk', 'cheese', 'yogurt', 'labneh', 'laban', 'jameed', 'kishk', 'cream', 'butter',
               'ghee', 'samneh', 'halloum', 'akkawi', 'nabulsi', 'feta', 'mozzarella', 'cheddar', 'kashkaval',
               'shanklish', 'majdoula', 'qishta', 'ashta', 'kefir', 'ayran', 'latte', 'cappuccino', 'mocha',
               'macchiato', 'frappuccino', 'sahlab', 'whey', 'casein', 'ice_cream', 'booza', 'knafeh', 'kunafa',
               'mohalabia', 'muhallabia', 'rashouf', 'kallaj', 'rice_pudding', 'custard', 'umm_ali', 'om_ali', 'aish_el_saraya', 'layali',
               'mansaf', 'fatteh', 'fattet', 'fattah', 'shish_barak', 'kibbeh_labanieh', 'shakriyeh',
               'kousa_bi_laban', 'tzatziki', 'khyar_bi_laban', 'cucumber_yogurt', 'pizza', 'lasagna', 'bechamel',
               'mac_and_cheese', 'alfredo', 'creamy', 'cheesecake', 'tiramisu', 'cake', 'muffin', 'cupcake',
               'brownies', 'donut', 'croissant', 'pancake', 'waffle', 'french_toast', 'mashed_potatoes',
               'chocolate', 'nutella', 'kinder', 'galaxy', 'snickers', 'mars', 'twix', 'maltesers', 'kitkat',
               'magnum', 'mcflurry', 'frozen_yogurt', 'milkshake', 'smoothie_with_milk', 'banana_milk',
               'date_milkshake', 'avocado_smoothie', 'mango_lassi', 'karak', 'tea_with_milk', 'nesquik',
               'laban_up', 'kiri', 'babybel', 'la_vache', 'puck', 'philadelphia', 'condensed', 'evaporated',
               'mass_gainer', 'protein_shake', 'protein_milk', 'skyr', 'activia', 'almarai', 'nadec',
               'halawet_el_jibn', 'warbat', 'qatayef_asafiri', 'qatayef_cheese', 'osmalieh', 'namoura',
               'znoud', 'shaabiyat', 'basbousa_with_cream', 'knafeh_with', 'feteer_with', 'kishta',
               'cheeseburger', 'big_mac', 'quarter_pounder', 'mcroyale', 'whopper', 'star_burger',
               'big_herfy', 'quesadilla', 'nachos', 'loaded_fries', 'mozzarella_sticks', 'cheese_rolls',
               'samosa_cheese', 'sambousek', 'borek', 'manousheh_half', 'cheese_zaatar', 'manakish_cheese',
               'manakish_akkawi', 'cheese_fatayer', 'toast_with_cheese', 'chicken_melt', 'fajita',
               'philadelphia_steak', 'caesar', 'greek_salad', 'halloumi', 'cinnabon', 'krispy', 'dunkin',
               'starbucks', 'spanish_latte', 'hot_chocolate', 'milk_chocolate', 'oatmeal_with_milk',
               'corn_flakes_with_milk', 'overnight_oats', 'chia_pudding', 'buttermilk', 'b_ready',
               'regag_bread_with_cheese', 'bulking_oats', 'bulking_smoothie', 'dates_with_milk',
               'fig_with_cheese', 'watermelon_with_halloumi', 'english_breakfast', 'cerelac',
               'cream_caramel', 'meghli', 'hareeseh', 'mashed', 'pesto', 'ranch', 'raha_with',
               'bulgarian', 'gouda', 'emmental', 'cheddar_slices', 'labneh_sandwich', 'cheese_sandwich',
               'cheese_omelette', 'egg_shakshuka_with_cheese', 'halloum_egg', 'swiss_roll', 'barni',
               'molten', 'san_sebastian', 'crepe', 'pain_au', 'cookies_chocolate', 'petit_four',
               'kunafa_cup', 'kunafa_chocolate', 'ice_cream_sandwich', 'soft_serve', 'baskin']

GLUTEN_WORDS = ['cheeseburger', 'quarter_pounder', 'mcnuggets', 'qamhiyeh', 'halawet', 'fish_fillet_meal',
                'ferrero', 'kinder_bueno', 'kinder_joy', 'bread', 'pita', 'toast', 'taboon', 'saj', 'shrak', 'markouk', 'samoon', 'kaak', 'bun',
                'baguette', 'bagel', 'croissant', 'manakish', 'manousheh', 'fatayer', 'meat_pie', 'chicken_pie',
                'sfeeha', 'lahm_bi',
                'pastry', 'borek', 'sambousek', 'samosa', 'spring_rolls', 'pasta', 'spaghetti', 'macarona',
                'lasagna', 'noodles', 'vermicelli', 'couscous', 'maftoul', 'bulgur', 'burghul', 'freekeh',
                'kibbeh', 'flour', 'semolina', 'oats', 'oatmeal', 'oat_', 'granola', 'muesli', 'corn_flakes',
                'cereal', 'weetabix', 'coco_pops', 'fitness', 'cerelac', 'pancake', 'waffle', 'french_toast',
                'cake', 'muffin', 'cupcake', 'brownies', 'donut', 'cookies', 'biscuit', 'oreo', 'digestive',
                'marie', 'lotus', 'wafer', 'loacker', 'kitkat', 'twix', 'maltesers', 'mars', 'bounty',
                'knafeh', 'kunafa', 'baklava', 'qatayef', 'maamoul', 'awameh', 'luqaimat', 'zalabia',
                'basbousa', 'hareeseh', 'namoura', 'nammoura', 'barazek', 'ghraybeh', 'petit_four',
                'osh_el', 'warbat', 'shaabiyat', 'osmalieh', 'znoud', 'balah', 'mushabbak', 'sfouf',
                'karabij', 'kleicha', 'shapura', 'umm_ali', 'om_ali', 'aish_el_saraya', 'feteer', 'msemen',
                'baghrir', 'regag', 'chebab', 'khanfaroosh', 'mutabbaq', 'masoub', 'balaleet', 'crepe',
                'pain_au', 'swiss_roll', 'cinnabon', 'krispy', 'dunkin', 'barni', '7_days', 'b_ready',
                'tiramisu', 'cheesecake', 'molten', 'pizza', 'burger', 'big_mac', 'whopper', 'quarter_pounder',
                'mcroyale', 'mcchicken', 'mcarabia', 'fillet_o_fish', 'sandwich', 'wrap', 'shawarma',
                'doner', 'hawawshi', 'arayes', 'quesadilla', 'tacos', 'burrito', 'zinger', 'twister',
                'nuggets', 'crispy', 'breaded', 'broasted', 'fried_chicken', 'popcorn_chicken',
                'chicken_popcorn', 'fish_fingers', 'fish_chips', 'tempura', 'dynamite', 'onion_rings',
                'mozzarella_sticks', 'corn_dog', 'hot_dog', 'cheese_rolls', 'pretzels', 'crackers',
                'fatteh', 'fattet', 'fattah', 'fattoush', 'tabbouleh', 'musakhan', 'makmoura', 'mansaf',
                'shish_barak', 'kishk', 'tashreeb', 'thareed', 'margoog', 'mataziz', 'qursan', 'harees',
                'jareesh', 'madrouba', 'koshari', 'ouzi_pastry', 'bastilla', 'ruqaq', 'falafel', 'taamiya',
                'mass_gainer', 'protein_bar', 'energy_oat_bar', 'granola_bar', 'rice_crispy', 'maggi',
                'indomie', 'instant_noodles', 'soy_sauce', 'barbican', 'dates_stuffed', 'date_energy',
                'date_cookies', 'halawa_sandwich', 'garlic_bread', 'bulking_oats', 'bulking_smoothie',
                'overnight_oats', 'oat_soup', 'oat_bread', 'protein_pancakes', 'english_breakfast',
                'avocado_toast', 'peanut_butter_toast', 'toast_with', 'rice_cake_with', 'club_sandwich',
                'philadelphia_steak', 'kunafa', 'mcflurry', 'ice_cream_sandwich', 'ice_cream_cone',
                'sub_sandwich', 'subway', 'shorbet_freekeh', 'chicken_soup', 'harira', 'kibbeh',
                'hummus_snack', 'lentil_pasta', 'egg_noodles', 'semolina', 'karabij', 'kaak_eid', 'kallaj', 'tamriyeh', 'asabe_zainab',
                'rashouf', 'tannour']

NUT_WORDS = ['almond', 'walnut', 'cashew', 'pistachio', 'peanut', 'hazelnut', 'pine_nut', 'pecan',
             'brazil_nut', 'macadamia', 'mixed_nuts', 'nuts', 'nutella', 'baklava', 'maamoul_pistachio',
             'maamoul_walnut', 'qatayef_with_nuts', 'osh_el', 'ferrero', 'kinder_bueno', 'snickers',
             'mansaf', 'maqluba', 'musakhan', 'makmoura', 'ouzi', 'muhammara', 'trail_mix', 'mlabbas',
             'fustukiyeh', 'raha_with', 'halva_with', 'barazek', 'ghraybeh', 'arabic_ice_cream', 'umm_ali',
             'om_ali', 'cinnamon_drink_with', 'hummus_with_meat', 'kunafa_chocolate', 'dates_stuffed',
             'protein_shake_whey_with_banana', 'bulking', 'duqqa', 'granola', 'muesli', 'm_m', 'baskin',
             'pesto', 'meghli', 'kleicha', 'stuffed_pigeon', 'qidreh', 'lotus_spread']

EGG_WORDS = ['egg', 'omelette', 'shakshuka', 'galayet', 'mfaraket', 'mayonnaise', 'mayo', 'cake', 'muffin',
             'cupcake', 'brownies', 'pancake', 'waffle', 'french_toast', 'crepe', 'custard', 'cream_caramel',
             'tiramisu', 'cheesecake', 'molten', 'donut', 'cookies', 'swiss_roll', 'barni', 'balaleet',
             'regag_bread_with_cheese', 'caesar', 'ranch', 'thousand_island', 'coleslaw', 'potato_salad',
             'pasta_salad', 'tuna_sandwich_with_mayo', 'club_sandwich', 'english_breakfast', 'halloum_egg',
             'breakfast_plate', 'ful_with_eggs', 'green_fava_with_eggs', 'egg_noodles', 'bastilla',
             'dynamite', 'tempura', 'chebab', 'khanfaroosh', 'mutabbaq_sweet', 'kunafa_chocolate',
             'protein_pancakes', 'garlic_sauce']

FISH_WORDS = ['fish', 'tuna', 'salmon', 'sardine', 'mackerel', 'tilapia', 'sea_bass', 'sea_bream', 'hammour',
              'cod', 'sayadieh', 'masgouf', 'omega_3', 'caesar']
SHELL_WORDS = ['shrimp', 'calamari', 'crab', 'octopus', 'sushi_roll_crab', 'dynamite']
SESAME_WORDS = ['tahini', 'tahina', 'sesame', 'hummus', 'halva', 'halawa', 'baba_ghanoush', 'mutabbal',
                'tarator', 'msabbaha', 'kaak_bread', 'barazek', 'simsimiyeh', 'zaatar', 'manakish_zaatar',
                'duqqa', 'foul_with_tahini', 'foul_iskandarani', 'kofta_bil_saniyeh', 'fatteh', 'falafel',
                'taamiya', 'raheb', 'dates_with_tahini', 'qudsiyeh', 'balila', 'kaak_malih',
                'halawet', 'sayadieh', 'arabic_pita']
SOY_WORDS = ['soy', 'tofu', 'edamame', 'teriyaki', 'chinese', 'sweet_sour', 'stir_fried', 'fried_rice']

PLANT_EXCLUDE = MEAT_WORDS  # anything with animal flesh is neither vegan nor vegetarian


def words_in(s, words):
    """Like has(), but over the id + name string: each word must start a
    slug word, so 'oat' doesn't fire inside 'float' or 'nuts' in 'donuts'."""
    return any(re.search(r'(^|[_ ])' + w, s) for w in words)


def filter_tags(food, cat, sub):
    i = food['id']
    # 'eggplant' would otherwise read as egg.
    s = (i + ' ' + food['name'].lower().replace(' ', '_')).replace('eggplant', 'aubergine')
    # Nut butters aren't dairy.
    s = re.sub(r'(peanut|almond|cashew)_butter', r'\1_spread', s)
    tags = []

    # meal time
    meals = set()
    if cat in ('eggs',) or sub in ('labneh', 'cheese', 'cereal', 'oats', 'manakish', 'breakfast_bakes',
                                   'pastry', 'fatteh', 'toast', 'arabic_bread', 'shrak_taboon', 'kaak',
                                   'spreads', 'coffee', 'tea', 'milk', 'foul', 'chickpeas', 'falafel'):
        meals.add('breakfast')
    if cat in ('dishes', 'meat', 'seafood', 'fastfood', 'legumes') or sub in ('rice', 'bulgur', 'pasta', 'potato',
                                                                  'cooked_veg', 'salads', 'lentils', 'beans'):
        meals.update(['lunch', 'dinner'])
    if sub in ('fatteh',):
        meals.discard('lunch')
    if cat in ('fruits', 'nuts_fats', 'sweets', 'packaged') or sub in ('yogurt', 'laban', 'shakes', 'juice',
                                                                      'chips', 'supplements', 'cheese', 'kaak', 'corn'):
        if sub not in ('oils', 'canned', 'cereal'):
            meals.add('snack')
    if cat == 'vegetables' and sub != 'cooked_veg':
        meals.update(['lunch', 'dinner'])
    if sub == 'butters' or has(i, 'kaak_with', 'kaak_sandwich', 'hummus_sandwich'):
        meals.add('breakfast')
    tags += ['meal:' + m for m in sorted(meals)]

    # preparation
    prep = None
    if has(s, 'boiled', 'steamed', 'stewed', 'simmered', 'poached') or 'مسلوق' in food['nameAr'] \
            or sub in ('soups',) or (sub in ('rice', 'bulgur', 'pasta') and 'cooked' in s and 'oil' not in s
                                     and 'ghee' not in s):
        prep = 'boiled'
    if (has(s, 'roasted') and cat in ('meat', 'seafood', 'vegetables', 'grains')) or has(s, 'grilled', 'mashwi', 'skewer', 'tikka', 'tawook', 'kebab', 'kabab', 'meshwi',
           'mashawi', 'arnous') or 'مشوي' in food['nameAr']:
        prep = 'grilled'
    if has(s, 'baked', 'oven') or sub in ('manakish', 'pastry', 'cakes', 'toast', 'arabic_bread',
                                           'shrak_taboon', 'kaak', 'breakfast_bakes', 'biscuits'):
        prep = 'baked'
    if has(s, 'fried', 'broasted', 'crispy', 'breaded', 'nuggets', 'fries', 'falafel', 'taamiya', 'tempura',
           'samosa', 'spring_rolls', 'awameh', 'luqaimat', 'zalabia', 'chips', 'onion_rings') \
            or 'مقلي' in food['nameAr']:
        if not has(s, 'air_fried', 'stir_fried', 'fried_rice'):
            prep = 'fried'
    # Raw wins: "uncooked" contains "cooked".
    if has(s, 'raw', 'dry', 'uncooked', 'nayyeh', 'sashimi') or (cat == 'fruits' and sub == 'fresh_fruit') \
            or sub in ('leafy', 'fresh_veg'):
        prep = 'raw'
    if prep:
        tags.append('prep:' + prep)

    # traits
    kcal = food['calories'] or 0
    protein = food['protein']
    if protein >= 15 or (kcal > 0 and protein * 4 / kcal >= 0.30 and protein >= 8):
        tags.append('trait:high_protein')
    if food['fiber'] >= 5:
        tags.append('trait:high_fiber')
    if not words_in(s, PLANT_EXCLUDE) and cat not in ('meat', 'seafood', 'drinks', 'sauces') \
            and sub not in ('supplements',):
        tags.append('trait:vegetarian')
        animal = words_in(s, DAIRY_WORDS) or words_in(s, EGG_WORDS) or has(s, 'honey') \
            or cat in ('dairy', 'eggs')
        if not animal and cat not in ('sweets', 'fastfood'):
            tags.append('trait:vegan')

    # allergens
    if words_in(s, DAIRY_WORDS) or cat == 'dairy':
        tags.append('allergen:dairy')
    if words_in(s, GLUTEN_WORDS) or cat == 'bread':
        tags.append('allergen:gluten')
    if words_in(s, NUT_WORDS) or sub in ('nuts', 'butters'):
        if not has(s, 'coconut', 'nutmeg'):
            tags.append('allergen:nuts')
    if words_in(s, EGG_WORDS) or cat == 'eggs':
        if not has(s, 'eggplant') or has(s, 'egg_', 'eggs'):
            tags.append('allergen:egg')
    if words_in(s, FISH_WORDS) or sub in ('tuna', 'sardines', 'salmon', 'fish'):
        tags.append('allergen:fish')
    if words_in(s, SHELL_WORDS) or sub == 'shellfish':
        tags.append('allergen:shellfish')
    if words_in(s, SESAME_WORDS):
        tags.append('allergen:sesame')
    if words_in(s, SOY_WORDS):
        tags.append('allergen:soy')

    # source
    if cat == 'fastfood' or sub in ('chains',) or has(s, 'restaurant', 'sushi', 'fast_food'):
        source = 'restaurant'
    elif cat == 'packaged' or sub in ('chocolate', 'chips', 'soft_drinks', 'cereal', 'supplements') or \
            has(s, 'almarai', 'nadec', 'activia', 'kiri', 'babybel', 'la_vache', 'puck', 'philadelphia',
                'nestle', 'nescafe', 'lotus', 'oreo', 'ulker', 'juhayna', 'rani', 'barni', '7_days', 'kinder',
                'magnum', 'nutella', 'lay', 'doritos', 'cheetos', 'pringles', 'bugles', 'sun_top', 'capri',
                'lipton', 'red_bull', 'coca', 'hammoudeh', 'bottled_water', 'pepsi', 'fanta', 'mirinda', 'tang', 'vimto', 'maggi', 'indomie'):
        source = 'brand'
    elif cat == 'dishes' or sub in ('egg_dishes', 'puddings', 'salads', 'soups'):
        source = 'home'
    else:
        source = None
    if source:
        tags.append('source:' + source)
    # dedupe, keep order
    seen = set()
    return [t for t in tags if not (t in seen or seen.add(t))]


def main():
    with open(DB, encoding='utf-8') as fh:
        data = json.load(fh)

    missing = []
    for food in data:
        got = classify(food)
        if got is None:
            missing.append(food['id'])
            continue
        cat, sub = got
        assert cat in CATEGORIES, (food['id'], cat)
        assert sub in SUB, (food['id'], sub)
        food['category'] = cat
        food['subcategory'] = SUB[sub][0]
        food['subcategoryAr'] = SUB[sub][1]
        food['filterTags'] = filter_tags(food, cat, sub)

    if missing:
        print('no category for:', ', '.join(missing))
        sys.exit(1)

    with open(DB, 'w', encoding='utf-8') as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)
    print(f'categorised {len(data)} foods')


if __name__ == '__main__':
    main()
