part of '../human_coach_chat_screen.dart';

extension _HumanCoachChatScreenStateMyMessage on _HumanCoachChatScreenState {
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
              // Equal top/bottom inset + centred row so the send circle sits
              // in the vertical middle of the pill, not raised toward the top.
              padding: EdgeInsetsDirectional.fromSTEB(4.w, 0.6.h, 1.2.w, 0.6.h),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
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
                        contentPadding: EdgeInsets.symmetric(vertical: 0.9.h),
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
                    padding: EdgeInsets.zero,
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
