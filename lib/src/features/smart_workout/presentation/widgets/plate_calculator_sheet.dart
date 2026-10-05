import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/units/weight_unit.dart';

/// Works in the lifter's unit: kilograms with 20/15/10 kg bars and 2.5 kg
/// steps, or pounds with 45/35/25 lb bars and 5 lb steps. Pure arithmetic,
/// nothing saved.
class PlateCalculatorSheet extends ConsumerStatefulWidget {
  const PlateCalculatorSheet({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const PlateCalculatorSheet(),
    );
  }

  @override
  ConsumerState<PlateCalculatorSheet> createState() => _PlateCalculatorSheetState();
}

class _PlateCalculatorSheetState extends ConsumerState<PlateCalculatorSheet> {
  double targetWeight = 100.0;
  double barWeight = 20.0;
  WeightUnit? _unitShown;

  static const _bars = {
    WeightUnit.kg: [20.0, 15.0, 10.0],
    WeightUnit.lb: [45.0, 35.0, 25.0],
  };

  static String _kg(double v) =>
      v % 1 == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    // Basic calculation
    final unit = ref.watch(weightUnitProvider);
    // First open, or the unit was flipped: start from that unit's usual
    // numbers (100 kg on a 20 kg bar / 225 lb on a 45 lb bar).
    if (_unitShown != unit) {
      _unitShown = unit;
      targetWeight = unit == WeightUnit.kg ? 100.0 : 225.0;
      barWeight = _bars[unit]!.first;
    }
    final step = unit == WeightUnit.kg ? 2.5 : 5.0;

    double plateWeight = (targetWeight - barWeight) / 2;
    if (plateWeight < 0) plateWeight = 0;

    final kgLabel = unit.word;

    return Container(
      decoration: BoxDecoration(
        color: Ax.ground,
        borderRadius: BorderRadius.vertical(top: Radius.circular(7.w)),
      ),
      padding: EdgeInsetsDirectional.only(
        start: 5.w,
        end: 5.w,
        top: 1.4.h,
        bottom: MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            2.h,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 11.w,
            height: 5,
            decoration: BoxDecoration(
              color: Ax.line,
              borderRadius: BorderRadius.circular(5),
            ),
          ),
          SizedBox(height: 2.2.h),

          // ── Title ───────────────────────────────────────────────────────
          Row(
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(
                  color: Ax.orangeBg,
                  borderRadius: BorderRadius.circular(3.5.w),
                ),
                child: Icon(
                  Icons.fitness_center_rounded,
                  color: Ax.orangeText,
                  size: 17.sp,
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'plate_calculator'.tr(context),
                            style: TextStyle(
                              fontSize: 18.sp,
                              fontWeight: FontWeight.w900,
                              color: Ax.ink,
                            ),
                          ),
                        ),
                        const WeightUnitToggle(),
                      ],
                    ),
                    Text(
                      'target_weight_includes_bar'.tr(context),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w500,
                        color: Ax.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 2.4.h),

          // ── The answer, first ───────────────────────────────────────────
          // It is what the sheet is opened for, so it leads — on the navy
          // hero surface, as big as the number on a plate.
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(vertical: 2.4.h, horizontal: 4.w),
            decoration: BoxDecoration(
              color: Ax.hero,
              borderRadius: BorderRadius.circular(6.w),
              boxShadow: Ax.heroShadow,
            ),
            child: Column(
              children: [
                Text(
                  'load_per_side'.tr(context),
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.onHeroMuted,
                  ),
                ),
                SizedBox(height: 0.8.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      _kg(plateWeight),
                      style: TextStyle(
                        fontSize: 40.sp,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        height: 1,
                        letterSpacing: -1,
                      ),
                    ),
                    SizedBox(width: 2.w),
                    Text(
                      kgLabel,
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w800,
                        color: Ax.orange,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 1.2.h),
                // How the total is made up, so the number can be checked
                // at a glance: bar + one side + the other.
                Text(
                  '⁦${_kg(barWeight)} + ${_kg(plateWeight)} × 2 = ${_kg(barWeight + plateWeight * 2)}⁩ $kgLabel',
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.onHeroMuted,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 2.h),

          // ── Target weight ───────────────────────────────────────────────
          Container(
            padding: EdgeInsets.all(4.w),
            decoration: Ax.card,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    L.t('Target weight (${unit.label})', 'الوزن المطلوب (${unit.word})'),
                    style: TextStyle(
                      fontSize: 14.5.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.ink,
                    ),
                  ),
                ),
                _stepButton(
                  Icons.remove_rounded,
                  () => setState(() => targetWeight = (targetWeight - step).clamp(0, 2000).toDouble()),
                ),
                SizedBox(
                  width: 20.w,
                  child: Text(
                    _kg(targetWeight),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.ink,
                    ),
                  ),
                ),
                _stepButton(
                  Icons.add_rounded,
                  () => setState(() => targetWeight += step),
                  primary: true,
                ),
              ],
            ),
          ),
          SizedBox(height: 1.4.h),

          // ── Bar weight ──────────────────────────────────────────────────
          // Three fixed choices, so three buttons you can see at once rather
          // than a dropdown that hides two of them.
          Container(
            padding: EdgeInsets.all(4.w),
            decoration: Ax.card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  L.t('Bar weight (${unit.label})', 'وزن البار (${unit.word})'),
                  style: TextStyle(
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.ink,
                  ),
                ),
                SizedBox(height: 1.2.h),
                Container(
                  padding: EdgeInsets.all(1.w),
                  decoration: BoxDecoration(
                    color: Ax.fill,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    children: [
                      for (final w in _bars[unit]!)
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(() => barWeight = w),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: EdgeInsets.symmetric(vertical: 1.1.h),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: barWeight == w
                                    ? Colors.white
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(99),
                                boxShadow: barWeight == w
                                    ? Ax.cardShadow
                                    : const [],
                              ),
                              child: Text(
                                '${_kg(w)} $kgLabel',
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w900,
                                  color: barWeight == w ? Ax.ink : Ax.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 2.4.h),

          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(vertical: 2.h),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Ax.orange,
                borderRadius: BorderRadius.circular(99),
                boxShadow: Ax.orangeShadow,
              ),
              child: Text(
                'done'.tr(context),
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w900,
                  // Navy: white on this orange is 2.8:1.
                  color: Ax.onOrange,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepButton(IconData icon, VoidCallback onTap, {bool primary = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: BoxDecoration(
          color: primary ? Ax.orange : Ax.fill,
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon,
          size: 18.sp,
          color: primary ? Ax.onOrange : Ax.ink,
        ),
      ),
    );
  }
}
