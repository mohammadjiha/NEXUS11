import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../auth/data/auth_repository.dart';
import '../../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../community/data/repositories/community_repository.dart';
import '../../profile/data/avatar_catalog.dart';
import '../data/buddy_repository.dart';
import '../models/buddy_pair.dart';

/// «رفيق الالتزام» — invite a player of your gym, agree on a weekly goal,
/// see each other's "done today" and count, and cheer. Nothing else about
/// either player is shown: no weights, plan, food, injuries, times or place.
class BuddyScreen extends ConsumerStatefulWidget {
  const BuddyScreen({super.key});

  @override
  ConsumerState<BuddyScreen> createState() => _BuddyScreenState();
}

class _BuddyScreenState extends ConsumerState<BuddyScreen> {
  bool _busy = false;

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
        'YOU_HAVE_ONE' => L.t('You already have a buddy.', 'عندك رفيق أصلاً.'),
        'THEY_HAVE_ONE' => L.t('They already have a buddy.',
            'هاللاعب عنده رفيق هلّق.'),
        'BLOCKED' => L.t("This invite can't be sent.", 'ما بينفع تبعت هالدعوة.'),
        'RECENTLY_DECLINED' => L.t(
            'They passed lately — try someone else, or later.',
            'ما قدر مؤخراً — جرّب حدا تاني، أو بعدين.'),
        'CHEER_LIMIT' => L.t('That is today\'s cheers — more tomorrow.',
            'خلصت تشجيعات اليوم — بكرا في كمان.'),
        'NOT_IN_GYM' => L.t('Only players of your gym.', 'بس لاعبين ناديك.'),
        _ => L.t('Could not do it — try again.', 'ما زبط، جرّب كمان مرة.'),
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _invite() async {
    final pick = await showModalBottomSheet<(GymMate, int)>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (_) => const _InviteSheet(),
    );
    if (pick == null) return;
    await _run(
      () => _repo.invite(pick.$1.uid, pick.$2),
      ok: L.t('Invite sent to ${pick.$1.name}.', 'انبعتت الدعوة لـ ${pick.$1.name}.'),
    );
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(L.t('Cancel', 'إلغاء'))),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(action, style: const TextStyle(color: Ax.danger))),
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
              hintText: L.t('What happened?', 'شو صار؟')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(L.t('Report and block', 'بلّغ واحظر'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final user = ref.read(currentUserModelProvider).asData?.value;
    final other = p.otherOf(me);
    await _run(() async {
      await ref.read(communityRepositoryProvider).reportContent(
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
    }, ok: L.t('Reported. The buddy link is over.', 'انبعت البلاغ، والربط انتهى.'));
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authStateProvider).asData?.value?.uid ?? '';
    final loading = !ref.watch(myBuddyPairsProvider).hasValue;
    final p = ref.watch(myBuddyProvider);
    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        foregroundColor: Ax.ink,
        elevation: 0,
        title: Text(L.t('Workout buddy', 'رفيق الالتزام'),
            style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900)),
        actions: [
          if (p != null && p.active)
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'end':
                    if (await _confirm(
                        L.t('End the buddy link?', 'تنهي الربط؟'),
                        L.t('Your buddy is not notified — they just see it ended.',
                            'رفيقك ما بيوصله إشعار — بس بيشوف إنه انتهى.'),
                        L.t('End', 'إنهاء'))) {
                      await _run(() => _repo.end(p.id),
                          ok: L.t('Ended.', 'انتهى الربط.'));
                    }
                  case 'block':
                    if (await _confirm(
                        L.t('Block your buddy?', 'تحظر رفيقك؟'),
                        L.t('The link ends and they cannot invite you again.',
                            'الربط بينتهي وما بيقدر يدعيك كمان مرة.'),
                        L.t('Block', 'حظر'))) {
                      await _run(() => _repo.end(p.id, block: true),
                          ok: L.t('Blocked.', 'انحظر.'));
                    }
                  case 'report':
                    await _report(p, me);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'end', child: Text(L.t('End the link', 'إنهاء الربط'))),
                PopupMenuItem(value: 'block', child: Text(L.t('Block', 'حظر'))),
                PopupMenuItem(value: 'report', child: Text(L.t('Report', 'تبليغ'))),
              ],
            ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: Ax.orange))
          : ListView(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
              children: [
                if (p == null || p.status == 'ended')
                  ..._none(p, me)
                else if (p.pending)
                  ..._pending(p, me)
                else
                  ..._active(p, me),
              ],
            ),
    );
  }

  List<Widget> _none(BuddyPair? endedByOther, String me) => [
        if (endedByOther != null)
          _Card(
            color: Ax.fill,
            child: Text(
              L.t('Your buddy link with ${endedByOther.nameOf(endedByOther.otherOf(me))} ended. You can invite someone else any time.',
                  'الربط مع ${endedByOther.nameOf(endedByOther.otherOf(me))} انتهى. بتقدر تدعي حدا تاني وقت ما بدك.'),
              style: TextStyle(fontSize: 13.5.sp, color: Ax.inkSoft, height: 1.45),
            ),
          ),
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.handshake_rounded, size: 34.sp, color: Ax.orangeText),
              SizedBox(height: 1.h),
              Text(
                L.t('Train with a buddy', 'تمرّن مع رفيق'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 18.sp, fontWeight: FontWeight.w900, color: Ax.ink),
              ),
              SizedBox(height: 0.8.h),
              Text(
                L.t(
                  'Pick a player of your gym. Once they accept, you share a weekly goal — "3 workouts this week" — and each of you sees when the other trained, and can cheer them on.',
                  'اختار لاعب من ناديك. لما يقبل، بيصير عندكم هدف أسبوعي مشترك — «3 تمارين هالأسبوع» — وكل واحد بيشوف إذا التاني تمرّن، وبيقدر يشجّعه.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5.sp, color: Ax.muted, height: 1.5),
              ),
              SizedBox(height: 2.h),
              FilledButton.icon(
                onPressed: _busy ? null : _invite,
                icon: const Icon(Icons.person_add_alt_1_rounded, color: Ax.onOrange),
                label: Text(L.t('Invite a player you know', 'ادعُ لاعب بتعرفه'),
                    style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w900,
                        color: Ax.onOrange)),
                style: FilledButton.styleFrom(
                  backgroundColor: Ax.orange,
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
    return [
      _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BuddyHeader(uid: other, name: p.nameOf(other)),
            SizedBox(height: 1.4.h),
            Text(
              iInvited
                  ? L.t('Waiting for ${p.nameOf(other)} to accept. Goal: ${p.target} workouts a week.',
                      'بانتظار موافقة ${p.nameOf(other)}. الهدف: ${p.target} تمارين بالأسبوع.')
                  : L.t('${p.nameOf(other)} wants to be your workout buddy: ${p.target} workouts a week, cheering each other on.',
                      '${p.nameOf(other)} بدّه يكون رفيق التزامك: ${p.target} تمارين بالأسبوع، وكل واحد بيشجّع التاني.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14.sp, color: Ax.inkSoft, height: 1.5),
            ),
            SizedBox(height: 2.h),
            if (iInvited)
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _run(() => _repo.end(p.id),
                        ok: L.t('Invite cancelled.', 'انلغت الدعوة.')),
                child: Text(L.t('Cancel the invite', 'إلغاء الدعوة')),
              )
            else ...[
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _run(() => _repo.respond(p.id, accept: true),
                        ok: L.t("You're buddies now 🤝", 'صرتوا رفقاء التزام 🤝')),
                style: FilledButton.styleFrom(
                  backgroundColor: Ax.orange,
                  padding: EdgeInsets.symmetric(vertical: 1.5.h),
                ),
                child: Text(L.t('Accept', 'قبول'),
                    style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w900,
                        color: Ax.onOrange)),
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

  List<Widget> _active(BuddyPair p, String me) {
    final now = DateTime.now();
    final other = p.otherOf(me);
    final mine = p.progressOf(me, now);
    final theirs = p.progressOf(other, now);
    final theyHide = p.hideProgress[other] ?? false;
    final iHide = p.hideProgress[me] ?? false;
    final iMuted = p.muted[me] ?? false;
    final cheersLeft = p.cheersLeft(me, now);
    final cheerForMe = p.lastCheerFrom == other && p.lastCheerKey.isNotEmpty &&
        p.lastCheerAt != null &&
        now.difference(p.lastCheerAt!).inHours < 48;

    return [
      _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BuddyHeader(uid: other, name: p.nameOf(other)),
            SizedBox(height: 1.6.h),
            Text(
              L.t('This week: ${p.target} workouts each',
                  'هدف الأسبوع: ${p.target} تمارين لكل واحد'),
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 14.5.sp, fontWeight: FontWeight.w900, color: Ax.ink),
            ),
            SizedBox(height: 1.4.h),
            _ProgressRow(
              label: L.t('You', 'إنت'),
              done: mine,
              target: p.target,
              today: p.doneToday(me, now),
            ),
            SizedBox(height: 1.h),
            theyHide
                ? Text(
                    L.t('${p.nameOf(other)} keeps their count private${p.doneToday(other, now) ? ' — trained today 💪' : ''}.',
                        '${p.nameOf(other)} مخبّي العدد${p.doneToday(other, now) ? ' — تمرّن اليوم 💪' : ''}.'),
                    style: TextStyle(fontSize: 13.sp, color: Ax.muted),
                  )
                : _ProgressRow(
                    label: p.nameOf(other),
                    done: theirs,
                    target: p.target,
                    today: p.doneToday(other, now),
                  ),
            SizedBox(height: 1.8.h),
            if (!p.doneToday(me, now))
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                          await _repo.done(p.id);
                        }, ok: L.t('Counted 💪', 'انحسب 💪')),
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: Text(L.t('I did my workout', 'أنجزت تمريني')),
              )
            else
              Text(
                L.t('Today counted ✅', 'تمرين اليوم انحسب ✅'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.goodText),
              ),
            SizedBox(height: 0.4.h),
            Text(
              L.t('Workouts you log in the app count by themselves.',
                  'التمارين اللي بتسجّلها بالتطبيق بتنحسب لحالها.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5.sp, color: Ax.muted),
            ),
          ],
        ),
      ),
      if (cheerForMe)
        _Card(
          color: Ax.orangeBg,
          child: Text(
            '${p.nameOf(other)}: ${buddyCheerText(p.lastCheerKey)}',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.ink),
          ),
        ),
      _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(L.t('Cheer ${p.nameOf(other)} on', 'شجّع ${p.nameOf(other)}'),
                style: TextStyle(
                    fontSize: 14.5.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
            SizedBox(height: 0.3.h),
            Text(
              L.t('$cheersLeft left today', 'باقيلك $cheersLeft اليوم'),
              style: TextStyle(fontSize: 12.sp, color: Ax.muted),
            ),
            SizedBox(height: 1.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: [
                for (final k in kBuddyCheers.keys)
                  ActionChip(
                    label: Text(buddyCheerText(k),
                        style: TextStyle(fontSize: 13.sp)),
                    onPressed: _busy || cheersLeft == 0
                        ? null
                        : () => _run(() => _repo.cheer(p.id, k),
                            ok: L.t('Sent 👍', 'انبعت 👍')),
                  ),
              ],
            ),
            SizedBox(height: 1.2.h),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => HumanCoachChatScreen(
                  chatId: p.chatId,
                  participantName: p.nameOf(other),
                ),
              )),
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              label: Text(L.t('Private message', 'رسالة خاصة')),
            ),
          ],
        ),
      ),
      _Card(
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: Ax.orange,
              title: Text(L.t('Mute buddy notifications', 'اكتم إشعارات الرفيق'),
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700)),
              value: iMuted,
              onChanged: _busy
                  ? null
                  : (v) => _run(() => _repo.settings(p.id, muted: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: Ax.orange,
              title: Text(L.t('Hide my count', 'خبّي العدد تبعي'),
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700)),
              subtitle: Text(
                  L.t('Your buddy only sees that you trained.',
                      'رفيقك بيشوف بس إنك تمرّنت.'),
                  style: TextStyle(fontSize: 12.sp, color: Ax.muted)),
              value: iHide,
              onChanged: _busy
                  ? null
                  : (v) => _run(() => _repo.settings(p.id, hideProgress: v)),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(L.t('Weekly goal', 'هدف الأسبوع'),
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700)),
              trailing: DropdownButton<int>(
                value: kBuddyTargets.contains(p.target) ? p.target : null,
                hint: Text('${p.target}'),
                items: [
                  for (final t in kBuddyTargets)
                    DropdownMenuItem(
                        value: t,
                        child: Text(L.t('$t a week', '$t بالأسبوع'))),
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
      ),
      const _PrivacyNote(),
    ];
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.color});
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
        margin: EdgeInsets.only(bottom: 1.4.h),
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: color ?? Colors.white,
          borderRadius: BorderRadius.circular(4.w),
          border: color == null ? Border.all(color: Ax.line) : null,
        ),
        child: child,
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
        Text(name,
            style: TextStyle(
                fontSize: 17.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
      ],
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({
    required this.label,
    required this.done,
    required this.target,
    required this.today,
  });
  final String label;
  final int done;
  final int target;
  final bool today;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          SizedBox(
            width: 22.w,
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.ink)),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: target == 0 ? 0 : (done / target).clamp(0.0, 1.0),
                minHeight: 1.2.h,
                backgroundColor: Ax.fill,
                color: done >= target ? Ax.good : Ax.orange,
              ),
            ),
          ),
          SizedBox(width: 2.w),
          Text('$done/$target${today ? ' 💪' : ''}',
              style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.ink)),
        ],
      );
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote();

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.6.h),
        child: Text(
          L.t(
            'Your buddy only sees your first name, whether you trained today and your count toward the goal (you can hide it). Never your weights, measurements, plan, food, injuries, times or place. No penalty if you miss a week. You can mute, end, block or report any time.',
            'رفيقك بيشوف بس اسمك الأول، وإذا تمرّنت اليوم، وعددك بالهدف (وبتقدر تخبّيه). ما بيشوف أبداً أوزانك ولا قياساتك ولا خطتك ولا أكلك ولا إصاباتك ولا أوقاتك ولا مكانك. ما في أي عقوبة إذا ما لحقت أسبوع. بتقدر تكتم أو تنهي أو تحظر أو تبلّغ وقت ما بدك.',
          ),
          style: TextStyle(fontSize: 12.sp, color: Ax.muted, height: 1.5),
        ),
      );
}

