part of '../buddy_screen.dart';

extension _BuddyScreenStatePlan on _BuddyScreenState {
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
}
