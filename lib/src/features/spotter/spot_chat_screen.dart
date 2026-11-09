import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import '../../core/widgets/app_snackbar.dart';
import '../../core/widgets/skeleton.dart';
import 'data/spotter_repository.dart';
import 'spotter_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// المساندة بعد القبول — the live chat, «تمت المساعدة», ratings, the archive,
// and the verified record on profiles.
//
//   spotRequests/{id}               status open → accepted → done
//                                   doneRequestedBy (one side) → confirmedBy (other)
//                                   ratingForHelper / ratingForRequester {stars, tags}
//   spotRequests/{id}/messages/{m}  from, text, kind (text|quick|location), at
//
// Location is shared by hand («📍 منطقة الأوزان — عند البنش»), never tracked.
// A finished chat is archived (read-only), never deleted.
// ─────────────────────────────────────────────────────────────────────────────

final _messagesProvider = StreamProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, id) {
  return ref.watch(spotterRepositoryProvider).watchMessages(id);
});

String _hm(DateTime? t) => t == null
    ? ''
    : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class SpotChatScreen extends ConsumerStatefulWidget {
  const SpotChatScreen({super.key, required this.requestId});
  final String requestId;

  static void open(BuildContext context, String id) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => SpotChatScreen(requestId: id)),
      );

  @override
  ConsumerState<SpotChatScreen> createState() => _SpotChatScreenState();
}

class _SpotChatScreenState extends ConsumerState<SpotChatScreen> {
  final _text = TextEditingController();
  bool _busy = false;
  bool _skipRating = false;

  String get _me => ref.read(spotterRepositoryProvider).currentUid ?? '';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send(String text, {String kind = 'text'}) async {
    try {
      await SpotterService.send(widget.requestId, _me, text, kind: kind);
      unawaited(HapticFeedback.selectionClick());
    } catch (caught) {
      logIgnoredError(caught, 'spotter.spot_chat_screen');
      if (mounted) AppSnackbar.error(context, L.t('Message not sent', 'الرسالة ما انبعتت'));
    }
  }

