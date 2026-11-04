import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../../core/utils/debounce.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/skeleton.dart';
import '../../auth/data/auth_repository.dart';
import '../../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../community/data/repositories/community_repository.dart';
import '../../profile/data/avatar_catalog.dart';
import '../data/buddy_repository.dart';
import '../models/buddy_pair.dart';
import 'buddy_schedule_screen.dart';

/// «رفيق الالتزام» — invite a player of your gym for one shared workout or
/// as a standing buddy, agree on a time, answer the shared reminder
/// («جاي / تأجيل / اعتذار»), and both say «تمرّنا سوا» after. The goal is
/// sessions together — no weights, no performance, no comparison. Nothing
/// else about either player is shown: no plan, food, injuries or place.
class BuddyScreen extends ConsumerStatefulWidget {
  const BuddyScreen({super.key});

  @override
  ConsumerState<BuddyScreen> createState() => _BuddyScreenState();
}

class _BuddyScreenState extends ConsumerState<BuddyScreen> {
  bool _busy = false;

  /// Which pair is shown when there are two (a standing buddy and a one-off).
  String? _pairId;

  /// «خلّيني أفكّر» — the private question put aside for this visit.
  final Set<String> _checkInLater = {};

  BuddyRepository get _repo => ref.read(buddyRepositoryProvider);

