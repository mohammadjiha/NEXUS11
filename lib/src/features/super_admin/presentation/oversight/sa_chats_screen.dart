import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/skeleton.dart';
import '../shell/sa_ui.dart';
import 'sa_data_views.dart';

/// Every conversation in the app (coach ↔ player, buddies), newest first —
/// or one person's, with [participantUid]. Read-only: the super admin can
/// look and remove a message, never write as someone.
class SaChatsScreen extends StatefulWidget {
  const SaChatsScreen({super.key, this.participantUid, this.title});
  final String? participantUid;
  final String? title;

  @override
  State<SaChatsScreen> createState() => _SaChatsScreenState();
}

class _SaChatsScreenState extends State<SaChatsScreen> {
  String _q = '';

  late final Query<Map<String, dynamic>> _query = () {
    Query<Map<String, dynamic>> q =
        FirebaseFirestore.instance.collection('chats');
    if ((widget.participantUid ?? '').isNotEmpty) {
      q = q.where('participants', arrayContains: widget.participantUid);
    }
    return q.orderBy('lastMessageTime', descending: true);
  }();

  @override
  Widget build(BuildContext context) {
    return SaPage(
      title: widget.title == null ? L.t('Chats', 'المحادثات') : L.t('${widget.title} chats', 'محادثات ${widget.title}'),
      subtitle: L.t("For oversight only — people's privacy is a trust, open a chat only when there's a reason", 'للمراقبة فقط — خصوصية الناس أمانة، افتح لما يكون في سبب'),
      heroChild: SaSearchField(
        hint: L.t('Search by participant or last message', 'ابحث باسم مشارك أو بآخر رسالة'),
        onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
      ),
      body: SaLiveList(
        query: _query,
        orderedByQuery: true,
        limit: 400,
        filter: (d) {
          final q = _q.trim().toLowerCase();
          if (q.isEmpty) return true;
          return '${_names(d).join(' ')} ${d['lastMessage'] ?? ''}'
              .toLowerCase()
              .contains(q);
        },
        empty: L.t('No chats', 'ما في محادثات'),
        tile: (context, doc) {
          final d = doc.data() ?? const {};
          final names = _names(d);
          return SaTile(
            icon: Icons.forum_rounded,
            color: Ax.blueText,
            title: names.isEmpty ? doc.id : names.join(' ↔ '),
            subtitle:
                '${d['lastMessage'] ?? ''}\n${saWhen(saDate(d['lastMessageTime']))}',
            onTap: () => saPush(
              context,
              SaChatThreadScreen(chatId: doc.id, title: names.join(' ↔ ')),
            ),
          );
        },
      ),
    );
  }
}

List<String> _names(Map<String, dynamic> d) {
  final m = d['participantNames'];
  if (m is Map) {
    return m.values.map((e) => '$e').where((e) => e.trim().isNotEmpty).toList();
  }
  return const [];
}

class SaChatThreadScreen extends StatefulWidget {
  const SaChatThreadScreen({super.key, required this.chatId, required this.title});
  final String chatId;
  final String title;

  @override
  State<SaChatThreadScreen> createState() => _SaChatThreadScreenState();
}

class _SaChatThreadScreenState extends State<SaChatThreadScreen> {
  late final DocumentReference<Map<String, dynamic>> _chat =
      FirebaseFirestore.instance.collection('chats').doc(widget.chatId);

  @override
  void initState() {
    super.initState();
    // Opening someone's conversation is itself a line in the log.
    unawaited(SaAudit.log(
      action: 'chat.view',
      targetType: 'chat',
      targetId: widget.chatId,
      targetLabel: widget.title,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return SaPage(
      title: widget.title.isEmpty ? L.t('Chat', 'محادثة') : widget.title,
      subtitle: L.t('Read only', 'قراءة فقط'),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _chat.snapshots(),
        builder: (context, chatSnap) {
          final names = <String, String>{};
          final pn = chatSnap.data?.data()?['participantNames'];
          if (pn is Map) {
            pn.forEach((k, v) => names['$k'] = '$v');
          }
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _chat
                .collection('messages')
                .orderBy('timestamp', descending: true)
                .limit(500)
                .snapshots(),
            builder: (context, snap) {
              if (snap.hasError) return Center(child: Text('${snap.error}'));
              if (!snap.hasData) {
                return const SkeletonListPage();
              }
              final docs = snap.data!.docs;
              if (docs.isEmpty) {
                return Center(child: Text(L.t('No messages', 'ما في رسائل')));
              }
              final first = names.keys.isEmpty ? null : names.keys.first;
              return ListView.builder(
                reverse: true,
                padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 4.h),
                itemCount: docs.length,
                itemBuilder: (context, i) {
                  final m = docs[i].data();
                  final sender = '${m['senderId'] ?? ''}';
                  final mine = sender == first;
                  final text = '${m['text'] ?? ''}'.trim();
                  final attach = m.keys.any((k) =>
                      k.toLowerCase().contains('url') ||
                      k.toLowerCase().contains('attachment'));
                  return Align(
                    alignment: mine
                        ? AlignmentDirectional.centerStart
                        : AlignmentDirectional.centerEnd,
                    child: GestureDetector(
                      onLongPress: () => _remove(context, docs[i].reference, text),
                      onTap: () => saPush(
                        context,
                        SaDocScreen(
                            title: L.t('Message', 'رسالة'), ref: docs[i].reference, allowDelete: true),
                      ),
                      child: Container(
                        constraints: BoxConstraints(maxWidth: 75.w),
                        margin: EdgeInsets.only(bottom: 0.8.h),
                        padding: EdgeInsets.all(3.w),
                        decoration: BoxDecoration(
                          color: mine ? Colors.white : Ax.blueText.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(3.w),
                          border: Border.all(color: Ax.line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(names[sender] ?? sender,
                                style: TextStyle(
                                    fontSize: 12.5.sp,
                                    fontWeight: FontWeight.w800,
                                    color: Ax.muted)),
                            if (text.isNotEmpty)
                              Text(text,
                                  style: TextStyle(fontSize: 14.5.sp, color: Ax.ink)),
                            if (attach)
                              Text(L.t('📎 Attachment — tap for details', '📎 مرفق — اضغط للتفاصيل'),
                                  style: TextStyle(
                                      fontSize: 13.sp, color: Ax.blueText)),
                            Text(saWhen(saDocTime(m)),
                                style: TextStyle(fontSize: 12.sp, color: Ax.faint)),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _remove(BuildContext context,
      DocumentReference<Map<String, dynamic>> ref, String text) async {
    if (!await saConfirm(context, L.t('Delete the message?', 'حذف الرسالة؟'),
        text.isEmpty ? L.t('It will be deleted for good.', 'رح تنحذف نهائياً.') : L.t('«$text»\nIt will be deleted for good.', '«$text»\nرح تنحذف نهائياً.'),
        yes: L.t('Delete', 'احذف'), danger: true)) {
      return;
    }
    if (!context.mounted) return;
    await saRun(context, () async {
      await ref.delete();
      unawaited(SaAudit.log(
        action: 'doc.delete',
        targetType: 'chat',
        targetId: ref.path,
        targetLabel: '${widget.title}: $text',
      ));
    }, ok: L.t('Deleted ✅', 'انحذفت ✅'));
  }
}
