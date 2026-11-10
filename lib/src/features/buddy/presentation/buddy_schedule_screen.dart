import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../auth/data/auth_repository.dart';
import '../data/buddy_repository.dart';
import '../models/buddy_pair.dart';

/// «متى بتقدر تتمرّن؟» — my free slots (kept to me; the buddy sees only
/// where we overlap), the time the app suggests from the overlap, and the
/// plan I propose: weekdays and a time for a standing buddy, one day for a
/// one-off.
class BuddyScheduleScreen extends ConsumerStatefulWidget {
  const BuddyScheduleScreen({super.key, required this.pairId});

  final String pairId;

  @override
  ConsumerState<BuddyScheduleScreen> createState() =>
      _BuddyScheduleScreenState();
}

class _BuddyScheduleScreenState extends ConsumerState<BuddyScheduleScreen> {
  Set<String>? _slots;
  bool _dirty = false;
  bool _busy = false;

  /// The plan being put together; starts as the app's suggestion.
  List<String>? _days;
  String? _date;
  String? _time;

  BuddyRepository get _repo => ref.read(buddyRepositoryProvider);

  Future<bool> _run(Future<void> Function() f, {String? ok}) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      await f();
      if (ok != null && mounted) AppSnackbar.success(context, ok);
      return true;
    } catch (caught) {
      logIgnoredError(caught, 'buddy.buddy_schedule_screen');
      if (mounted) {
        AppSnackbar.error(
          context,
          L.t('Could not do it — try again.', 'ما زبط، جرّب كمان مرة.'),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid)) ?? '';
    final pairs = ref.watch(myBuddyPairsProvider).asData?.value ?? const [];
    final p = pairs.where((x) => x.id == widget.pairId).firstOrNull;
    final saved = ref.watch(myBuddySlotsProvider(widget.pairId)).asData?.value;
    if (_slots == null && saved != null) _slots = {...saved};
    final slots = _slots ?? <String>{};
    final now = DateTime.now();

    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.ground,
        foregroundColor: Hp.ink,
        elevation: 0,
        title: Text(
          L.t('When can you train?', 'متى بتقدر تتمرّن؟'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
        ),
      ),
      body: p == null || !p.active
          ? const Center(child: CircularProgressIndicator(color: Hp.orange))
          : ListView(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
              children: [
                _grid(p, slots),
                SizedBox(height: 1.4.h),
                _plan(p, me, now),
                SizedBox(height: 1.4.h),
                if (p.availSet[p.otherOf(me)] != true)
                  _note(
                    L.t(
                      "${p.nameOf(p.otherOf(me))} hasn't set their times yet. We'll nudge them once.",
                      '${p.nameOf(p.otherOf(me))} لسا ما حدد أوقاته. بنبعتله تذكير لطيف مرة وحدة.',
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _card(Widget child, {Color? color}) => Container(
    padding: EdgeInsets.all(4.w),
    decoration: BoxDecoration(
      color: color ?? Colors.white,
      borderRadius: BorderRadius.circular(4.w),
      border: color == null ? Border.all(color: Hp.line) : null,
    ),
    child: child,
  );

  Widget _note(String text) => Padding(
    padding: EdgeInsets.symmetric(horizontal: 2.w),
    child: Text(
      text,
      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.5),
    ),
  );

  Widget _grid(BuddyPair p, Set<String> slots) {
    final cell = TextStyle(
      fontSize: 12.5.sp,
      fontWeight: FontWeight.w700,
      color: Hp.muted,
    );
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            L.t('My free times', 'أوقاتي المتاحة'),
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 0.3.h),
          Text(
            L.t('Tap the times that suit you.', 'اكبس عالأوقات اللي بتناسبك.'),
            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
          ),
          SizedBox(height: 1.2.h),
          Row(
            children: [
              SizedBox(width: 11.w),
              for (final d in kBuddyDays)
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      buddyDayLabel(d, short: true).replaceFirst('ال', ''),
                      textAlign: TextAlign.center,
                      style: cell,
                      maxLines: 1,
                    ),
                  ),
                ),
            ],
          ),
          for (final s in kBuddySlots.keys)
            Padding(
              padding: EdgeInsets.only(top: 0.6.h),
              child: Row(
                children: [
                  SizedBox(
                    width: 11.w,
                    child: Text(buddySlotLabel(s), style: cell),
                  ),
                  for (final d in kBuddyDays)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 0.5.w),
                        child: _slot(p, slots, '${d}_$s'),
                      ),
                    ),
                ],
              ),
            ),
          SizedBox(height: 1.h),
          Wrap(
            spacing: 4.w,
            children: [
              _legend(Hp.blueBg, L.t('You', 'إنت')),
              _legend(Hp.good, L.t('Both of you', 'إنتو التنين')),
            ],
          ),
          SizedBox(height: 0.6.h),
          Text(
            L.t(
              'Your buddy never sees your whole week — only where you overlap.',
              'رفيقك ما بيشوف جدولك كامل، بس الأوقات اللي بتلتقوا فيها.',
            ),
            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.4),
          ),
          if (_dirty) ...[
            SizedBox(height: 1.2.h),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final ok = await _run(
                        () => _repo.availability(p.id, [...slots]),
                        ok: L.t('Saved', 'انحفظت'),
                      );
                      if (ok && mounted) {
                        setState(() {
                          _dirty = false;
                          _days = null;
                          _date = null;
                          _time = null;
                        });
                      }
                    },
              style: FilledButton.styleFrom(backgroundColor: Hp.ink),
              child: Text(
                L.t('Save my times', 'احفظ أوقاتي'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _legend(Color c, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 3.w,
        height: 3.w,
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.circular(1.w),
        ),
      ),
      SizedBox(width: 1.w),
      Text(
        label,
        style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700),
      ),
    ],
  );

  Widget _slot(BuddyPair p, Set<String> slots, String key) {
    final mine = slots.contains(key);
    // Overlap is the server's, from what was saved — shown only for a slot
    // still mine.
    final both = mine && p.overlap.contains(key) && !_dirty;
    return InkWell(
      borderRadius: BorderRadius.circular(2.w),
      onTap: () => setState(() {
        mine ? slots.remove(key) : slots.add(key);
        _slots = slots;
        _dirty = true;
      }),
      child: Container(
        height: 4.2.h,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: both ? Hp.good : (mine ? Hp.blueBg : Hp.fill),
          borderRadius: BorderRadius.circular(2.w),
        ),
        child: mine
            ? AppGlyph(
                both ? PhosphorIconsDuotone.checks : PhosphorIconsDuotone.check,
                size: 13.sp,
                color: both ? Colors.white : Hp.blue,
              )
            : null,
      ),
    );
  }

  Widget _plan(BuddyPair p, String me, DateTime now) {
    final suggestion = suggestPlan(
      p.overlap,
      once: p.once,
      target: p.target,
      now: now,
    );
    final days =
        _days ?? suggestion?.days ?? (p.plan?.days ?? const <String>[]);
    final date = _date ?? suggestion?.date ?? (p.plan?.date ?? '');
    final time = _time ?? suggestion?.time ?? (p.plan?.time ?? '18:00');
    final plan = BuddyPlan(days: days, date: date, time: time);
    final ready = p.once ? date.isNotEmpty : days.isNotEmpty;
    final other = p.nameOf(p.otherOf(me));
    final light = TextStyle(
      fontSize: 12.5.sp,
      color: Hp.onHeroMuted,
      height: 1.4,
    );
    final today = DateTime(now.year, now.month, now.day);

    Widget chip(String label, bool on, VoidCallback tap) => Padding(
      padding: EdgeInsetsDirectional.only(end: 1.5.w, bottom: 0.8.h),
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: tap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
          decoration: BoxDecoration(
            color: on ? Hp.orange : Hp.heroRaised,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w800,
              color: on ? Hp.onOrange : Colors.white,
            ),
          ),
        ),
      ),
    );

    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            suggestion != null &&
                    _days == null &&
                    _date == null &&
                    _time == null
                ? L.t('💡 The app suggests', '💡 اقتراح التطبيق')
                : L.t('Your time', 'موعدكم'),
            style: light.copyWith(fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 0.6.h),
          Text(
            ready ? plan.label(once: p.once) : L.t('Pick a day', 'اختار يوم'),
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 0.4.h),
          Text(
            suggestion == null
                ? L.t(
                    'Once you both set your times, the app suggests one that fits.',
                    'لما تحددوا أوقاتكم الاتنين، التطبيق بيقترح وقت بيناسبكم.',
                  )
                : L.t('You are both free then.', 'فاضيين فيه انتو التنين.'),
            style: light,
          ),
          SizedBox(height: 1.4.h),
          Wrap(
            children: [
              if (p.once)
                for (var i = 0; i < 14; i++)
                  chip(
                    () {
                      final d = today.add(Duration(days: i));
                      return '${buddyDayLabel(buddyDayName(d), short: true)} ${d.day}/${d.month}';
                    }(),
                    date == buddyDayKey(today.add(Duration(days: i))),
                    () => setState(
                      () => _date = buddyDayKey(today.add(Duration(days: i))),
                    ),
                  )
              else
                for (final d in kBuddyDays)
                  chip(buddyDayLabel(d), days.contains(d), () {
                    setState(() {
                      final next = [...days];
                      next.contains(d) ? next.remove(d) : next.add(d);
                      _days = [
                        for (final x in kBuddyDays)
                          if (next.contains(x)) x,
                      ];
                    });
                  }),
            ],
          ),
          SizedBox(height: 0.6.h),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _busy || !ready
                      ? null
                      : () async {
                          final ok = await _run(
                            () => _repo.proposePlan(p.id, plan),
                            ok: L.t('Sent to $other', 'انبعت لـ $other'),
                          );
                          if (ok && mounted) unawaited(Navigator.of(context).maybePop());
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: Hp.orange,
                    padding: EdgeInsets.symmetric(vertical: 1.5.h),
                  ),
                  child: Text(
                    L.t('Suggest it to $other', 'اقترحه على $other'),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.onOrange,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              OutlinedButton(
                onPressed: () async {
                  final m = buddyMinutes(time) ?? 18 * 60;
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
                  );
                  if (t != null) {
                    setState(
                      () => _time =
                          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
                    );
                  }
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Hp.heroRaised),
                  padding: EdgeInsets.symmetric(
                    vertical: 1.5.h,
                    horizontal: 3.w,
                  ),
                ),
                child: Text(
                  buddyTimeLabel(time),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (p.plan != null) ...[
            SizedBox(height: 0.4.h),
            TextButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final ok = await _run(() => _repo.clearPlan(p.id));
                      if (ok && mounted) unawaited(Navigator.of(context).maybePop());
                    },
              child: Text(
                L.t('No fixed time for now', 'بدون موعد ثابت هلّق'),
                style: TextStyle(fontSize: 12.5.sp, color: Hp.onHeroMuted),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
