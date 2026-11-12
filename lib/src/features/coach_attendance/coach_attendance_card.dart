import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import '../../core/utils/report_error.dart';
import '../../core/widgets/app_snackbar.dart';
import '../auth/data/auth_repository.dart';
import 'coach_attendance_data.dart';

/// The coach's «دوامي اليوم» card: today's shift, and one button to check in
/// (only inside the gym) or out. Coaches only.
class CoachAttendanceCard extends ConsumerStatefulWidget {
  const CoachAttendanceCard({super.key});

  @override
  ConsumerState<CoachAttendanceCard> createState() => _CoachAttendanceCardState();
}

class _CoachAttendanceCardState extends ConsumerState<CoachAttendanceCard> {
  bool _busy = false;

  Future<void> _run(Future<CoachAttendanceResult> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await action();
      if (!mounted) return;
      AppSnackbar.auto(context, r.message);
    } catch (e, st) {
      reportSilentError(e, st, 'coachAttendance');
      if (!mounted) return;
      AppSnackbar.auto(
        context,
        L.t('Could not save your attendance. Check your connection and try again.',
            'ما قدرنا نسجّل الدوام. تأكد من النت وجرّب كمان مرة.'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = me?.gymId ?? '';
    if (me == null || gymId.isEmpty || (me.role ?? '').toLowerCase() != 'coach') {
      return const SizedBox.shrink();
    }
    final key = (gymId: gymId, coachUid: me.uid);
    final shift = ref.watch(coachShiftProvider(key)).asData?.value;
    final recAsync = ref.watch(myCoachAttendanceTodayProvider(key));
    final rec = recAsync.asData?.value;
    final now = DateTime.now();
    final todayShift = shift != null && shift.worksOn(now) ? shift : null;
    final name = '${me.firstName ?? ''} ${me.lastName ?? ''}'.trim();
    final service = ref.read(coachAttendanceServiceProvider);

    final String status;
    final Color statusColor;
    if (rec == null) {
      status = shift != null && todayShift == null
          ? L.t('Day off today', 'اليوم مش يوم دوامك')
          : L.t('Not checked in yet', 'لسا ما سجّلت حضور');
      statusColor = Hp.muted;
    } else if (!rec.checkedOut) {
      final late = rec.lateMinutes();
      status = L.t('In since ${formatDateTimeClock(rec.checkInAt ?? now)}',
              'حاضر من الساعة ${formatDateTimeClock(rec.checkInAt ?? now)}') +
          (late > 0 ? L.t(' · $late min late', ' · متأخر $late د') : '');
      statusColor = late > 0 ? Hp.warn : Hp.goodText;
    } else {
      status = L.t(
        'Done · ${formatDuration(rec.worked())}',
        'خلّصت دوامك · ${formatDuration(rec.worked())}',
      );
      statusColor = Hp.goodText;
    }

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
                child: const AppGlyph(PhosphorIconsDuotone.clockUser, color: Hp.blueText),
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
                      todayShift != null
                          ? todayShift.label
                          : shift == null
                              ? L.t('No hours set by the gym yet',
                                  'الإدارة لسا ما حدّدت ساعات دوامك')
                              : L.t('Not a working day', 'مش يوم دوام'),
                      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          Text(
            status,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              color: statusColor,
            ),
          ),
          if (rec == null || !rec.checkedOut) ...[
            SizedBox(height: 1.2.h),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _busy || recAsync.isLoading
                    ? null
                    : rec == null
                        ? () => _run(() => service.checkIn(
                              gymId: gymId,
                              coachUid: me.uid,
                              coachName: name.isEmpty ? me.email : name,
                              shift: shift,
                            ))
                        : () => _run(() => service.checkOut(
                              gymId: gymId,
                              coachUid: me.uid,
                              dateKey: rec.dateKey,
                            )),
                icon: _busy
                    ? SizedBox(
                        width: 4.w,
                        height: 4.w,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Hp.onOrange,
                        ),
                      )
                    : AppGlyph(
                        rec == null
                            ? PhosphorIconsDuotone.signIn
                            : PhosphorIconsDuotone.signOut,
                        color: Hp.onOrange,
                        matchTextDirection: true,
                      ),
                label: Text(
                  rec == null
                      ? L.t('Check in', 'سجّل حضور')
                      : L.t('Check out', 'سجّل انصراف'),
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: rec == null ? Hp.orange : Hp.ink,
                  foregroundColor: Hp.onOrange,
                  elevation: 0,
                  padding: EdgeInsets.symmetric(vertical: 1.3.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                ),
              ),
            ),
            if (rec == null) ...[
              SizedBox(height: 0.6.h),
              Text(
                L.t('Check-in works only inside the gym. Your location is not stored.',
                    'تسجيل الحضور بيشتغل بس وإنت جوّا النادي. موقعك ما بينحفظ.'),
                style: TextStyle(fontSize: 11.sp, color: Hp.muted),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
