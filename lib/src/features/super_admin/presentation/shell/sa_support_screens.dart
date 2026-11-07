import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../support/support_chat.dart';
import 'sa_ui.dart';
import 'sa_user_screen.dart';

/// Every conversation, most recent activity first.
final _saTicketsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
      return supportTickets
          .orderBy('updatedAt', descending: true)
          .limit(300)
          .snapshots()
          .map((s) => s.docs.map((d) => {...d.data(), 'id': d.id}).toList());
    });

final _saTicketProvider = StreamProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, id) {
      return supportTickets
          .doc(id)
          .snapshots()
          .map((d) => d.exists ? {...?d.data(), 'id': d.id} : null);
    });

String _ago(DateTime? d) {
  if (d == null) return '';
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 1) return L.t('now', 'هلأ');
  if (m < 60) return L.t('${m}m', '$m د');
  if (m < 60 * 24) return L.t('${m ~/ 60}h', '${m ~/ 60} س');
  return L.t('${m ~/ (60 * 24)}d', '${m ~/ (60 * 24)} يوم');
}

// ── Inbox ────────────────────────────────────────────────────────────────────

class SaSupportInboxScreen extends ConsumerStatefulWidget {
  const SaSupportInboxScreen({super.key});

  @override
  ConsumerState<SaSupportInboxScreen> createState() => _SaSupportInboxState();
}

class _SaSupportInboxState extends ConsumerState<SaSupportInboxScreen> {
  bool _open = true;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_saTicketsProvider);
    final all = async.asData?.value ?? const <Map<String, dynamic>>[];
    final open = all.where((t) => t['status'] == 'open').toList();
    final closed = all.where((t) => t['status'] != 'open').toList();
    final unread = open.where((t) => t['unreadForAdmin'] == true).length;
    final list = _open ? open : closed;
    final gyms = ref.watch(saGymsProvider).asData?.value ?? const [];
    final gymName = {
      for (final g in gyms) g['id'] as String: g['name'] as String? ?? ''
    };

    Widget seg(String t, bool on, VoidCallback tap) => Expanded(
      child: GestureDetector(
        onTap: tap,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.h),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? Ax.orange : Ax.heroRaised,
            borderRadius: BorderRadius.circular(3.w),
          ),
          child: Text(t,
              style: TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14.sp)),
        ),
      ),
    );

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        SaHero(
          title: L.t('Live support', 'الدعم المباشر'),
          subtitle: unread > 0
              ? L.t('$unread chats with new messages', '$unread محادثة فيها رسائل جديدة')
              : L.t('${open.length} open', '${open.length} مفتوحة'),
          trailing: IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          child: Row(children: [
            seg(L.t('Open (${open.length})', 'مفتوحة (${open.length})'), _open, () => setState(() => _open = true)),
            SizedBox(width: 2.w),
            seg(L.t('Closed (${closed.length})', 'مسكّرة (${closed.length})'), !_open, () => setState(() => _open = false)),
          ]),
        ),
        Expanded(
          child: async.isLoading
              ? const SkeletonListPage()
              : list.isEmpty
                  ? Center(
                      child: Text(_open ? L.t('No open chats ✅', 'ما في محادثات مفتوحة ✅') : L.t('Nothing here', 'ما في شي'),
                          style: TextStyle(fontSize: 15.sp, color: Ax.muted)))
                  : ListView.builder(
                      padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 6.h),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final t = list[i];
                        final isNew = t['unreadForAdmin'] == true;
                        final g = gymName[t['userGymId']] ?? '';
                        return Padding(
                          padding: EdgeInsets.only(bottom: 1.2.h),
                          child: Material(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(4.w),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(4.w),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      SaSupportChatScreen(ticketId: t['id'] as String),
                                ),
                              ),
                              child: Container(
                                padding: EdgeInsets.all(3.5.w),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(4.w),
                                  border: Border.all(
                                      color: isNew ? Ax.orange : Ax.line,
                                      width: isNew ? 1.6 : 1),
                                ),
                                child: Row(children: [
                                  Container(
                                    width: 11.w,
                                    height: 11.w,
                                    decoration: BoxDecoration(
                                      color: isNew ? Ax.orangeBg : Ax.fill,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(Icons.person_rounded,
                                        color: isNew ? Ax.orangeText : Ax.muted,
                                        size: 18.sp),
                                  ),
                                  SizedBox(width: 3.w),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(children: [
                                          Expanded(
                                            child: Text(
                                              '${t['userName'] ?? '—'}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  fontSize: 15.5.sp,
                                                  fontWeight: FontWeight.w900,
                                                  color: Ax.ink),
                                            ),
                                          ),
                                          Text(_ago(saDate(t['updatedAt'])),
                                              style: TextStyle(
                                                  fontSize: 12.5.sp,
                                                  color: isNew ? Ax.orangeText : Ax.muted)),
                                        ]),
                                        Text(
                                          [
                                            saRoleLabel(t['userRole'] as String?),
                                            if (g.isNotEmpty) g,
                                          ].join(' · '),
                                          style: TextStyle(fontSize: 12.5.sp, color: Ax.muted),
                                        ),
                                        SizedBox(height: 0.4.h),
                                        Text(
                                          '${t['lastSender'] == 'admin' ? 'إنت: ' : ''}${t['lastMessage'] ?? ''}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14.sp,
                                            color: isNew ? Ax.ink : Ax.inkSoft,
                                            fontWeight: isNew ? FontWeight.w700 : FontWeight.w400,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ]),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ]),
    );
  }
}