/// Pick a gym mate and the weekly goal. Pops (mate, target).
class _InviteSheet extends ConsumerStatefulWidget {
  const _InviteSheet();

  @override
  ConsumerState<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<_InviteSheet> {
  String _q = '';
  int _target = 3;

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
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => Padding(
        padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(L.t('Invite a buddy', 'ادعُ رفيق'),
                style: TextStyle(
                    fontSize: 17.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
            SizedBox(height: 1.h),
            Text(L.t('Weekly goal', 'هدف الأسبوع'),
                style: TextStyle(
                    fontSize: 13.sp, fontWeight: FontWeight.w800, color: Ax.muted)),
            SizedBox(height: 0.5.h),
            Wrap(
              spacing: 2.w,
              children: [
                for (final t in kBuddyTargets)
                  ChoiceChip(
                    selected: _target == t,
                    selectedColor: Ax.orangeBg,
                    label: Text(L.t('$t a week', '$t بالأسبوع'),
                        style: TextStyle(
                            fontSize: 13.5.sp, fontWeight: FontWeight.w800)),
                    onSelected: (_) => setState(() => _target = t),
                  ),
              ],
            ),
            SizedBox(height: 1.4.h),
            TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(
                hintText: L.t('Search players of your gym', 'دوّر على لاعب من ناديك'),
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: Ax.fill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.w),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            SizedBox(height: 0.8.h),
            Expanded(
              child: mates == null
                  ? const Center(
                      child: CircularProgressIndicator(color: Ax.orange))
                  : ListView.builder(
                      controller: scroll,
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
                          title: Text(m.name,
                              style: TextStyle(
                                  fontSize: 14.5.sp,
                                  fontWeight: FontWeight.w700)),
                          trailing: TextButton(
                            onPressed: () =>
                                Navigator.pop(context, (m, _target)),
                            child: Text(L.t('Invite', 'ادعُ'),
                                style: TextStyle(
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w900)),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
