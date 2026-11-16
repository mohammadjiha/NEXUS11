part of '../human_coach_chat_screen.dart';

extension _HumanCoachChatScreenStateSendMessage on _HumanCoachChatScreenState {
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

  String get _initial {
    final n = widget.participantName.trim();
    return n.isNotEmpty ? n.substring(0, 1).toUpperCase() : '?';
  }

  /// The other participant's uid, from the chat id (`uidA_uidB`).
  String _peerUid() {
    final myUid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid)) ?? '';
    if (myUid.isEmpty) return '';
    return widget.chatId
        .split('_')
        .firstWhere((id) => id.isNotEmpty && id != myUid, orElse: () => '');
  }

  // Circle avatar with the participant's initial + optional online dot.
  //
  // The AI chat's avatar is a solid orange square holding the logo; this one
  // is a circle holding a letter. Deliberately different: the two chats sit
  // one tap apart, and the shape is what tells you at a glance whether you're
  // talking to a person or to the assistant.
  //
  // The circle holds their real picture when they have one (a photo, else a
  // chosen avatar); the initial stays as the fallback while it loads or when
  // there is none.
  //
  // [online] null: no dot (message bubbles, empty state). Otherwise green
  // while they have the app open, red when they don't — the same answer as
  // the line under their name (see presence.dart).
  Widget _participantAvatar(double size, {bool? online}) {
    final myUid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid)) ?? '';
    final otherUid = _peerUid();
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
        if (online != null)
          PositionedDirectional(
            bottom: 0,
            start: 0,
            child: Container(
              width: size * 0.3,
              height: size * 0.3,
              decoration: BoxDecoration(
                color: online ? Hp.goodText : Hp.danger,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
      ],
    );
  }

  PreferredSizeWidget _buildAppBar() {
    // Real presence, not a constant: green «متصل الآن» only while they have
    // the app open in the foreground, red «غير متصل» otherwise.
    final online =
        ref.watch(userOnlineProvider(_peerUid())).asData?.value ?? false;
    final statusText = online
        ? L.t('Online now', 'متصل الآن')
        : L.t('Offline', 'غير متصل');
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
          _participantAvatar(11.w, online: online),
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
                      ? '${L.t('Your player', 'لاعبك')} · $statusText'
                      : statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    // Same colour as the dot on the avatar right beside it.
                    color: online ? Hp.goodText : Hp.danger,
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
}
