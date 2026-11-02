import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/widgets/whatsapp_dues_button.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';

/// Renewals: who is about to lapse, who just did, and whether they come back.
///
/// Built around one number — the renewal rate — and the one action that moves
/// it: a WhatsApp message to the right member at the right time. Everything
/// here is read from the gym's existing member stream; nothing new is stored.
///
/// HOW A RENEWAL IS COUNTED
/// There is no renewal history in the data, only each member's current
/// subscription dates. So, over the last 30 days:
///  • renewed = a member who already existed before their current
///    subscription started, and whose current subscription started in the
///    window (they were a member, and they paid again);
///  • lapsed  = a member whose subscription ended in the window and who has
///    not renewed (their end date is still in the past).
/// rate = renewed ÷ (renewed + lapsed).
class RenewalsBoardScreen extends ConsumerStatefulWidget {
  const RenewalsBoardScreen({super.key});

  @override
  ConsumerState<RenewalsBoardScreen> createState() =>
      _RenewalsBoardScreenState();
}

enum _Bucket { soon, justExpired, expired }

class _RenewalsBoardScreenState extends ConsumerState<RenewalsBoardScreen> {
  // The admin area's own dark palette.
  static const _bg = Hp.ground;
  static const _card = Colors.white;
  static const _muted = Hp.muted;
  static const _amber = Hp.orangeText;
  static const _red = Hp.danger;
  static const _green = Hp.goodText;
  static const _wa = Color(0xFF128C7E);

  _Bucket _bucket = _Bucket.soon;
  Future<Map<String, dynamic>?>? _nudgeStats;

  @override
  void initState() {
    super.initState();
    final gymId = ref.read(currentGymIdProvider);
    if (gymId != null) _nudgeStats = _loadNudgeStats(gymId);
  }

