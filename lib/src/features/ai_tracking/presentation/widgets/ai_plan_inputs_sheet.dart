import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../services/ai_model_plan.dart';

/// Asks only for what NEXUS's model needs and the app doesn't have.
/// Returns the answers, or null when the player closes it.
Future<AiPlanAnswers?> showAiPlanInputsSheet(
  BuildContext context,
  List<AiPlanAsk> asks,
) {
  return showModalBottomSheet<AiPlanAnswers>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Hp.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
    ),
    builder: (_) => _AiPlanInputsSheet(asks: asks),
  );
}

class _AiPlanInputsSheet extends StatefulWidget {
  const _AiPlanInputsSheet({required this.asks});
  final List<AiPlanAsk> asks;

  @override
  State<_AiPlanInputsSheet> createState() => _AiPlanInputsSheetState();
}

class _AiPlanInputsSheetState extends State<_AiPlanInputsSheet> {
  String _level = '';
  int _days = 0;
  String _goal = '';
  String _gender = '';
  final _age = TextEditingController();
  final _weight = TextEditingController();

  @override
  void dispose() {
    _age.dispose();
    _weight.dispose();
    super.dispose();
  }

  bool _has(AiPlanAsk a) => widget.asks.contains(a);

  int get _ageValue => int.tryParse(_age.text.trim()) ?? 0;
  double get _weightValue =>
      double.tryParse(_weight.text.trim().replaceAll(',', '.')) ?? 0;

  bool get _complete =>
      (!_has(AiPlanAsk.level) || _level.isNotEmpty) &&
      (!_has(AiPlanAsk.days) || _days > 0) &&
      (!_has(AiPlanAsk.goal) || _goal.isNotEmpty) &&
      (!_has(AiPlanAsk.gender) || _gender.isNotEmpty) &&
      (!_has(AiPlanAsk.age) || (_ageValue >= 12 && _ageValue <= 90)) &&
      (!_has(AiPlanAsk.weight) || (_weightValue >= 30 && _weightValue <= 250));

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 3.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 0.5.h,
                decoration: BoxDecoration(
                  color: Hp.line,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            SizedBox(height: 2.h),
            Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: Hp.orangeBg,
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                  alignment: Alignment.center,
                  child: AppGlyph(PhosphorIconsDuotone.sparkle,
                      size: 17.sp, color: Hp.orange),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Text(
                    L.t('A few things first', 'كم سؤال قبل الخطة'),
                    style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.ink,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.h),
            Text(
              L.t(
                "NEXUS's model builds your week from these. They stay on this page and don't change your plan.",
                'موديل NEXUS بيبني أسبوعك منهم. بيضلّوا بهاي الصفحة وما بيغيّروا خطتك.',
              ),
              style: TextStyle(
                fontSize: 12.5.sp,
                color: Hp.muted,
                height: 1.45,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (_has(AiPlanAsk.level)) ...[
              _label(L.t('Your level', 'مستواك')),
              _choices<String>(
                value: _level,
                options: [
                  ('beginner', L.t('Beginner', 'مبتدئ')),
                  ('intermediate', L.t('Intermediate', 'متوسط')),
                  ('advanced', L.t('Advanced', 'متقدم')),
                ],
                onPick: (v) => setState(() => _level = v),
              ),
            ],
            if (_has(AiPlanAsk.days)) ...[
              _label(L.t('Days a week', 'كم يوم بالأسبوع')),
              _choices<int>(
                value: _days,
                options: [for (var d = 2; d <= 6; d++) (d, '$d')],
                onPick: (v) => setState(() => _days = v),
              ),
            ],
            if (_has(AiPlanAsk.goal)) ...[
              _label(L.t('Your goal', 'هدفك')),
              _choices<String>(
                value: _goal,
                options: [
                  ('muscle_gain', L.t('Build muscle', 'بناء عضل')),
                  ('fat_loss', L.t('Lose fat', 'تنزيل دهون')),
                  ('recomp', L.t('Get fit', 'لياقة وشد')),
                  ('strength', L.t('Strength', 'قوة')),
                ],
                onPick: (v) => setState(() => _goal = v),
              ),
            ],
            if (_has(AiPlanAsk.gender)) ...[
              _label(L.t('Sex', 'الجنس')),
              _choices<String>(
                value: _gender,
                options: [
                  ('male', L.t('Male', 'ذكر')),
                  ('female', L.t('Female', 'أنثى')),
                ],
                onPick: (v) => setState(() => _gender = v),
              ),
            ],
            if (_has(AiPlanAsk.age) || _has(AiPlanAsk.weight))
              Row(
                children: [
                  if (_has(AiPlanAsk.age))
                    Expanded(
                      child: _numberField(
                        L.t('Age', 'العمر'),
                        _age,
                        L.t('years', 'سنة'),
                      ),
                    ),
                  if (_has(AiPlanAsk.age) && _has(AiPlanAsk.weight))
                    SizedBox(width: 3.w),
                  if (_has(AiPlanAsk.weight))
                    Expanded(
                      child: _numberField(
                        L.t('Weight', 'الوزن'),
                        _weight,
                        L.t('kg', 'كغ'),
                        decimal: true,
                      ),
                    ),
                ],
              ),
            SizedBox(height: 3.h),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _complete
                    ? () => Navigator.of(context).pop(AiPlanAnswers(
                          level: _level,
                          days: _days,
                          goal: _goal,
                          gender: _gender,
                          age: _ageValue,
                          weight: _weightValue,
                        ))
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Hp.orange,
                  foregroundColor: Hp.onOrange,
                  disabledBackgroundColor: Hp.fill,
                  disabledForegroundColor: Hp.faint,
                  elevation: 0,
                  padding: EdgeInsets.symmetric(vertical: 1.7.h),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99)),
                ),
                icon: const AppGlyph(PhosphorIconsDuotone.sparkle, size: 18),
                label: Text(
                  'ai_generate_plan'.tr(context),
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
        padding: EdgeInsets.only(top: 2.4.h, bottom: 1.h),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13.5.sp,
            fontWeight: FontWeight.w800,
            color: Hp.ink,
          ),
        ),
      );

  Widget _choices<T>({
    required T value,
    required List<(T, String)> options,
    required ValueChanged<T> onPick,
  }) {
    return Wrap(
      spacing: 2.w,
      runSpacing: 1.h,
      children: [
        for (final (v, label) in options)
          GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              onPick(v);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.1.h),
              decoration: BoxDecoration(
                color: v == value ? Hp.orange : Hp.fill,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: v == value ? Hp.onOrange : Hp.inkSoft,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _numberField(
    String label,
    TextEditingController controller,
    String unit, {
    bool decimal = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(label),
        TextField(
          controller: controller,
          onChanged: (_) => setState(() {}),
          keyboardType: TextInputType.numberWithOptions(decimal: decimal),
          inputFormatters: [
            FilteringTextInputFormatter.allow(
                RegExp(decimal ? r'[0-9.,]' : r'[0-9]')),
            LengthLimitingTextInputFormatter(5),
          ],
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w800,
            color: Hp.ink,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: Hp.fill,
            suffixText: unit,
            suffixStyle: TextStyle(
              fontSize: 12.sp,
              color: Hp.muted,
              fontWeight: FontWeight.w700,
            ),
            contentPadding:
                EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.5.w),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ],
    );
  }
}
