import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import '../../core/widgets/app_snackbar.dart';
import '../attendance/presence_tracker.dart';
import '../auth/data/auth_repository.dart';
import 'attendance_history_screen.dart';
import 'attendance_widgets.dart';
import 'coach_attendance_data.dart';

/// The coach's «دوامي اليوم» card. No buttons to check in or out: arrival
/// and leaving are recorded from the gym's location. The card shows today's
/// hours, where the server has the coach now, and today's periods; asks for
/// the location permission when it is missing; and opens the full record.
///
/// It also takes a reading whenever the coach opens or returns to the app,
/// which starts the background following around the shift.
class CoachAttendanceCard extends ConsumerStatefulWidget {
  const CoachAttendanceCard({super.key});

  @override
  ConsumerState<CoachAttendanceCard> createState() =>
      _CoachAttendanceCardState();
}

class _CoachAttendanceCardState extends ConsumerState<CoachAttendanceCard>
    with WidgetsBindingObserver {
  LocationPermission? _perm;
  bool _serviceOn = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final p = await Geolocator.checkPermission();
    final on = await Geolocator.isLocationServiceEnabled();
    if (mounted) {
      setState(() {
        _perm = p;
        _serviceOn = on;
      });
    }
    final me = ref.read(currentUserModelProvider).asData?.value;
    if (me == null) return;
    unawaited(
      PresenceTracker.sighting(uid: me.uid, gymId: me.gymId, role: me.role),
    );
  }

  Future<void> _enable() async {
    final ok = await PresenceTracker.requestAlwaysForCoach();
    if (!mounted) return;
    if (!ok && _perm == LocationPermission.deniedForever) {
      await Geolocator.openAppSettings();
    }
    await _refresh();
    if (!mounted) return;
    AppSnackbar.auto(
      context,
      ok
          ? L.t(
              'Done — your shift is recorded automatically.',
              'تمام — دوامك رح ينسجّل لحاله.',
            )
          : L.t(
              'Location is needed to record your shift.',
              'لازم الموقع عشان ينسجّل دوامك.',
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = me?.gymId ?? '';
    if (me == null ||
        gymId.isEmpty ||
        (me.role ?? '').toLowerCase() != 'coach') {
      return const SizedBox.shrink();
    }
    final k = (gymId: gymId, uid: me.uid);
    final schedule =
        ref.watch(coachScheduleProvider(k)).asData?.value ??
        WeeklySchedule.empty;
    final presence = ref.watch(myPresenceProvider(k)).asData?.value;
    final today = dayKey(DateTime.now());
    final days =
        ref
            .watch(
              userAttendanceRangeProvider((
                gymId: gymId,
                uid: me.uid,
                from: today,
                to: today,
              )),
            )
            .asData
            ?.value ??
        const <AttendanceDay>[];
    final day = days.isEmpty ? null : days.first;
    final periods = schedule.on(DateTime.now().weekday);
    final (phaseText, phaseColor) = phaseLabel(presence?.phase ?? 'Outside');

    final granted =
        _perm == LocationPermission.always ||
        (_perm == LocationPermission.whileInUse && !Platform.isIOS);
    final needsAsk = _perm != null && (!granted || !_serviceOn);

    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10.w,
                height: 10.w,
                decoration: BoxDecoration(
                  color: Hp.blueBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const AppGlyph(
                  PhosphorIconsDuotone.clockUser,
                  color: Hp.blueText,
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      L.t('My shift today', 'دوامي اليوم'),
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      periods.isNotEmpty
                          ? periods.map((p) => p.label).join(' · ')
                          : schedule.isEmpty
                          ? L.t(
                              'No hours set by the gym yet',
                              'الإدارة لسا ما حدّدت ساعات دوامك',
                            )
                          : L.t('Day off', 'يوم عطلة'),
                      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                    ),
                  ],
                ),
              ),
              AttendanceChip(phaseText, phaseColor),
            ],
          ),
          if (day != null && day.periods.isNotEmpty) ...[
            SizedBox(height: 1.h),
            Text(
              [
                L.t(
                  'In ${formatMs(day.periods.first.start)}',
                  'دخلت ${formatMs(day.periods.first.start)}',
                ),
                if (day.lateMin > 0)
                  L.t('${day.lateMin} min late', 'متأخر ${day.lateMin} د'),
                L.t(
                  'present ${formatMinutes(day.presenceMin)}',
                  'وجودك ${formatMinutes(day.presenceMin)}',
                ),
              ].join(' · '),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
                color: day.lateMin > 0 ? Hp.warn : Hp.goodText,
              ),
            ),
          ],
          if (presence?.phase == 'EntryPending') ...[
            SizedBox(height: 0.6.h),
            Text(
              L.t(
                'Arrival is confirmed after a few minutes inside the gym.',
                'وصولك بيتأكّد بعد دقايق وإنت جوّا النادي.',
              ),
              style: TextStyle(fontSize: 11.5.sp, color: Hp.muted),
            ),
          ],
          if (presence?.phase == 'ExitPending') ...[
            SizedBox(height: 0.6.h),
            Text(
              L.t(
                'You stepped out. If you come back soon it stays the same shift.',
                'طلعت من النادي. إذا رجعت خلال فترة السماح بيضل نفس الدوام.',
              ),
              style: TextStyle(fontSize: 11.5.sp, color: Hp.warn),
            ),
          ],
          if (needsAsk) ...[
            SizedBox(height: 1.2.h),
            Text(
              !_serviceOn
                  ? L.t(
                      'Location is off on your phone — your shift cannot be recorded.',
                      'الموقع مطفي بجوالك — دوامك ما رح ينسجّل.',
                    )
                  : Platform.isIOS
                  ? L.t(
                      'Allow location "Always" for background shift tracking while the system permits. '
                          'Location fixes verify attendance and are buffered temporarily offline.',
                      'اسمح بالموقع «دائماً» لمتابعة الدوام بالخلفية طالما النظام بيسمح. '
                          'قراءات الموقع بتنبعت للتحقق من الحضور وبتنحفظ مؤقتاً بدون إنترنت.',
                    )
                  : L.t(
                      'Allow location so your shift is recorded automatically. '
                          'Location fixes verify attendance and are buffered temporarily offline.',
                      'اسمح بالموقع عشان دوامك ينسجّل تلقائياً. قراءات الموقع بتنبعت للتحقق من الحضور وبتنحفظ مؤقتاً بدون إنترنت.',
                    ),
              style: TextStyle(fontSize: 12.sp, color: Hp.danger),
            ),
            SizedBox(height: 0.8.h),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _serviceOn
                    ? _enable
                    : Geolocator.openLocationSettings,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Hp.orange,
                  foregroundColor: Hp.onOrange,
                  elevation: 0,
                  padding: EdgeInsets.symmetric(vertical: 1.2.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                ),
                child: Text(
                  _serviceOn
                      ? L.t('Allow location', 'اسمح بالموقع')
                      : L.t('Turn on location', 'شغّل الموقع'),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ],
          SizedBox(height: 0.6.h),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AttendanceHistoryScreen(
                    gymId: gymId,
                    uid: me.uid,
                    name: me.firstName ?? '',
                  ),
                ),
              ),
              child: Text(L.t('My attendance record', 'سجل دوامي')),
            ),
          ),
        ],
      ),
    );
  }
}
