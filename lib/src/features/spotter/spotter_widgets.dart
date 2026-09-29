import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/nexus_athletic.dart';
import '../../core/widgets/app_snackbar.dart';
import '../auth/data/auth_repository.dart';
import '../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../user/models/user_model.dart';
import 'spotter_service.dart';

bool _isStaff(UserModel? u) =>
    const {'coach', 'owner', 'admin', 'gym_admin'}
        .contains((u?.role ?? '').toLowerCase());

String _mmss(Duration d) {
  final s = d.inSeconds.clamp(0, 5999);
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// "I take spot requests" (member) / "I'm on duty" (coach).
///
/// Turning it on checks the phone is inside the gym, then records presence
/// for 2 hours (4 for staff). It is off by default and stays the member's
/// choice; while on, it quietly renews itself whenever the app is opened in
/// the gym.
class SpotAvailabilityCard extends ConsumerStatefulWidget {
  const SpotAvailabilityCard({super.key, this.dark = false});

  /// Coach screens use a white card on grey; the player's use the Ax card.
  final bool dark;

  @override
  ConsumerState<SpotAvailabilityCard> createState() =>
      _SpotAvailabilityCardState();
}

class _SpotAvailabilityCardState extends ConsumerState<SpotAvailabilityCard> {
  bool _busy = false;
  bool _refreshed = false;

  Future<void> _toggle(UserModel me, bool on) async {
    final gymId = me.gymId;
    if (gymId == null || gymId.isEmpty) return;
    setState(() => _busy = true);
    try {
      if (on) {
        final c = await SpotterService.markPresent(
          gymId: gymId,
          uid: me.uid,
          accepting: true,
          hours: _isStaff(me) ? 4 : 2,
        );
        if (!mounted) return;
        if (!c.inside) {
          AppSnackbar.auto(context, c.message);
          return;
        }
        await SpotterService.setAcceptingPref(true);
      } else {
        await SpotterService.setAcceptingPref(false);
        await SpotterService.clearPresence(gymId, me.uid);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = me?.gymId;
    if (me == null || gymId == null || gymId.isEmpty) {
      return const SizedBox.shrink();
    }
    if (!_refreshed) {
      _refreshed = true;
      SpotterService.refreshQuietly(gymId: gymId, uid: me.uid);
    }
    final pres = ref.watch(spotPresenceProvider((gymId, me.uid))).asData?.value;
    final on = pres != null && pres.$1;
    final staff = _isStaff(me);
    final stats = staff ? null : ref.watch(spotterStatsProvider(me.uid)).asData?.value;

    final title = staff
        ? L.t('On duty for spot requests', 'مناوب لطلبات المساندة')
        : L.t('I take spot requests', 'بستقبل طلبات مساندة');
    final String sub;
    if (on) {
      final t = TimeOfDay.fromDateTime(pres.$2).format(context);
      sub = L.t('In the gym · until $t', 'بالنادي · لحد $t');
    } else {
      sub = staff
          ? L.t('Members in the gym can ask you for a spot',
              'اللاعبين بالنادي بيقدروا يطلبوا منك مساندة')
          : L.t('Help members at your level or below with a spot',
              'ساعد لاعبين بمستواك أو أقل لما يحتاجوا مساندة');
    }

    return Container(
      margin: EdgeInsets.only(bottom: 1.6.h),
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.4.h),
      decoration: widget.dark
          ? BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4.w),
              border: Border.all(color: const Color(0xFFE5E5EA)),
            )
          : Ax.card,
      child: Row(
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: on ? Ax.goodBg : Ax.fill,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.back_hand_rounded,
              size: 16.sp,
              color: on ? Ax.goodText : Ax.muted,
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Ax.ink,
                        ),
                      ),
                    ),
                    if (stats != null && stats.$3) ...[
                      SizedBox(width: 1.5.w),
                      Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 2.w, vertical: 0.2.h),
                        decoration: BoxDecoration(
                          color: Ax.orangeBg,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          L.t('Trusted', 'موثوق'),
                          style: TextStyle(
                            fontSize: 10.5.sp,
                            fontWeight: FontWeight.w900,
                            color: Ax.orangeText,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  stats != null && stats.$1 > 0 && !on
                      ? L.t('You have helped ${stats.$1} times',
                          'ساعدت ${stats.$1} مرات')
                      : sub,
                  style: TextStyle(fontSize: 12.sp, color: Ax.muted),
                ),
              ],
            ),
          ),
          _busy
              ? SizedBox(
                  width: 18.sp,
                  height: 18.sp,
                  child: const CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Ax.orange,
                  ),
                )
              : Switch.adaptive(
                  value: on,
                  activeTrackColor: Ax.orange,
                  onChanged: (v) => _toggle(me, v),
                ),
        ],
      ),
    );
  }
}