  Future<void> _shareSpot() async {
    String zone = 'free_weights';
    final note = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(6.w))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, MediaQuery.viewInsetsOf(ctx).bottom + 3.h),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(L.t('Where are you in the gym?', 'وين إنت بالنادي؟'),
                style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
            SizedBox(height: 0.6.h),
            Text(L.t('Shared once, by you — your location is never tracked.',
                    'بتنشارك مرة وحدة منك — موقعك ما بيتتبّع.'),
                style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
            SizedBox(height: 1.6.h),
            Wrap(spacing: 2.w, runSpacing: 1.h, children: [
              for (final z in spotZones)
                ChoiceChip(
                  label: Text(spotZoneLabel(z)),
                  selected: zone == z,
                  selectedColor: Hp.orangeBg,
                  onSelected: (_) => setS(() => zone = z),
                ),
            ]),
            SizedBox(height: 1.4.h),
            TextField(
              controller: note,
              maxLength: 60,
              decoration: InputDecoration(
                hintText: L.t('e.g. by the bench press', 'مثلاً عند جهاز البنش'),
                counterText: '',
                filled: true,
                fillColor: Hp.fill,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            SizedBox(height: 1.6.h),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Hp.orange,
                padding: EdgeInsets.symmetric(vertical: 1.5.h),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(L.t('Share', 'شارك'), style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900)),
            ),
          ]),
        ),
      ),
    );
    if (ok != true) return;
    final where = [spotZoneLabel(zone), if (note.text.trim().isNotEmpty) note.text.trim()].join(' — ');
    await _send('📍 $where', kind: 'location');
  }

  Future<void> _askDone() async {
    setState(() => _busy = true);
    try {
      await SpotterService.requestDone(widget.requestId, _me);
    } catch (caught) {
      logIgnoredError(caught, 'spotter.spot_chat_screen');
      if (mounted) AppSnackbar.error(context, L.t('Try again', 'جرّب كمان مرة'));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _confirmDone() async {
    setState(() => _busy = true);
    try {
      await SpotterService.confirmDone(widget.requestId, _me);
      unawaited(HapticFeedback.mediumImpact());
    } catch (caught) {
      logIgnoredError(caught, 'spotter.spot_chat_screen');
      if (mounted) AppSnackbar.error(context, L.t('Try again', 'جرّب كمان مرة'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(spotRequestProvider(widget.requestId)).asData?.value;
    final msgs = ref.watch(_messagesProvider(widget.requestId)).asData?.value ?? const [];
    if (r == null) {
      return const Scaffold(
        backgroundColor: Hp.ground,
        body: SafeArea(child: SkeletonListPage(count: 6)),
      );
    }
    final me = _me;
    final iAmRequester = me == r.requesterUid;
    final otherName = r.otherName(me).isEmpty ? L.t('Member', 'لاعب') : r.otherName(me);
    final live = r.status == 'accepted';
    final done = r.status == 'done';
    final myRating = iAmRequester ? r.ratingForHelper : r.ratingForRequester;

    return Scaffold(
      backgroundColor: Hp.ground,
      body: Column(children: [
        // ── Header: who, what, where ─────────────────────────────────────────
        Container(
          width: double.infinity,
          color: Hp.hero,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(2.w, 0.5.h, 4.w, 1.6.h),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true, color: Colors.white, size: 20.sp),
                ),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(height: 0.8.h),
                    Text(otherName,
                        style: TextStyle(color: Colors.white, fontSize: 19.sp, fontWeight: FontWeight.w900)),
                    Text(r.summary,
                        style: TextStyle(color: Hp.onHeroMuted, fontSize: 14.sp, fontWeight: FontWeight.w700)),
                    if (r.whereText.isNotEmpty)
                      GlyphLabel(PhosphorIconsDuotone.mapPin, r.whereText, style: TextStyle(color: Hp.onHeroMuted, fontSize: 12.5.sp)),
                  ]),
                ),
                if (live && r.doneRequestedBy.isEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: 0.8.h),
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Hp.good,
                        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _busy ? null : _askDone,
                      child: Text(L.t('Done', 'تمت المساعدة'),
                          style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w900)),
                    ),
                  ),
              ]),
            ),
          ),
        ),

        if (live && r.doneRequestedBy.isNotEmpty)
          _banner(
            r.doneRequestedBy == me
                ? L.t('Waiting for $otherName to confirm…', 'بانتظار $otherName يأكّد…')
                : L.t('$otherName says the help is done.', '$otherName بيقول خلصت المساعدة.'),
            action: r.doneRequestedBy == me
                ? null
                : (L.t('Confirm', 'أكّد'), _busy ? null : _confirmDone),
          ),
        if (done)
          _banner(L.t('Help completed ✅ — this chat is archived.', 'تمت المساعدة ✅ — المحادثة مؤرشفة.'),
              color: Hp.goodText, bg: Hp.goodBg),
        if (r.status == 'open')
          _banner(L.t('Waiting for someone to accept…', 'بانتظار حدا يقبل الطلب…')),
        if (r.status == 'cancelled' || r.status == 'no_helpers' || r.expired)
          _banner(L.t('This request is closed.', 'الطلب انسكّر.')),

        // ── Messages ─────────────────────────────────────────────────────────
        Expanded(
          // A builder, so only the bubbles on screen are built — a long chat
          // used to lay out every message up front.
          child: Builder(builder: (context) {
            final showRating = done && myRating == null && !_skipRating;
            final head = showRating ? 1 : 0;
            return ListView.builder(
              reverse: true,
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 1.h),
              itemCount: head + msgs.length + 1,
              itemBuilder: (context, i) {
                if (showRating && i == 0) {
                  return _RatingCard(
                    requestId: r.id,
                    forHelper: iAmRequester,
                    otherName: otherName,
                    onSkip: () => setState(() => _skipRating = true),
                  );
                }
                final k = i - head;
                if (k < msgs.length) return _bubble(msgs[msgs.length - 1 - k], me);
                return _systemLine(L.t('${r.acceptedByName ?? ''} accepted the request', '${r.acceptedByName ?? ''} قبل الطلب'));
              },
            );
          }),
        ),

        // ── Composer ─────────────────────────────────────────────────────────
        if (live)
          Container(
            decoration: BoxDecoration(color: Colors.white, boxShadow: Hp.cardShadow),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(3.w, 1.h, 3.w, 1.h),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    height: 4.6.h,
                    child: ListView(scrollDirection: Axis.horizontal, children: [
                      _quick(L.t('Share where I am', 'شارك مكاني'), _shareSpot,
                          icon: PhosphorIconsDuotone.mapPin),
                      for (final q in [
                        L.t("I'm here", 'أنا وصلت'),
                        L.t('Standing by the machine', 'واقف عند الجهاز'),
                        L.t('Coming in a minute', 'جاي بدقيقة'),
                        L.t('Thanks!', 'تسلم، شكراً!'),
                      ])
                        _quick(q, () => _send(q, kind: 'quick')),
                    ]),
                  ),
                  SizedBox(height: 0.8.h),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _text,
                        maxLength: 500,
                        minLines: 1,
                        maxLines: 4,
                        style: TextStyle(fontSize: 14.sp, color: Hp.ink),
                        decoration: InputDecoration(
                          hintText: L.t('Message…', 'اكتب رسالة…'),
                          counterText: '',
                          isDense: true,
                          filled: true,
                          fillColor: Hp.fill,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    SizedBox(width: 2.w),
                    IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: Hp.orange),
                      onPressed: () {
                        final t = _text.text;
                        _text.clear();
                        _send(t);
                      },
                      icon: const AppGlyph(PhosphorIconsDuotone.paperPlaneRight, matchTextDirection: true, color: Colors.white),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _quick(String label, VoidCallback onTap, {DuoIcon? icon}) => Padding(
        padding: EdgeInsetsDirectional.only(end: 2.w),
        child: ActionChip(
          avatar: icon == null ? null : AppGlyph(icon, size: 16, color: Hp.orange),
          label: Text(label, style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: Hp.inkSoft)),
          backgroundColor: Hp.fill,
          side: BorderSide.none,
          onPressed: onTap,
        ),
      );

  Widget _systemLine(String t) => Padding(
        padding: EdgeInsets.symmetric(vertical: 1.h),
        child: Center(child: Text(t, style: TextStyle(fontSize: 12.5.sp, color: Hp.muted))),
      );

  Widget _bubble(Map<String, dynamic> m, String me) {
    final mine = m['from'] == me;
    final at = (m['at'] as Timestamp?)?.toDate();
    final loc = m['kind'] == 'location';
    return Align(
      alignment: mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: Container(
        constraints: BoxConstraints(maxWidth: 75.w),
        margin: EdgeInsets.symmetric(vertical: 0.4.h),
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: loc ? Hp.orangeBg : (mine ? Hp.hero : Colors.white),
          borderRadius: BorderRadius.circular(16),
          border: mine || loc ? null : Border.all(color: Hp.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${m['text'] ?? ''}',
              style: TextStyle(
                fontSize: 14.sp,
                color: loc ? Hp.orangeText : (mine ? Colors.white : Hp.ink),
                fontWeight: loc ? FontWeight.w800 : FontWeight.w600,
              )),
          Text(_hm(at),
              style: TextStyle(fontSize: 12.5.sp, color: mine && !loc ? Hp.onHeroMuted : Hp.muted)),
        ]),
      ),
    );
  }

  Widget _banner(String text, {(String, VoidCallback?)? action, Color? color, Color? bg}) => Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
        color: bg ?? Hp.orangeBg,
        child: Row(children: [
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: color ?? Hp.orangeText)),
          ),
          if (action != null)
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Hp.good,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: action.$2,
              child: Text(action.$1, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900)),
            ),
        ]),
      );
}

