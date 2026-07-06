/// Localizes English workout day / category / routine names for DISPLAY only
/// (e.g. "Chest Day" → "يوم الصدر", "Lower Body" → "الجزء السفلي").
///
/// The values are kept in English internally (used as map keys / logic), so
/// call this ONLY when showing them to the user. For English locales it returns
/// the value unchanged.
String localizeWorkoutLabel(String value, String locale) {
  if (!locale.startsWith('ar')) return value;

  const exact = {
    'Upper Body': 'الجزء العلوي',
    'Lower Body': 'الجزء السفلي',
    'Full Body': 'تمرين كامل الجسم',
    'Full Body Day': 'يوم كامل الجسم',
    'Leg Day': 'يوم الأرجل',
    'Legs Day': 'يوم الأرجل',
    'Arms Day': 'يوم الذراعين',
    'Chest Day': 'يوم الصدر',
    'Back Day': 'يوم الظهر',
    'Shoulders Day': 'يوم الأكتاف',
    'Biceps Day': 'يوم البايسبس',
    'Triceps Day': 'يوم الترايسبس',
    'Core Day': 'يوم البطن',
    'Push Day': 'يوم الدفع',
    'Pull Day': 'يوم السحب',
    'Shoulders & Arms Day': 'أكتاف وذراعين',
    'Shoulders & Arms': 'أكتاف وذراعين',
    'Rest Day': 'راحة',
    'Recovery Day': 'يوم استشفاء',
  };
  final fixed = exact[value];
  if (fixed != null) return fixed;

  // Word-level fallback for anything the exact map didn't cover.
  const words = {
    'Chest': 'صدر',
    'Back': 'ظهر',
    'Legs': 'أرجل',
    'Shoulders': 'أكتاف',
    'Biceps': 'بايسبس',
    'Triceps': 'ترايسبس',
    'Core': 'بطن',
    'Arms': 'ذراعين',
    'Recovery': 'استشفاء',
    'Push': 'دفع',
    'Pull': 'سحب',
    'Full Body': 'شامل',
  };

  String translateWords(String s) {
    var r = s;
    words.forEach((k, v) => r = r.replaceAll(k, v));
    return r;
  }

  // "<X> Day" → "يوم <X>" (correct Arabic word order) instead of "<X> Day".
  if (value.endsWith(' Day')) {
    final base = value.substring(0, value.length - 4);
    return 'يوم ${translateWords(base)}';
  }
  return translateWords(value);
}
