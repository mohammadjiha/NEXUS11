part of '../admin_notifications_view.dart';

final adminNotifHistoryProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, gymId) {
  final repo = ref.watch(adminRepositoryProvider);
  // Auto-cleanup: entries older than 30 days are pruned every time the
  // screen opens (fire-and-forget; the stream below reflects the result).
  repo.pruneOldNotificationHistory(gymId);
  return repo.getNotificationHistory(gymId);
});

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
            msg['title'] as String? ?? '',
            style: TextStyle(
                color: Hp.ink,
                fontSize: 19.sp,
                fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 1.5.h),
          Text(
            msg['body'] as String? ?? '',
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
