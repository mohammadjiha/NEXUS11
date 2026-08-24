import 'package:flutter/material.dart';
import '../../../core/utils/image_decode.dart';

/// The local render for a food, keyed by its EMOJI.
///
/// Twelve images cover the whole library. The `foods` collection lives in
/// Firestore, has no fixed size, and grows every time someone scans a barcode
/// — so a file per food was never possible. Same solution as the exercise
/// library: key by category, not by item.
///
/// The emoji is the key rather than `tags` because `tags` is free text. One
/// food in the live data carries both `vegetable` and `سلق` — English and
/// Arabic in the same list — so there is no closed set to match against. Every
/// food has exactly one emoji, and FoodModel requires it.
///
/// Longest-match order matters: the table is scanned in insertion order and
/// returns on the first hit, so nothing here may be a prefix of anything else.
/// Emoji are whole code points, so this holds — but if a compound emoji is
/// ever added (👨‍🍳 style, joined by ZWJ), put it ABOVE its components.
String foodImageFor(String emoji) {
  const table = <String, String>{
    // Vegetables
    '🥬': 'vegetables', '🥦': 'vegetables', '🥕': 'vegetables',
    '🌽': 'vegetables', '🍅': 'vegetables', '🥒': 'vegetables',
    '🫑': 'vegetables', '🍆': 'vegetables', '🧅': 'vegetables',
    '🧄': 'vegetables', '🍄': 'vegetables', '🥗': 'vegetables',
    '🌶': 'vegetables', '🥔': 'vegetables', '🫒': 'vegetables',

    // Fruit
    '🍎': 'fruit', '🍏': 'fruit', '🍌': 'fruit', '🍊': 'fruit',
    '🍓': 'fruit', '🍇': 'fruit', '🥝': 'fruit', '🍉': 'fruit',
    '🥭': 'fruit', '🍑': 'fruit', '🍐': 'fruit', '🍒': 'fruit',
    '🍍': 'fruit', '🥥': 'fruit', '🍋': 'fruit', '🫐': 'fruit',
    '🥑': 'fruit',

    // Red meat
    '🥩': 'red_meat', '🍖': 'red_meat', '🥓': 'red_meat',
    '🌭': 'red_meat', '🍔': 'red_meat',

    // Poultry
    '🍗': 'poultry', '🐔': 'poultry', '🦃': 'poultry',

    // Seafood
    '🐟': 'seafood', '🍣': 'seafood', '🍤': 'seafood', '🦐': 'seafood',
    '🦑': 'seafood', '🐠': 'seafood', '🦀': 'seafood', '🦞': 'seafood',
    '🐙': 'seafood', '🍥': 'seafood',

    // Dairy & eggs
    '🥛': 'dairy_eggs', '🧀': 'dairy_eggs', '🥚': 'dairy_eggs',
    '🍳': 'dairy_eggs', '🧈': 'dairy_eggs', '🍶': 'dairy_eggs',
    '🥣': 'dairy_eggs',

    // Grains
    '🍚': 'grains', '🍞': 'grains', '🥖': 'grains', '🥐': 'grains',
    '🍝': 'grains', '🌾': 'grains', '🥯': 'grains', '🫓': 'grains',
    '🥞': 'grains', '🌮': 'grains', '🌯': 'grains', '🍜': 'grains',
    '🍕': 'grains', '🥪': 'grains', '🧇': 'grains', '🥙': 'grains',

    // Legumes & nuts
    '🫘': 'legumes_nuts', '🥜': 'legumes_nuts', '🌰': 'legumes_nuts',
    '🫛': 'legumes_nuts',

    // Supplements
    '💊': 'supplements', '🥤': 'supplements', '⚡': 'supplements',
    '🧪': 'supplements', '💪': 'supplements',

    // Sweets
    '🍫': 'sweets', '🍪': 'sweets', '🍰': 'sweets', '🍩': 'sweets',
    '🍬': 'sweets', '🧁': 'sweets', '🍦': 'sweets', '🥧': 'sweets',
    '🍯': 'sweets', '🍮': 'sweets', '🍿': 'sweets', '🥨': 'sweets',
    '🍭': 'sweets',

    // Drinks
    '☕': 'drinks', '🍵': 'drinks', '🧃': 'drinks', '🫖': 'drinks',
    '💧': 'drinks', '🥃': 'drinks', '🧉': 'drinks',
  };

  final key = emoji.trim();
  for (final entry in table.entries) {
    if (key.contains(entry.key)) return entry.value;
  }
  // Barcode-scanned products carry whatever emoji the scanner picked, so an
  // unmatched food is normal, not a bug.
  return 'default';
}

