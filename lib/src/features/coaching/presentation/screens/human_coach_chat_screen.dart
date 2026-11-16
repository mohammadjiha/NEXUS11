import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';
import 'package:uuid/uuid.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../community/data/repositories/community_repository.dart';
import '../../../presence/presence.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../data/chat_repository.dart';
import '../../models/message_model.dart';
import '../../providers/chat_provider.dart';

part 'human_coach_chat_screen/send_message.dart';
part 'human_coach_chat_screen/my_message.dart';

class HumanCoachChatScreen extends ConsumerStatefulWidget {
  final String chatId;
  final String participantName;
  final bool isCoachView; // If true, the current user is the coach.

  const HumanCoachChatScreen({
    super.key,
    required this.chatId,
    required this.participantName,
    this.isCoachView = false,
  });

  @override
  ConsumerState<HumanCoachChatScreen> createState() =>
      _HumanCoachChatScreenState();
}

class _HumanCoachChatScreenState extends ConsumerState<HumanCoachChatScreen> {
  final TextEditingController _controller = TextEditingController();

  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final currentUser = ref.read(currentUserModelProvider).value;
      if (currentUser != null) {
        ref
            .read(chatRepositoryProvider)
            .markAsRead(widget.chatId, currentUser.uid);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final messagesAsync = ref.watch(chatMessagesProvider(widget.chatId));
    final currentUser = ref.watch(currentUserModelProvider).value;

    return Scaffold(
      // The home colours, as in the AI coach chat: grey page, white bubbles
      // for them, indigo for you.
      backgroundColor: Hp.ground,
      appBar: _buildAppBar(),
      body: Column(
        children: [
          Expanded(
            child: messagesAsync.when(
              loading: () => const SkeletonListPage(count: 5),
              error: (err, _) => Center(
                child: Text(
                  '${'error'.tr(context)}: $err',
                  style: const TextStyle(color: Hp.danger),
                ),
              ),
              data: (messages) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_scrollController.hasClients && messages.isNotEmpty) {
                    _scrollController.jumpTo(
                      _scrollController.position.maxScrollExtent,
                    );
                  }
                });

                if (messages.isEmpty) {
                  // An invitation, not a bare line of grey text. The Arabic
                  // table held the ENGLISH string for this key, so Arabic
                  // players saw "!No messages yet. Say hi" (reversed by the
                  // bidi algorithm on top). Inline L.t can't fall through.
                  return Center(
                    child: Padding(
                      padding: EdgeInsets.all(NxSpace.xl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _participantAvatar(20.w),
                          SizedBox(height: NxSpace.md),
                          Text(
                            L.t('Start the conversation',
                                'ابدأ المحادثة'),
                            style: Hp.title,
                          ),
                          SizedBox(height: NxSpace.xs),
                          Text(
                            L.t(
                              'Say hi to ${widget.participantName} — replies land right here.',
                              'سلّم على ${widget.participantName} — الرد بيوصلك هون.',
                            ),
                            textAlign: TextAlign.center,
                            style: Hp.body.copyWith(
                              color: Hp.muted,
                              fontSize: 14.sp,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  controller: _scrollController,
                  padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final msg = messages[index];
                    final isMe = msg.senderId == currentUser?.uid;

                    // Simple date logic
                    Widget? dateDivider;
                    if (index == 0) {
                      dateDivider = _buildDateDivider(msg.timestamp, context);
                    } else {
                      final prevMsg = messages[index - 1];
                      if (msg.timestamp.difference(prevMsg.timestamp).inDays >
                              0 ||
                          msg.timestamp.day != prevMsg.timestamp.day) {
                        dateDivider = _buildDateDivider(msg.timestamp, context);
                      }
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ?dateDivider,
                        isMe ? _buildMyMessage(msg) : _buildOtherMessage(msg),
                      ],
                    );
                  },
                );
              },
            ),
          ),
          _buildInputBar(context),
        ],
      ),
    );
  }
}
