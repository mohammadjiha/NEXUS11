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
import '../../../profile/data/avatar_catalog.dart';
import '../../data/chat_repository.dart';
import '../../models/message_model.dart';
import '../../providers/chat_provider.dart';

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

  void _sendMessage(String text, BuildContext context) async {
    if (text.trim().isEmpty) return;

    final currentUser = ref.read(currentUserModelProvider).value;
    if (currentUser == null) return;

    final msgText = text.trim();
    _controller.clear();

    final msg = MessageModel(
      id: const Uuid().v4(),
      senderId: currentUser.uid,
      text: msgText,
      timestamp: DateTime.now(),
    );
    final messenger = ScaffoldMessenger.of(context);
    final failedMessage = 'failed_to_send_message'.tr(context);

    try {
      final receiverUid = widget.chatId
          .split('_')
          .firstWhere((id) => id != currentUser.uid, orElse: () => '');
      final senderName = currentUser.firstName?.isNotEmpty ?? false
          ? '${currentUser.firstName} ${currentUser.lastName}'.trim()
          : currentUser.email;

      await ref
          .read(chatRepositoryProvider)
          .sendMessage(
            chatId: widget.chatId,
            message: msg,
            receiverUid: receiverUid,
            senderName: senderName,
            receiverName: widget.participantName,
          );
      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text('$failedMessage: $e')));
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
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

  String get _initial {
    final n = widget.participantName.trim();
    return n.isNotEmpty ? n.substring(0, 1).toUpperCase() : '?';
  }

  // Circle avatar with the participant's initial + optional green online dot.
  //
  // The AI chat's avatar is a solid orange square holding the logo; this one
  // is a circle holding a letter. Deliberately different: the two chats sit
  // one tap apart, and the shape is what tells you at a glance whether you're
  // talking to a person or to the assistant.
  //
  // The circle holds their real picture when they have one (a photo, else a
  // chosen avatar); the initial stays as the fallback while it loads or when
  // there is none.
  Widget _participantAvatar(double size, {bool online = false}) {
    final myUid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid)) ?? '';
    final otherUid = widget.chatId
        .split('_')
        .firstWhere((id) => id.isNotEmpty && id != myUid, orElse: () => '');
    final pic = myUid.isEmpty
        ? ''
        : ref.watch(chatPeerPictureProvider(otherUid)).asData?.value ?? '';
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (pic.isNotEmpty)
          UserAvatar(size: size, imageRef: pic, initials: _initial)
        else
          Container(
            width: size,
            height: size,
            decoration: const BoxDecoration(
              // A person: the body blue, as a tint — the AI keeps the orange
              // square, so the two chats stay tellable-apart at a glance.
              color: Hp.blueBg,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              _initial,
              style: TextStyle(
                color: Hp.blueText,
                fontWeight: FontWeight.w900,
                fontSize: size * 0.4,
              ),
            ),
          ),
        if (online)
          PositionedDirectional(
            bottom: 0,
            start: 0,
            child: Container(
              width: size * 0.3,
              height: size * 0.3,
              decoration: BoxDecoration(
                color: Hp.goodText,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
      ],
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: Hp.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 8.h,
      // One soft line under the white header, so it sits above the grey page.
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: Hp.line),
      ),
      leadingWidth: 13.w,
      leading: Center(
        child: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(
            width: 10.w,
            height: 10.w,
            decoration: const BoxDecoration(
              color: Hp.fill,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: AppGlyph(
              // Carries matchTextDirection and flips in Arabic. The old
              // arrow_back_ios_new_rounded does NOT.
              PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
              color: Hp.ink,
              size: 18.sp,
            ),
          ),
        ),
      ),
      titleSpacing: 0,
      title: Row(
        children: [
          _participantAvatar(11.w, online: true),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.participantName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                    letterSpacing: -0.3,
                  ),
                ),
                SizedBox(height: 0.1.h),
                Text(
                  widget.isCoachView
                      ? '${L.t('Your player', 'لاعبك')} · ${'online_now'.tr(context)}'
                      : 'online_now'.tr(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    // Green, matching the AI chat's "Online" line and the dot
                    // on the avatar right beside it — which was already green
                    // while this text was grey.
                    color: Hp.goodText,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        // Report this conversation (App Store Guideline 1.2).
        Padding(
          padding: EdgeInsetsDirectional.only(end: 2.w),
          child: GestureDetector(
            onTap: _confirmReportChat,
            child: Container(
              width: 10.w,
              height: 10.w,
              decoration: const BoxDecoration(
                color: Hp.fill,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: AppGlyph(PhosphorIconsDuotone.flag,
                  color: Hp.muted, size: 18.sp),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(end: 3.w),
          child: GestureDetector(
            onTap: _confirmDeleteChat,
            child: Container(
              width: 10.w,
              height: 10.w,
              decoration: const BoxDecoration(
                color: Hp.fill,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              // Red stays: this deletes the conversation.
              child: AppGlyph(PhosphorIconsDuotone.trash,
                  color: Hp.danger, size: 18.sp),
            ),
          ),
        ),
      ],
      // The hairline under the header is gone, matching the AI chat and the
      // rest of the redesign — nothing separates a header from its body with
      // a rule any more.
    );
  }

  /// Report the other participant / this conversation (App Store 1.2).
  Future<void> _confirmReportChat() async {
    final me = ref.read(currentUserModelProvider).asData?.value;
    final auth = ref.read(authStateProvider).asData?.value;
    final myUid = auth?.uid ?? me?.uid ?? '';
    final gymId = me?.gymId?.trim() ?? '';
    if (myUid.isEmpty || gymId.isEmpty) return;

    final otherUid = widget.chatId
        .split('_')
        .firstWhere((id) => id != myUid, orElse: () => '');

    final reasons = <String, String>{
      'harassment': L.t('Harassment or bullying', 'تنمّر أو مضايقة'),
      'inappropriate':
          L.t('Inappropriate or offensive', 'محتوى غير لائق أو مسيء'),
      'spam': L.t('Spam or scam', 'محتوى مزعج أو احتيال'),
      'other': L.t('Something else', 'سبب آخر'),
    };

    final chosen = await showModalBottomSheet<String>(
      useSafeArea: true,
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 2.5.h, 5.w, 1.h),
              child: Text(
                L.t('Report conversation', 'الإبلاغ عن المحادثة'),
                style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
              ),
            ),
            ...reasons.entries.map(
              (e) => ListTile(
                title: Text(e.value, style: TextStyle(fontSize: 14.sp)),
                onTap: () => Navigator.pop(ctx, e.key),
              ),
            ),
            SizedBox(height: 1.h),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(communityRepositoryProvider).reportContent(
            reporterId: myUid,
            gymId: gymId,
            targetType: 'message',
            targetId: widget.chatId,
            reportedUserId: otherUid,
            reportedUserName: widget.participantName,
            reason: chosen,
          );
      messenger.showSnackBar(SnackBar(
        content: Text(L.t(
            'Thanks for reporting. Our team will review this within 24 hours.',
            'شكرًا لإبلاغك. سيراجع فريقنا هذا خلال 24 ساعة.')),
      ));
    } catch (caught) {
      logIgnoredError(caught, 'coaching.human_coach_chat_screen');
      messenger.showSnackBar(SnackBar(
        content: Text(L.t('Could not send report. Try again.',
            'تعذّر إرسال البلاغ. حاول مرة أخرى.')),
      ));
    }
  }

  Future<void> _confirmDeleteChat() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text('delete_chat_q'.tr(context),
            style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800)),
        content: Text('delete_chat_desc'.tr(context),
            style: TextStyle(fontSize: 14.sp, color: Hp.muted)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('cancel'.tr(context),
                style: const TextStyle(color: Hp.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('delete'.tr(context),
                style: const TextStyle(
                    color: Hp.danger, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final deletedMsg = 'chat_deleted'.tr(context);
    final errorPrefix = 'error_prefix'.tr(context);
    try {
      await ref.read(chatRepositoryProvider).deleteChat(widget.chatId);
      if (mounted) navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(deletedMsg)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$errorPrefix$e')));
    }
  }

  Widget _buildDateDivider(DateTime date, BuildContext context) {
    String text;
    final now = DateTime.now();
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      text = 'today'.tr(context);
    } else if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day - 1) {
      text = 'yesterday'.tr(context);
    } else {
      // Numeric: English month names on an Arabic screen otherwise.
      text = '\u2066${DateFormat('yyyy/MM/dd').format(date)}\u2069';
    }

    return Padding(
      padding: EdgeInsets.symmetric(vertical: 2.h),
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w600,
            color: Hp.muted,
          ),
        ),
      ),
    );
  }

  Widget _buildOtherMessage(MessageModel msg) {
    return Padding(
      padding: EdgeInsets.only(bottom: 2.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _participantAvatar(7.w),
          SizedBox(width: 2.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 4.w,
                    vertical: 1.6.h,
                  ),
                  decoration: BoxDecoration(
                    // White on the grey page — the same bubble the AI chat
                    // uses, so the two screens read as one app.
                    color: Hp.surface,
                    boxShadow: [
                      BoxShadow(
                        color: Hp.ink.withValues(alpha: 0.05),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                    borderRadius: const BorderRadiusDirectional.only(
                      topStart: Radius.circular(6),
                      topEnd: Radius.circular(20),
                      bottomStart: Radius.circular(20),
                      bottomEnd: Radius.circular(20),
                    ).resolve(Directionality.of(context)),
                  ),
                  child: Text(
                    msg.text,
                    style: TextStyle(
                      fontSize: 16.sp,
                      // w500: Tajawal's regular is light enough that body text
                      // on a grey fill read as disabled.
                      fontWeight: FontWeight.w500,
                      color: Hp.ink,
                      height: 1.6,
                    ),
                  ),
                ),
                SizedBox(height: 0.6.h),
                Padding(
                  padding: EdgeInsetsDirectional.only(start: 2.w),
                  child: Text(
                    // Isolated LTR: "PM 6:34" read backwards in Arabic.
                    '\u2066${DateFormat('h:mm a').format(msg.timestamp)}\u2069',
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      color: Hp.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 15.w),
        ],
      ),
    );
  }

  Widget _buildMyMessage(MessageModel msg) {
    return Padding(
      padding: EdgeInsets.only(bottom: 2.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(width: 15.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 4.w,
                    vertical: 1.6.h,
                  ),
                  decoration: BoxDecoration(
                    // Indigo, matching the AI chat's own bubble. "This side
                    // is you" should look the same in both conversations.
                    color: Hp.orange,
                    boxShadow: [
                      BoxShadow(
                        color: Hp.orange.withValues(alpha: 0.22),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                    borderRadius: const BorderRadiusDirectional.only(
                      topStart: Radius.circular(20),
                      topEnd: Radius.circular(6),
                      bottomStart: Radius.circular(20),
                      bottomEnd: Radius.circular(20),
                    ).resolve(Directionality.of(context)),
                  ),
                  child: Text(
                    msg.text,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      height: 1.5,
                    ),
                  ),
                ),
                SizedBox(height: 0.6.h),
                Padding(
                  padding: EdgeInsetsDirectional.only(end: 2.w),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        // Isolated LTR: "PM 6:34" read backwards in Arabic.
                    '\u2066${DateFormat('h:mm a').format(msg.timestamp)}\u2069',
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w600,
                          color: Hp.muted,
                        ),
                      ),
                      SizedBox(width: 1.w),
                      // Green stays: this is a read receipt, and green means
                      // "done" everywhere in the app.
                      AppGlyph(PhosphorIconsDuotone.checks,
                          size: 17.sp, color: Hp.goodText),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputBar(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
      padding: EdgeInsets.fromLTRB(3.w, 1.2.h, 3.w, 1.5.h),
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Hp.ink.withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Container(
              padding: EdgeInsetsDirectional.only(start: 4.w, end: 1.2.w),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      maxLines: 4,
                      minLines: 1,
                      decoration: InputDecoration(
                        // The Arabic table had English for 'message'.
                        hintText: L.t(
                          'Message ${widget.participantName}…',
                          'اكتب رسالة لـ ${widget.participantName}…',
                        ),
                        hintStyle: TextStyle(
                          color: Hp.muted,
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w600,
                        ),
                        // MUST stay false. AppTheme's global
                        // inputDecorationTheme sets `filled: true` with a
                        // WHITE fillColor, which would paint a block over this
                        // field's own pill.
                        filled: false,
                        border: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 1.5.h),
                      ),
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.ink,
                      ),
                    ),
                  ),
                  SizedBox(width: 1.5.w),
                  Padding(
                    padding: EdgeInsets.only(bottom: 0.7.h),
                    // Indigo when there is something to send, grey otherwise.
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _controller,
                      builder: (context, value, _) {
                        final ready = value.text.trim().isNotEmpty;
                        return GestureDetector(
                          onTap: () => _sendMessage(_controller.text, context),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 11.w,
                            height: 11.w,
                            decoration: BoxDecoration(
                              color: ready ? Hp.orange : Hp.faint,
                              shape: BoxShape.circle,
                              boxShadow: ready ? Hp.orangeShadow : null,
                            ),
                            alignment: Alignment.center,
                            child: AppGlyph(
                              // Mirrors itself under an RTL Directionality —
                              // send_rounded does not, and pointed left in
                              // Arabic.
                              PhosphorIconsDuotone.arrowRight, matchTextDirection: true,
                              color: Hp.onOrange,
                              size: 19.sp,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