/// The same twelve categories, matched against a food's NAME.
///
/// Needed because DietTemplateItem — the rows inside a saved meal plan —
/// carries only a name, amount and calorie count. It has no emoji field, so
/// [foodImageFor] has nothing to key on there.
///
/// Deliberately conservative: a miss returns null and the caller falls back,
/// rather than guessing. Better a plain box than a fish beside "protein bar".
String? foodImageForName(String name) {
  final n = name.toLowerCase();
  const table = <String, List<String>>{
    'poultry': ['chicken', 'turkey', 'دجاج', 'ديك', 'صدر'],
    'red_meat': ['beef', 'steak', 'lamb', 'mince', 'burger', 'bacon',
                 'لحم', 'بقر', 'غنم', 'ستيك'],
    'seafood': ['fish', 'salmon', 'tuna', 'shrimp', 'prawn', 'cod', 'sardine',
                'سمك', 'سلمون', 'تونا', 'روبيان', 'جمبري'],
    'dairy_eggs': ['egg', 'milk', 'cheese', 'yogurt', 'yoghurt', 'labneh',
                   'butter', 'cottage', 'بيض', 'حليب', 'جبن', 'لبن', 'زبادي',
                   'لبنة', 'زبدة'],
    'supplements': ['whey', 'casein', 'protein powder', 'scoop', 'creatine',
                    'bcaa', 'shake', 'واي', 'بروتين', 'كرياتين', 'مكمل'],
    'grains': ['rice', 'bread', 'oat', 'pasta', 'noodle', 'quinoa', 'toast',
               'tortilla', 'couscous', 'cereal', 'أرز', 'خبز', 'شوفان',
               'معكرونة', 'برغل', 'كسكس'],
    'legumes_nuts': ['bean', 'lentil', 'chickpea', 'hummus', 'nut', 'almond',
                     'walnut', 'peanut', 'فول', 'عدس', 'حمص', 'لوز', 'جوز',
                     'فستق', 'مكسرات'],
    'fruit': ['apple', 'banana', 'orange', 'berry', 'berries', 'grape',
              'mango', 'melon', 'peach', 'pear', 'kiwi', 'date', 'avocado',
              'تفاح', 'موز', 'برتقال', 'فراولة', 'عنب', 'مانجو', 'تمر',
              'أفوكادو'],
    'vegetables': ['salad', 'broccoli', 'spinach', 'carrot', 'tomato',
                   'cucumber', 'pepper', 'lettuce', 'potato', 'veg', 'onion',
                   'سلطة', 'بروكلي', 'سبانخ', 'جزر', 'طماطم', 'بندورة',
                   'خيار', 'خضار', 'بطاطا'],
    'sweets': ['chocolate', 'cookie', 'cake', 'donut', 'candy', 'ice cream',
               'honey', 'شوكولا', 'حلوى', 'كعك', 'بسكويت', 'عسل'],
    'drinks': ['coffee', 'tea', 'juice', 'water', 'قهوة', 'شاي', 'عصير',
               'ماء'],
  };

  for (final entry in table.entries) {
    for (final needle in entry.value) {
      if (n.contains(needle)) return entry.key;
    }
  }
  return null;
}

String foodImagePath(String emoji) =>
    'assets/images/food/${foodImageFor(emoji)}.webp';

/// The food's render, degrading to the emoji itself.
///
/// Three steps, in order:
///   1. the PNG for the emoji's category
///   2. the emoji, drawn as text — if that file is missing
///   3. nothing, if the emoji is empty too
///
/// So the screens work before a single image exists, and improve as the folder
/// fills up. [inset] pulls the render in from the edges: the generated art
/// fills 80–98% of its 1024px frame depending on the subject, and a drinks
/// glass at 98% looked cramped inside a circular tile that a compact fruit
/// group at 86% did not.
class FoodImage extends StatelessWidget {
  const FoodImage({
    super.key,
    this.emoji = '',
    this.name = '',
    required this.size,
    this.inset = 0.12,
    this.emojiScale = 0.62,
  });

  /// The food's emoji, when it has one. Preferred over [name] — it's a fixed
  /// symbol, where a name is free text in two languages.
  final String emoji;

  /// The food's name, used only when there is no emoji to key on: saved plan
  /// rows (DietTemplateItem) carry a name and nothing else.
  final String name;

  final double size;
  final double inset;

  /// Emoji font size as a fraction of [size], used only by the fallback.
  final double emojiScale;

  String get _asset {
    if (emoji.trim().isNotEmpty) return foodImagePath(emoji);
    final byName = foodImageForName(name);
    return 'assets/images/food/${byName ?? 'default'}.webp';
  }

  @override
  Widget build(BuildContext context) {
    // Only an EMOJI is worth drawing as a fallback glyph. Falling back to the
    // name would print "Casein Protein" in a 40pt box.
    final fallback = emoji.trim().isEmpty
        ? const SizedBox.shrink()
        : Text(
            emoji,
            style: TextStyle(fontSize: size * emojiScale),
            strutStyle: StrutStyle(
              // MUST match the TextStyle's fontSize. A StrutStyle that omits
              // it falls back to the ambient DefaultTextStyle (14), and with
              // forceStrutHeight on, the line box is pinned to THAT — so a
              // large glyph paints straight out of a tiny box and over
              // whatever sits above it.
              fontSize: size * emojiScale,
              forceStrutHeight: true,
              height: 1.0,
              leading: 0,
              leadingDistribution: TextLeadingDistribution.even,
            ),
          );

    return SizedBox(
      width: size,
      height: size,
      child: Padding(
        padding: EdgeInsets.all(size * inset),
        child: Image.asset(
          _asset,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          // Twelve 512x512 category PNGs, drawn small and drawn often.
          cacheWidth: decodePx(context, size * (1 - inset * 2)),
          errorBuilder: (_, __, ___) => Center(child: fallback),
        ),
      ),
    );
  }
}
