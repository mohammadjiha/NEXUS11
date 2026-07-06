/// Localizes meal-slot names for DISPLAY only (e.g. "Breakfast" → "الفطور",
/// "Meal 2" → "الوجبة 2"). Meal names are used as internal keys, so call this
/// only when showing them. Returns the value unchanged for English locales.
String localizeMealName(String value, String locale) {
  if (!locale.startsWith('ar')) return value;
  const map = {
    'Breakfast': 'الفطور',
    'Lunch': 'الغداء',
    'Dinner': 'العشاء',
    'Snack': 'وجبة خفيفة',
    'Snacks': 'وجبات خفيفة',
    'Pre-Workout': 'قبل التمرين',
    'Post-Workout': 'بعد التمرين',
    'Morning Snack': 'وجبة الصباح الخفيفة',
    'Afternoon Snack': 'وجبة بعد الظهر الخفيفة',
    'Evening Snack': 'وجبة المساء الخفيفة',
  };
  final trimmed = value.trim();
  final fixed = map[trimmed];
  if (fixed != null) return fixed;
  // "Meal 2" / "Meal 3" → "الوجبة 2"
  final m = RegExp(r'^Meal\s+(\d+)$').firstMatch(trimmed);
  if (m != null) return 'الوجبة ${m.group(1)}';
  return value;
}
