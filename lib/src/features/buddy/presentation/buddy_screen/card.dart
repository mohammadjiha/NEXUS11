part of '../buddy_screen.dart';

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
