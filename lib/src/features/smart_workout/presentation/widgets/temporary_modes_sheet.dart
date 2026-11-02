import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../providers/split_setup_provider.dart';
import '../../services/training_conditions.dart';

/// Temporary situations for the app's own plan — sick, travelling, Ramadan
/// (SplitSetupData.sickUntil / travelUntil / ramadanUntil). A row of three
/// buttons under the plan's block card; each opens a short sheet. While one
/// is on, its card on the workout home (TrainingCheckCards) says so and
/// ends it.

/// A home-kit key in words.
String travelKitLabel(String k) => switch (k) {
      'dumbbells' => L.t('dumbbells', 'دمبلز'),
      'bands' => L.t('bands', 'أحبال مطاطية'),
      'kettlebell' => L.t('kettlebell', 'كيتل بل'),
      'barbell' => L.t('barbell', 'بار'),
      'bench' => L.t('bench', 'بنش'),
      'pullup_bar' => L.t('pull-up bar', 'عقلة'),
      _ => k,
    };

class TemporaryModesRow extends ConsumerWidget {
  const TemporaryModesRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(splitSetupDataProvider).value;
    if (setup == null) return const SizedBox.shrink();
    final now = DateTime.now();
    // Ramadan mode only in Ramadan: outside it the button is greyed and
    // says when the next one starts.
    final inRamadan = ramadanAround(now) != null;
    Widget pill(DuoIcon icon, String label, bool on, VoidCallback onTap,
            {bool enabled = true}) =>
        Expanded(
          child: GestureDetector(
            onTap: onTap,
            child: Opacity(
              opacity: enabled ? 1 : 0.45,
              child: Container(
                padding: EdgeInsets.symmetric(vertical: 1.h),
                decoration: BoxDecoration(
                  color: on ? Hp.blueBg : Hp.fill,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AppGlyph(icon,
                        size: 13.sp, color: on ? Hp.blueText : Hp.inkSoft),
                    SizedBox(width: 1.2.w),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: on ? Hp.blueText : Hp.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          L.t('Something different this week?', 'في ظرف مؤقت؟'),
          style: Hp.caption.copyWith(fontWeight: FontWeight.w800),
        ),
        SizedBox(height: 0.8.h),
        Row(
          children: [
            pill(PhosphorIconsDuotone.thermometer, L.t('Sick', 'مريض'), setup.sickOn(now),
                () => _show(context, const _SickSheet())),
            SizedBox(width: 2.w),
            pill(PhosphorIconsDuotone.suitcase, L.t('Travelling', 'مسافر'),
                setup.travelOn(now), () => _show(context, const _TravelSheet())),
            SizedBox(width: 2.w),
            pill(
              PhosphorIconsDuotone.moon,
              L.t('Ramadan', 'رمضان'),
              setup.ramadanOn(now),
              () {
                if (inRamadan) {
                  _show(context, const _RamadanSheet());
                  return;
                }
                final next = nextRamadanStart(now);
                AppSnackbar.show(
                  context,
                  L.t(
                    'Ramadan mode works in Ramadan only — the next one starts around ${next.day}/${next.month}/${next.year}.',
                    'وضع رمضان بيشتغل برمضان بس — رمضان الجاي تقريباً ${next.day}/${next.month}/${next.year}.',
                  ),
                  type: SnackType.info,
                );
              },
              enabled: inRamadan,
            ),
          ],
        ),
      ],
    );
  }

  static Future<void> _show(BuildContext context, Widget sheet) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        useRootNavigator: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => sheet,
      );
}

DateTime _inDays(int n) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day).add(Duration(days: n - 1));
}

