import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../auth/data/auth_repository.dart';
import 'human_coach_chat_screen.dart';

/// `/chat?id=…&name=…` — a coach ↔ player conversation opened from a
/// notification, straight into the thread, like any messenger.
///
/// HumanCoachChatScreen needs the other person's name and which side the
/// reader is on; a link carries only the chat id (and the sender's name when
/// the notification had it). The rest is worked out here.
///
/// The chat id is `{uid}_{uid}`. A link naming a chat the signed-in user is
/// not part of opens nothing — the rules would refuse the messages anyway,
/// but an empty thread with someone else's name on it is not a thing to show.
class ChatLinkScreen extends ConsumerWidget {
  const ChatLinkScreen({super.key, required this.chatId, this.name});

  final String chatId;
  final String? name;

  static const _staff = {'coach', 'owner', 'admin', 'gym_admin'};

  static Future<String> _otherName(String chatId, String myUid) async {
    try {
      final d = await FirebaseFirestore.instance
          .collection('chats')
          .doc(chatId)
          .get();
      final names = d.data()?['participantNames'];
      if (names is Map) {
        for (final e in names.entries) {
          if (e.key != myUid && '${e.value}'.trim().isNotEmpty) {
            return '${e.value}'.trim();
          }
        }
      }
    } catch (e, st) {
      reportSilentError(e, st, 'chat.otherName');
    }
    return L.t('Chat', 'محادثة');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    if (me == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Ax.orange)),
      );
    }
    if (!chatId.split('_').contains(me.uid)) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Text(L.t('This conversation is not yours.', 'هاي المحادثة مش إلك.')),
        ),
      );
    }
    final isCoach = _staff.contains((me.role ?? '').toLowerCase());
    final given = name?.trim() ?? '';
    final other = given.isNotEmpty
        ? given
        : ref.watch(_otherNameProvider((chatId: chatId, me: me.uid))).asData?.value;
    if (other == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Ax.orange)),
      );
    }
    return HumanCoachChatScreen(
      chatId: chatId,
      participantName: other,
      isCoachView: isCoach,
    );
  }
}

final _otherNameProvider = FutureProvider.autoDispose
    .family<String, ({String chatId, String me})>((ref, k) {
  return ChatLinkScreen._otherName(k.chatId, k.me);
});