  Future<void> _run(Future<void> Function() f, {String? ok}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      if (ok != null && mounted) AppSnackbar.success(context, ok);
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, switch (BuddyRepository.codeOf(e)) {
        'YOU_HAVE_ONE' => L.t(
          'You already have a buddy like this.',
          'عندك رفيق من هالنوع أصلاً.',
        ),
        'THEY_HAVE_ONE' => L.t(
          'They already have a buddy like this.',
          'هاللاعب عنده رفيق من هالنوع هلّق.',
        ),
        'BLOCKED' => L.t(
          "This invite can't be sent.",
          'ما بينفع تبعت هالدعوة.',
        ),
        'RECENTLY_DECLINED' => L.t(
          'They passed lately — try someone else, or later.',
          'ما قدر مؤخراً — جرّب حدا تاني، أو بعدين.',
        ),
        'CHEER_LIMIT' => L.t(
          "That's today's messages — more tomorrow.",
          'خلصت رسائل اليوم — بكرا في كمان.',
        ),
        'NOT_IN_GYM' => L.t('Only players of your gym.', 'بس لاعبين ناديك.'),
        'ALREADY' => L.t('Already counted.', 'انحسبت من قبل.'),
        _ => L.t('Could not do it — try again.', 'ما زبط، جرّب كمان مرة.'),
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _invite({
    required bool canOngoing,
    required bool canOnce,
  }) async {
    final pick = await showModalBottomSheet<(GymMate, String, int)>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (_) => _InviteSheet(canOngoing: canOngoing, canOnce: canOnce),
    );
    if (pick == null) return;
    await _run(
      () => _repo.invite(pick.$1.uid, kind: pick.$2, target: pick.$3),
      ok: L.t(
        'Invite sent to ${pick.$1.name}.',
        'انبعتت الدعوة لـ ${pick.$1.name}.',
      ),
    );
  }

  void _schedule(BuddyPair p) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => BuddyScheduleScreen(pairId: p.id)),
  );

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L.t('Cancel', 'إلغاء')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action, style: const TextStyle(color: Hp.danger)),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _report(BuddyPair p, String me) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Report your buddy', 'بلّغ عن رفيقك')),
        content: TextField(
          controller: reason,
          maxLines: 3,
          maxLength: 300,
          decoration: InputDecoration(
            hintText: L.t('What happened?', 'شو صار؟'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('Report and block', 'بلّغ واحظر')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final user = ref.read(currentUserModelProvider).asData?.value;
    final other = p.otherOf(me);
    await _run(
      () async {
        await ref
            .read(communityRepositoryProvider)
            .reportContent(
              reporterId: me,
              gymId: user?.gymId ?? '',
              targetType: 'user',
              targetId: other,
              reportedUserId: other,
              reportedUserName: p.nameOf(other),
              contentSnapshot: 'buddy',
              reason: reason.text.trim(),
            );
        await _repo.end(p.id, block: true);
      },
      ok: L.t(
        'Reported. The buddy link is over.',
        'انبعت البلاغ، والربط انتهى.',
      ),
    );
  }

  Future<void> _pause(BuddyPair p) async {
    final days = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                L.t('Pause for a week', 'وقّف لأسبوع'),
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700),
              ),
              onTap: () => Navigator.pop(ctx, 7),
            ),
            ListTile(
              title: Text(
                L.t('Pause for two weeks', 'وقّف لأسبوعين'),
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700),
              ),
              onTap: () => Navigator.pop(ctx, 14),
            ),
          ],
        ),
      ),
    );
    if (days == null) return;
    await _run(
      () => _repo.settings(p.id, pauseDays: days),
      ok: L.t(
        'Paused. No reminders until then.',
        'توقّفت. ما في تذكيرات لحد ما ترجع.',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid)) ?? '';
    final loading = !ref.watch(myBuddyPairsProvider).hasValue;
    final pairs = ref.watch(myOpenBuddiesProvider);
    final p =
        pairs.where((x) => x.id == _pairId).firstOrNull ??
        (pairs.isEmpty ? null : pairs.first);
    final open = pairs.where((x) => x.open).toList();
    final canOnce = !open.any((x) => x.once);
    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.ground,
        foregroundColor: Hp.ink,
        elevation: 0,
        title: Text(
          L.t('Workout buddy', 'رفيق الالتزام'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
        ),
        actions: [
          if (p != null && p.active)
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'pause':
                    await _pause(p);
                  case 'end':
                    if (await _confirm(
                      L.t('End the buddy link?', 'تنهي الربط؟'),
                      L.t(
                        'Your buddy is not notified — they just see it ended.',
                        'رفيقك ما بيوصله إشعار — بس بيشوف إنه انتهى.',
                      ),
                      L.t('End', 'إنهاء'),
                    )) {
                      await _run(
                        () => _repo.end(p.id),
                        ok: L.t('Ended.', 'انتهى الربط.'),
                      );
                    }
                  case 'block':
                    if (await _confirm(
                      L.t('Block your buddy?', 'تحظر رفيقك؟'),
                      L.t(
                        'The link ends and they cannot invite you again.',
                        'الربط بينتهي وما بيقدر يدعيك كمان مرة.',
                      ),
                      L.t('Block', 'حظر'),
                    )) {
                      await _run(
                        () => _repo.end(p.id, block: true),
                        ok: L.t('Blocked.', 'انحظر.'),
                      );
                    }
                  case 'report':
                    await _report(p, me);
                }
              },
              itemBuilder: (_) => [
                if (!p.paused(DateTime.now()))
                  PopupMenuItem(
                    value: 'pause',
                    child: Text(L.t('Pause for a while', 'وقّف مؤقتاً')),
                  ),
                PopupMenuItem(
                  value: 'end',
                  child: Text(L.t('End the link', 'إنهاء الربط')),
                ),
                PopupMenuItem(value: 'block', child: Text(L.t('Block', 'حظر'))),
                PopupMenuItem(
                  value: 'report',
                  child: Text(L.t('Report', 'تبليغ')),
                ),
              ],
            ),
        ],
      ),
      body: loading
          ? const SkeletonListPage()
          : ListView(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
              children: [
                if (open.length > 1) _switcher(open, p!, me),
                if (p == null || p.status == 'ended')
                  ..._none(p, me)
                else if (p.pending)
                  ..._pending(p, me)
                else
                  ..._active(p, me),
                if (p != null && p.open && canOnce)
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _invite(canOngoing: false, canOnce: true),
                    icon: const AppGlyph(PhosphorIconsDuotone.calendarCheck),
                    label: Text(
                      L.t(
                        'Invite someone for a one-off workout',
                        'ادعُ حدا لتمرين مشترك مرة وحدة',
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _switcher(List<BuddyPair> open, BuddyPair shown, String me) => Padding(
    padding: EdgeInsets.only(bottom: 1.2.h),
    child: Wrap(
      spacing: 2.w,
      children: [
        for (final x in open)
          ChoiceChip(
            selected: x.id == shown.id,
            selectedColor: Hp.orangeBg,
            label: Text(
              '${x.nameOf(x.otherOf(me))} · ${x.once ? L.t('one-off', 'مرة وحدة') : L.t('buddy', 'دائم')}',
              style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800),
            ),
            onSelected: (_) => setState(() => _pairId = x.id),
          ),
      ],
    ),
  );

  List<Widget> _none(BuddyPair? endedByOther, String me) => [
    if (endedByOther != null)
      _Card(
        color: Hp.fill,
        child: Text(
          endedByOther.endedBy == 'checkin'
              ? (endedByOther.once
                    ? L.t(
                        'Your shared workout with ${endedByOther.nameOf(endedByOther.otherOf(me))} is done. You can invite anyone any time.',
                        'التمرين المشترك مع ${endedByOther.nameOf(endedByOther.otherOf(me))} خلص. بتقدر تدعي أي حدا وقت ما بدك.',
                      )
                    : L.t(
                        'Your time as buddies with ${endedByOther.nameOf(endedByOther.otherOf(me))} has come to an end. You can invite someone else any time.',
                        'انتهت الفترة مع ${endedByOther.nameOf(endedByOther.otherOf(me))}. بتقدر تدعي حدا تاني وقت ما بدك.',
                      ))
              : L.t(
                  'Your buddy link with ${endedByOther.nameOf(endedByOther.otherOf(me))} ended. You can invite someone else any time.',
                  'الربط مع ${endedByOther.nameOf(endedByOther.otherOf(me))} انتهى. بتقدر تدعي حدا تاني وقت ما بدك.',
                ),
          style: TextStyle(fontSize: 14.sp, color: Hp.inkSoft, height: 1.45),
        ),
      ),
    _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppGlyph(PhosphorIconsDuotone.handshake, size: 34.sp, color: Hp.orangeText),
          SizedBox(height: 1.h),
          Text(
            L.t('Train with a buddy', 'تمرّن مع رفيق'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 0.8.h),
          Text(
            L.t(
              'Pick a player of your gym — for one workout together, or as a standing buddy. You agree on a time, get one reminder each, and count the sessions you did together. Your weights and workouts stay yours.',
              'اختار لاعب من ناديك، لتمرين مشترك مرة وحدة أو كرفيق دائم. بتتفقوا على موعد، وبيوصلكم تذكير، وبتعدّوا المرات اللي تمرّنتوا فيها سوا. أوزانك وتمارينك بتضل إلك.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.sp, color: Hp.muted, height: 1.5),
          ),
          SizedBox(height: 2.h),
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _invite(canOngoing: true, canOnce: true),
            icon: const AppGlyph(
              PhosphorIconsDuotone.userPlus,
              color: Hp.onOrange,
            ),
            label: Text(
              L.t('Invite a player you know', 'ادعُ لاعب بتعرفه'),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w900,
                color: Hp.onOrange,
              ),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: Hp.orange,
              padding: EdgeInsets.symmetric(vertical: 1.6.h),
            ),
          ),
        ],
      ),
    ),
    const _PrivacyNote(),
  ];

  List<Widget> _pending(BuddyPair p, String me) {
    final other = p.otherOf(me);
    final iInvited = p.invitedBy == me;
    final what = p.once
        ? L.t('one workout together', 'تمرين مشترك مرة وحدة')
        : L.t(
            'a standing buddy — ${_times(p.target)} together a week',
            'رفيق التزام دائم: تتمرّنوا سوا ${_times(p.target)} بالأسبوع',
          );
    return [
      _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BuddyHeader(uid: other, name: p.nameOf(other)),
            SizedBox(height: 1.4.h),
            Text(
              iInvited
                  ? L.t(
                      'Waiting for ${p.nameOf(other)} to accept: $what.',
                      'بانتظار موافقة ${p.nameOf(other)}: $what.',
                    )
                  : L.t(
                      '${p.nameOf(other)} invites you: $what. Then you pick a time that suits you both.',
                      '${p.nameOf(other)} بدّه: $what. بعدها بتختاروا وقت بيناسبكم.',
                    ),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14.sp, color: Hp.inkSoft, height: 1.5),
            ),
            SizedBox(height: 2.h),
            if (iInvited)
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _run(
                        () => _repo.end(p.id),
                        ok: L.t('Invite cancelled.', 'انلغت الدعوة.'),
                      ),
                child: Text(L.t('Cancel the invite', 'إلغاء الدعوة')),
              )
            else ...[
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _run(
                        () => _repo.respond(p.id, accept: true),
                        ok: L.t("You're in 🤝", 'تمام، صرتوا سوا 🤝'),
                      ),
                style: FilledButton.styleFrom(
                  backgroundColor: Hp.orange,
                  padding: EdgeInsets.symmetric(vertical: 1.5.h),
                ),
                child: Text(
                  L.t('Accept', 'قبول'),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.onOrange,
                  ),
                ),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(() => _repo.respond(p.id, accept: false)),
                child: Text(L.t('Not now', 'مش هلّق')),
              ),
            ],
          ],
        ),
      ),
      const _PrivacyNote(),
    ];
  }

  static String _times(int n) => switch (n) {
    1 => L.t('once', 'مرة'),
    2 => L.t('twice', 'مرتين'),
    _ => L.t('$n times', '$n مرات'),
  };

  List<Widget> _active(BuddyPair p, String me) {
    final now = DateTime.now();
    final other = p.otherOf(me);
    final paused = p.paused(now);
    return [
      if (p.checkInOpen &&
          p.checkInVotes[me] == null &&
          !_checkInLater.contains(p.id))
        _checkIn(p, me),
      _Card(
        child: Column(
          children: [
            _BuddyHeader(uid: other, name: p.nameOf(other)),
            SizedBox(height: 0.4.h),
            Text(
              p.once
                  ? L.t('One workout together', 'تمرين مشترك مرة وحدة')
                  : L.t('Standing buddy', 'رفيق التزام دائم'),
              style: TextStyle(
                fontSize: 12.5.sp,
                color: Hp.muted,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (p.badgeOn) ...[
              SizedBox(height: 0.8.h),
              _pill(
                L.t('Active workout buddy', 'رفيق تمرين نشط'),
                Hp.goodBg,
                Hp.goodText,
              ),
            ],
            if (p.hideProgress[other] != true && p.doneToday(other, now)) ...[
              SizedBox(height: 0.8.h),
              _pill(L.t('Trained today', 'تمرّن اليوم'), Hp.fill, Hp.ink),
            ],
          ],
        ),
      ),
      if (paused)
        _Card(
          color: Hp.fill,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                L.t(
                  'Paused until ${_dayLabel(buddyDayOf(p.pausedUntil), now)} — no reminders for either of you.',
                  'الشراكة موقّفة لحد ${_dayLabel(buddyDayOf(p.pausedUntil), now)}، وما في تذكيرات لحدا فيكم.',
                ),
                style: TextStyle(
                  fontSize: 14.sp,
                  color: Hp.inkSoft,
                  height: 1.45,
                ),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(() => _repo.settings(p.id, pauseDays: 0)),
                child: Text(L.t('Resume now', 'رجّعها هلّق')),
              ),
            ],
          ),
        )
      else
        ..._plan(p, me, now),
      _quick(p, me, now),
      if (!p.once) _goal(p, now),
      _history(p, me),
      if (p.shared[other] case final s?
          when s.$1 == buddyDayKey(now) && (p.shareWorkout[other] ?? false))
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                L.t(
                  '${p.nameOf(other)} shared today\'s workout',
                  '${p.nameOf(other)} شارك تمرينه اليوم',
                ),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.ink,
                ),
              ),
              if (s.$2.isNotEmpty) ...[
                SizedBox(height: 0.3.h),
                Text(
                  s.$2,
                  style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                ),
              ],
              SizedBox(height: 0.8.h),
              Wrap(
                spacing: 1.5.w,
                runSpacing: 0.6.h,
                children: [for (final e in s.$3) _pill(e, Hp.fill, Hp.inkSoft)],
              ),
            ],
          ),
        ),
      if (p.togetherTotal >= kBuddyBadgeAt &&
          !p.badgeOn &&
          p.badgeVotes[me] == null)
        _badgeOffer(p),
      _settings(p, me),
      const _PrivacyNote(),
    ];
  }

  Widget _pill(String text, Color bg, Color fg) => Container(
    padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.4.h),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: fg),
    ),
  );

  /// «اليوم» / «بكرا» / «السبت 24/10».
  String _dayLabel(DateTime d, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
    if (diff == 0) return L.t('Today', 'اليوم');
    if (diff == 1) return L.t('Tomorrow', 'بكرا');
    if (diff == -1) return L.t('Yesterday', 'مبارح');
    return '${buddyDayLabel(buddyDayName(d))} ${d.day}/${d.month}';
  }

  Widget _checkIn(BuddyPair p, String me) {
    final other = p.nameOf(p.otherOf(me));
    final once = p.checkInReason == 'once';
    return _Card(
      color: Hp.orangeBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '💬',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 24.sp),
          ),
          Text(
            once
                ? L.t(
                    'Keep training together as buddies?',
                    'بدكم تكمّلوا كرفقاء التزام دائمين؟',
                  )
                : L.t(
                    'Keep going as workout buddies?',
                    'حاب تكملوا كرفقاء التزام؟',
                  ),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 0.6.h),
          Text(
            L.t(
              'Your answer is private. If you both say yes, you carry on; if not, it ends quietly and nobody learns who chose.',
              'جوابك خاص. إذا الاتنين قالوا «نكمّل» بتستمروا، وإذا لا، بتنتهي بهدوء وما حدا بيعرف مين اختار.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5.sp, color: Hp.inkSoft, height: 1.5),
          ),
          SizedBox(height: 1.4.h),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _run(
                    () => _repo.checkIn(p.id, yes: true),
                    ok: L.t('Saved — thanks', 'انحفظ جوابك'),
                  ),
            style: FilledButton.styleFrom(
              backgroundColor: Hp.good,
              padding: EdgeInsets.symmetric(vertical: 1.4.h),
            ),
            child: Text(
              L.t('Sure, let\'s keep going 🤝', 'أكيد، نكمّل 🤝'),
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900),
            ),
          ),
          SizedBox(height: 0.6.h),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() => _checkInLater.add(p.id)),
                  child: Text(L.t('Let me think', 'خلّيني أفكّر')),
                ),
              ),
              SizedBox(width: 2.w),
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          if (await _confirm(
                            L.t('End it here?', 'تنهوها هون؟'),
                            L.t(
                              '$other only sees that the period ended.',
                              '$other بيشوف بس إنه الفترة انتهت.',
                            ),
                            L.t('End', 'إنهاء'),
                          )) {
                            await _run(() => _repo.checkIn(p.id, yes: false));
                          }
                        },
                  child: Text(L.t("No, that's enough", 'لا، بكفّي هيك')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _plan(BuddyPair p, String me, DateTime now) {
    final other = p.otherOf(me);
    final plan = p.plan;
    final out = <Widget>[];
    final confirmDay = p.toConfirm(me, now);
    if (confirmDay != null) out.add(_confirmCard(p, me, confirmDay, now));

    if (plan == null) {
      out.add(
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                p.once
                    ? L.t('Pick your day', 'اختاروا يوم التمرين')
                    : L.t('Agree on a time', 'اتفقوا على موعد'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.ink,
                ),
              ),
              SizedBox(height: 0.4.h),
              Text(
                p.overlap.isNotEmpty
                    ? L.t(
                        'You share ${p.overlap.length} free times — the app has a suggestion.',
                        'في ${p.overlap.length} أوقات فاضيين فيها انتو التنين، والتطبيق عنده اقتراح.',
                      )
                    : (p.availSet[me] ?? false)
                    ? L.t(
                        'Waiting for ${p.nameOf(other)} to set their times.',
                        'بانتظار ${p.nameOf(other)} يحدد أوقاته.',
                      )
                    : L.t(
                        'Each of you marks when you are free; the app suggests a time that fits both.',
                        'كل واحد بيحدد أوقاته، والتطبيق بيقترح وقت بيناسبكم انتو التنين.',
                      ),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  color: Hp.muted,
                  height: 1.45,
                ),
              ),
              SizedBox(height: 1.2.h),
              FilledButton(
                onPressed: () => _schedule(p),
                style: FilledButton.styleFrom(backgroundColor: Hp.ink),
                child: Text(
                  p.overlap.isNotEmpty
                      ? L.t('See the suggestion', 'شوف الاقتراح')
                      : L.t('Set my times', 'حدد أوقاتي'),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              SizedBox(height: 0.6.h),
              Text(
                L.t(
                  'No fixed time? Train when it suits and say «we trained together» after.',
                  'ما في موعد ثابت؟ تمرّنوا وقت ما يزبط، وبعدها أكّدوا «تمرّنا سوا».',
                ),
                style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.4),
              ),
            ],
          ),
        ),
      );
      if (confirmDay == null) out.add(_togetherToday(p, me, now));
      return out;
    }

    if (!plan.agreed) {
      final mine = plan.by == me;
      out.add(
        _Card(
          color: mine ? null : Hp.orangeBg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                mine
                    ? L.t(
                        'Waiting for ${p.nameOf(other)} to agree',
                        'بانتظار ${p.nameOf(other)} يوافق',
                      )
                    : L.t(
                        '${p.nameOf(other)} suggested a time',
                        '${p.nameOf(other)} اقترح موعد',
                      ),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w900,
                  color: mine ? Hp.muted : Hp.orangeText,
                ),
              ),
              SizedBox(height: 0.6.h),
              Text(
                plan.label(once: p.once),
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.ink,
                ),
              ),
              SizedBox(height: 1.2.h),
              Row(
                children: [
                  if (!mine) ...[
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy
                            ? null
                            : () => _run(
                                () => _repo.acceptPlan(p.id),
                                ok: L.t('Agreed ✓', 'اتفقتوا ✓'),
                              ),
                        style: FilledButton.styleFrom(backgroundColor: Hp.good),
                        child: Text(
                          L.t('Agree ✓', 'موافق ✓'),
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 2.w),
                  ],
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _schedule(p),
                      child: Text(
                        mine
                            ? L.t('Change it', 'عدّل')
                            : L.t('Suggest another', 'اقترح غيره'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      if (confirmDay == null) out.add(_togetherToday(p, me, now));
      return out;
    }

    final next = p.nextSession(now);
    if (next != null &&
        (confirmDay == null || buddyDayKey(next) != buddyDayKey(confirmDay))) {
      out.add(_sessionCard(p, me, next, now));
    } else if (next == null && confirmDay == null) {
      out.add(
        _Card(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  plan.label(once: p.once),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _schedule(p),
                child: Text(L.t('Change', 'تعديل')),
              ),
            ],
          ),
        ),
      );
    }
    return out;
  }

  /// Training together without a set time still counts — both say so.
  Widget _togetherToday(BuddyPair p, String me, DateTime now) {
    final day = buddyDayKey(now);
    final s = p.sessionOn(day);
    if (s.counted) {
      return _Card(
        color: Hp.goodBg,
        child: Text(
          L.t(
            'Counted: you trained together today 🤝',
            'انحسبت: تمرّنتوا سوا اليوم 🤝',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w900,
            color: Hp.goodText,
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: 1.4.h),
      child: OutlinedButton.icon(
        onPressed: _busy
            ? null
            : () => _run(
                () => _repo.confirm(p.id, day, 'together'),
                ok: L.t(
                  'Sent — it counts once ${p.nameOf(p.otherOf(me))} says so too.',
                  'انبعت، وبتنحسب لما ${p.nameOf(p.otherOf(me))} يأكد كمان.',
                ),
              ),
        icon: const AppGlyph(PhosphorIconsDuotone.handshake),
        label: Text(L.t('We trained together today', 'تمرّنا سوا اليوم')),
      ),
    );
  }

  String _rsvpLabel(String? a) => switch (a) {
    'coming' => L.t('coming 👍', 'جاي 👍'),
    'postpone' => L.t('wants to postpone', 'بدّه يأجّل'),
    'excuse' => L.t("can't make it 🙏", 'اعتذر 🙏'),
    _ => L.t('no answer yet', 'لسا ما ردّ'),
  };

  Widget _statusDot(String who, String? a) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 2.6.w,
        height: 2.6.w,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: a == 'coming'
              ? Hp.goodOnHero
              : (a == null ? Hp.onHeroMuted : Hp.orange),
        ),
      ),
      SizedBox(width: 1.4.w),
      Text(
        '$who: ${_rsvpLabel(a)}',
        style: TextStyle(
          fontSize: 12.5.sp,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    ],
  );

  Widget _sessionCard(BuddyPair p, String me, DateTime day, DateTime now) {
    final other = p.otherOf(me);
    final key = buddyDayKey(day);
    final s = p.sessionOn(key);
    final status = p.statusOn(key);
    final start = p.startOn(day);
    final today = key == buddyDayKey(now);
    String? soon;
    if (today && start != null) {
      final m = start.difference(now).inMinutes;
      if (m > 0 && m <= 120) soon = L.t('in $m min', 'بعد $m دقيقة');
      if (m <= 0) soon = L.t('now', 'هلّق');
    }
    Widget answer(String label, String value, {bool primary = false}) =>
        Expanded(
          child: Padding(
            padding: EdgeInsetsDirectional.only(end: 1.5.w),
            child: primary
                ? FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() => _repo.rsvp(p.id, key, value)),
                    style: FilledButton.styleFrom(
                      backgroundColor: Hp.orange,
                      padding: EdgeInsets.symmetric(vertical: 1.3.h),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.onOrange,
                      ),
                    ),
                  )
                : OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _run(
                            () => _repo.rsvp(p.id, key, value),
                            ok: L.t(
                              '${p.nameOf(other)} is told — no blame.',
                              'وصلت لـ ${p.nameOf(other)}، بدون لوم.',
                            ),
                          ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Hp.heroRaised),
                      padding: EdgeInsets.symmetric(vertical: 1.3.h),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
          ),
        );
    return Container(
      margin: EdgeInsets.only(bottom: 1.4.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  today
                      ? L.t('Your session today', 'تمرينكم اليوم')
                      : L.t('Your next session', 'تمرينكم الجاي'),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.onHeroMuted,
                  ),
                ),
              ),
              if (soon != null)
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 2.4.w,
                    vertical: 0.3.h,
                  ),
                  decoration: BoxDecoration(
                    color: Hp.goodOnHero.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    soon,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.goodOnHero,
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: 0.6.h),
          Text(
            '${_dayLabel(day, now)} · ${buddyTimeLabel(p.plan!.time)}',
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 1.2.h),
          Wrap(
            spacing: 4.w,
            runSpacing: 0.6.h,
            children: [
              _statusDot(L.t('You', 'إنت'), s.rsvp[me]),
              _statusDot(p.nameOf(other), s.rsvp[other]),
            ],
          ),
          SizedBox(height: 1.4.h),
          if (status == 'excused')
            Text(
              L.t(
                'Not this time 🙏 — next one on schedule.',
                'مش هالمرة 🙏، والموعد الجاي بمكانه.',
              ),
              style: TextStyle(
                fontSize: 14.sp,
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            )
          else if (status == 'postponed')
            Text(
              p.once
                  ? L.t(
                      'Postponed — pick a new day.',
                      'تأجّل، اختاروا يوم جديد.',
                    )
                  : L.t(
                      'Postponed this time. Agree on another day by message.',
                      'تأجّل هالمرة. اتفقوا على يوم تاني برسالة.',
                    ),
              style: TextStyle(
                fontSize: 14.sp,
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            )
          else if (s.rsvp[me] == null)
            Row(
              children: [
                answer(L.t('Coming 👍', 'جاي 👍'), 'coming', primary: true),
                answer(L.t('Postpone', 'تأجيل'), 'postpone'),
                answer(L.t("Can't", 'اعتذار'), 'excuse'),
              ],
            )
          else
            Text(
              L.t(
                'Each of you logs your own workout. Your weights are not shared.',
                'كل واحد بيسجّل تمرينه من حسابه. أوزانك ما بتنشارك.',
              ),
              style: TextStyle(fontSize: 12.5.sp, color: Hp.onHeroMuted),
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => _schedule(p),
              child: Text(
                L.t('Change the time', 'غيّر الموعد'),
                style: TextStyle(fontSize: 12.5.sp, color: Hp.onHeroMuted),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _confirmCard(BuddyPair p, String me, DateTime day, DateTime now) {
    final other = p.otherOf(me);
    final key = buddyDayKey(day);
    final theirs = p.sessionOn(key).out[other];
    return _Card(
      color: Hp.goodBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '🤝',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 24.sp),
          ),
          Text(
            L.t(
              'How was ${_dayLabel(day, now).toLowerCase()}\'s session?',
              'كيف كان تمرين ${_dayLabel(day, now)}؟',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          if (theirs == 'together') ...[
            SizedBox(height: 0.4.h),
            Text(
              L.t(
                '${p.nameOf(other)} said you trained together.',
                '${p.nameOf(other)} أكّد إنكم تمرّنتوا سوا.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5.sp, color: Hp.inkSoft),
            ),
          ],
          SizedBox(height: 1.2.h),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _run(
                    () => _repo.confirm(p.id, key, 'together'),
                    ok: L.t('🤝', '🤝'),
                  ),
            style: FilledButton.styleFrom(
              backgroundColor: Hp.good,
              padding: EdgeInsets.symmetric(vertical: 1.4.h),
            ),
            child: Text(
              L.t('We trained together ✓', 'تمرّنا سوا ✓'),
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900),
            ),
          ),
          SizedBox(height: 0.6.h),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() => _repo.confirm(p.id, key, 'postponed')),
                  child: Text(L.t('We postponed', 'أجّلنا')),
                ),
              ),
              SizedBox(width: 2.w),
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() => _repo.confirm(p.id, key, 'excused')),
                  child: Text(L.t("I couldn't make it", 'ما قدرت أجي')),
                ),
              ),
            ],
          ),
          SizedBox(height: 0.6.h),
          Text(
            L.t(
              '«I couldn\'t make it» reaches ${p.nameOf(other)} as «sorry, not this time 🙏» — no absence count, no blame.',
              '«ما قدرت أجي» بتوصل لـ ${p.nameOf(other)} كـ «اعتذر هالمرة 🙏» بس. بدون عدّاد غياب ولا لوم.',
            ),
            style: TextStyle(fontSize: 12.5.sp, color: Hp.inkSoft, height: 1.45),
          ),
        ],
      ),
    );
  }

  Widget _quick(BuddyPair p, String me, DateTime now) {
    final other = p.otherOf(me);
    final left = p.cheersLeft(me, now);
    final fromThem =
        p.lastCheerFrom == other &&
        p.lastCheerKey.isNotEmpty &&
        p.lastCheerAt != null &&
        now.difference(p.lastCheerAt!).inHours < 24;
    Widget chips(Map<String, (String, String)> m) => Wrap(
      spacing: 2.w,
      runSpacing: 1.h,
      children: [
        for (final k in m.keys)
          ActionChip(
            label: Text(buddyCheerText(k), style: TextStyle(fontSize: 12.5.sp)),
            onPressed: _busy || left == 0
                ? null
                : () => _run(
                    () => _repo.cheer(p.id, k),
                    ok: L.t('Sent 👍', 'انبعت 👍'),
                  ),
          ),
      ],
    );
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  L.t(
                    'Quick message to ${p.nameOf(other)}',
                    'رسالة سريعة لـ ${p.nameOf(other)}',
                  ),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                  ),
                ),
              ),
              Text(
                L.t('$left left today', 'باقيلك $left اليوم'),
                style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
              ),
            ],
          ),
          if (fromThem) ...[
            SizedBox(height: 0.8.h),
            Row(
              children: [
                Text(
                  '${p.nameOf(other)}: ',
                  style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                ),
                _pill(buddyCheerText(p.lastCheerKey), Hp.orangeBg, Hp.ink),
              ],
            ),
          ],
          SizedBox(height: 1.h),
          chips(kBuddyQuick),
          SizedBox(height: 1.h),
          chips(kBuddyCheers),
          SizedBox(height: 1.2.h),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => HumanCoachChatScreen(
                  chatId: p.chatId,
                  participantName: p.nameOf(other),
                ),
              ),
            ),
            icon: const AppGlyph(PhosphorIconsDuotone.chatCircle),
            label: Text(L.t('Private message', 'رسالة خاصة')),
          ),
        ],
      ),
    );
  }

  Widget _goal(BuddyPair p, DateTime now) {
    final n = p.togetherThisWeek(now);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  L.t('Your goal this week', 'هدفكم هالأسبوع'),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                  ),
                ),
              ),
              _pill(
                L.t('$n of ${p.target}', '$n من ${p.target}'),
                n >= p.target ? Hp.goodBg : Hp.orangeBg,
                n >= p.target ? Hp.goodText : Hp.orangeText,
              ),
            ],
          ),
          SizedBox(height: 0.3.h),
          Text(
            L.t(
              'Train together ${_times(p.target)}',
              'نتمرّن سوا ${_times(p.target)}',
            ),
            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
          ),
          SizedBox(height: 1.h),
          Row(
            children: [
              for (var i = 0; i < p.target; i++)
                Expanded(
                  child: Container(
                    height: 1.2.h,
                    margin: EdgeInsetsDirectional.only(
                      end: i == p.target - 1 ? 0 : 1.5.w,
                    ),
                    decoration: BoxDecoration(
                      color: i < n ? Hp.good : Hp.fill,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
            ],
          ),
          if (n >= p.target) ...[
            SizedBox(height: 0.8.h),
            Text(
              L.t('Done for the week 🎉', 'خلّصتوا هدف الأسبوع 🎉'),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w800,
                color: Hp.goodText,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _history(BuddyPair p, String me) {
    final other = p.otherOf(me);
    if (p.historyShared) {
      final weeks = p.startedAt == null
          ? 0
          : (DateTime.now().difference(p.startedAt!).inDays ~/ 7);
      Widget stat(String big, String small) => Expanded(
        child: Column(
          children: [
            Text(
              big,
              style: TextStyle(
                fontSize: 19.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
            Text(
              small,
              style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
            ),
          ],
        ),
      );
      return _Card(
        child: Row(
          children: [
            stat(
              '${p.togetherTotal}',
              L.t('times together', 'مرة تمرّنتوا سوا'),
            ),
            if (weeks > 0)
              stat(
                L.t(
                  '$weeks wk',
                  weeks == 1
                      ? 'أسبوع'
                      : weeks == 2
                      ? 'أسبوعين'
                      : weeks <= 10
                      ? '$weeks أسابيع'
                      : '$weeks أسبوع',
                ),
                L.t('as buddies', 'مع بعض'),
              ),
          ],
        ),
      );
    }
    final mine = p.shareHistory[me] ?? false;
    return _Card(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  L.t('Our sessions together', 'سجل تمارينّا المشتركة'),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                  ),
                ),
                SizedBox(height: 0.3.h),
                Text(
                  mine
                      ? L.t(
                          'Shown once ${p.nameOf(other)} agrees too.',
                          'بيظهر لما ${p.nameOf(other)} يوافق كمان.',
                        )
                      : L.t(
                          'How many times you trained together — shown only if you both agree.',
                          'عدد المرات اللي تمرّنتوا فيها سوا، بيظهر بس إذا الاتنين وافقوا.',
                        ),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    color: Hp.muted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: mine,
            activeThumbColor: Hp.orange,
            onChanged: _busy
                ? null
                : (v) => _run(() => _repo.settings(p.id, shareHistory: v)),
          ),
        ],
      ),
    );
  }

  Widget _badgeOffer(BuddyPair p) => Container(
    margin: EdgeInsets.only(bottom: 1.4.h),
    padding: EdgeInsets.all(4.w),
    decoration: BoxDecoration(
      color: Hp.hero,
      borderRadius: BorderRadius.circular(5.w),
    ),
    child: Column(
      children: [
        Text('🏅', style: TextStyle(fontSize: 30.sp)),
        Text(
          L.t('Active workout buddy', 'رفيق تمرين نشط'),
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w900,
            color: Colors.white,
          ),
        ),
        SizedBox(height: 0.4.h),
        Text(
          L.t(
            'You trained together ${p.togetherTotal} times! Show the badge on your gym profiles? Only if you both say yes — no names, no numbers.',
            'تمرّنتوا سوا ${p.togetherTotal} مرة! بدكم تظهر الشارة على ملفاتكم بالنادي؟ بس إذا الاتنين وافقوا، وبدون أسماء ولا أرقام.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12.5.sp,
            color: Hp.onHeroMuted,
            height: 1.45,
          ),
        ),
        SizedBox(height: 1.2.h),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: _busy
                    ? null
                    : () => _run(() => _repo.badge(p.id, show: true)),
                style: FilledButton.styleFrom(backgroundColor: Hp.orange),
                child: Text(
                  L.t('Yes, show it', 'آه، أظهرها'),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.onOrange,
                  ),
                ),
              ),
            ),
            SizedBox(width: 2.w),
            Expanded(
              child: OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _run(() => _repo.badge(p.id, show: false)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Hp.heroRaised),
                ),
                child: Text(L.t('Keep it ours', 'خليها إلنا')),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _settings(BuddyPair p, String me) {
    Widget sw(
      String title,
      String? sub,
      bool value,
      Future<void> Function(bool) set,
    ) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      activeThumbColor: Hp.orange,
      title: Text(
        title,
        style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700),
      ),
      subtitle: sub == null
          ? null
          : Text(
              sub,
              style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
            ),
      value: value,
      onChanged: _busy ? null : (v) => _run(() => set(v)),
    );
    return _Card(
      child: Column(
        children: [
          sw(
            L.t('Mute reminders', 'اكتم التذكيرات'),
            L.t('No reminder before a session', 'ما بيوصلك تذكير قبل الموعد'),
            p.muteReminders[me] ?? false,
            (v) => _repo.settings(p.id, muteReminders: v),
          ),
          sw(
            L.t('Mute quick messages', 'اكتم الرسائل والتشجيع'),
            null,
            p.muted[me] ?? false,
            (v) => _repo.settings(p.id, muted: v),
          ),
          sw(
            L.t('Hide my commitment', 'خبّي التزامي'),
            L.t(
              'Your buddy does not see when you train on your own',
              'رفيقك ما بيشوف إذا تمرّنت لحالك',
            ),
            p.hideProgress[me] ?? false,
            (v) => _repo.settings(p.id, hideProgress: v),
          ),
          sw(
            L.t('Share my workout summary', 'شارك ملخص تمريني'),
            L.t(
              'Exercise names only, never weights',
              'أسماء التمارين بس، بدون أوزان',
            ),
            p.shareWorkout[me] ?? false,
            (v) => _repo.settings(p.id, shareWorkout: v),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              L.t('My free times', 'أوقاتي المتاحة'),
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700),
            ),
            trailing: const AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true),
            onTap: () => _schedule(p),
          ),
          if (!p.once)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                L.t('Our weekly goal', 'هدفنا سوا'),
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700),
              ),
              trailing: DropdownButton<int>(
                value: kBuddyTargets.contains(p.target) ? p.target : null,
                hint: Text('${p.target}'),
                items: [
                  for (final t in kBuddyTargets)
                    DropdownMenuItem(
                      value: t,
                      child: Text(
                        L.t('${_times(t)} a week', '${_times(t)} بالأسبوع'),
                      ),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (t) => t == null
                          ? null
                          : _run(() => _repo.settings(p.id, target: t)),
              ),
            ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.color});
  final Widget child;
  final Color? color;

  @override
  // A Material, not a decorated box: the switches and tiles inside paint
  // their ink on it.
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: 1.4.h),
    child: Material(
      color: color ?? Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4.w),
        side: color == null
            ? const BorderSide(color: Hp.line)
            : BorderSide.none,
      ),
      child: Padding(padding: EdgeInsets.all(4.w), child: child),
    ),
  );
}