/// Optional rating of the other side, about the help itself.
class _RatingCard extends StatefulWidget {
  const _RatingCard({
    required this.requestId,
    required this.forHelper,
    required this.otherName,
    required this.onSkip,
  });
  final String requestId;
  final bool forHelper;
  final String otherName;
  final VoidCallback onSkip;

  @override
  State<_RatingCard> createState() => _RatingCardState();
}

class _RatingCardState extends State<_RatingCard> {
  int _stars = 0;
  final Set<String> _tags = {};
  bool _sending = false;

  @override
  Widget build(BuildContext context) {
    final tags = widget.forHelper ? spotHelperTags : spotRequesterTags;
    return Container(
      margin: EdgeInsets.only(bottom: 1.4.h),
      padding: EdgeInsets.all(4.w),
      decoration: Hp.card,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          widget.forHelper
              ? L.t('How was ${widget.otherName}\'s help?', 'كيف كانت مساعدة ${widget.otherName}؟')
              : L.t('How was it helping ${widget.otherName}?', 'كيف كانت تجربتك مع ${widget.otherName}؟'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.ink),
        ),
        Text(L.t('Optional', 'اختياري'), style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
        SizedBox(height: 1.h),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 1; i <= 5; i++)
            IconButton(
              onPressed: () => setState(() => _stars = i),
              icon: AppGlyph(i <= _stars ? PhosphorIconsDuotone.star : PhosphorIconsDuotone.star,
                  color: const Color(0xFFF5A524), size: 26.sp),
            ),
        ]),
        Wrap(spacing: 2.w, runSpacing: 0.8.h, alignment: WrapAlignment.center, children: [
          for (final t in tags)
            FilterChip(
              label: Text(spotTagLabel(t)),
              selected: _tags.contains(t),
              selectedColor: Hp.orangeBg,
              onSelected: (v) => setState(() => v ? _tags.add(t) : _tags.remove(t)),
            ),
        ]),
        SizedBox(height: 1.4.h),
        Row(children: [
          Expanded(
            child: TextButton(
              onPressed: widget.onSkip,
              child: Text(L.t('Skip', 'تخطّي'), style: TextStyle(fontSize: 14.sp, color: Hp.muted)),
            ),
          ),
          Expanded(
            flex: 2,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Hp.orange,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _stars == 0 || _sending
                  ? null
                  : () async {
                      setState(() => _sending = true);
                      try {
                        await SpotterService.rate(widget.requestId,
                            forHelper: widget.forHelper, stars: _stars, tags: _tags.toList());
                        if (context.mounted) AppSnackbar.auto(context, L.t('Thanks! 🙏', 'شكراً! 🙏'));
                      } catch (caught) {
                        logIgnoredError(caught, 'spotter.spot_chat_screen');
                        if (mounted) setState(() => _sending = false);
                      }
                    },
              child: Text(L.t('Send rating', 'ابعت التقييم'),
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900)),
            ),
          ),
        ]),
      ]),
    );
  }
}

