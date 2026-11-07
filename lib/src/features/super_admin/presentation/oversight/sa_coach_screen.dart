import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../shell/sa_actions.dart';
import '../shell/sa_ui.dart';
import '../shell/sa_user_screen.dart';
import 'sa_chats_screen.dart';
import 'sa_data_views.dart';

final _coachPlayersProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, coachUid) {
  return FirebaseFirestore.instance
      .collection('users')
      .where('assignedCoachUid', isEqualTo: coachUid)
      .snapshots()
      .map((s) => s.docs
          .where((d) => d.data()['deleted'] != true && d.data()['isDeleted'] != true)
          .map((d) => {...d.data(), 'uid': d.id})
          .toList());
});

final _coachChatsProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, coachUid) {
  return FirebaseFirestore.instance
      .collection('chats')
      .where('participants', arrayContains: coachUid)
      .snapshots()
      .map((s) => s.docs.map((d) => {...d.data(), 'id': d.id}).toList());
});

/// One coach as the super admin sees them: their players, who they have not
/// answered, their templates and broadcasts — and moving their players.
class SaCoachScreen extends ConsumerWidget {
  const SaCoachScreen({super.key, required this.coach});
  final Map<String, dynamic> coach;

  String get _uid => '${coach['uid']}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final players = ref.watch(_coachPlayersProvider(_uid)).asData?.value ?? const [];
    final chats = ref.watch(_coachChatsProvider(_uid)).asData?.value ?? const [];
    final now = DateTime.now();

    // Per player: their chat with this coach.
    final chatWith = <String, Map<String, dynamic>>{};
    for (final c in chats) {
      for (final p in (c['participants'] as List? ?? const [])) {
        if (p != _uid) chatWith['$p'] = c;
      }
    }
    int unread(Map<String, dynamic>? c) {
      final u = c?['unreadCounts'];
      return u is Map ? ((u[_uid] as num?)?.toInt() ?? 0) : 0;
    }

    // Waiting on the coach: the player wrote, and the coach hasn't read it.
    final waiting = chats.where((c) => unread(c) > 0).toList()
      ..sort((a, b) => (saDate(a['lastMessageTime']) ?? now)
          .compareTo(saDate(b['lastMessageTime']) ?? now));
    final waitingLong = waiting.where((c) {
      final t = saDate(c['lastMessageTime']);
      return t != null && now.difference(t).inHours >= 24;
    }).length;
    final silent = players.where((p) {
      final c = chatWith['${p['uid']}'];
      final t = saDate(c?['lastMessageTime']);
      return t == null || now.difference(t).inDays >= 14;
    }).length;
    final expired = players.where((p) {
      final e = saDate(p['subscriptionEnd']);
      return e != null && e.isBefore(now);
    }).length;

    final sorted = [...players]..sort((a, b) => saUserName(a).compareTo(saUserName(b)));