Widget _chips<T>({
  required T? selected,
  required Map<T, String> options,
  required ValueChanged<T> onTap,
  bool Function(T)? isOn,
}) {
  return Wrap(
    spacing: 2.w,
    runSpacing: 1.h,
    children: [
      for (final e in options.entries)
        GestureDetector(
          onTap: () => onTap(e.key),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: EdgeInsets.symmetric(horizontal: 3.6.w, vertical: 1.1.h),
            decoration: BoxDecoration(
              color: (isOn?.call(e.key) ?? selected == e.key)
                  ? Hp.orange
                  : Hp.fill,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              e.value,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w800,
                color: (isOn?.call(e.key) ?? selected == e.key)
                    ? Hp.onOrange
                    : Hp.inkSoft,
              ),
            ),
          ),
        ),
    ],
  );
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.title,
    required this.sub,
    required this.children,
    required this.action,
    required this.onSave,
  });

  final String title;
  final String sub;
  final List<Widget> children;
  final String action;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Hp.title),
          SizedBox(height: 0.6.h),
          Text(sub, style: Hp.caption.copyWith(height: 1.5)),
          SizedBox(height: 2.h),
          ...children,
          SizedBox(height: 3.h),
          ElevatedButton(
            onPressed: onSave,
            style: ElevatedButton.styleFrom(
              backgroundColor: Hp.orange,
              disabledBackgroundColor: Hp.line,
              padding: EdgeInsets.symmetric(vertical: 1.8.h),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            child: Text(
              action,
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w900,
                color: onSave == null ? Hp.muted : Hp.onOrange,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SickSheet extends ConsumerStatefulWidget {
  const _SickSheet();

  @override
  ConsumerState<_SickSheet> createState() => _SickSheetState();
}

class _SickSheetState extends ConsumerState<_SickSheet> {
  int? _days;

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: L.t('Sick?', 'مريض؟'),
      sub: L.t(
        'Rest until you are better: no sessions on those days, and the week after comes back lighter (85 % of your weights). Fever, or a cold below the neck (chest, body aches): no training at all.',
        'ارتاح لحد ما تطيب: ما في حصص بهالأيام، والأسبوع اللي بعدها بيرجع أخف (85% من أوزانك). إذا عندك حرارة، أو الرشح تحت الرقبة (صدر، وجع جسم)، لا تتمرّن أبداً.',
      ),
      action: L.t('Rest', 'ارتاح'),
      onSave: _days == null
          ? null
          : () {
              ref.read(splitSetupDataProvider.notifier).setSick(_inDays(_days!));
              Navigator.pop(context);
            },
      children: [
        Text(L.t('For how long?', 'لكم يوم؟'), style: Hp.heading),
        SizedBox(height: 1.h),
        _chips<int>(
          selected: _days,
          options: {
            2: L.t('2 days', 'يومين'),
            3: L.t('3 days', '3 أيام'),
            5: L.t('5 days', '5 أيام'),
            7: L.t('A week', 'أسبوع'),
          },
          onTap: (v) => setState(() => _days = v),
        ),
      ],
    );
  }
}

class _TravelSheet extends ConsumerStatefulWidget {
  const _TravelSheet();

  @override
  ConsumerState<_TravelSheet> createState() => _TravelSheetState();
}

class _TravelSheetState extends ConsumerState<_TravelSheet> {
  int? _days;
  final Set<String> _kit = {};

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: L.t('Travelling?', 'مسافر؟'),
      sub: L.t(
        'Your plan switches to what you have with you — a hotel gym is "gym" only if it has machines; otherwise pick what is there. Back to the gym plan on the day you set.',
        'خطتك بتتحوّل للمتوفّر معك. اختار الأدوات اللي موجودة (ولا إشي = وزن الجسم). بترجع خطة النادي باليوم اللي بتحدده.',
      ),
      action: L.t('Save', 'احفظ'),
      onSave: _days == null
          ? null
          : () {
              ref
                  .read(splitSetupDataProvider.notifier)
                  .setTravel(_inDays(_days!), _kit.toList());
              Navigator.pop(context);
            },
      children: [
        Text(L.t('For how long?', 'لكم يوم؟'), style: Hp.heading),
        SizedBox(height: 1.h),
        _chips<int>(
          selected: _days,
          options: {
            3: L.t('3 days', '3 أيام'),
            7: L.t('A week', 'أسبوع'),
            14: L.t('2 weeks', 'أسبوعين'),
            21: L.t('3 weeks', '3 أسابيع'),
          },
          onTap: (v) => setState(() => _days = v),
        ),
        SizedBox(height: 2.h),
        Text(L.t('What do you have there?', 'شو في معك؟'), style: Hp.heading),
        SizedBox(height: 1.h),
        _chips<String>(
          selected: null,
          isOn: _kit.contains,
          options: {
            for (final k in const [
              'dumbbells', 'bands', 'kettlebell', 'bench', 'pullup_bar',
            ])
              k: travelKitLabel(k),
          },
          onTap: (k) => setState(() {
            if (!_kit.remove(k)) _kit.add(k);
          }),
        ),
      ],
    );
  }
}

