import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../../core/localization/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../auth/data/auth_repository.dart';
import '../../data/admin_repository.dart';
import '../screens/admin_dashboard_screen.dart';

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
  }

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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('اختر شخصاً واحداً على الأقل من البحث.')));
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
          // Tab bar
          Container(
            margin:
                EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(3.w),
            ),
            child: TabBar(
              controller: _tab,
              indicatorSize: TabBarIndicatorSize.tab,
              indicator: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(3.w),
              ),
              dividerColor: Colors.transparent,
              labelStyle: TextStyle(
                  fontSize: 13.sp, fontWeight: FontWeight.w700),
              unselectedLabelStyle: TextStyle(
                  fontSize: 13.sp, fontWeight: FontWeight.w600),
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white38,
              tabs: [
                Tab(text: L.t('Broadcast', 'إرسال جماعي')),
                Tab(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('super_admin_inbox'.tr(context),
                          style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w700)),
                      if (unreadCount > 0) ...[
                        SizedBox(width: 1.5.w),
                        Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 1.5.w, vertical: 0.3.h),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFF3B30),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$unreadCount',
                            style: TextStyle(
                                fontSize: 8.sp,
                                fontWeight: FontWeight.w800,
                                color: Colors.white),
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
                    _buildComposer(),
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
              GestureDetector(
                onTap: () =>
                    ref.read(adminBottomNavProvider.notifier).setIndex(0),
                child: Container(
                  width: 9.w,
                  height: 9.w,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.arrow_back_ios_new_rounded,
                      color: Colors.white, size: 12.sp),
                ),
              ),
              SizedBox(width: 3.w),
              Text(
                L.t('Notifications', 'الإشعارات'),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildComposer() {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        border:
            Border.all(color: Colors.white.withValues(alpha: 0.08), width: 0.5),
        borderRadius: BorderRadius.circular(4.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.all(4.w),
            child: Row(
              children: [
                Container(
                  width: 8.w,
                  height: 8.w,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF3B30).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  alignment: Alignment.center,
                  child: Text('📢', style: TextStyle(fontSize: 14.sp)),
                ),
                SizedBox(width: 3.w),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      L.t('Broadcast Message', 'رسالة جماعية'),
                      style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white),
                    ),
                    SizedBox(height: 0.2.h),
                    Text(
                      L.t('Send push notifications instantly', 'أرسل إشعارات فورية'),
                      style: TextStyle(
                          fontSize: 12.sp,
                          color: Colors.white.withValues(alpha: 0.4)),
                    ),
                  ],
                )
              ],
            ),
          ),
          Divider(color: Colors.white.withValues(alpha: 0.07), height: 1),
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
                    _buildGroupChip('all_players', L.t('All Players', 'كل اللاعبين')),
                    _buildGroupChip('active', L.t('Active', 'النشطون')),
                    _buildGroupChip('expiring', L.t('Expiring Soon', 'ينتهي قريبًا')),
                    _buildGroupChip('all_coaches', L.t('All Coaches', 'كل المدربين')),
                    _buildGroupChip('specific', '🔍 محددين'),
                  ],
                ),
                if (_selectedGroups.contains('specific')) ...[
                  SizedBox(height: 1.5.h),
                  _buildSpecificPicker(),
                ],
                SizedBox(height: 2.h),
                _buildLabel(L.t('MESSAGE TYPE', 'نوع الرسالة')),
                Wrap(
                  spacing: 2.w,
                  runSpacing: 1.h,
                  children: [
                    _buildTypePill('general', L.t('General', 'عام')),
                    _buildTypePill('alert', L.t('Alert', 'تنبيه')),
                    _buildTypePill('payment', L.t('Payment', 'دفع')),
                    _buildTypePill('event', L.t('Event', 'فعالية')),
                  ],
                ),
                SizedBox(height: 2.h),
                _buildLabel(L.t('CONTENT', 'المحتوى')),
                TextField(
                  controller: _titleController,
                  style: TextStyle(
                      fontSize: 12.sp,
                      color: Colors.white,
                      fontWeight: FontWeight.w600),
                  decoration: InputDecoration(
                    hintText: L.t('Notification Title', 'عنوان الإشعار'),
                    hintStyle:
                        TextStyle(color: Colors.white.withValues(alpha: 0.2)),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(3.w),
                        borderSide: BorderSide.none),
                    contentPadding: EdgeInsets.symmetric(
                        horizontal: 4.w, vertical: 1.5.h),
                  ),
                ),
                SizedBox(height: 1.h),
                TextField(
                  controller: _bodyController,
                  style: TextStyle(fontSize: 11.sp, color: Colors.white),
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: L.t('Write message...', 'اكتب الرسالة...'),
                    hintStyle:
                        TextStyle(color: Colors.white.withValues(alpha: 0.2)),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(3.w),
                        borderSide: BorderSide.none),
                    contentPadding: EdgeInsets.symmetric(
                        horizontal: 4.w, vertical: 1.5.h),
                  ),
                ),
                SizedBox(height: 2.h),
                SizedBox(
                  width: double.infinity,
                  height: 6.h,
                  child: ElevatedButton(
                    onPressed: _isSending ? null : _send,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFF3B30),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w)),
                    ),
                    child: _isSending
                        ? const CircularProgressIndicator(
                            color: Colors.white)
                        : Text(
                            L.t('Send Now', 'إرسال الآن'),
                            style: TextStyle(
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w800,
                                color: Colors.white),
                          ),
                  ),
                ),
              ],
            ),
          )
        ],
      ),
    );
  }

  Widget _buildSpecificPicker() {
    final user = ref.read(currentUserModelProvider).asData?.value;
    final gymId = user?.gymId ?? '';
    final allPlayers = ref.watch(adminPlayersProvider(gymId)).asData?.value ?? [];
    final allCoaches = ref.watch(adminCoachesProvider(gymId)).asData?.value ?? [];

    final everyone = [
      ...allPlayers.map((p) => {
        'uid': p.uid,
        'name': '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim(),
        'role': 'لاعب',
      }),
      ...allCoaches.map((c) => {
        'uid': c.uid,
        'name': '${c.firstName ?? ''} ${c.lastName ?? ''}'.trim(),
        'role': 'كوتش',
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
                  color: const Color(0xFFFF3B30).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFFF3B30).withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(u['name'] ?? '',
                        style: TextStyle(color: Colors.white, fontSize: 10.sp, fontWeight: FontWeight.w600)),
                    SizedBox(width: 1.w),
                    Text('(${u['role']})',
                        style: TextStyle(color: Colors.white38, fontSize: 9.sp)),
                    SizedBox(width: 1.5.w),
                    GestureDetector(
                      onTap: () => setState(() => _specificUsers.removeWhere((s) => s['uid'] == u['uid'])),
                      child: const Icon(Icons.close_rounded, color: Colors.white54, size: 14),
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
          style: TextStyle(color: Colors.white, fontSize: 12.sp),
          onChanged: (v) => setState(() => _searchQuery = v),
          decoration: InputDecoration(
            hintText: 'ابحث باسم اللاعب أو الكوتش...',
            hintStyle: TextStyle(color: Colors.white30, fontSize: 11.sp),
            prefixIcon: const Icon(Icons.search_rounded, color: Colors.white30, size: 18),
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.07),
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
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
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
                      border: isLast ? null : Border(
                        bottom: BorderSide(color: Colors.white.withValues(alpha: 0.05)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 8.w, height: 8.w,
                          decoration: BoxDecoration(
                            color: u['role'] == 'كوتش'
                                ? const Color(0xFFFF9500).withValues(alpha: 0.15)
                                : const Color(0xFF5BA8FF).withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            (u['name']?.isNotEmpty ?? false) ? u['name']![0].toUpperCase() : '?',
                            style: TextStyle(
                              fontSize: 11.sp,
                              fontWeight: FontWeight.w700,
                              color: u['role'] == 'كوتش'
                                  ? const Color(0xFFFF9500)
                                  : const Color(0xFF5BA8FF),
                            ),
                          ),
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: Text(u['name'] ?? '',
                              style: TextStyle(color: Colors.white, fontSize: 11.sp, fontWeight: FontWeight.w600)),
                        ),
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.3.h),
                          decoration: BoxDecoration(
                            color: u['role'] == 'كوتش'
                                ? const Color(0xFFFF9500).withValues(alpha: 0.15)
                                : const Color(0xFF5BA8FF).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(u['role'] ?? '',
                              style: TextStyle(
                                color: u['role'] == 'كوتش'
                                    ? const Color(0xFFFF9500)
                                    : const Color(0xFF5BA8FF),
                                fontSize: 8.sp,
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
          fontSize: 11.sp,
          fontWeight: FontWeight.w800,
          color: Colors.white.withValues(alpha: 0.3),
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _buildGroupChip(String id, String label) {
    final isSel = _selectedGroups.contains(id);
    return GestureDetector(
      onTap: () => _toggleGroup(id),
      child: Container(
        padding:
            EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: isSel
              ? const Color(0xFFFF3B30)
              : Colors.white.withValues(alpha: 0.07),
          border: Border.all(
              color: isSel
                  ? const Color(0xFFFF3B30)
                  : Colors.white.withValues(alpha: 0.1)),
          borderRadius: BorderRadius.circular(5.w),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w700,
            color: isSel ? Colors.white : Colors.white.withValues(alpha: 0.6),
          ),
        ),
      ),
    );
  }

  Widget _buildTypePill(String id, String label) {
    final isSel = _selectedType == id;
    return GestureDetector(
      onTap: () => setState(() => _selectedType = id),
      child: Container(
        padding:
            EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: isSel
              ? Colors.white.withValues(alpha: 0.15)
              : Colors.white.withValues(alpha: 0.07),
          border: Border.all(
              color: isSel
                  ? Colors.white.withValues(alpha: 0.2)
                  : Colors.white.withValues(alpha: 0.08)),
          borderRadius: BorderRadius.circular(5.w),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w700,
            color: isSel ? Colors.white : Colors.white.withValues(alpha: 0.45),
          ),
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
        backgroundColor: const Color(0xFF1C1C1E),
        title: Text(
          isArabic ? 'حذف الإشعار؟' : 'Delete notification?',
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Text(
          isArabic
              ? 'بينحذف من سجل الإرسال عندك فقط — اللاعبين اللي وصلهم ما بيتأثروا.'
              : 'Removes it from your sent history only — players who already received it are not affected.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(isArabic ? 'إلغاء' : 'Cancel',
                style: const TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(isArabic ? 'حذف' : 'Delete',
                style: const TextStyle(color: Color(0xFFFF3B30))),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding:
              EdgeInsets.symmetric(horizontal: 4.5.w, vertical: 1.h),
          child: Text(
            L.t('SENT HISTORY', 'سجل الإرسال'),
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
              color: Colors.white.withValues(alpha: 0.4),
              letterSpacing: 0.5,
            ),
          ),
        ),
        historyAsync.when(
          data: (history) {
            if (history.isEmpty) {
              return Padding(
                padding: EdgeInsets.symmetric(horizontal: 4.5.w),
                child: Text(L.t('No sent notifications yet.', 'لا توجد إشعارات مرسلة بعد.'),
                    style:
                        TextStyle(color: Colors.white38, fontSize: 11.sp)),
              );
            }
            return Column(
              children: history.map((doc) {
                final ts = doc['sentAt'] as Timestamp?;
                final dateStr = ts != null
                    ? DateFormat('MMM d · HH:mm').format(ts.toDate())
                    : L.t('Just now', 'الآن');
                // Map raw keys → human-readable Arabic labels
                final groupLabels = <String, String>{
                  'all_players':          L.t('All players', 'كل اللاعبين'),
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
                    .join('، ');
                return Container(
                  margin: EdgeInsets.only(
                      left: 4.w, right: 4.w, bottom: 0.8.h),
                  padding: EdgeInsets.all(3.w),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.07),
                        width: 0.5),
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 12.w,
                        height: 12.w,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        alignment: Alignment.center,
                        child:
                            Text('📣', style: TextStyle(fontSize: 18.sp)),
                      ),
                      SizedBox(width: 4.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              doc['title'] ?? '',
                              style: TextStyle(
                                  fontSize: 18.sp,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white),
                            ),
                            SizedBox(height: 0.5.h),
                            Text(
                              doc['body'] ?? '',
                              style: TextStyle(
                                  fontSize: 15.sp,
                                  color: Colors.white.withValues(alpha: 0.35)),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(dateStr,
                              style: TextStyle(
                                  fontSize: 13.sp,
                                  color: Colors.white.withValues(alpha: 0.2))),
                          SizedBox(height: 1.h),
                          Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: 3.w, vertical: 0.6.h),
                            decoration: BoxDecoration(
                              color: const Color(0xFF34C759)
                                  .withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(3.w),
                            ),
                            child: Text(
                              targets,
                              style: TextStyle(
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF34C759)),
                            ),
                          ),
                          SizedBox(height: 0.8.h),
                          GestureDetector(
                            onTap: () => _confirmDeleteHistoryItem(
                                doc['id'] as String?),
                            child: Padding(
                              padding: EdgeInsets.all(1.w),
                              child: Icon(Icons.delete_outline_rounded,
                                  size: 16.sp,
                                  color: const Color(0xFFFF3B30)
                                      .withValues(alpha: 0.7)),
                            ),
                          ),
                        ],
                      )
                    ],
                  ),
                );
              }).toList(),
            );
          },
          loading: () =>
              const Center(child: CircularProgressIndicator()),
          error: (e, _) =>
              Center(child: Text('error_with_detail'.trP(context, {'e': e}))),
        ),
      ],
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
                Text('📬', style: TextStyle(fontSize: 48.sp)),
                SizedBox(height: 2.h),
                Text(
                  L.t('No messages from Super Admin', 'لا توجد رسائل من السوبر أدمن'),
                  style: TextStyle(
                      color: Colors.white54,
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  L.t('System messages will appear here', 'ستظهر رسائل النظام هنا'),
                  style: TextStyle(
                      color: Colors.white30, fontSize: 11.sp),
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
                showModalBottomSheet(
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
                      ? const Color(0xFF5BA8FF).withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.04),
                  border: Border.all(
                    color: isUnread
                        ? const Color(0xFF5BA8FF).withValues(alpha: 0.25)
                        : Colors.white.withValues(alpha: 0.07),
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
                        color: const Color(0xFF5BA8FF).withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child:
                          Text('🛡️', style: TextStyle(fontSize: 22.sp)),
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
                                  color: const Color(0xFF5BA8FF),
                                ),
                              ),
                              if (isUnread) ...[
                                SizedBox(width: 2.w),
                                Container(
                                  width: 2.w,
                                  height: 2.w,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF5BA8FF),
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
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(height: 0.5.h),
                          Text(
                            msg['body'] ?? '',
                            style: TextStyle(
                                fontSize: 14.sp,
                                color: Colors.white.withValues(alpha: 0.45)),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          SizedBox(height: 0.8.h),
                          Text(
                            dateStr,
                            style: TextStyle(
                                fontSize: 12.sp,
                                color: Colors.white.withValues(alpha: 0.25)),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded,
                        color: Colors.white30, size: 18.sp),
                  ],
                ),
              ),
            );
          },
        );
      },
      loading: () =>
          const Center(child: CircularProgressIndicator(color: Color(0xFFFF3B30))),
      error: (e, _) => Center(
          child: Text('error_with_detail'.trP(context, {'e': e}),
              style: const TextStyle(color: Colors.white54))),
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
        color: const Color(0xFF1C1C1E),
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
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
          Row(
            children: [
              Text('🛡️', style: TextStyle(fontSize: 24.sp)),
              SizedBox(width: 2.w),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('nexus_super_admin'.tr(context),
                      style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF5BA8FF))),
                  Text(dateStr,
                      style: TextStyle(
                          fontSize: 11.sp,
                          color: Colors.white.withValues(alpha: 0.3))),
                ],
              ),
            ],
          ),
          SizedBox(height: 2.h),
          Text(
            msg['title'] ?? '',
            style: TextStyle(
                color: Colors.white,
                fontSize: 19.sp,
                fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 1.5.h),
          Text(
            msg['body'] ?? '',
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.7), fontSize: 15.sp, height: 1.5),
          ),
        ],
      ),
    );
  }
}