  Future<Map<String, dynamic>?> _loadNudgeStats(String gymId) async {
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('inactivityNudgeStats')
          .call(<String, dynamic>{'gymId': gymId, 'days': 30});
      return Map<String, dynamic>.from(res.data as Map);
    } catch (_) {
      // Not deployed yet, or offline: the card simply does not show.
      return null;
    }
  }

  static int _daysLeft(DateTime end, DateTime now) {
    final a = DateTime(now.year, now.month, now.day);
    final b = DateTime(end.year, end.month, end.day);
    return b.difference(a).inDays;
  }

  String _name(UserModel p) {
    final n = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    return n.isEmpty ? p.email : n;
  }

  @override
  Widget build(BuildContext context) {
    final gymId = ref.watch(currentGymIdProvider);
    final playersAsync = gymId == null
        ? const AsyncValue<List<UserModel>>.data([])
        : ref.watch(adminPlayersProvider(gymId));
    final gymName = gymId == null
        ? ''
        : (() {
            final g = ref.watch(gymInfoProvider(gymId)).asData?.value ??
                const <String, dynamic>{};
            return (g['name'] as String?) ?? (g['gymName'] as String?) ?? '';
          })();

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Hp.ink),
        title: Text(
          L.t('Renewals', 'متابعة التجديد'),
          style: TextStyle(
            color: Hp.ink,
            fontSize: 18.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: playersAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: _red),
        ),
        error: (e, _) => Center(
          child: Text(
            L.t('Could not load members', 'تعذّر تحميل الأعضاء'),
            style: TextStyle(color: _muted, fontSize: 14.sp),
          ),
        ),
        data: (all) => _body(context, all, gymName),
      ),
    );
  }

  Widget _body(BuildContext context, List<UserModel> all, String gymName) {
    final now = DateTime.now();
    final players = all
        .where((p) => (p.role ?? 'player').toLowerCase() == 'player')
        .toList();

    final soon = <UserModel>[];
    final justExpired = <UserModel>[];
    final expired = <UserModel>[];
    int renewed = 0, lapsed = 0;
    final windowStart = now.subtract(const Duration(days: 30));

    for (final p in players) {
      final end = p.subscriptionEnd;
      if (end != null) {
        final d = _daysLeft(end, now);
        if (d >= 0 && d <= 7) {
          soon.add(p);
        } else if (d < 0 && d >= -7) {
          justExpired.add(p);
        } else if (d < -7 && d >= -60) {
          expired.add(p);
        }
        if (end.isBefore(now) && end.isAfter(windowStart)) lapsed++;
      }
      final start = p.subscriptionStart;
      if (start != null &&
          start.isAfter(windowStart) &&
          !start.isAfter(now) &&
          // An existing member paying again — not a brand-new sign-up.
          p.createdAt.isBefore(start.subtract(const Duration(days: 3)))) {
        renewed++;
      }
    }

    int byEnd(UserModel a, UserModel b) =>
        (a.subscriptionEnd ?? now).compareTo(b.subscriptionEnd ?? now);
    soon.sort(byEnd);
    justExpired.sort((a, b) => byEnd(b, a));
    expired.sort((a, b) => byEnd(b, a));

    final list = switch (_bucket) {
      _Bucket.soon => soon,
      _Bucket.justExpired => justExpired,
      _Bucket.expired => expired,
    };
    final rate = (renewed + lapsed) == 0 ? null : renewed / (renewed + lapsed);

    return ListView(
      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
      children: [
        // ── The number this screen exists to move ─────────────────────────
        Container(
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(4.w),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      L.t('Renewal rate · last 30 days',
                          'نسبة التجديد · آخر 30 يوم'),
                      style: TextStyle(
                        color: _muted,
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 0.6.h),
                    Text(
                      rate == null ? '—' : '${(rate * 100).round()}%',
                      style: TextStyle(
                        color: rate == null
                            ? Hp.ink
                            : rate >= 0.7
                            ? _green
                            : rate >= 0.4
                            ? _amber
                            : _red,
                        fontSize: 28.sp,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      L.t('$renewed renewed · $lapsed lapsed',
                          '$renewed جدّدوا · $lapsed ما جدّدوا'),
                      style: TextStyle(
                        color: Hp.inkSoft,
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              AppGlyph(PhosphorIconsDuotone.arrowsClockwise, color: _green, size: 30.sp),
            ],
          ),
        ),
        SizedBox(height: 1.4.h),

        // ── Inactivity nudges: did they come back? ────────────────────────
        FutureBuilder<Map<String, dynamic>?>(
          future: _nudgeStats,
          builder: (context, snap) {
            final s = snap.data;
            if (s == null || (s['sent'] as num? ?? 0) == 0) {
              return const SizedBox.shrink();
            }
            final sent = (s['sent'] as num).toInt();
            final back = (s['returned'] as num? ?? 0).toInt();
            final r = s['returnRate'] as num?;
            return Container(
              margin: EdgeInsets.only(bottom: 1.4.h),
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: _card,
                borderRadius: BorderRadius.circular(4.w),
              ),
              child: Row(
                children: [
                  AppGlyph(PhosphorIconsDuotone.bellRinging,
                      color: _amber, size: 20.sp),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Text(
                      L.t(
                        'Inactivity reminders (30 days): $back of $sent came back to train'
                            '${r == null ? '' : ' · ${(r * 100).round()}% within a week'}',
                        'تنبيه الانقطاع (30 يوم): رجع $back من $sent للتمرين'
                            '${r == null ? '' : ' · ${(r * 100).round()}% خلال أسبوع'}',
                      ),
                      style: TextStyle(
                        color: Hp.ink,
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w700,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),

        // ── Buckets ───────────────────────────────────────────────────────
        Row(
          children: [
            _tab(_Bucket.soon, L.t('Ending in 7 days', 'تنتهي خلال 7 أيام'),
                soon.length, _amber),
            SizedBox(width: 2.w),
            _tab(_Bucket.justExpired, L.t('Just ended', 'انتهت هالأسبوع'),
                justExpired.length, _red),
            SizedBox(width: 2.w),
            _tab(_Bucket.expired, L.t('Ended earlier', 'منتهية من قبل'),
                expired.length, Hp.muted),
          ],
        ),
        SizedBox(height: 1.6.h),

        if (list.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 6.h),
            child: Center(
              child: Text(
                L.t('Nobody here — nice.', 'ما في حدا هون'),
                style: TextStyle(color: _muted, fontSize: 14.sp),
              ),
            ),
          )
        else
          for (final p in list) _row(context, p, now, gymName),
      ],
    );
  }

  Widget _tab(_Bucket b, String label, int count, Color colour) {
    final on = _bucket == b;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _bucket = b),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(vertical: 1.2.h, horizontal: 1.w),
          decoration: BoxDecoration(
            color: on ? colour.withValues(alpha: 0.18) : _card,
            borderRadius: BorderRadius.circular(3.w),
            border: Border.all(
              color: on ? colour : Hp.line,
            ),
          ),
          child: Column(
            children: [
              Text(
                '$count',
                style: TextStyle(
                  color: colour,
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: TextStyle(
                  color: Hp.inkSoft,
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, UserModel p, DateTime now, String gymName) {
    final d = _daysLeft(p.subscriptionEnd!, now);
    final owes = p.amountRemaining ?? 0;
    final when = d > 0
        ? L.t('in $d days', 'بعد $d أيام')
        : d == 0
        ? L.t('today', 'اليوم')
        : L.t('${-d} days ago', 'قبل ${-d} يوم');
    final colour = d >= 0 ? _amber : _red;

    // How engaged they still are — a member who trained last week is an easy
    // renewal; one who stopped a month ago needs a different conversation.
    String? lastTrained;
    final lw = p.lastWorkoutDate;
    if (lw != null && lw.length == 10) {
      final t = DateTime.tryParse(lw);
      if (t != null) {
        final ago = DateTime(now.year, now.month, now.day)
            .difference(t)
            .inDays;
        lastTrained = ago <= 0
            ? L.t('trained today', 'تمرّن اليوم')
            : L.t('last trained $ago d ago', 'آخر تمرين قبل $ago يوم');
      }
    }

    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _name(p),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Hp.ink,
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 0.5.h),
                Wrap(
                  spacing: 2.w,
                  runSpacing: 0.5.h,
                  children: [
                    _chip(when, colour),
                    if (owes > 0)
                      _chip(
                        L.t('owes ${owes.toStringAsFixed(owes % 1 == 0 ? 0 : 2)} JD',
                            'عليه ${owes.toStringAsFixed(owes % 1 == 0 ? 0 : 2)} د.أ'),
                        _red,
                      ),
                    if (p.isFrozen) _chip(L.t('frozen', 'مجمّد'), Hp.muted),
                    if ((p.subscriptionPlan ?? '').isNotEmpty)
                      _chip(p.subscriptionPlan!, Hp.muted),
                  ],
                ),
                if (lastTrained != null) ...[
                  SizedBox(height: 0.5.h),
                  Text(
                    lastTrained,
                    style: TextStyle(
                      color: _muted,
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(width: 2.w),
          GestureDetector(
            onTap: () => openWhatsAppToPlayer(
              context,
              phone: p.phone,
              playerName: p.firstName ?? _name(p),
              // Owing something → the dues message; otherwise the renewal one.
              amountDue: owes > 0 ? owes : null,
              gymName: gymName,
            ),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.1.h),
              decoration: BoxDecoration(
                color: _wa,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppGlyph(PhosphorIconsDuotone.chatCircleDots, color: Hp.ink, size: 14.sp),
                  SizedBox(width: 1.5.w),
                  Text(
                    L.t('WhatsApp', 'واتساب'),
                    style: TextStyle(
                      color: Hp.ink,
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String text, Color colour) => Container(
    padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.3.h),
    decoration: BoxDecoration(
      color: colour.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: colour,
        fontSize: 13.sp,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}
