part of '../buddy_screen.dart';

extension _BuddyScreenStateGoal on _BuddyScreenState {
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
              'Train together ${_BuddyScreenState._times(p.target)}',
              'نتمرّن سوا ${_BuddyScreenState._times(p.target)}',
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
                        L.t('${_BuddyScreenState._times(t)} a week', '${_BuddyScreenState._times(t)} بالأسبوع'),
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
