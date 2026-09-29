import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/widgets/whatsapp_dues_button.dart';
import '../admin/data/admin_repository.dart';
import '../auth/data/auth_repository.dart';
import '../user/models/user_model.dart';
import 'journey_model.dart';

/// Member journey for the gym owner: how many members are at each stage,
/// how that moved over the last 30 days, and who is at each stage — with the
/// reason and the suggested next step.
///
/// Reads only what computeMemberJourney wrote (the gym snapshot and its daily
/// history) plus the gym's member stream for names and phones.
class JourneyBoardScreen extends ConsumerStatefulWidget {
  const JourneyBoardScreen({super.key});

  @override
  ConsumerState<JourneyBoardScreen> createState() => _JourneyBoardScreenState();
}

class _JourneyBoardScreenState extends ConsumerState<JourneyBoardScreen> {
  // The admin area's own dark palette.
  static const _bg = Color(0xFF0A0A0F);
  static const _card = Color(0xFF1C1C1E);
  static const _muted = Colors.white54;
  static const _wa = Color(0xFF128C7E);

  JourneyStage _stage = JourneyStage.attention;

  String _name(UserModel p) {
    final n = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    return n.isEmpty ? p.email : n;
  }

  @override
  Widget build(BuildContext context) {
    final gymId = ref.watch(currentGymIdProvider);
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          L.t('Member journey', 'رحلة الأعضاء'),
          style: TextStyle(
            color: Colors.white,
            fontSize: 18.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: gymId == null
          ? _empty()
          : ref.watch(gymJourneyProvider(gymId)).when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: Color(0xFFFF9500)),
              ),
              error: (e, _) => _message(
                L.t('Could not load the journey', 'تعذّر تحميل رحلة الأعضاء'),
              ),
              data: (snap) => snap == null ? _empty() : _body(gymId, snap),
            ),
    );
  }

  Widget _empty() => _message(
    L.t(
      'The journey is computed every night at 3:30. The first result shows '
          'here tomorrow morning.',
      'رحلة الأعضاء بتنحسب كل ليلة الساعة 3:30. أول نتيجة بتظهر هون بكرا الصبح.',
    ),
  );

  Widget _message(String text) => Center(
    child: Padding(
      padding: EdgeInsets.all(8.w),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: _muted, fontSize: 14.sp, height: 1.5),
      ),
    ),
  );

  Widget _body(String gymId, GymJourneySnapshot snap) {
    final history = ref.watch(gymJourneyHistoryProvider(gymId)).asData?.value ??
        const <JourneyDay>[];
    final players = ref.watch(adminPlayersProvider(gymId)).asData?.value ??
        const <UserModel>[];
    final byUid = {for (final p in players) p.uid: p};
    final gymName = (() {
      final g = ref.watch(gymInfoProvider(gymId)).asData?.value ??
          const <String, dynamic>{};
      return (g['name'] as String?) ?? (g['gymName'] as String?) ?? '';
    })();

    // The oldest run in the window is the baseline for "vs 30 days ago".
    final baseline = history.length >= 2 ? history.last : null;

    // Moves over the window, summed from the daily transitions.
    var back = 0, settled = 0, slipping = 0, lost = 0;
    for (final d in history) {
      d.transitions.forEach((k, v) {
        final parts = k.split('>');
        if (parts.length != 2) return;
        final from = journeyStageFrom(parts[0]);
        final to = journeyStageFrom(parts[1]);
        if (to == JourneyStage.regular &&
            (from == JourneyStage.attention ||
                from == JourneyStage.lapsed ||
                from == JourneyStage.frozen)) {
          back += v;
        } else if (to == JourneyStage.regular &&
            from == JourneyStage.newMember) {
          settled += v;
        } else if (to == JourneyStage.attention &&
            from == JourneyStage.regular) {
          slipping += v;
        } else if (to == JourneyStage.lapsed) {
          lost += v;
        }
      });
    }

    final list = snap.members.entries
        .where((e) => e.value.stage == _stage)
        .toList()
      ..sort((a, b) =>
          (b.value.daysInStage ?? 0).compareTo(a.value.daysInStage ?? 0));

    return ListView(
      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
      children: [
        Text(
          L.t('Updated ${snap.day}', 'آخر تحديث ${snap.day}'),
          style: TextStyle(color: _muted, fontSize: 12.sp),
        ),
        SizedBox(height: 1.2.h),

        // ── Stage tiles ──────────────────────────────────────────────────
        Row(
          children: [
            for (final s in journeyStageOrder) ...[
              Expanded(child: _tile(s, snap.counts[s] ?? 0, baseline)),
              if (s != journeyStageOrder.last) SizedBox(width: 1.6.w),
            ],
          ],
        ),
        SizedBox(height: 1.6.h),

        // ── What moved ───────────────────────────────────────────────────
        Container(
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(4.w),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                history.length < 2
                    ? L.t('Movement (builds up day by day)',
                        'الحركة (بتتجمّع يوم بيوم)')
                    : L.t('Movement · last ${history.length} days',
                        'الحركة · آخر ${history.length} يوم'),
                style: TextStyle(
                  color: _muted,
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 1.2.h),
              _move(L.t('Came back to regular training', 'رجعوا للانتظام'),
                  back, JourneyStage.regular.colorOnDark),
              _move(L.t('New members who became regular', 'جداد صاروا منتظمين'),
                  settled, JourneyStage.newMember.colorOnDark),
              _move(L.t('Regulars who slipped', 'منتظمين بلّشوا يغيبوا'),
                  slipping, JourneyStage.attention.colorOnDark),
              _move(L.t('Lapsed', 'انقطعوا'), lost,
                  JourneyStage.lapsed.colorOnDark),
            ],
          ),
        ),
        SizedBox(height: 2.h),

        // ── Who ──────────────────────────────────────────────────────────
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final s in journeyStageOrder) ...[
                _filter(s, snap.counts[s] ?? 0),
                SizedBox(width: 2.w),
              ],
            ],
          ),
        ),
        SizedBox(height: 1.6.h),
        if (list.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 5.h),
            child: Center(
              child: Text(
                L.t('Nobody at this stage', 'ما في حدا بهالمرحلة'),
                style: TextStyle(color: _muted, fontSize: 14.sp),
              ),
            ),
          )
        else
          for (final e in list)
            if (byUid[e.key] != null) _row(byUid[e.key]!, e.value, gymName),
      ],
    );
  }

  Widget _tile(JourneyStage s, int count, JourneyDay? baseline) {
    final c = s.colorOnDark;
    final before = baseline?.counts[s];
    final delta = before == null ? null : count - before;
    return Container(
      padding: EdgeInsets.symmetric(vertical: 1.4.h, horizontal: 1.w),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(3.w),
        border: Border(top: BorderSide(color: c, width: 2.5)),
      ),
      child: Column(
        children: [
          Text(
            '$count',
            style: TextStyle(
              color: c,
              fontSize: 20.sp,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            s.label,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: TextStyle(
              color: Colors.white70,
              fontSize: 10.5.sp,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
          if (delta != null && delta != 0) ...[
            SizedBox(height: 0.3.h),
            Text(
              delta > 0 ? '+$delta' : '$delta',
              style: TextStyle(
                color: _muted,
                fontSize: 10.5.sp,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _move(String label, int n, Color c) => Padding(
    padding: EdgeInsets.only(bottom: 0.8.h),
    child: Row(
      children: [
        Container(
          width: 2.w,
          height: 2.w,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        ),
        SizedBox(width: 2.5.w),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: Colors.white,
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Text(
          '$n',
          style: TextStyle(
            color: c,
            fontSize: 15.sp,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    ),
  );

  Widget _filter(JourneyStage s, int count) {
    final on = _stage == s;
    final c = s.colorOnDark;
    return GestureDetector(
      onTap: () => setState(() => _stage = s),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: on ? c.withValues(alpha: 0.18) : _card,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: on ? c : Colors.white.withValues(alpha: 0.06),
          ),
        ),
        child: Text(
          '${s.label} · $count',
          style: TextStyle(
            color: on ? c : Colors.white70,
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _row(UserModel p, MemberJourney j, String gymName) {
    final c = j.stage.colorOnDark;
    final days = j.daysInStage;
    final owes = p.amountRemaining ?? 0;
    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(4.w),
        border: BorderDirectional(start: BorderSide(color: c, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _name(p),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (days != null && days > 0)
                Text(
                  L.t('$days d at this stage', 'من $days يوم'),
                  style: TextStyle(color: _muted, fontSize: 11.5.sp),
                ),
            ],
          ),
          SizedBox(height: 0.6.h),
          Wrap(
            spacing: 1.6.w,
            runSpacing: 0.5.h,
            children: [
              for (final r in j.reasons)
                Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 2.2.w, vertical: 0.3.h),
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    r.text,
                    style: TextStyle(
                      color: c,
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          if (j.next != 'none') ...[
            SizedBox(height: 1.h),
            Row(
              children: [
                Icon(Icons.arrow_forward_rounded,
                    color: Colors.white54, size: 13.sp),
                SizedBox(width: 1.5.w),
                Expanded(
                  child: Text(
                    journeyNextStepText(j.next),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                ),
                SizedBox(width: 2.w),
                GestureDetector(
                  onTap: () => openWhatsAppToPlayer(
                    context,
                    phone: p.phone,
                    playerName: p.firstName ?? _name(p),
                    amountDue: owes > 0 ? owes : null,
                    gymName: gymName,
                    customText: journeyWhatsAppText(j.next, p.firstName),
                  ),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: 3.w, vertical: 0.9.h),
                    decoration: BoxDecoration(
                      color: _wa,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Icon(Icons.chat_rounded,
                        color: Colors.white, size: 14.sp),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
