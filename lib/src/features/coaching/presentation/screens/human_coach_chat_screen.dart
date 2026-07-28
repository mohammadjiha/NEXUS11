import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';
import 'package:uuid/uuid.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../community/data/repositories/community_repository.dart';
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
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: _buildAppBar(),
      body: Column(
        children: [
          Expanded(
            child: messagesAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: Color(0xFF1C1C1E)),
              ),
              error: (err, _) => Center(
                child: Text(
                  '${'error'.tr(context)}: $err',
                  style: const TextStyle(color: Colors.red),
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
                  return Center(
                    child: Text(
                      'no_messages_yet_say_hi'.tr(context),
                      style: TextStyle(
                        color: const Color(0xFF8E8E93),
                        fontSize: 14.sp,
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
  Widget _participantAvatar(double size, {bool online = false}) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xFF5B6472), Color(0xFF333A44)],
            ),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            _initial,
            style: TextStyle(
              color: Colors.white,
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
                color: const Color(0xFF34C759),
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
      backgroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 7.h,
      leadingWidth: 11.w,
      leading: Center(
        child: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(
            width: 8.w,
            height: 8.w,
            decoration: BoxDecoration(
              color: const Color(0xFFEEF0F3),
              borderRadius: BorderRadius.circular(2.6.w),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.arrow_back_ios_new_rounded,
                color: const Color(0xFF0D0D0F), size: 13.sp),
          ),
        ),
      ),
      titleSpacing: 0,
      title: Row(
        children: [
          _participantAvatar(9.w, online: true),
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
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w900,
                    color: const Color(0xFF0D0D0F),
                  ),
                ),
                Text(
                  widget.isCoachView
                      ? '${L.t('Your player', 'لاعبك')} · ${'online_now'.tr(context)}'
                      : 'online_now'.tr(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF8A8A90),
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
              width: 8.w,
              height: 8.w,
              decoration: BoxDecoration(
                color: const Color(0xFFEEF0F3),
                borderRadius: BorderRadius.circular(2.6.w),
              ),
              alignment: Alignment.center,
              child: Icon(Icons.flag_outlined,
                  color: const Color(0xFF8E8E93), size: 16.sp),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(end: 3.w),
          child: GestureDetector(
            onTap: _confirmDeleteChat,
            child: Container(
              width: 8.w,
              height: 8.w,
              decoration: BoxDecoration(
                color: const Color(0xFFEEF0F3),
                borderRadius: BorderRadius.circular(2.6.w),
              ),
              alignment: Alignment.center,
              child: Icon(Icons.delete_outline_rounded,
                  color: const Color(0xFFFF3B30), size: 16.sp),
            ),
          ),
        ),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(0.5),
        child: Container(color: const Color(0xFFE7E9ED), height: 0.5),
      ),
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
                style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w900),
              ),
            ),
            ...reasons.entries.map(
              (e) => ListTile(
                title: Text(e.value, style: TextStyle(fontSize: 14.5.sp)),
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
    } catch (_) {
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
            style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w800)),
        content: Text('delete_chat_desc'.tr(context),
            style: TextStyle(fontSize: 14.sp, color: const Color(0xFF6E6E73))),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('cancel'.tr(context),
                style: const TextStyle(color: Color(0xFF8E8E93))),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('delete'.tr(context),
                style: const TextStyle(
                    color: Color(0xFFFF3B30), fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(chatRepositoryProvider).deleteChat(widget.chatId);
      if (mounted) navigator.pop();
      messenger.showSnackBar(
          SnackBar(content: Text('chat_deleted'.tr(context))));
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('${'error_prefix'.tr(context)}$e')));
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
      text = DateFormat('MMM d, yyyy').format(date);
    }

    return Padding(
      padding: EdgeInsets.symmetric(vertical: 2.h),
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13.sp,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF8E8E93),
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
                    vertical: 1.5.h,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(18),
                      topRight: Radius.circular(18),
                      bottomRight: Radius.circular(18),
                      bottomLeft: Radius.circular(6),
                    ),
                    border: Border.all(color: const Color(0xFFE7E9ED)),
                  ),
                  child: Text(
                    msg.text,
                    style: TextStyle(
                      fontSize: 15.sp,
                      color: const Color(0xFF0D0D0F),
                      height: 1.4,
                    ),
                  ),
                ),
                SizedBox(height: 0.5.h),
                Padding(
                  padding: EdgeInsetsDirectional.only(start: 2.w),
                  child: Text(
                    DateFormat('h:mm a').format(msg.timestamp),
                    style: TextStyle(
                      fontSize: 12.sp,
                      color: const Color(0xFFC7C7CC),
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
                    vertical: 1.5.h,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFA4D5E),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(18),
                      topRight: Radius.circular(18),
                      bottomLeft: Radius.circular(18),
                      bottomRight: Radius.circular(6),
                    ),
                  ),
                  child: Text(
                    msg.text,
                    style: TextStyle(
                      fontSize: 15.sp,
                      color: Colors.white,
                      height: 1.4,
                    ),
                  ),
                ),
                SizedBox(height: 0.5.h),
                Padding(
                  padding: EdgeInsetsDirectional.only(end: 2.w),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        DateFormat('h:mm a').format(msg.timestamp),
                        style: TextStyle(
                          fontSize: 12.sp,
                          color: const Color(0xFFB3B6BC),
                        ),
                      ),
                      SizedBox(width: 1.w),
                      Icon(Icons.done_all_rounded,
                          size: 14.sp, color: const Color(0xFF34C759)),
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
      padding: EdgeInsets.fromLTRB(3.w, 1.h, 3.w, 1.5.h),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE7E9ED))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Container(
              padding: EdgeInsetsDirectional.only(start: 4.w, end: 1.2.w),
              decoration: BoxDecoration(
                color: const Color(0xFFEEF0F3),
                borderRadius: BorderRadius.circular(4.5.w),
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
                        hintText:
                            '${'message'.tr(context)} ${widget.participantName}...',
                        hintStyle: TextStyle(
                          color: const Color(0xFF8A8A90),
                          fontSize: 16.sp,
                        ),
                        border: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 1.5.h),
                      ),
                      style: TextStyle(
                        fontSize: 16.sp,
                        color: const Color(0xFF0D0D0F),
                      ),
                    ),
                  ),
                  SizedBox(width: 1.5.w),
                  Padding(
                    padding: EdgeInsets.only(bottom: 0.9.h),
                    child: GestureDetector(
                      onTap: () => _sendMessage(_controller.text, context),
                      child: Container(
                        width: 9.5.w,
                        height: 9.5.w,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFA4D5E),
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        alignment: Alignment.center,
                        child: Icon(Icons.send_rounded,
                            color: Colors.white, size: 18.sp),
                      ),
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