// ── «محادثات المساندة» ───────────────────────────────────────────────────────

class SpotChatsScreen extends ConsumerStatefulWidget {
  const SpotChatsScreen({super.key});

  @override
  ConsumerState<SpotChatsScreen> createState() => _SpotChatsScreenState();
}

class _SpotChatsScreenState extends ConsumerState<SpotChatsScreen> {
  int _tab = 0; // 0 active, 1 I helped, 2 helped me

  @override
  Widget build(BuildContext context) {
    final me = ref.read(spotterRepositoryProvider).currentUid ?? '';
    final async = ref.watch(mySpotRequestsProvider(me));
    final all = async.asData?.value ?? const <SpotRequest>[];
    final loadError = async.hasError && async.asData == null;
    final active = all.where((r) => r.status == 'accepted' || (r.status == 'open' && !r.expired)).toList();
    final iHelped = all.where((r) => r.acceptedBy == me && r.status == 'done').toList();
    final helpedMe = all.where((r) => r.requesterUid == me && r.status == 'done').toList();
    final list = switch (_tab) { 0 => active, 1 => iHelped, _ => helpedMe };
    final record = ref.watch(spotRecordProvider(me)).asData?.value;

    return Scaffold(
      backgroundColor: Hp.ground,
      body: Column(children: [
        Container(
          width: double.infinity,
          color: Hp.hero,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.w, 0.5.h, 4.w, 2.h),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                IconButton(
                  onPressed: () => context.canPop() ? context.pop() : Navigator.of(context).maybePop(),
                  icon: AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true, color: Colors.white, size: 20.sp),
                ),
                Text(L.t('Spotting chats', 'محادثات المساندة'),
                    style: TextStyle(color: Colors.white, fontSize: 19.sp, fontWeight: FontWeight.w900)),
                if (record != null && record.completed > 0)
                  Text(
                    L.t('You helped ${record.completed} times${record.ratings > 0 ? ' · ★ ${record.avg.toStringAsFixed(1)}' : ''}',
                        'ساعدت ${record.completed} مرة${record.ratings > 0 ? ' · ★ ${record.avg.toStringAsFixed(1)}' : ''}'),
                    style: TextStyle(color: Hp.onHeroMuted, fontSize: 14.sp, fontWeight: FontWeight.w700),
                  ),
                SizedBox(height: 1.4.h),
                Row(children: [
                  _seg(0, L.t('Active (${active.length})', 'النشطة (${active.length})')),
                  SizedBox(width: 2.w),
                  _seg(1, L.t('I helped', 'ساعدتهم')),
                  SizedBox(width: 2.w),
                  _seg(2, L.t('Helped me', 'ساعدوني')),
                ]),
              ]),
            ),
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? Center(
                  child: Text(
                    loadError
                        ? L.t('Could not load your chats. Check your connection and try again.',
                            'ما قدرنا نحمّل محادثاتك. تأكد من النت وجرّب كمان مرة.')
                        : switch (_tab) {
                      0 => L.t('No active requests', 'ما في طلبات نشطة'),
                      1 => L.t('You have not helped anyone yet', 'لسا ما ساعدت حدا'),
                      _ => L.t('Nobody has helped you yet', 'لسا ما حدا ساعدك'),
                    },
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14.sp, color: loadError ? Hp.danger : Hp.muted),
                  ),
                )
              : ListView(
                  padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 4.h),
                  children: [for (final r in list) _row(r, me)],
                ),
        ),
      ]),
    );
  }

  Widget _seg(int i, String label) => Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _tab = i),
          child: Container(
            padding: EdgeInsets.symmetric(vertical: 1.h),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _tab == i ? Hp.orange : Hp.heroRaised,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(label,
                style: TextStyle(color: Colors.white, fontSize: 12.5.sp, fontWeight: FontWeight.w800)),
          ),
        ),
      );

  Widget _row(SpotRequest r, String me) {
    final name = r.otherName(me).isEmpty
        ? (r.status == 'open' ? L.t('Waiting for a helper', 'بانتظار مساعد') : L.t('Member', 'لاعب'))
        : r.otherName(me);
    final rated = me == r.requesterUid ? r.ratingForHelper : r.ratingForRequester;
    final when = r.closedAt ?? r.createdAt;
    return GestureDetector(
      onTap: () => SpotChatScreen.open(context, r.id),
      child: Container(
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.all(4.w),
        decoration: Hp.card,
        child: Row(children: [
          CircleAvatar(
            radius: 5.5.w,
            backgroundColor: r.status == 'done' ? Hp.goodBg : Hp.orangeBg,
            child: AppGlyph(
              r.status == 'done' ? PhosphorIconsDuotone.check : PhosphorIconsDuotone.hand,
              color: r.status == 'done' ? Hp.goodText : Hp.orangeText,
              size: 17.sp,
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
              Text(r.summary, style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
              if (when != null)
                Text('${when.day}/${when.month} · ${_hm(when)}${rated != null ? ' · ★ ${rated['stars']}' : ''}',
                    style: TextStyle(fontSize: 12.5.sp, color: Hp.faint)),
            ]),
          ),
          AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true, color: Hp.muted, size: 20.sp),
        ]),
      ),
    );
  }
}

