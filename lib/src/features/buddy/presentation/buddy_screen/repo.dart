part of '../buddy_screen.dart';

extension _BuddyScreenStateRepo on _BuddyScreenState {
  BuddyRepository get _repo => ref.read(buddyRepositoryProvider);

  Future<void> _run(Future<void> Function() f, {String? ok}) async {
    if (_busy) return;
    _rebuild(() => _busy = true);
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
      if (mounted) _rebuild(() => _busy = false);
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
            onSelected: (_) => _rebuild(() => _pairId = x.id),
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
            'a standing buddy — ${_BuddyScreenState._times(p.target)} together a week',
            'رفيق التزام دائم: تتمرّنوا سوا ${_BuddyScreenState._times(p.target)} بالأسبوع',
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
                  onPressed: () => _rebuild(() => _checkInLater.add(p.id)),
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
}
