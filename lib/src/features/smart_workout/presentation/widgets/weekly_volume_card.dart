import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/design/home_palette.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/weekly_volume_provider.dart';

/// "Sets this week, per muscle": what's done since Saturday against what the
/// plan has, on a bar that marks the useful weekly range for the player's
/// level. The first few muscles show; tap the header (or «كل العضلات») for
/// all of them and what the shaded band means.
class WeeklyVolumeCard extends ConsumerStatefulWidget {
  const WeeklyVolumeCard({super.key});

  @override
  ConsumerState<WeeklyVolumeCard> createState() => _WeeklyVolumeCardState();
}

class _WeeklyVolumeCardState extends ConsumerState<WeeklyVolumeCard> {
  bool _open = false;

  static String _name(String mg) => switch (mg) {
        'Chest' => L.t('Chest', 'صدر'),
        'Back' => L.t('Back', 'ظهر'),
        'Legs' => L.t('Legs', 'رجل'),
        'Shoulders' => L.t('Shoulders', 'كتف'),
        'Biceps' => L.t('Biceps', 'باي'),
        'Triceps' => L.t('Triceps', 'تراي'),
        'Abs' => L.t('Abs', 'بطن'),
        'Traps' => L.t('Traps', 'ترابيس'),
        'Forearms' => L.t('Forearms', 'ساعد'),
        _ => mg,
      };

  @override
  Widget build(BuildContext context) {
    final rows = ref.watch(weeklyVolumeProvider);
    if (rows.isEmpty) return const SizedBox.shrink();
    final level =
        ref.watch(splitSetupDataProvider).value?.experienceLevel ?? '';
    final range = weeklySetRange(level);
    final totalDone = rows.fold<int>(0, (a, r) => a + r.done);
    final totalPlanned = rows.fold<int>(0, (a, r) => a + r.planned);
    // Closed, the first four still show — the bars are the point, a closed
    // card with only a total hid them behind a tap nobody made.
    const peek = 4;
    final shown = _open ? rows : rows.take(peek).toList();
    final more = rows.length > peek;
    // The bar's full width: a little past the top of the range, or past the
    // biggest number shown.
    var scale = range.high + 4;
    for (final r in rows) {
      if (r.planned > scale) scale = r.planned;
      if (r.done > scale) scale = r.done;
    }

    return Container(
      margin: EdgeInsets.fromLTRB(4.4.w, 0, 4.4.w, 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.5.w),
        border: Border.all(color: Hp.line),
        boxShadow: Hp.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _open = !_open),
            child: Row(
              children: [
                AppIcon(AppIcons.weeklyVolume, size: 22.sp, tintable: false),
                SizedBox(width: 2.4.w),
                Expanded(
                  child: Text(
                    L.t('Sets this week, per muscle', 'جولاتك هالأسبوع لكل عضلة'),
                    style: TextStyle(
                      fontSize: 14.5.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.ink,
                    ),
                  ),
                ),
                Text(
                  totalPlanned > 0
                      ? '$totalDone / $totalPlanned'
                      : '$totalDone',
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.muted,
                  ),
                ),
                SizedBox(width: 1.w),
                AppGlyph(
                  _open
                      ? PhosphorIconsDuotone.caretUp
                      : PhosphorIconsDuotone.caretDown,
                  color: Hp.faint,
                  size: 18.sp,
                ),
              ],
            ),
          ),
          if (_open) ...[
            SizedBox(height: 1.2.h),
            Text(
              L.t(
                'The useful range for your level is ${range.low}–${range.high} sets a week for each muscle (the shaded band).',
                'النطاق المفيد لمستواك ${range.low}–${range.high} جولة بالأسبوع لكل عضلة (الجزء المظلّل).',
              ),
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
                color: Hp.muted,
                height: 1.4,
              ),
            ),
            // The helper muscles: an estimate, apart from the direct sets.
            if (rows.any((r) => r.indirect > 0)) ...[
              SizedBox(height: 0.8.h),
              Text(
                L.t(
                  'Also helped (an estimate, not counted above): ${[for (final r in rows) if (r.indirect > 0) '${_name(r.muscle)} +${r.indirect}'].join(' · ')}. Sets where the muscle assisted another; they don\'t change your plan.',
                  'ساعدت كمان (رقم تقديري، مش محسوب فوق): ${[for (final r in rows) if (r.indirect > 0) '${_name(r.muscle)} +${r.indirect}'].join(' · ')}. جولات اشتغلت فيها العضلة كمساعدة لعضلة تانية، وما بتغيّر خطتك.',
                ),
                style: TextStyle(
                  fontSize: 11.5.sp,
                  fontWeight: FontWeight.w600,
                  color: Hp.faint,
                  height: 1.4,
                ),
              ),
            ],
          ],
          SizedBox(height: 1.4.h),
          ...[
            for (final r in shown)
              Padding(
                padding: EdgeInsets.only(bottom: 1.1.h),
                child: Row(
                  children: [
                    SizedBox(
                      width: 15.w,
                      child: Text(
                        _name(r.muscle),
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.inkSoft,
                        ),
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, c) {
                          final w = c.maxWidth;
                          double at(int v) => w * (v / scale).clamp(0.0, 1.0);
                          // Bars run from the start edge (right in Arabic).
                          return SizedBox(
                            height: 1.2.h,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: Hp.fill,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                  ),
                                ),
                                // The useful range.
                                PositionedDirectional(
                                  start: at(range.low),
                                  width: at(range.high) - at(range.low),
                                  top: 0,
                                  bottom: 0,
                                  child: Container(
                                    color: Hp.goodBg,
                                  ),
                                ),
                                // Planned for the week.
                                if (r.planned > 0)
                                  PositionedDirectional(
                                    start: 0,
                                    width: at(r.planned),
                                    top: 0,
                                    bottom: 0,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: Hp.faint,
                                        ),
                                        borderRadius:
                                            BorderRadius.circular(99),
                                      ),
                                    ),
                                  ),
                                // Done so far.
                                PositionedDirectional(
                                  start: 0,
                                  width: at(r.done),
                                  top: 0,
                                  bottom: 0,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: Hp.orange,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    SizedBox(width: 2.w),
                    SizedBox(
                      width: 13.w,
                      child: Text(
                        r.planned > 0 ? '${r.done}/${r.planned}' : '${r.done}',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w800,
                          // The plan itself outside the range → amber.
                          color: r.planned > 0 &&
                                  (r.planned < range.low ||
                                      r.planned > range.high)
                              ? Hp.warn
                              : Hp.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (more)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: EdgeInsets.only(top: 0.4.h),
                child: Center(
                  child: Text(
                    _open
                        ? L.t('Show less', 'أقل')
                        : L.t('All muscles (${rows.length})',
                            'كل العضلات (${rows.length})'),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.blueText,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
