import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../design/nexus_athletic.dart';
import '../providers/shared_preferences_provider.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Training weights in kilograms OR pounds.
//
// The rule: everything is STORED in kilograms, always. Pounds are only how
// a weight is shown and typed. So sessions, history, records, the coach's
// plans, suggestions and reports keep working on the numbers they always
// had, and someone can switch units at any time without anything in their
// history changing.
//
//   typed 100 lb  → saved 45.36 kg → shown again as 100 lb
//
// The choice is per device (shared preferences), and the same switch is in
// the account settings and on the workout screens.
// ─────────────────────────────────────────────────────────────────────────────

enum WeightUnit { kg, lb }

/// The chosen unit, readable where there is no `ref` (model getters such as
/// a spot request's one-line summary). Kept in step by [WeightUnitNotifier].
WeightUnit currentWeightUnit = WeightUnit.kg;

/// Exact, by definition.
const double kKgPerLb = 0.45359237;

final weightUnitProvider = NotifierProvider<WeightUnitNotifier, WeightUnit>(
  WeightUnitNotifier.new,
);

class WeightUnitNotifier extends Notifier<WeightUnit> {
  static const _key = 'weight_unit';

  @override
  WeightUnit build() {
    final saved = ref.read(sharedPreferencesProvider).getString(_key);
    return currentWeightUnit = saved == 'lb' ? WeightUnit.lb : WeightUnit.kg;
  }

  Future<void> set(WeightUnit u) async {
    state = currentWeightUnit = u;
    await ref.read(sharedPreferencesProvider).setString(_key, u.name);
  }
}

extension WeightUnitX on WeightUnit {
  /// "kg" / "lb" — Latin, like the numbers beside it.
  String get label => this == WeightUnit.kg ? 'kg' : 'lb';

  /// For a sentence: "كغ" / "باوند".
  String get word => this == WeightUnit.kg ? L.t('kg', 'كغ') : L.t('lb', 'باوند');

  /// Kilograms → this unit.
  double fromKg(double kg) => this == WeightUnit.kg ? kg : kg / kKgPerLb;

  /// This unit → kilograms (what is saved).
  double toKg(double v) => this == WeightUnit.kg ? v : v * kKgPerLb;

  /// A stored kilogram value as text in this unit, for a field or a label:
  /// whole numbers stay whole ("80"), otherwise one decimal ("176.4").
  String show(double kg) => trimNum(fromKg(kg));

  /// "80 kg" / "176.4 lb".
  String withUnit(double kg) => '${show(kg)} $label';

  /// What a field in this unit holds, as kilograms to save. Empty or
  /// unreadable → 0.
  double parseToKg(String text) {
    final v = double.tryParse(text.trim().replaceAll(',', '.')) ?? 0;
    return toKg(v);
  }

  /// Saved kilograms, rounded so a pound value round-trips cleanly
  /// (100 lb → 45.36 kg → 100.0 lb).
  String kgForStorage(String typed) {
    final kg = parseToKg(typed);
    return trimNum(kg, decimals: 2);
  }

  /// The usual small plate/step in this unit, in kilograms: 2.5 kg or 5 lb.
  double get stepKg => this == WeightUnit.kg ? 2.5 : 5 * kKgPerLb;

  /// The next step up for a given piece of equipment, in kilograms: a
  /// machine or cable stack moves 5 kg / 10 lb, a dumbbell 2 kg / 5 lb (per
  /// hand), a bar 2.5 kg / 5 lb.
  double stepKgFor(String equipment) {
    final eq = equipment.trim().toLowerCase();
    if (eq == 'machine' || eq == 'cable' || eq == 'smith machine') {
      return this == WeightUnit.kg ? 5 : 10 * kKgPerLb;
    }
    if (eq == 'dumbbell' || eq == 'kettle bells') {
      return this == WeightUnit.kg ? 2 : 5 * kKgPerLb;
    }
    return stepKg;
  }
}

/// 80.0 → "80", 82.5 → "82.5", 176.37 → "176.4".
String trimNum(double v, {int decimals = 1}) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  final s = v.toStringAsFixed(decimals);
  return s.contains('.') ? s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '') : s;
}

/// Rewrites a field's text from one unit to the other — used when the
/// switch is flipped mid-workout, so what is already typed stays the same
/// weight.
void convertField(TextEditingController c, WeightUnit from, WeightUnit to) {
  if (from == to) return;
  final v = double.tryParse(c.text.trim().replaceAll(',', '.'));
  if (v == null || v == 0) return;
  c.text = to.show(from.toKg(v));
}

/// The small kg | lb switch shown on workout screens and in settings.
class WeightUnitToggle extends ConsumerWidget {
  const WeightUnitToggle({super.key, this.onChanged});

  /// Called with (old, new) before the provider changes — screens holding
  /// typed values use it to convert them.
  final void Function(WeightUnit from, WeightUnit to)? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unit = ref.watch(weightUnitProvider);
    Widget seg(WeightUnit u) {
      final sel = unit == u;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: sel
            ? null
            : () {
                onChanged?.call(unit, u);
                ref.read(weightUnitProvider.notifier).set(u);
              },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.6.h),
          decoration: BoxDecoration(
            color: sel ? Ax.ink : Colors.transparent,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            u.label,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w800,
              color: sel ? Colors.white : Ax.muted,
            ),
          ),
        ),
      );
    }

    return Directionality(
      // kg on the left, lb on the right, in both languages.
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Ax.fill,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [seg(WeightUnit.kg), seg(WeightUnit.lb)],
        ),
      ),
    );
  }
}

/// Rewrites every "80 كغ" / "80 كغم" / "80 kg" inside a sentence into the
/// chosen unit — for text written on the server in kilograms (plan
/// suggestions, spot request notifications). Kilograms: unchanged.
String convertKgText(String text, WeightUnit u) {
  if (u == WeightUnit.kg || text.isEmpty) return text;
  return text.replaceAllMapped(
    RegExp(r'(\d+(?:[.,]\d+)?)\s*(كغم|كغ|kg)(?![a-zA-Z])'),
    (m) {
      final v = double.tryParse(m.group(1)!.replaceAll(',', '.')) ?? 0;
      final ar = m.group(2) != 'kg';
      return '${u.show(v)} ${ar ? 'باوند' : 'lb'}';
    },
  );
}