class _BuddyHeader extends ConsumerWidget {
  const _BuddyHeader({required this.uid, required this.name});
  final String uid;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pic = ref.watch(buddyPictureProvider(uid)).asData?.value;
    return Column(
      children: [
        UserAvatar(
          size: 18.w,
          photoUrl: pic?.photoUrl,
          avatarId: pic?.avatarId,
          initials: name.isEmpty ? '' : name.characters.first,
        ),
        SizedBox(height: 0.8.h),
        Text(
          name,
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
          ),
        ),
      ],
    );
  }
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.6.h),
    child: Text(
      L.t(
        'Your buddy sees your first name, your answer to a session, the sessions you did together, and whether you trained today (you can hide it). Never your weights, measurements, plan, food, injuries or place — nor your whole week, only the times you both are free. There are no ratings. You can mute, pause, end, block or report any time.',
        'رفيقك بيشوف اسمك الأول، وردّك على الموعد، والمرات اللي تمرّنتوا فيها سوا، وإذا تمرّنت اليوم (وبتقدر تخبّيها). ما بيشوف أبداً أوزانك ولا قياساتك ولا خطتك ولا أكلك ولا إصاباتك ولا مكانك، ولا جدولك كامل، بس الأوقات اللي فاضيين فيها انتو التنين. ما في تقييم. بتقدر تكتم أو توقّف أو تنهي أو تحظر أو تبلّغ وقت ما بدك.',
      ),
      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.5),
    ),
  );
}