/// The requester's flow: fill in → waiting → accepted → rate.
class SpotRequestSheet extends ConsumerStatefulWidget {
  const SpotRequestSheet({super.key, this.exercise = '', this.weight = 0});
  final String exercise;
  final double weight;

  static Future<void> show(BuildContext context,
      {String exercise = '', double weight = 0}) {
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (_) => SpotRequestSheet(exercise: exercise, weight: weight),
    );
  }

  @override
  ConsumerState<SpotRequestSheet> createState() => _SpotRequestSheetState();
}

class _SpotRequestSheetState extends ConsumerState<SpotRequestSheet> {
  late final _exercise = TextEditingController(text: widget.exercise);
  late final _weight = TextEditingController(
    text: widget.weight > 0
        ? widget.weight.toString().replaceAll(RegExp(r'\.0$'), '')
        : '',
  );
  final _place = TextEditingController();
  String? _requestId;
  bool _sending = false;
  String? _error;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _requestId != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _exercise.dispose();
    _weight.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _send(UserModel me) async {
    final gymId = me.gymId;
    if (gymId == null || gymId.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      // The requester must be inside the gym too.
      final c = await SpotterService.markPresent(
        gymId: gymId,
        uid: me.uid,
        accepting: await SpotterService.acceptingPref(),
      );
      if (!c.inside) {
        setState(() => _error = c.message);
        return;
      }
      final id = await SpotterService.createRequest(
        gymId: gymId,
        uid: me.uid,
        firstName: (me.firstName ?? '').trim(),
        exercise: _exercise.text.trim(),
        weight: double.tryParse(_weight.text.trim().replaceAll(',', '.')) ?? 0,
        place: _place.text.trim(),
      );
      setState(() => _requestId = id);
    } catch (_) {
      setState(() => _error = L.t('Could not send. Try again.',
          'ما انبعت الطلب. جرّب كمان مرة.'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 1.2.h, 5.w, 3.h + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 0.6.h,
                decoration: BoxDecoration(
                  color: Ax.line,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            SizedBox(height: 2.h),
            if (_requestId == null)
              _form(me)
            else
              _live(me, _requestId!),
          ],
        ),
      ),
    );
  }

  InputDecoration _dec(String label) => InputDecoration(
    labelText: label,
    filled: true,
    fillColor: Ax.fill,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(3.w),
      borderSide: BorderSide.none,
    ),
  );

  Widget _form(UserModel? me) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          L.t('Need a spot?', 'حدا يسنّدني؟'),
          style: TextStyle(
            fontSize: 20.sp,
            fontWeight: FontWeight.w900,
            color: Ax.ink,
          ),
        ),
        SizedBox(height: 0.6.h),
        Text(
          L.t(
            'Goes to the coach on duty and to members in the gym who can '
                'help. No phone numbers are shared.',
            'بيوصل للمدرب المناوب وللاعبين الموجودين بالنادي اللي بيقدروا '
                'يساعدوا. ما في أرقام هواتف بتنشارك.',
          ),
          style: TextStyle(fontSize: 12.5.sp, color: Ax.muted, height: 1.4),
        ),
        SizedBox(height: 2.h),
        TextField(
          controller: _exercise,
          style: Ax.body,
          decoration: _dec(L.t('Exercise', 'التمرين')),
        ),
        SizedBox(height: 1.2.h),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _weight,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: Ax.body,
                decoration: _dec(L.t('Weight (kg)', 'الوزن (كغ)')),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _place,
                maxLength: 80,
                style: Ax.body,
                decoration: _dec(L.t('Where are you?', 'وين إنت؟')).copyWith(
                  hintText: L.t('e.g. bench by the mirrors',
                      'مثلاً البنش جنب المرايات'),
                  counterText: '',
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 1.4.h),
        Container(
          padding: EdgeInsets.all(3.w),
          decoration: BoxDecoration(
            color: Ax.warnBg,
            borderRadius: BorderRadius.circular(3.w),
          ),
          child: Text(
            L.t(
              'Spotting is a shared responsibility. For very heavy lifts, '
                  'ask a coach.',
              'المساندة مسؤولية الطرفين. للأوزان الثقيلة جداً، الأفضل تطلب المدرب.',
            ),
            style: TextStyle(fontSize: 12.sp, color: Ax.warn, height: 1.4),
          ),
        ),
        if (_error != null) ...[
          SizedBox(height: 1.2.h),
          Text(
            _error!,
            style: TextStyle(
              fontSize: 13.sp,
              color: Ax.danger,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        SizedBox(height: 2.h),
        ElevatedButton(
          onPressed: _sending || me == null || _exercise.text.trim().isEmpty
              ? null
              : () => _send(me),
          style: ElevatedButton.styleFrom(
            backgroundColor: Ax.orange,
            foregroundColor: Ax.onOrange,
            elevation: 0,
            padding: EdgeInsets.symmetric(vertical: 1.7.h),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4.w),
            ),
          ),
          child: Text(
            _sending
                ? L.t('Checking you are in the gym…', 'عم نتأكد إنك بالنادي…')
                : L.t('Ask for a spot', 'اطلب مساندة'),
            style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900),
          ),
        ),
      ],
    );
  }

  Widget _live(UserModel? me, String id) {
    final r = ref.watch(spotRequestProvider(id)).asData?.value;
    if (r == null) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 6.h),
        child: const Center(child: CircularProgressIndicator(color: Ax.orange)),
      );
    }
    return SpotRequestBody(request: r, me: me, onClose: () => Navigator.pop(context));
  }
}