class _RamadanSheet extends ConsumerStatefulWidget {
  const _RamadanSheet();

  @override
  ConsumerState<_RamadanSheet> createState() => _RamadanSheetState();
}

class _RamadanSheetState extends ConsumerState<_RamadanSheet> {
  TimeOfDay? _reminder = const TimeOfDay(hour: 21, minute: 30);

  @override
  Widget build(BuildContext context) {
    final r = _reminder;
    // Until the end of this Ramadan (by the calendar, a day of margin).
    final ramadan = ramadanAround(DateTime.now());
    final end = ramadan?.end;
    return _SheetFrame(
      title: L.t('Ramadan mode', 'وضع رمضان'),
      sub: L.t(
        'Shorter sessions (45 min), one exercise fewer and a rep more in reserve, so you keep what you built without draining yourself. Best time: 1½–2 hours after iftar.',
        'حصص أقصر (45 دقيقة)، تمرين أقل وعدّة زيادة بالخزان — بتحافظ على اللي بنيته بدون ما تتعب حالك. أحسن وقت: ساعة ونص لساعتين بعد الإفطار.',
      ),
      action: L.t('Start Ramadan mode', 'شغّل وضع رمضان'),
      onSave: end == null
          ? null
          : () {
              ref
                  .read(splitSetupDataProvider.notifier)
                  .setRamadan(end, reminder: _reminder);
              Navigator.pop(context);
            },
      children: [
        if (end != null)
          Text(
            L.t('Until the end of Ramadan (around ${end.day}/${end.month}), then back to normal by itself.',
                'لآخر رمضان (تقريباً ${end.day}/${end.month})، وبعدها بترجع خطتك عادي لحالها.'),
            style: Hp.body.copyWith(fontWeight: FontWeight.w700),
          ),
        SizedBox(height: 2.h),
        Text(L.t('Workout reminder', 'تذكير التمرين'), style: Hp.heading),
        SizedBox(height: 1.h),
        _chips<int>(
          selected: r == null ? 0 : 1,
          options: {
            1: r == null
                ? L.t('After iftar', 'بعد الإفطار')
                : L.t('At ${r.format(context)}', 'الساعة ${r.format(context)}'),
            0: L.t('No change', 'بدون تغيير'),
          },
          onTap: (v) async {
            if (v == 0) {
              setState(() => _reminder = null);
              return;
            }
            final picked = await showTimePicker(
              context: context,
              initialTime: _reminder ?? const TimeOfDay(hour: 21, minute: 30),
            );
            if (picked != null && mounted) setState(() => _reminder = picked);
          },
        ),
        SizedBox(height: 0.8.h),
        Text(
          L.t('When Ramadan mode ends, the reminder goes back to its old time.',
              'لما يخلص وضع رمضان، التذكير بيرجع لوقته القديم.'),
          style: Hp.caption,
        ),
      ],
    );
  }
}