/// Pick a gym mate, the kind of partnership and (for a standing buddy) the
/// goal together. Pops (mate, kind, target).
class _InviteSheet extends ConsumerStatefulWidget {
  const _InviteSheet({required this.canOngoing, required this.canOnce});
  final bool canOngoing;
  final bool canOnce;

  @override
  ConsumerState<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<_InviteSheet> {
  String _q = '';
  late String _kind = widget.canOngoing ? 'ongoing' : 'once';
  int _target = 2;

  Widget _option(
    String kind,
    String icon,
    String title,
    String sub,
    bool enabled,
  ) {
    final on = _kind == kind;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: InkWell(
        borderRadius: BorderRadius.circular(4.w),
        onTap: enabled ? () => setState(() => _kind = kind) : null,
        child: Container(
          margin: EdgeInsets.only(bottom: 1.h),
          padding: EdgeInsets.all(3.w),
          decoration: BoxDecoration(
            color: on ? Hp.orangeBg : Colors.white,
            borderRadius: BorderRadius.circular(4.w),
            border: Border.all(color: on ? Hp.orange : Hp.line, width: 1.5),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppGlyph(
                on
                    ? PhosphorIconsDuotone.radioButton
                    : PhosphorIconsDuotone.circle,
                color: on ? Hp.orange : Hp.faint,
              ),
              SizedBox(width: 2.w),
              Text(icon, style: TextStyle(fontSize: 19.sp)),
              SizedBox(width: 2.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.ink,
                      ),
                    ),
                    Text(
                      sub,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: Hp.muted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mates = ref.watch(gymMatesProvider).asData?.value;
    final q = _q.trim().toLowerCase();
    final list = [
      for (final m in mates ?? const <GymMate>[])
        if (q.isEmpty || m.name.toLowerCase().contains(q)) m,
    ];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => Padding(
        padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
        child: CustomScrollView(
          controller: scroll,
          slivers: [
            SliverList.list(
              children: [
                Text(
                  L.t('Invite a buddy', 'ادعُ رفيق'),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                  ),
                ),
                SizedBox(height: 1.2.h),
                Text(
                  L.t('What kind?', 'شو نوع الشراكة؟'),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.muted,
                  ),
                ),
                SizedBox(height: 0.6.h),
                _option(
                  'once',
                  '🗓️',
                  L.t('One workout together', 'تمرين مشترك لمرة وحدة'),
                  L.t(
                    'Agree on one day; it ends by itself after.',
                    'تتفقوا على يوم واحد وبعده بتخلص لحالها.',
                  ),
                  widget.canOnce,
                ),
                _option(
                  'ongoing',
                  '🤝',
                  L.t('Standing buddy', 'رفيق التزام دائم'),
                  L.t(
                    'Set days each week and a goal together. Stop any time.',
                    'أيام ثابتة كل أسبوع وهدف مشترك. بتوقفوها وقت ما بدكم.',
                  ),
                  widget.canOngoing,
                ),
                if (_kind == 'ongoing') ...[
                  SizedBox(height: 0.4.h),
                  Text(
                    L.t('Together, a week', 'هدفكم سوا بالأسبوع'),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.muted,
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Wrap(
                    spacing: 2.w,
                    children: [
                      for (final t in kBuddyTargets)
                        ChoiceChip(
                          selected: _target == t,
                          selectedColor: Hp.orangeBg,
                          label: Text(
                            _BuddyScreenState._times(t),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          onSelected: (_) => setState(() => _target = t),
                        ),
                    ],
                  ),
                ],
                SizedBox(height: 1.4.h),
                TextField(
                  onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
                  decoration: InputDecoration(
                    hintText: L.t(
                      'Search players of your gym',
                      'دوّر على لاعب من ناديك',
                    ),
                    prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass),
                    filled: true,
                    fillColor: Hp.fill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(3.w),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                SizedBox(height: 0.8.h),
                Text(
                  L.t(
                    'They see your name and the kind of partnership only. Your weights and workouts stay yours.',
                    'بيشوف اسمك ونوع الشراكة بس. أوزانك وتمارينك بتضل إلك.',
                  ),
                  style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                ),
              ],
            ),
            if (mates == null)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: CircularProgressIndicator(color: Hp.orange),
                  ),
                ),
              )
            else
              SliverList.builder(
                itemCount: list.length,
                itemBuilder: (c, i) {
                  final m = list[i];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: UserAvatar(
                      size: 11.w,
                      photoUrl: m.photoUrl,
                      avatarId: m.avatarId,
                      initials: m.name.characters.first,
                    ),
                    title: Text(
                      m.name,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    trailing: TextButton(
                      onPressed: () =>
                          Navigator.pop(context, (m, _kind, _target)),
                      child: Text(
                        L.t('Invite', 'ادعُ'),
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