// ── One conversation ─────────────────────────────────────────────────────────

class SaSupportChatScreen extends ConsumerStatefulWidget {
  const SaSupportChatScreen({super.key, required this.ticketId});
  final String ticketId;

  @override
  ConsumerState<SaSupportChatScreen> createState() => _SaSupportChatState();
}

class _SaSupportChatState extends ConsumerState<SaSupportChatScreen> {
  Object? _markedAt;
  static List<String> get _quick => [
    L.t('Hi! How can we help?', 'أهلاً! كيف فينا نساعدك؟'),
    L.t("OK, we're working on it and will get back to you.", 'تمام، عم نشتغل عليها وبنرجعلك.'),
    L.t('Could you send us a screenshot?', 'ممكن تبعتلنا صورة للشاشة؟'),
    L.t("It's fixed, try now and tell me if it's OK.", 'انحلّت، جرّب هلأ وقلّي إذا تمام.'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(_saTicketProvider(widget.ticketId)).asData?.value;
    final me = ref.watch(currentUserModelProvider).asData?.value;
    if (t != null && t['unreadForAdmin'] == true && _markedAt != t['updatedAt']) {
      _markedAt = t['updatedAt'];
      SupportApi.markRead(widget.ticketId, admin: true).catchError((_) {});
    }
    final open = t?['status'] == 'open';
    final uid = t?['uid'] as String?;

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        SaHero(
          title: '${t?['userName'] ?? '…'}',
          subtitle: [
            saRoleLabel(t?['userRole'] as String?),
            if ((t?['phone'] as String? ?? '').isNotEmpty) '\u2066${t!['phone']}\u2069',
            open ? L.t('Open', 'مفتوحة') : L.t('Closed', 'مسكّرة'),
          ].join(' · '),
          trailing: IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          child: Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Ax.onHeroMuted),
                ),
                icon: const Icon(Icons.person_rounded, size: 18),
                label: Text(L.t('Profile', 'صفحته'), style: TextStyle(fontSize: 14.sp)),
                onPressed: uid == null
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => SaUserScreen(uid: uid))),
              ),
            ),
            SizedBox(width: 2.w),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: open ? Ax.good : Ax.orange,
                ),
                icon: Icon(open ? Icons.check_rounded : Icons.refresh_rounded, size: 18),
                label: Text(open ? L.t('Solved — close', 'انحلّت — سكّر') : L.t('Reopen', 'افتحها من جديد'),
                    style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800)),
                onPressed: t == null
                    ? null
                    : () async {
                        try {
                          await SupportApi.setClosed(
                              widget.ticketId, me?.uid ?? '', open);
                        } catch (e) {
                          if (context.mounted) AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
                        }
                      },
              ),
            ),
          ]),
        ),
        Expanded(child: SupportThread(ticketId: widget.ticketId, mine: 'admin')),
        if (open) ...[
          SizedBox(
            height: 5.h,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: 3.w),
              itemCount: _quick.length,
              separatorBuilder: (_, _) => SizedBox(width: 2.w),
              itemBuilder: (_, i) => ActionChip(
                label: Text(_quick[i], style: TextStyle(fontSize: 13.sp)),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Ax.line),
                onPressed: () => SupportApi.sendAsAdmin(
                    widget.ticketId, me?.uid ?? '', _quick[i]),
              ),
            ),
          ),
          SupportComposer(
            hint: L.t('Your reply…', 'ردّك…'),
            onSend: (text) => SupportApi.sendAsAdmin(widget.ticketId, me?.uid ?? '', text),
          ),
        ] else
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.all(3.h),
              child: Text(L.t('The chat is closed. Reopen it from the top if you want to reply.', 'المحادثة مسكّرة. افتحها من فوق إذا بدك ترد.'),
                  style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
            ),
          ),
      ]),
    );
  }
}

/// Count of conversations waiting on the super admin.
final saSupportUnreadProvider = StreamProvider.autoDispose<int>((ref) {
  return FirebaseFirestore.instance
      .collection('supportTickets')
      .where('unreadForAdmin', isEqualTo: true)
      .snapshots()
      .map((s) => s.docs.where((d) => d.data()['status'] == 'open').length)
      .handleError((_) => 0);
});
