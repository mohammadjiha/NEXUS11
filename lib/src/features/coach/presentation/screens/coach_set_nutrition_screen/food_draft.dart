part of '../coach_set_nutrition_screen.dart';

// ─── Draft models (mutable during editing) ────────────────────────────────────
class _FoodDraft {
  String emoji;

  final TextEditingController nameCtrl;
  final TextEditingController amountCtrl;
  final TextEditingController caloriesCtrl;
  final TextEditingController proteinCtrl;
  final TextEditingController carbsCtrl;
  final TextEditingController fatCtrl;

  _FoodDraft({
    required this.emoji,
    required String name,
    required String amount,
    required int calories,
    required double protein,
    required double carbs,
    required double fat,
  })  : nameCtrl = TextEditingController(text: name),
        amountCtrl = TextEditingController(text: amount),
        caloriesCtrl = TextEditingController(text: calories == 0 ? '' : '$calories'),
        proteinCtrl = TextEditingController(text: protein == 0 ? '' : protein.toStringAsFixed(0)),
        carbsCtrl = TextEditingController(text: carbs == 0 ? '' : carbs.toStringAsFixed(0)),
        fatCtrl = TextEditingController(text: fat == 0 ? '' : fat.toStringAsFixed(0));

  String get name => nameCtrl.text;
  String get amount => amountCtrl.text;
  int get calories => int.tryParse(caloriesCtrl.text) ?? 0;
  double get protein => double.tryParse(proteinCtrl.text) ?? 0;
  double get carbs => double.tryParse(carbsCtrl.text) ?? 0;
  double get fat => double.tryParse(fatCtrl.text) ?? 0;

  void dispose() {
    nameCtrl.dispose();
    amountCtrl.dispose();
    caloriesCtrl.dispose();
    proteinCtrl.dispose();
    carbsCtrl.dispose();
    fatCtrl.dispose();
  }
}

class _MealDraft {
  String icon;
  List<_FoodDraft> foods;
  TimeOfDay? pickedTime;

  final TextEditingController nameCtrl;

  _MealDraft({
    required this.icon,
    required String name,
    required String time,
    required this.foods,
  })  : nameCtrl = TextEditingController(text: name),
        pickedTime = _parseTime(time);

  String get name => nameCtrl.text;

  String get time {
    if (pickedTime == null) return '';
    final h = pickedTime!.hourOfPeriod == 0 ? 12 : pickedTime!.hourOfPeriod;
    final m = pickedTime!.minute.toString().padLeft(2, '0');
    final period = pickedTime!.period == DayPeriod.am ? 'AM' : 'PM';
    return '$h:$m $period';
  }

  static TimeOfDay? _parseTime(String s) {
    if (s.isEmpty) return null;
    try {
      final parts = s.split(':');
      if (parts.length < 2) return null;
      int hour = int.parse(parts[0].trim());
      final rest = parts[1].trim().split(' ');
      int minute = int.parse(rest[0]);
      final isPm = rest.length > 1 && rest[1].toUpperCase() == 'PM';
      if (isPm && hour != 12) hour += 12;
      if (!isPm && hour == 12) hour = 0;
      return TimeOfDay(hour: hour, minute: minute);
    } catch (caught) {
      logIgnoredError(caught, 'coach.coach_set_nutrition_screen');
      return null;
    }
  }

  void dispose() {
    nameCtrl.dispose();
    for (final f in foods) {
      f.dispose();
    }
  }
}