/// «المساندات الموثّقة» on a profile: completed helps (both confirmed) and
/// the average rating they earned. Nothing shows until there is one.
class SpotRecordCard extends ConsumerWidget {
  const SpotRecordCard({super.key, required this.uid, this.onTap});
  final String uid;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(spotRecordProvider(uid)).asData?.value;
    if (r == null || r.completed == 0) return const SizedBox.shrink();
    final top = (r.tags.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(3);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(4.w),
        decoration: Hp.card,
        child: Row(children: [
          Container(
            padding: EdgeInsets.all(2.6.w),
            decoration: BoxDecoration(color: Hp.goodBg, borderRadius: BorderRadius.circular(12)),
            child: AppGlyph(PhosphorIconsDuotone.sealCheck, color: Hp.goodText, size: 19.sp),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(L.t('Verified spots', 'مساندات موثّقة'),
                  style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, fontWeight: FontWeight.w700)),
              Text(
                L.t('Helped ${r.completed} times${r.ratings > 0 ? ' · ★ ${r.avg.toStringAsFixed(1)}' : ''}',
                    'ساعد ${r.completed} مرة${r.ratings > 0 ? ' · ★ ${r.avg.toStringAsFixed(1)}' : ''}'),
                style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.ink),
              ),
              if (top.isNotEmpty)
                Text(top.map((e) => spotTagLabel(e.key)).join(' · '),
                    style: TextStyle(fontSize: 12.5.sp, color: Hp.orangeText, fontWeight: FontWeight.w700)),
            ]),
          ),
          if (onTap != null) AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true, color: Hp.muted, size: 20.sp),
        ]),
      ),
    );
  }
}

/// For the router / notifications: /spot_chat?id=…
class SpotChatRoute extends StatelessWidget {
  const SpotChatRoute({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context) => id.isEmpty
      ? const Scaffold(body: Center(child: Text('—')))
      : SpotChatScreen(requestId: id);
}

/// Opens a request's chat by id (used by the in-app incoming box).
void openSpotChat(BuildContext context, String id) => context.push('/spot_chat?id=$id');