/// The request as either side sees it — shared by the sheet (requester) and
/// the screen a notification opens (helper, or requester again).
class SpotRequestBody extends ConsumerStatefulWidget {
  const SpotRequestBody({
    super.key,
    required this.request,
    required this.me,
    this.onClose,
  });
  final SpotRequest request;
  final UserModel? me;
  final VoidCallback? onClose;

  @override
  ConsumerState<SpotRequestBody> createState() => _SpotRequestBodyState();
}

class _SpotRequestBodyState extends ConsumerState<SpotRequestBody> {
  bool _busy = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _openChat(String otherUid, String otherName) {
    final me = widget.me;
    if (me == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HumanCoachChatScreen(
          chatId: spotChatId(me.uid, otherUid),
          participantName: otherName,
        ),
      ),
    );
  }

  Future<void> _accept() async {
    final me = widget.me;
    if (me == null) return;
    setState(() => _busy = true);
    // The helper has to be in the gym too — checked here, enforced by the
    // server (it reads the presence this writes).
    final gymId = widget.request.gymId;
    final c = await SpotterService.markPresent(
      gymId: gymId,
      uid: me.uid,
      accepting: true,
      hours: _isStaff(me) ? 4 : 2,
    );
    if (!mounted) return;
    if (!c.inside) {
      setState(() => _busy = false);
      AppSnackbar.auto(context, c.message);
      return;
    }
    final err = await SpotterService.accept(widget.request.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) AppSnackbar.auto(context, err);
  }

  Widget _title(String t) => Text(
    t,
    style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Ax.ink),
  );

  Widget _btn(String label, VoidCallback? onTap,
      {bool primary = true, IconData? icon}) {
    return ElevatedButton.icon(
      onPressed: onTap,
      icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 16.sp),
      label: Text(
        label,
        style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w900),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: primary ? Ax.orange : Ax.fill,
        foregroundColor: primary ? Ax.onOrange : Ax.ink,
        elevation: 0,
        padding: EdgeInsets.symmetric(vertical: 1.6.h),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final me = widget.me;
    final mine = me != null && me.uid == r.requesterUid;
    final iAmHelper = me != null && me.uid == r.acceptedBy;
    final left = r.expiresAt == null
        ? Duration.zero
        : r.expiresAt!.difference(DateTime.now());

    final details = Container(
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Ax.fill,
        borderRadius: BorderRadius.circular(3.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!mine)
            Text(
              r.requesterName.isEmpty ? L.t('A member', 'لاعب') : r.requesterName,
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w900,
                color: Ax.ink,
              ),
            ),
          Text(
            [
              r.exercise,
              if (r.weight > 0)
                '⁦${r.weight.toString().replaceAll(RegExp(r'\.0$'), '')}⁩ ${L.t('kg', 'كغ')}',
            ].join(' · '),
            style: TextStyle(fontSize: 14.sp, color: Ax.ink),
          ),
          if (r.place.isNotEmpty)
            Text(
              '📍 ${r.place}',
              style: TextStyle(fontSize: 13.sp, color: Ax.muted),
            ),
        ],
      ),
    );

    final children = <Widget>[];

    if (r.status == 'open' && !r.expired) {
      children.addAll([
        _title(mine
            ? L.t('Looking for a spotter…', 'عم ندوّر على حدا يسنّدك…')
            : L.t('Can you spot?', 'بتقدر تسنّده؟')),
        SizedBox(height: 1.2.h),
        details,
        SizedBox(height: 1.4.h),
        Row(
          children: [
            Icon(Icons.timer_outlined, size: 15.sp, color: Ax.muted),
            SizedBox(width: 1.5.w),
            Text(
              '⁦${_mmss(left)}⁩ ${L.t('left', 'باقي')}',
              style: TextStyle(fontSize: 13.sp, color: Ax.muted),
            ),
            if (mine && r.notified > 0) ...[
              const Spacer(),
              Text(
                L.t('Sent to ${r.notified}', 'وصل لـ ${r.notified}'),
                style: TextStyle(fontSize: 13.sp, color: Ax.muted),
              ),
            ],
          ],
        ),
        SizedBox(height: 2.h),
        if (mine)
          _btn(L.t('Cancel', 'إلغاء الطلب'), () async {
            await SpotterService.cancel(r.id);
            widget.onClose?.call();
          }, primary: false)
        else
          _btn(
            _busy
                ? L.t('Checking you are in the gym…', 'عم نتأكد إنك بالنادي…')
                : L.t('I\'m coming', 'أنا جاي'),
            _busy ? null : _accept,
            icon: Icons.back_hand_rounded,
          ),
      ]);
    } else if (r.status == 'accepted' || r.status == 'done') {
      final other = mine ? (r.acceptedBy ?? '') : r.requesterUid;
      final otherName = mine
          ? (r.acceptedByName ?? L.t('Your spotter', 'المساعد'))
          : r.requesterName;
      if (mine || iAmHelper) {
        children.addAll([
          _title(mine
              ? L.t('${r.acceptedByName ?? ''} is coming 💪',
                  '${r.acceptedByName ?? ''} جاي يسنّدك 💪')
              : L.t('You\'re spotting ${r.requesterName}',
                  'إنت رايح تسنّد ${r.requesterName}')),
          SizedBox(height: 1.2.h),
          details,
          SizedBox(height: 2.h),
          _btn(L.t('Chat', 'محادثة'), () => _openChat(other, otherName),
              primary: false, icon: Icons.chat_bubble_rounded),
          if (mine && r.rating == null) ...[
            SizedBox(height: 2.h),
            Text(
              L.t('Done? Did it help?', 'خلصتوا؟ فادك؟'),
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w800,
                color: Ax.ink,
              ),
            ),
            SizedBox(height: 1.h),
            Row(
              children: [
                Expanded(
                  child: _btn(L.t('Helped 👍', 'فادني 👍'), () async {
                    await SpotterService.finishAndRate(r.id, true);
                    if (mounted) {
                      AppSnackbar.auto(context,
                          L.t('Thanks! 🙏', 'شكراً! 🙏'));
                    }
                    widget.onClose?.call();
                  }),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: _btn(L.t('Didn\'t help', 'ما فاد'), () async {
                    await SpotterService.finishAndRate(r.id, false);
                    widget.onClose?.call();
                  }, primary: false),
                ),
              ],
            ),
          ],
          if (r.rating != null) ...[
            SizedBox(height: 1.6.h),
            Text(
              r.rating == 'helped'
                  ? L.t('Rated: helped 👍', 'التقييم: فاد 👍')
                  : L.t('Rated: didn\'t help', 'التقييم: ما فاد'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.sp, color: Ax.muted),
            ),
          ],
        ]);
      } else {
        children.addAll([
          _title(L.t('Someone got there first 🙏', 'في حدا سبقك 🙏')),
          SizedBox(height: 1.h),
          Text(
            L.t('Thanks for being ready to help.', 'شكراً إنك كنت جاهز تساعد.'),
            style: TextStyle(fontSize: 13.sp, color: Ax.muted),
          ),
        ]);
      }
    } else {
      final msg = switch (r.status) {
        'no_helpers' => L.t(
            'Nobody available in the gym right now — ask a coach at the floor.',
            'ما في حدا متاح بالنادي هلأ — اطلب من مدرب على الأرض.'),
        'cooldown' => L.t('One request every 5 minutes — try again shortly.',
            'طلب واحد كل 5 دقائق — جرّب بعد شوي.'),
        'cancelled' => L.t('Request cancelled.', 'الطلب انلغى.'),
        _ => L.t('Nobody accepted in time.', 'ما حدا قبل بالوقت.'),
      };
      children.addAll([
        _title(L.t('Request closed', 'الطلب انسكّر')),
        SizedBox(height: 1.h),
        Text(msg, style: TextStyle(fontSize: 13.5.sp, color: Ax.muted, height: 1.4)),
      ]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}

/// Opened from a notification: /spot_request?id=…
class SpotRequestScreen extends ConsumerWidget {
  const SpotRequestScreen({super.key, required this.requestId});
  final String requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final async = ref.watch(spotRequestProvider(requestId));
    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Ax.ink),
        title: Text(
          L.t('Spot request', 'طلب مساندة'),
          style: TextStyle(
            fontSize: 17.sp,
            fontWeight: FontWeight.w900,
            color: Ax.ink,
          ),
        ),
      ),
      body: async.when(
        loading: () =>
            const Center(child: CircularProgressIndicator(color: Ax.orange)),
        error: (e, _) => Center(
          child: Text(
            L.t('Could not open this request.', 'ما قدرنا نفتح الطلب.'),
            style: Ax.caption,
          ),
        ),
        data: (r) => r == null
            ? Center(
                child: Text(
                  L.t('This request no longer exists.', 'الطلب مش موجود.'),
                  style: Ax.caption,
                ),
              )
            : ListView(
                padding: EdgeInsets.all(5.w),
                children: [
                  Container(
                    padding: EdgeInsets.all(4.5.w),
                    decoration: Ax.card,
                    child: SpotRequestBody(
                      request: r,
                      me: me,
                      onClose: () => Navigator.of(context).maybePop(),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// For the gym owner: set the gym's location for Spotter by standing inside.
class GymLocationTile extends ConsumerStatefulWidget {
  const GymLocationTile({super.key, required this.gymId});
  final String gymId;

  @override
  ConsumerState<GymLocationTile> createState() => _GymLocationTileState();
}

class _GymLocationTileState extends ConsumerState<GymLocationTile> {
  bool _busy = false;
  double _radius = 150;

  Future<void> _set() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(L.t('Set gym location', 'تحديد موقع النادي')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(L.t(
                'Stand inside the gym (in the middle if you can). Your '
                    'current position becomes the gym\'s location for spot '
                    'requests.',
                'اوقف جوّا النادي (بالنص إذا بتقدر). موقعك الحالي رح يصير موقع '
                    'النادي لطلبات المساندة.',
              )),
              SizedBox(height: 1.6.h),
              Text(L.t('Radius: ${_radius.round()} m',
                  'نصف القطر: ${_radius.round()} متر')),
              Slider(
                value: _radius,
                min: 50,
                max: 400,
                divisions: 14,
                onChanged: (v) => setD(() => _radius = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L.t('Cancel', 'إلغاء')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(L.t('Use my location', 'استخدم موقعي')),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    final c = await SpotterService.setGymLocationHere(widget.gymId, _radius);
    if (!mounted) return;
    setState(() => _busy = false);
    AppSnackbar.auto(
      context,
      c.inside
          ? L.t('Gym location saved ✅', 'انحفظ موقع النادي ✅')
          : c.message,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.location_on_rounded, color: Colors.white70),
      title: Text(
        L.t('Gym location (spot requests)', 'موقع النادي (طلبات المساندة)'),
        style: TextStyle(
          color: Colors.white,
          fontSize: 14.5.sp,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        L.t('Members must be inside it to ask or help',
            'اللاعب لازم يكون جوّاه ليطلب أو يساعد'),
        style: TextStyle(color: Colors.white54, fontSize: 12.sp),
      ),
      trailing: _busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right_rounded, color: Colors.white38),
      onTap: _busy ? null : _set,
    );
  }
}
