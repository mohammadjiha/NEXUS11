import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';

final adminNotifHistoryProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, gymId) {
  final repo = ref.watch(adminRepositoryProvider);
  // Auto-cleanup: entries older than 30 days are pruned every time the
  // screen opens (fire-and-forget; the stream below reflects the result).
  repo.pruneOldNotificationHistory(gymId);
  return repo.getNotificationHistory(gymId);
});

class AdminNotificationsView extends ConsumerStatefulWidget {
  const AdminNotificationsView({super.key});

  @override
  ConsumerState<AdminNotificationsView> createState() =>
      _AdminNotificationsViewState();
}

class _AdminNotificationsViewState
    extends ConsumerState<AdminNotificationsView>
    with SingleTickerProviderStateMixin {
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  late final TabController _tab;

  final List<String> _selectedGroups = ['all_players'];
  String _selectedType = 'general';
  bool _isSending = false;

  // ── Specific recipients ───────────────────────────────────────────────────
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  final List<Map<String, String>> _specificUsers = []; // {uid, name, role}

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 2, vsync: this);
    // The preview and the character counters follow what is typed.
    _titleController.addListener(_onDraftChanged);
    _bodyController.addListener(_onDraftChanged);
  }

  void _onDraftChanged() => setState(() {});

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    _searchCtrl.dispose();
    _tab.dispose();
    super.dispose();
  }

  void _toggleGroup(String group) {
    setState(() {
      if (_selectedGroups.contains(group)) {
        _selectedGroups.remove(group);
      } else {
        _selectedGroups.add(group);
      }
    });
  }

  Future<void> _send() async {
    if (_titleController.text.trim().isEmpty ||
        _bodyController.text.trim().isEmpty ||
        _selectedGroups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('notif_fill_all_fields'.tr(context))));
      return;
    }
    if (_selectedGroups.contains('specific') && _specificUsers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(L.t('Pick at least one person from the search.', 'اختر شخصاً واحداً على الأقل من البحث.'))));
      return;
    }
    setState(() => _isSending = true);
    try {
      final user = ref.read(currentUserModelProvider).asData?.value;
      if (user != null) {
        final gymId = user.gymId ?? '';
        final repo = ref.read(adminRepositoryProvider);

        // Atomic server-side broadcast (L1): the history doc + per-recipient
        // fan-out (with targeting resolved on the server) happen in one call,
        // so closing the app can't leave a half-delivered broadcast.
        final specificUids = _selectedGroups.contains('specific')
            ? _specificUsers
                .map((u) => u['uid'] ?? '')
                .where((id) => id.isNotEmpty)
                .toList()
            : <String>[];

        final sent = await repo.broadcastGymNotification(
          gymId: gymId,
          title: _titleController.text.trim(),
          body: _bodyController.text.trim(),
          type: _selectedType,
          targetGroups: _selectedGroups.toList(),
          specificUids: specificUids,
        );

        _titleController.clear();
        _bodyController.clear();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('notif_sent_count'.trP(context, {'n': sent}))));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('error_with_detail'.trP(context, {'e': e}))));
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = user?.gymId ?? '';
    final historyAsync = ref.watch(adminNotifHistoryProvider(gymId));
    final inboxAsync = ref.watch(superAdminMessagesProvider(gymId));

    // Unread count for badge
    final inboxData = inboxAsync.asData?.value ?? [];
    final unreadCount = inboxData.where((m) => m['read'] != true).length;

    return SafeArea(
      child: Column(
        children: [
          _buildTopbar(context, ref),
          // Tab bar: a white pill track, the open tab filled navy.
          Container(
            margin:
                EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
            padding: EdgeInsets.all(1.w),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: NxRadius.pillAll,
              border: Border.all(color: Hp.line),
            ),
            child: TabBar(
              controller: _tab,
              indicatorSize: TabBarIndicatorSize.tab,
              indicator: BoxDecoration(
                color: Hp.ink,
                borderRadius: NxRadius.pillAll,
              ),
              dividerColor: Colors.transparent,
              splashBorderRadius: NxRadius.pillAll,
              labelPadding: EdgeInsets.symmetric(horizontal: 2.w),
              labelStyle: TextStyle(
                  fontSize: 13.sp, fontWeight: FontWeight.w800),
              unselectedLabelStyle: TextStyle(
                  fontSize: 13.sp, fontWeight: FontWeight.w600),
              labelColor: Colors.white,
              unselectedLabelColor: Hp.muted,
              tabs: [
                Tab(
                  height: 5.h,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppGlyph(PhosphorIconsDuotone.megaphone, size: 15.sp),
                      SizedBox(width: 1.5.w),
                      Flexible(
                        child: Text(L.t('Broadcast', 'إرسال جماعي'),
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                ),
                Tab(
                  height: 5.h,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text('super_admin_inbox'.tr(context),
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      if (unreadCount > 0) ...[
                        SizedBox(width: 1.5.w),
                        Container(
                          constraints: BoxConstraints(minWidth: 5.w),
                          padding: EdgeInsets.symmetric(
                              horizontal: 1.5.w, vertical: 0.2.h),
                          decoration: BoxDecoration(
                            color: Hp.orange,
                            borderRadius: NxRadius.pillAll,
                          ),
                          child: Text(
                            '$unreadCount',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w800,
                                color: Hp.onOrange),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tab,
              children: [
                // ── Tab 0: Broadcast ──────────────────────────────────
                ListView(
                  padding: EdgeInsets.only(bottom: 12.h),
                  children: [
                    _buildComposer(gymId),
                    _buildHistory(historyAsync),
                  ],
                ),
                // ── Tab 1: Super Admin Inbox ──────────────────────────
                _buildInbox(inboxAsync, gymId),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopbar(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                L.t('Notifications', 'الإشعارات'),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildComposer(String gymId) {
    final players = ref.watch(adminPlayersProvider(gymId)).asData?.value;
    final coaches = ref.watch(adminCoachesProvider(gymId)).asData?.value;
    final audience = _Audience.of(
        players ?? const [], coaches ?? const [], _specificUsers);
    final audienceLoaded = players != null && coaches != null;
    final total = audience.total(_selectedGroups);

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.all(4.w),
            child: Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: Hp.orangeBg,
                    borderRadius: NxRadius.mdAll,
                  ),
                  alignment: Alignment.center,
                  child: AppGlyph(PhosphorIconsDuotone.megaphone,
                      color: Hp.orangeText, size: 18.sp),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        L.t('Broadcast Message', 'رسالة جماعية'),
                        style: Hp.heading,
                      ),
                      SizedBox(height: 0.2.h),
                      Text(
                        L.t('Send push notifications instantly',
                            'أرسل إشعارات فورية'),
                        style: Hp.caption,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Hp.line, height: 1),
          Padding(
            padding: EdgeInsets.all(4.w),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildLabel(L.t('TO (RECIPIENTS)', 'إلى (المستلمون)')),
                Wrap(
                  spacing: 2.w,
                  runSpacing: 1.h,
                  children: [
                    _buildGroupChip('all_players',
                        L.t('All Players', 'كل اللاعبين'), audience),
                    _buildGroupChip(
                        'active', L.t('Active', 'النشطون'), audience),
                    _buildGroupChip('expiring',
                        L.t('Expiring Soon', 'ينتهي قريبًا'), audience),
                    _buildGroupChip('all_coaches',
                        L.t('All Coaches', 'كل المدربين'), audience),
                    _buildGroupChip(
                        'specific', L.t('Specific', 'محددين'), audience,
                        icon: PhosphorIconsDuotone.magnifyingGlass),
                  ],
                ),
                if (_selectedGroups.contains('specific')) ...[
                  SizedBox(height: 1.5.h),
                  _buildSpecificPicker(),
                ],
                SizedBox(height: 1.5.h),
                _buildAudienceSummary(total, audienceLoaded),
                SizedBox(height: 2.5.h),
                _buildLabel(L.t('MESSAGE TYPE', 'نوع الرسالة')),
                Wrap(
                  spacing: 2.w,
                  runSpacing: 1.h,
                  children: [
                    for (final id in _types.keys) _buildTypePill(id),
                  ],
                ),
                SizedBox(height: 2.5.h),
                _buildLabel(L.t('CONTENT', 'المحتوى')),
                TextField(
                  controller: _titleController,
                  maxLength: _titleMax,
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  buildCounter: _buildCounter,
                  textInputAction: TextInputAction.next,
                  style: TextStyle(
                      fontSize: 14.sp,
                      color: Hp.ink,
                      fontWeight: FontWeight.w700),
                  decoration: _fieldDecoration(
                      L.t('Notification Title', 'عنوان الإشعار'),
                      icon: PhosphorIconsDuotone.textT),
                ),
                SizedBox(height: 0.5.h),
                TextField(
                  controller: _bodyController,
                  maxLength: _bodyMax,
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  buildCounter: _buildCounter,
                  style: TextStyle(
                      fontSize: 13.5.sp, color: Hp.ink, height: 1.5),
                  minLines: 3,
                  maxLines: 5,
                  decoration: _fieldDecoration(
                      L.t('Write message...', 'اكتب الرسالة...')),
                ),
                SizedBox(height: 2.h),
                _buildLabel(L.t('PREVIEW', 'معاينة')),
                _buildPreview(),
                SizedBox(height: 2.5.h),
                _buildSendButton(total),
              ],
            ),
          )
        ],
      ),
    );
  }

  /// One line under the recipient chips saying how many people the current
  /// selection reaches, so the owner knows before pressing send.
  Widget _buildAudienceSummary(int total, bool loaded) {
    final none = loaded && total == 0;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.2.h),
      decoration: BoxDecoration(
        color: none ? Hp.warnBg : Hp.blueBg,
        borderRadius: NxRadius.mdAll,
      ),
      child: Row(
        children: [
          AppGlyph(
              none
                  ? PhosphorIconsDuotone.info
                  : PhosphorIconsDuotone.usersThree,
              size: 16.sp,
              color: none ? Hp.warn : Hp.blueText),
          SizedBox(width: 2.5.w),
          Expanded(
            child: !loaded
                ? Text(L.t('Counting recipients…', 'جاري حساب المستلمين…'),
                    style: Hp.caption)
                : none
                    ? Text(
                        L.t('Nobody in this selection yet',
                            'لا يوجد أحد ضمن هذا الاختيار'),
                        style: Hp.caption.copyWith(
                            color: Hp.warn, fontWeight: FontWeight.w700))
                    : Text.rich(
                        TextSpan(children: [
                          TextSpan(
                              text: L.t('Will reach ', 'سيصل الإشعار إلى ')),
                          TextSpan(
                            text: _people(total),
                            style: const TextStyle(
                                color: Hp.blueText,
                                fontWeight: FontWeight.w800),
                          ),
                        ]),
                        style: Hp.caption.copyWith(color: Hp.inkSoft),
                      ),
          ),
        ],
      ),
    );
  }

  /// "N people" with Arabic number agreement (شخص / شخصين / أشخاص).
  String _people(int n) {
    if (!L.isAr) return n == 1 ? '1 person' : '$n people';
    if (n == 1) return 'شخص واحد';
    if (n == 2) return 'شخصين';
    if (n <= 10) return '$n أشخاص';
    return '$n شخص';
  }

  InputDecoration _fieldDecoration(String hint, {DuoIcon? icon}) {
    OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
          borderRadius: NxRadius.mdAll,
          borderSide: BorderSide(color: c, width: w),
        );
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
          color: Hp.muted.withValues(alpha: 0.7),
          fontSize: 13.5.sp,
          fontWeight: FontWeight.w500),
      prefixIcon: icon == null
          ? null
          : AppGlyph(icon, color: Hp.muted, size: 17.sp),
      filled: true,
      fillColor: Hp.fill,
      contentPadding:
          EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.7.h),
      border: border(Hp.line, 1),
      enabledBorder: border(Hp.line, 1),
      focusedBorder: border(Hp.orange, 1.6),
      errorBorder: border(Hp.danger, 1.2),
      focusedErrorBorder: border(Hp.danger, 1.6),
    );
  }

  /// "12/60" under a field — a guide, not a wall: going over turns it red
  /// but the text is still sent as typed.
  Widget? _buildCounter(BuildContext context,
      {required int currentLength, required bool isFocused, int? maxLength}) {
    final over = maxLength != null && currentLength > maxLength;
    return Text(
      '$currentLength/$maxLength',
      style: TextStyle(
        fontSize: 11.sp,
        fontWeight: over ? FontWeight.w800 : FontWeight.w600,
        color: over ? Hp.danger : Hp.muted,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  /// How the notification will look on a phone, filled live from the fields.
  Widget _buildPreview() {
    final title = _titleController.text.trim();
    final body = _bodyController.text.trim();
    final type = _types[_selectedType] ?? _types['general']!;
    return Container(
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: NxRadius.lgAll,
        boxShadow: Hp.heroShadow,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: Hp.orange,
              borderRadius: NxRadius.mdAll,
            ),
            alignment: Alignment.center,
            child: AppGlyph(type.icon, color: Hp.onOrange, size: 16.sp),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('NEXUS',
                        style: TextStyle(
                            fontSize: 11.sp,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: Hp.onHeroMuted)),
                    Text('  ·  ${type.label}',
                        style: TextStyle(
                            fontSize: 11.sp, color: Hp.onHeroMuted)),
                    const Spacer(),
                    Text(L.t('now', 'الآن'),
                        style: TextStyle(
                            fontSize: 11.sp, color: Hp.onHeroMuted)),
                  ],
                ),
                SizedBox(height: 0.5.h),
                Text(
                  title.isEmpty
                      ? L.t('Notification title', 'عنوان الإشعار')
                      : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: title.isEmpty
                        ? Colors.white.withValues(alpha: 0.45)
                        : Colors.white,
                  ),
                ),
                SizedBox(height: 0.3.h),
                Text(
                  body.isEmpty
                      ? L.t('Your message will appear here.',
                          'نص رسالتك سيظهر هنا.')
                      : body,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    height: 1.45,
                    color: body.isEmpty
                        ? Hp.onHeroMuted.withValues(alpha: 0.6)
                        : Hp.onHeroMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSendButton(int total) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: NxRadius.pillAll,
        boxShadow: _isSending ? null : Hp.orangeShadow,
      ),
      child: SizedBox(
        width: double.infinity,
        height: 6.5.h,
        child: ElevatedButton(
          onPressed: _isSending ? null : _send,
          style: ElevatedButton.styleFrom(
            backgroundColor: Hp.orange,
            disabledBackgroundColor: Hp.orange.withValues(alpha: 0.55),
            elevation: 0,
            shape: const StadiumBorder(),
          ),
          child: _isSending
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.5, color: Hp.ink),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppGlyph(PhosphorIconsDuotone.paperPlaneRight, matchTextDirection: true,
                        size: 17.sp, color: Hp.onOrange),
                    SizedBox(width: 2.w),
                    Text(
                      L.t('Send Now', 'إرسال الآن'),
                      style: TextStyle(
                          fontSize: 15.5.sp,
                          fontWeight: FontWeight.w800,
                          // Navy: white on this orange is 2.8:1.
                          color: Hp.onOrange),
                    ),
                    if (total > 0) ...[
                      SizedBox(width: 2.w),
                      Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 2.2.w, vertical: 0.3.h),
                        decoration: BoxDecoration(
                          color: Hp.ink,
                          borderRadius: NxRadius.pillAll,
                        ),
                        child: Text(
                          '$total',
                          style: TextStyle(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }

  static String _roleLabel(String? role) =>
      role == 'coach' ? L.t('Coach', 'كوتش') : L.t('Player', 'لاعب');

  Widget _buildSpecificPicker() {
    final user = ref.read(currentUserModelProvider).asData?.value;
    final gymId = user?.gymId ?? '';
    final allPlayers = ref.watch(adminPlayersProvider(gymId)).asData?.value ?? [];
    final allCoaches = ref.watch(adminCoachesProvider(gymId)).asData?.value ?? [];

    final everyone = [
      ...allPlayers.map((p) => {
        'uid': p.uid,
        'name': '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim(),
        'role': 'player',
      }),
      ...allCoaches.map((c) => {
        'uid': c.uid,
        'name': '${c.firstName ?? ''} ${c.lastName ?? ''}'.trim(),
        'role': 'coach',
      }),
    ];

    final q = _searchQuery.toLowerCase();
    final filtered = q.isEmpty
        ? <Map<String, String>>[]
        : everyone
            .where((u) =>
                (u['name'] ?? '').toLowerCase().contains(q) &&
                !_specificUsers.any((s) => s['uid'] == u['uid']))
            .cast<Map<String, String>>()
            .take(8)
            .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Selected chips
        if (_specificUsers.isNotEmpty) ...[
          Wrap(
            spacing: 2.w,
            runSpacing: 0.8.h,
            children: _specificUsers.map((u) {
              return Container(
                padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.6.h),
                decoration: BoxDecoration(
                  color: Hp.orange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Hp.orange.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(u['name'] ?? '',
                        style: TextStyle(color: Hp.ink, fontSize: 12.sp, fontWeight: FontWeight.w600)),
                    SizedBox(width: 1.w),
                    Text('(${_roleLabel(u['role'])})',
                        style: TextStyle(color: Hp.muted, fontSize: 11.5.sp)),
                    SizedBox(width: 1.5.w),
                    GestureDetector(
                      onTap: () => setState(() => _specificUsers.removeWhere((s) => s['uid'] == u['uid'])),
                      child: const AppGlyph(PhosphorIconsDuotone.x, color: Hp.muted, size: 14),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
          SizedBox(height: 1.h),
        ],

        // Search field
        TextField(
          controller: _searchCtrl,
          style: TextStyle(color: Hp.ink, fontSize: 12.sp),
          onChanged: (v) => debounceSetState(this, () => setState(() => _searchQuery = v)),
          decoration: InputDecoration(
            hintText: L.t('Search by player or coach name...', 'ابحث باسم اللاعب أو الكوتش...'),
            hintStyle: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
            prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Hp.muted, size: 18),
            filled: true,
            fillColor: Hp.fill,
            contentPadding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.2.h),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(2.5.w),
              borderSide: BorderSide.none,
            ),
          ),
        ),

        // Results
        if (filtered.isNotEmpty) ...[
          SizedBox(height: 0.5.h),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(color: Hp.line),
            ),
            child: Column(
              children: filtered.asMap().entries.map((e) {
                final u = e.value;
                final isLast = e.key == filtered.length - 1;
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _specificUsers.add(u);
                      _searchQuery = '';
                      _searchCtrl.clear();
                    });
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.2.h),
                    decoration: BoxDecoration(
                      border: isLast ? null : const Border(
                        bottom: BorderSide(color: Hp.line),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 8.w, height: 8.w,
                          decoration: BoxDecoration(
                            color: u['role'] == 'coach'
                                ? Hp.orange.withValues(alpha: 0.15)
                                : Hp.blue.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            (u['name']?.isNotEmpty ?? false) ? u['name']![0].toUpperCase() : '?',
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w700,
                              color: u['role'] == 'coach'
                                  ? Hp.orangeText
                                  : Hp.blueText,
                            ),
                          ),
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: Text(u['name'] ?? '',
                              style: TextStyle(color: Hp.ink, fontSize: 12.5.sp, fontWeight: FontWeight.w600)),
                        ),
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.3.h),
                          decoration: BoxDecoration(
                            color: u['role'] == 'coach'
                                ? Hp.orange.withValues(alpha: 0.15)
                                : Hp.blue.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(_roleLabel(u['role']),
                              style: TextStyle(
                                color: u['role'] == 'coach'
                                    ? Hp.orangeText
                                    : Hp.blueText,
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w700,
                              )),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildLabel(String text) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5.sp,
          fontWeight: FontWeight.w800,
          color: Hp.inkSoft,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  /// A recipient group: a quiet pill until chosen, then orange with a check
  /// (the same chip as the trial goals), with how many people it holds.
  Widget _buildGroupChip(String id, String label, _Audience audience,
      {DuoIcon? icon}) {
    final isSel = _selectedGroups.contains(id);
    final n = audience.count(id);
    return GestureDetector(
      onTap: () => _toggleGroup(id),
      child: AnimatedContainer(
        duration: NxMotion.fast,
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: isSel ? Hp.orangeBg : Hp.surface,
          borderRadius: NxRadius.pillAll,
          border: Border.all(
            color: isSel ? Hp.orange : Hp.line,
            width: isSel ? 1.6 : 1.2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isSel || icon != null) ...[
              AppGlyph(isSel ? PhosphorIconsDuotone.check : icon,
                  size: 14.sp, color: isSel ? Hp.orangeText : Hp.muted),
              SizedBox(width: 1.2.w),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                color: isSel ? Hp.orangeText : Hp.inkSoft,
              ),
            ),
            if (id != 'specific' || n > 0) ...[
              SizedBox(width: 1.5.w),
              Text(
                '$n',
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w800,
                  color: isSel ? Hp.orangeText : Hp.muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// A message type, each with its own icon and tone so the choice reads
  /// at a glance and matches the icon in the preview.
  Widget _buildTypePill(String id) {
    final type = _types[id]!;
    final isSel = _selectedType == id;
    return GestureDetector(
      onTap: () => setState(() => _selectedType = id),
      child: AnimatedContainer(
        duration: NxMotion.fast,
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: isSel ? type.bg : Hp.surface,
          borderRadius: NxRadius.pillAll,
          border: Border.all(
            color: isSel ? type.text : Hp.line,
            width: isSel ? 1.6 : 1.2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppGlyph(type.icon,
                size: 14.sp, color: isSel ? type.text : Hp.muted),
            SizedBox(width: 1.2.w),
            Text(
              type.label,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                color: isSel ? type.text : Hp.inkSoft,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteHistoryItem(String? docId) async {
    if (docId == null) return;
    final gymId =
        ref.read(currentUserModelProvider).asData?.value?.gymId ?? '';
    if (gymId.isEmpty) return;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          isArabic ? 'حذف الإشعار؟' : 'Delete notification?',
          style: const TextStyle(
              color: Hp.ink, fontWeight: FontWeight.bold),
        ),
        content: Text(
          isArabic
              ? 'بينحذف من سجل الإرسال عندك فقط — اللاعبين اللي وصلهم ما بيتأثروا.'
              : 'Removes it from your sent history only — players who already received it are not affected.',
          style: const TextStyle(color: Hp.inkSoft),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(isArabic ? 'إلغاء' : 'Cancel',
                style: const TextStyle(color: Hp.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(isArabic ? 'حذف' : 'Delete',
                style: const TextStyle(color: Hp.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await ref
        .read(adminRepositoryProvider)
        .deleteNotificationHistoryItem(gymId, docId);
  }

  Widget _buildHistory(
      AsyncValue<List<Map<String, dynamic>>> historyAsync) {
    final count = historyAsync.asData?.value.length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(4.5.w, 2.h, 4.5.w, 1.2.h),
          child: Row(
            children: [
              Text(
                L.t('Sent history', 'سجل الإرسال'),
                style: Hp.heading.copyWith(fontSize: 14.5.sp),
              ),
              if (count > 0) ...[
                SizedBox(width: 2.w),
                Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 2.w, vertical: 0.2.h),
                  decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: NxRadius.pillAll,
                  ),
                  child: Text('$count',
                      style: TextStyle(
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.inkSoft)),
                ),
              ],
              const Spacer(),
              AppGlyph(PhosphorIconsDuotone.clockCounterClockwise, size: 13.sp, color: Hp.muted),
              SizedBox(width: 1.w),
              Text(L.t('Kept 30 days', 'يُحفظ 30 يوماً'),
                  style: Hp.caption.copyWith(fontSize: 11.sp)),
            ],
          ),
        ),
        historyAsync.when(
          data: (history) {
            if (history.isEmpty) return _buildHistoryEmpty();
            return Column(
              children: history.map((doc) {
                final ts = doc['sentAt'] as Timestamp?;
                final dateStr = ts != null
                    ? DateFormat('MMM d · HH:mm').format(ts.toDate())
                    : L.t('Just now', 'الآن');
                // Map raw keys → human-readable Arabic labels. The first
                // five are what the composer sends today; the rest are kept
                // for entries written by older builds.
                final groupLabels = <String, String>{
                  'all_players':          L.t('All players', 'كل اللاعبين'),
                  'active':               L.t('Active', 'النشطون'),
                  'expiring':             L.t('Expiring soon', 'ينتهي قريبًا'),
                  'all_coaches':          L.t('All coaches', 'كل المدربين'),
                  'specific':             L.t('Specific people', 'أشخاص محددون'),
                  'active_players':       L.t('Active players', 'اللاعبون النشطون'),
                  'expiring_soon':        L.t('Expiring soon', 'الاشتراكات المنتهية قريباً'),
                  'unpaid':               L.t('Unpaid', 'غير المدفوعين'),
                  'no_coach':             L.t('No coach', 'بدون كوتش'),
                  'coaches':              L.t('Coaches', 'الكوتشات'),
                  'specific_players':     L.t('Specific players', 'لاعبون محددون'),
                };
                final rawGroups = (doc['targetGroups'] as List?) ?? [];
                final targets = rawGroups
                    .map((g) => groupLabels[g.toString()] ?? g.toString())
                    .join(L.t(', ', '، '));
                final type = _types[doc['type']] ?? _types['general']!;
                return Container(
                  margin: EdgeInsets.only(
                      left: 4.w, right: 4.w, bottom: 1.h),
                  padding: EdgeInsets.all(3.5.w),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: NxRadius.lgAll,
                    boxShadow: Hp.cardShadow,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 10.w,
                        height: 10.w,
                        decoration: BoxDecoration(
                          color: type.bg,
                          borderRadius: NxRadius.mdAll,
                        ),
                        alignment: Alignment.center,
                        child: AppGlyph(type.icon,
                            size: 16.sp, color: type.text),
                      ),
                      SizedBox(width: 3.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    doc['title'] ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 14.sp,
                                        fontWeight: FontWeight.w800,
                                        color: Hp.ink),
                                  ),
                                ),
                                SizedBox(width: 2.w),
                                Text(dateStr,
                                    style: TextStyle(
                                        fontSize: 11.sp,
                                        color: Hp.muted)),
                              ],
                            ),
                            SizedBox(height: 0.4.h),
                            Text(
                              doc['body'] ?? '',
                              style: TextStyle(
                                  fontSize: 12.5.sp,
                                  height: 1.45,
                                  color: Hp.inkSoft),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            SizedBox(height: 1.h),
                            Row(
                              children: [
                                Flexible(
                                  child: Container(
                                    padding: EdgeInsets.symmetric(
                                        horizontal: 2.5.w, vertical: 0.4.h),
                                    decoration: BoxDecoration(
                                      color: Hp.goodBg,
                                      borderRadius: NxRadius.pillAll,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        AppGlyph(PhosphorIconsDuotone.checks,
                                            size: 12.sp,
                                            color: Hp.goodText),
                                        SizedBox(width: 1.w),
                                        Flexible(
                                          child: Text(
                                            targets,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 11.5.sp,
                                                fontWeight: FontWeight.w700,
                                                color: Hp.goodText),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                InkResponse(
                                  onTap: () => _confirmDeleteHistoryItem(
                                      doc['id'] as String?),
                                  radius: 20,
                                  child: Padding(
                                    padding: EdgeInsets.all(1.w),
                                    child: AppGlyph(
                                        PhosphorIconsDuotone.trash,
                                        size: 16.sp,
                                        color: Hp.danger
                                            .withValues(alpha: 0.7)),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            );
          },
          loading: () => const SkeletonListPage(),
          error: (e, _) =>
              Center(child: Text('error_with_detail'.trP(context, {'e': e}))),
        ),
      ],
    );
  }

  Widget _buildHistoryEmpty() {
    return Container(
      width: double.infinity,
      margin: EdgeInsets.symmetric(horizontal: 4.w),
      padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 3.5.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: NxRadius.lgAll,
        border: Border.all(color: Hp.line),
      ),
      child: Column(
        children: [
          Container(
            width: 16.w,
            height: 16.w,
            decoration: const BoxDecoration(
              color: Hp.orangeBg,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: AppGlyph(PhosphorIconsDuotone.trayArrowUp,
                size: 22.sp, color: Hp.orangeText),
          ),
          SizedBox(height: 1.5.h),
          Text(
            L.t('No sent notifications yet.', 'لا توجد إشعارات مرسلة بعد.'),
            textAlign: TextAlign.center,
            style: Hp.heading.copyWith(fontSize: 14.sp),
          ),
          SizedBox(height: 0.6.h),
          Text(
            L.t(
                'Every broadcast you send shows up here with its time and recipients.',
                'كل رسالة ترسلها ستظهر هنا مع وقتها والمستلمين.'),
            textAlign: TextAlign.center,
            style: Hp.caption,
          ),
        ],
      ),
    );
  }

  // ── Super Admin Inbox ─────────────────────────────────────────────────

  Widget _buildInbox(
      AsyncValue<List<Map<String, dynamic>>> inboxAsync, String gymId) {
    return inboxAsync.when(
      data: (messages) {
        if (messages.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppGlyph.emoji('📬', size: 48.sp),
                SizedBox(height: 2.h),
                Text(
                  L.t('No messages from Super Admin', 'لا توجد رسائل من السوبر أدمن'),
                  style: TextStyle(
                      color: Hp.muted,
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  L.t('System messages will appear here', 'ستظهر رسائل النظام هنا'),
                  style: TextStyle(
                      color: Hp.muted, fontSize: 12.5.sp),
                ),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
          itemCount: messages.length,
          itemBuilder: (_, i) {
            final msg = messages[i];
            final isUnread = msg['read'] != true;
            final ts = msg['sentAt'] as Timestamp?;
            final dateStr = ts != null
                ? DateFormat('MMM d, yyyy · HH:mm').format(ts.toDate())
                : '';
            final id = msg['id'] as String? ?? '';

            return GestureDetector(
              onTap: () {
                if (isUnread && id.isNotEmpty) {
                  ref
                      .read(adminRepositoryProvider)
                      .markSuperAdminMessageRead(gymId, id);
                }
                // Show full message
                showModalBottomSheet(useSafeArea: true, 
                  context: context,
                  backgroundColor: Colors.transparent,
                  isScrollControlled: true,
                  builder: (_) => _MessageDetailSheet(msg: msg),
                );
              },
              child: Container(
                margin: EdgeInsets.only(bottom: 1.5.h),
                padding: EdgeInsets.all(5.w),
                decoration: BoxDecoration(
                  color: isUnread
                      ? Hp.blue.withValues(alpha: 0.08)
                      : Colors.white,
                  border: Border.all(
                    color: isUnread
                        ? Hp.blue.withValues(alpha: 0.25)
                        : Hp.line,
                    width: isUnread ? 1 : 0.5,
                  ),
                  borderRadius: BorderRadius.circular(4.w),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 14.w,
                      height: 14.w,
                      decoration: BoxDecoration(
                        color: Hp.blue.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child:
                          AppGlyph.emoji('🛡️', size: 22.sp),
                    ),
                    SizedBox(width: 4.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'nexus_super_admin'.tr(context),
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w700,
                                  color: Hp.blueText,
                                ),
                              ),
                              if (isUnread) ...[
                                SizedBox(width: 2.w),
                                Container(
                                  width: 2.w,
                                  height: 2.w,
                                  decoration: const BoxDecoration(
                                    color: Hp.blue,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          SizedBox(height: 0.7.h),
                          Text(
                            msg['title'] ?? '',
                            style: TextStyle(
                              fontSize: 16.sp,
                              fontWeight: isUnread
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: Hp.ink,
                            ),
                          ),
                          SizedBox(height: 0.5.h),
                          Text(
                            msg['body'] ?? '',
                            style: TextStyle(
                                fontSize: 14.sp,
                                color: Hp.muted),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          SizedBox(height: 0.8.h),
                          Text(
                            dateStr,
                            style: TextStyle(
                                fontSize: 12.sp,
                                color: Hp.faint),
                          ),
                        ],
                      ),
                    ),
                    AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                        color: Hp.muted, size: 18.sp),
                  ],
                ),
              ),
            );
          },
        );
      },
      loading: () => const SkeletonListPage(),
      error: (e, _) => Center(
          child: Text('error_with_detail'.trP(context, {'e': e}),
              style: const TextStyle(color: Hp.muted))),
    );
  }
}

// ─── Message Detail Sheet ─────────────────────────────────────────────────────

class _MessageDetailSheet extends StatelessWidget {
  final Map<String, dynamic> msg;
  const _MessageDetailSheet({required this.msg});

  @override
  Widget build(BuildContext context) {
    final ts = msg['sentAt'] as Timestamp?;
    final dateStr = ts != null
        ? DateFormat('MMM d, yyyy · HH:mm').format(ts.toDate())
        : '';

    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
      padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              width: 12.w,
              height: 4,
              margin: EdgeInsets.only(bottom: 2.h),
              decoration: BoxDecoration(
                  color: Hp.fill,
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
          Row(
            children: [
              AppGlyph.emoji('🛡️', size: 24.sp),
              SizedBox(width: 2.w),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('nexus_super_admin'.tr(context),
                      style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w700,
                          color: Hp.blueText)),
                  Text(dateStr,
                      style: TextStyle(
                          fontSize: 12.5.sp,
                          color: Hp.muted)),
                ],
              ),
            ],
          ),
          SizedBox(height: 2.h),
          Text(
            msg['title'] ?? '',
            style: TextStyle(
                color: Hp.ink,
                fontSize: 19.sp,
                fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 1.5.h),
          Text(
            msg['body'] ?? '',
            style: TextStyle(
                color: Hp.inkSoft, fontSize: 15.sp, height: 1.5),
          ),
        ],
      ),
    );
  }
}

/// A message type's look: one icon and tone used by its chip, the preview
/// and its row in the sent history.
class _TypeStyle {
  const _TypeStyle(this.icon, this.text, this.bg, this.en, this.ar);
  final DuoIcon icon;
  final Color text;
  final Color bg;
  final String en;
  final String ar;
  String get label => L.t(en, ar);
}

const _types = <String, _TypeStyle>{
  'general': _TypeStyle(
      PhosphorIconsDuotone.bell, Hp.blueText, Hp.blueBg, 'General', 'عام'),
  'alert': _TypeStyle(
      PhosphorIconsDuotone.warning, Hp.warn, Hp.warnBg, 'Alert', 'تنبيه'),
  'payment': _TypeStyle(
      PhosphorIconsDuotone.money, Hp.goodText, Hp.goodBg, 'Payment', 'دفع'),
  'event': _TypeStyle(
      PhosphorIconsDuotone.calendarBlank, Hp.orangeText, Hp.orangeBg, 'Event', 'فعالية'),
};

const _titleMax = 60;
const _bodyMax = 240;

/// Who each recipient group reaches, worked out the way the
/// broadcastGymNotification function resolves it on the server (active =
/// not switched off, expiring = ends within 7 days), so the count shown
/// matches the «sent to N» snackbar.
class _Audience {
  _Audience(this._groups);

  factory _Audience.of(List<UserModel> players, List<UserModel> coaches,
      List<Map<String, String>> specific) {
    final now = DateTime.now();
    final in7d = now.add(const Duration(days: 7));
    Set<String> ids(Iterable<UserModel> users) =>
        users.map((u) => u.uid).toSet();
    return _Audience({
      'all_players': ids(players),
      'active': ids(players.where((p) => p.isActive)),
      'expiring': ids(players.where((p) {
        final end = p.subscriptionEnd;
        return end != null && !end.isBefore(now) && !end.isAfter(in7d);
      })),
      'all_coaches': ids(coaches),
      'specific': specific
          .map((u) => u['uid'] ?? '')
          .where((id) => id.isNotEmpty)
          .toSet(),
    });
  }

  final Map<String, Set<String>> _groups;

  int count(String group) => _groups[group]?.length ?? 0;

  /// People in the union of the chosen groups — someone who is both active
  /// and expiring gets one notification, so they count once.
  int total(Iterable<String> selected) =>
      {for (final g in selected) ...?_groups[g]}.length;
}