    return SaPage(
      title: saUserName(coach),
      subtitle: L.t("Coach · ${coach['gymId'] ?? ''}", 'مدرب · ${coach['gymId'] ?? ''}'),
      heroChild: Column(children: [
        Row(children: [
          SaHeroStat('${players.length}', L.t('players', 'لاعب')),
          SizedBox(width: 2.w),
          SaHeroStat('${waiting.length}', L.t('waiting for a reply', 'بستنّوا رد')),
          SizedBox(width: 2.w),
          SaHeroStat('$waitingLong', 'أكثر من يوم'),
        ]),
        SizedBox(height: 1.h),
        Row(children: [
          SaHeroStat('$silent', 'بلا تواصل 14 يوم'),
          SizedBox(width: 2.w),
          SaHeroStat('$expired', 'اشتراك منتهي'),
          SizedBox(width: 2.w),
          SaHeroStat('${chats.length}', L.t('chats', 'محادثة')),
        ]),
      ]),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 6.h),
        children: [
          SaSectionTitle(L.t('Tools', 'أدوات')),
          SaCard(children: [
            SaTile(
              icon: Icons.person_rounded,
              title: L.t('Account', 'حسابه'),
              subtitle: L.t('Status, role, password, deletion', 'الحالة، الدور، كلمة السر، الحذف'),
              onTap: () => saPush(context, SaUserScreen(uid: _uid)),
            ),
            SaTile(
              icon: Icons.forum_rounded,
              color: Ax.blueText,
              title: L.t('Chats', 'محادثاته'),
              onTap: () => saPush(context,
                  SaChatsScreen(participantUid: _uid, title: saUserName(coach))),
            ),
            SaTile(
              icon: Icons.view_list_rounded,
              title: L.t('Templates', 'قوالبه'),
              trailing: SaCount(FirebaseFirestore.instance
                  .collection('coachWorkoutTemplates')
                  .where('coachId', isEqualTo: _uid)),
              onTap: () => saPush(
                context,
                SaListScreen(
                  title: L.t("${saUserName(coach)}'s templates", 'قوالب ${saUserName(coach)}'),
                  query: FirebaseFirestore.instance
                      .collection('coachWorkoutTemplates')
                      .where('coachId', isEqualTo: _uid),
                  icon: Icons.view_list_rounded,
                  itemTitle: (d) => '${d['title'] ?? d['name'] ?? ''}',
                  allowDelete: true,
                ),
              ),
            ),
            SaTile(
              icon: Icons.campaign_rounded,
              title: L.t('Notifications sent to players', 'الإشعارات اللي بعتها للاعبين'),
              trailing: SaCount(FirebaseFirestore.instance
                  .collection('coachNotifications')
                  .where('senderId', isEqualTo: _uid)),
              onTap: () => saPush(
                context,
                SaListScreen(
                  title: L.t("${saUserName(coach)}'s notifications", 'إشعارات ${saUserName(coach)}'),
                  query: FirebaseFirestore.instance
                      .collection('coachNotifications')
                      .where('senderId', isEqualTo: _uid),
                  icon: Icons.campaign_rounded,
                  itemTitle: (d) => '${d['title'] ?? ''}',
                  itemSubtitle: (d) => '${d['body'] ?? ''} · ${saWhen(saDocTime(d))}',
                ),
              ),
            ),
            SaTile(
              icon: Icons.swap_horiz_rounded,
              color: Ax.orangeText,
              title: L.t('Move all their players to another coach', 'انقل كل لاعبينه لمدرب ثاني'),
              subtitle: L.t('${players.length} players', '${players.length} لاعب'),
              onTap: players.isEmpty
                  ? null
                  : () => _reassign(context, ref, players),
            ),
          ]),
          if (waiting.isNotEmpty) ...[
            SaSectionTitle(L.t('Waiting for their reply', 'بستنّوا رده')),
            SaCard(children: [
              for (final c in waiting.take(30))
                SaTile(
                  icon: Icons.mark_chat_unread_rounded,
                  color: Ax.warn,
                  title: _otherName(c),
                  subtitle:
                      '${c['lastMessage'] ?? ''} · ${saAgo(saDate(c['lastMessageTime']))}',
                  badge: unread(c),
                  onTap: () => saPush(context,
                      SaChatThreadScreen(chatId: '${c['id']}', title: _otherName(c))),
                ),
            ]),
          ],
          SaSectionTitle(L.t('Their players (${players.length})', 'لاعبينه (${players.length})')),
          if (sorted.isEmpty)
            Text(L.t('No players', 'ما عنده لاعبين'), style: TextStyle(color: Ax.muted, fontSize: 14.sp))
          else
            SaCard(children: [
              for (final p in sorted)
                Builder(builder: (_) {
                  final c = chatWith['${p['uid']}'];
                  final end = saDate(p['subscriptionEnd']);
                  return SaTile(
                    icon: Icons.person_rounded,
                    title: saUserName(p),
                    subtitle: [
                      c == null
                          ? L.t('No chat', 'ما في محادثة')
                          : L.t("Last contact ${saAgo(saDate(c['lastMessageTime']))}", 'آخر تواصل ${saAgo(saDate(c['lastMessageTime']))}'),
                      if (end != null)
                        end.isBefore(now) ? L.t('Ended', 'منتهي') : L.t('Until ${saDay(end)}', 'لحد ${saDay(end)}'),
                      if (p['isActive'] == false) L.t('Suspended', 'موقوف'),
                    ].join(' · '),
                    badge: unread(c),
                    onTap: () => saPush(context, SaUserScreen(uid: '${p['uid']}')),
                  );
                }),
            ]),
        ],
      ),
    );
  }

  String _otherName(Map<String, dynamic> c) {
    final names = c['participantNames'];
    if (names is Map) {
      for (final e in names.entries) {
        if (e.key != _uid) return '${e.value}';
      }
    }
    return '—';
  }

  Future<void> _reassign(BuildContext context, WidgetRef ref,
      List<Map<String, dynamic>> players) async {
    final gymId = '${coach['gymId'] ?? ''}';
    final snap = await FirebaseFirestore.instance
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('role', isEqualTo: 'coach')
        .get();
    final others = snap.docs
        .where((d) => d.id != _uid && d.data()['isActive'] != false)
        .map((d) => {...d.data(), 'uid': d.id})
        .toList();
    if (!context.mounted) return;
    final pick = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(
            leading: const Icon(Icons.person_off_rounded),
            title: Text(L.t('No coach', 'بدون مدرب')),
            onTap: () => Navigator.pop(ctx, const <String, dynamic>{'uid': ''}),
          ),
          for (final c in others)
            ListTile(
              leading: const Icon(Icons.sports_rounded),
              title: Text(saUserName(c)),
              onTap: () => Navigator.pop(ctx, c),
            ),
        ]),
      ),
    );
    if (pick == null || !context.mounted) return;
    final toUid = '${pick['uid']}';
    final toName = toUid.isEmpty ? '' : saUserName(pick);
    if (!await saConfirm(
        context,
        L.t('Move ${players.length} players?', 'نقل ${players.length} لاعب؟'),
        toUid.isEmpty
            ? L.t("They'll have no coach.", 'رح يصيروا بدون مدرب.')
            : L.t("They'll all move to $toName.", 'رح ينتقلوا كلهم لـ $toName.'))) {
      return;
    }
    if (!context.mounted) return;
    await saRun(context, () async {
      for (final p in players) {
        await SaActions.assignCoach('${p['uid']}', p['gymId'] as String?,
            coachUid: toUid, coachName: toName);
      }
      unawaited(SaAudit.log(
        action: 'coach.reassign',
        targetType: 'user',
        targetId: _uid,
        targetLabel: saUserName(coach),
        gymId: gymId,
        details: {'players': players.length, 'to': toName.isEmpty ? '—' : toName},
      ));
    }, ok: L.t('Moved ✅', 'انتقلوا ✅'));
  }
}
