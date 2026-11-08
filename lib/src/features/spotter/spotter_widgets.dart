import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import '../../core/units/weight_unit.dart';
import '../../core/widgets/app_snackbar.dart';
import '../../core/widgets/skeleton.dart';
import '../auth/data/auth_repository.dart';
import '../user/models/user_model.dart';
import 'gym_location_picker_screen.dart';
import 'spot_chat_screen.dart';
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
  const SpotAvailabilityCard({super.key, this.dark = false, this.tile = false});

  /// Coach screens use a white card on grey; the player's use the Ax card.
  final bool dark;

  /// Half a row on the player's workout tab («أدوات الصالة»), next to NEXUS
  /// Scan: icon, chats and the switch on top, the title and one line under
  /// them. No margin of its own.
  final bool tile;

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
    final record = staff ? null : ref.watch(spotRecordProvider(me.uid)).asData?.value;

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

    final iconChip = Container(
      width: 10.w,
      height: 10.w,
      decoration: BoxDecoration(
        color: on ? Hp.goodBg : Hp.fill,
        shape: BoxShape.circle,
      ),
      child: AppGlyph(
        PhosphorIconsDuotone.hand,
        size: 16.sp,
        color: on ? Hp.goodText : Hp.muted,
      ),
    );
    final titleRow = Row(
      children: [
        Flexible(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: Hp.ink,
            ),
          ),
        ),
        if (stats != null && stats.$3) ...[
          SizedBox(width: 1.5.w),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.2.h),
            decoration: BoxDecoration(
              color: Hp.orangeBg,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              L.t('Trusted', 'موثوق'),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w900,
                color: Hp.orangeText,
              ),
            ),
          ),
        ],
      ],
    );
    final subText = Text(
      (record?.completed ?? 0) > 0 && !on
          ? L.t('You have helped ${record!.completed} times',
              'ساعدت ${record.completed} مرة')
          : sub,
      maxLines: widget.tile ? 2 : null,
      overflow: widget.tile ? TextOverflow.ellipsis : null,
      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.35),
    );
    // «محادثات المساندة»: active requests, people helped, archive.
    final chats = IconButton(
      tooltip: L.t('Spotting chats', 'محادثات المساندة'),
      onPressed: () => context.push('/spot_chats'),
      visualDensity: widget.tile ? VisualDensity.compact : null,
      icon: AppGlyph(PhosphorIconsDuotone.chats, color: Hp.inkSoft, size: 19.sp),
    );
    final toggle = _busy
        ? SizedBox(
            width: 18.sp,
            height: 18.sp,
            child: const CircularProgressIndicator(
              strokeWidth: 2,
              color: Hp.orange,
            ),
          )
        : Switch(
            value: on,
            onChanged: (v) => _toggle(me, v),
            materialTapTargetSize:
                widget.tile ? MaterialTapTargetSize.shrinkWrap : null,
            // The platform default drew a black outline and thumb here.
            thumbColor: const WidgetStatePropertyAll(Colors.white),
            trackColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? Hp.orange : Hp.faint,
            ),
            trackOutlineColor:
                const WidgetStatePropertyAll(Colors.transparent),
          );

    if (widget.tile) {
      return Container(
        padding: EdgeInsets.all(3.6.w),
        decoration: Hp.card,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                iconChip,
                // Half a 384-dp phone is 13 dp short of the chip, chats and
                // switch side by side: the controls shrink there instead of
                // pushing the chip off the card.
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [chats, toggle],
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
            SizedBox(height: 1.4.h),
            titleRow,
            SizedBox(height: 0.2.h),
            subText,
          ],
        ),
      );
    }

    return Container(
      // On the player's workout page it sits between cards inset 4.4.w
      // (PlanSourceBanner, the today card) — same inset, same edges. The
      // coach home wraps it in its own padding.
      margin: widget.dark
          ? EdgeInsets.only(bottom: 1.6.h)
          : EdgeInsets.fromLTRB(4.4.w, 0.6.h, 4.4.w, 1.6.h),
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.4.h),
      decoration: widget.dark
          ? BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4.w),
              border: Border.all(color: Hp.line),
            )
          : Hp.card,
      child: Row(
        children: [
          iconChip,
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [titleRow, subText],
            ),
          ),
          chats,
          toggle,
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
    // Typed in the lifter's unit; the request stores kilograms.
    text: widget.weight > 0
        ? currentWeightUnit.show(widget.weight)
        : '',
  );
  final _place = TextEditingController();
  String _helpType = 'spot';
  String _zone = 'free_weights';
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
        weight: currentWeightUnit.parseToKg(_weight.text),
        place: _place.text.trim(),
        helpType: _helpType,
        zone: _zone,
      );
      setState(() => _requestId = id);
    } catch (caught) {
      logIgnoredError(caught, 'spotter.spotter_widgets');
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
                  color: Hp.line,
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

  Widget _chipsLabel(String t) => Padding(
        padding: EdgeInsets.only(bottom: 0.8.h),
        child: Text(t, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.inkSoft)),
      );

  InputDecoration _dec(String label) => InputDecoration(
    labelText: label,
    filled: true,
    fillColor: Hp.fill,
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
            fontSize: 19.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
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
          style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.4),
        ),
        SizedBox(height: 2.h),
        _chipsLabel(L.t('What do you need?', 'شو بدك؟')),
        Wrap(spacing: 2.w, runSpacing: 1.h, children: [
          for (final t in spotHelpTypes)
            ChoiceChip(
              label: Text(spotHelpLabel(t)),
              selected: _helpType == t,
              selectedColor: Hp.orangeBg,
              onSelected: (_) => setState(() => _helpType = t),
            ),
        ]),
        SizedBox(height: 1.6.h),
        _chipsLabel(L.t('Where in the gym?', 'وين بالنادي؟')),
        Wrap(spacing: 2.w, runSpacing: 1.h, children: [
          for (final z in spotZones)
            ChoiceChip(
              label: Text(spotZoneLabel(z)),
              selected: _zone == z,
              selectedColor: Hp.orangeBg,
              onSelected: (_) => setState(() => _zone = z),
            ),
        ]),
        SizedBox(height: 1.6.h),
        TextField(
          controller: _exercise,
          style: Hp.body,
          onChanged: (_) => setState(() {}),
          decoration: _dec(L.t('Exercise (optional)', 'التمرين (اختياري)')),
        ),
        SizedBox(height: 1.2.h),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _weight,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: Hp.body,
                decoration: _dec(L.t('Weight (${currentWeightUnit.label})', 'الوزن (${currentWeightUnit.word})')),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _place,
                maxLength: 80,
                style: Hp.body,
                decoration: _dec(L.t('Note', 'ملاحظة')).copyWith(
                  hintText: L.t('e.g. by the bench press',
                      'مثلاً عند جهاز البنش'),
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
            color: Hp.warnBg,
            borderRadius: BorderRadius.circular(3.w),
          ),
          child: Text(
            L.t(
              'Spotting is a shared responsibility. For very heavy lifts, '
                  'ask a coach.',
              'المساندة مسؤولية الطرفين. للأوزان الثقيلة جداً، الأفضل تطلب المدرب.',
            ),
            style: TextStyle(fontSize: 12.5.sp, color: Hp.warn, height: 1.4),
          ),
        ),
        if (_error != null) ...[
          SizedBox(height: 1.2.h),
          Text(
            _error!,
            style: TextStyle(
              fontSize: 12.5.sp,
              color: Hp.danger,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        SizedBox(height: 2.h),
        ElevatedButton(
          onPressed: _sending || me == null ? null : () => _send(me),
          style: ElevatedButton.styleFrom(
            backgroundColor: Hp.orange,
            foregroundColor: Hp.onOrange,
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
            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900),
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
        child: const Center(child: CircularProgressIndicator(color: Hp.orange)),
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

  void _openChat() => SpotChatScreen.open(context, widget.request.id);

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
    if (err != null) {
      AppSnackbar.auto(context, err);
    } else {
      _openChat();
    }
  }

  Widget _title(String t) => Text(
    t,
    style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink),
  );

  Widget _btn(String label, VoidCallback? onTap,
      {bool primary = true, DuoIcon? icon}) {
    return ElevatedButton.icon(
      onPressed: onTap,
      icon: icon == null ? const SizedBox.shrink() : AppGlyph(icon, size: 16.sp),
      label: Text(
        label,
        style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: primary ? Hp.orange : Hp.fill,
        foregroundColor: primary ? Hp.onOrange : Hp.ink,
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
        color: Hp.fill,
        borderRadius: BorderRadius.circular(3.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!mine)
            Text(
              r.requesterName.isEmpty ? L.t('A member', 'لاعب') : r.requesterName,
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
          Text(
            r.summary,
            style: TextStyle(fontSize: 14.sp, color: Hp.ink),
          ),
          if (r.whereText.isNotEmpty)
            GlyphLabel(
              PhosphorIconsDuotone.mapPin,
              r.whereText,
              style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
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
            AppGlyph(PhosphorIconsDuotone.timer, size: 15.sp, color: Hp.muted),
            SizedBox(width: 1.5.w),
            Text(
              '\u2066${_mmss(left)}\u2069 ${L.t('left', 'باقي')}',
              style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
            ),
            if (mine && r.notified > 0) ...[
              const Spacer(),
              Text(
                L.t('Sent to ${r.notified}', 'وصل لـ ${r.notified}'),
                style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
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
            icon: PhosphorIconsDuotone.hand,
          ),
      ]);
    } else if (r.status == 'accepted' || r.status == 'done') {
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
          _btn(
            r.status == 'done'
                ? L.t('Open the chat (archived)', 'افتح المحادثة (مؤرشفة)')
                : L.t('Open the chat', 'افتح المحادثة'),
            _openChat,
            icon: PhosphorIconsDuotone.chatCircle,
          ),
          SizedBox(height: 1.h),
          Text(
            L.t('Agree where to meet, then press «Done» in the chat — the other side confirms.',
                'اتفقوا وين تلتقوا، وبعدين اضغطوا «تمت المساعدة» بالمحادثة — والثاني بيأكّد.'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.4),
          ),
        ]);
      } else {
        children.addAll([
          _title(L.t('Someone got there first 🙏', 'في حدا سبقك 🙏')),
          SizedBox(height: 1.h),
          Text(
            L.t('Thanks for being ready to help.', 'شكراً إنك كنت جاهز تساعد.'),
            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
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
        Text(msg, style: TextStyle(fontSize: 14.sp, color: Hp.muted, height: 1.4)),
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
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.ground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Hp.ink),
        title: Text(
          L.t('Spot request', 'طلب مساندة'),
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
          ),
        ),
      ),
      body: async.when(
        loading: () =>
            const SkeletonListPage(),
        error: (e, _) => Center(
          child: Text(
            L.t('Could not open this request.', 'ما قدرنا نفتح الطلب.'),
            style: Hp.caption,
          ),
        ),
        data: (r) => r == null
            ? Center(
                child: Text(
                  L.t('This request no longer exists.', 'الطلب مش موجود.'),
                  style: Hp.caption,
                ),
              )
            : ListView(
                padding: EdgeInsets.all(5.w),
                children: [
                  Container(
                    padding: EdgeInsets.all(4.5.w),
                    decoration: Hp.card,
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

/// For the gym owner: place the gym on a map and draw its circle.
class GymLocationTile extends StatelessWidget {
  const GymLocationTile({super.key, required this.gymId});
  final String gymId;

  @override
  Widget build(BuildContext context) {
    // Light: it sits on the admin panel's white card now (was white text
    // for the old dark panel — invisible on white).
    return ListTile(
      leading: Container(
        width: 10.w,
        height: 10.w,
        decoration: BoxDecoration(color: Hp.blueBg, borderRadius: BorderRadius.circular(12)),
        child: const AppGlyph(PhosphorIconsDuotone.mapPin, color: Hp.blueText),
      ),
      title: Text(
        L.t('Gym location (spot requests)', 'موقع النادي (طلبات المساندة)'),
        style: TextStyle(
          color: Hp.ink,
          fontSize: 14.sp,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        L.t('Set it on the map — members must be inside the circle',
            'حدّده على الخريطة — اللاعب لازم يكون جوّا الدائرة'),
        style: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
      ),
      trailing: const AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true, color: Hp.faint),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => GymLocationPickerScreen(gymId: gymId),
        ),
      ),
    );
  }
}
