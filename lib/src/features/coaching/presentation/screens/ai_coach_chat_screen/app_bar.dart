part of '../ai_coach_chat_screen.dart';

extension _AiCoachChatScreenStateAppBar on _AiCoachChatScreenState {
  PreferredSizeWidget _buildAppBar() {
    final status = _isTyping
        ? L.t('Typing…', 'يكتب الآن…')
        : L.t('Online — always here for you', 'متصل — دائماً هنا لأجلك');
    final statusColor = _isTyping ? Hp.orangeText : Hp.goodText;

    return AppBar(
      backgroundColor: Hp.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 8.5.h,
      leadingWidth: 14.w,
      leading: Center(
        // Carries matchTextDirection and flips in Arabic. The old
        // arrow_back_ios_new_rounded does NOT.
        child: _roundButton(
          PhosphorIconsDuotone.arrowLeft,
          () => Navigator.pop(context),
        ),
      ),
      titleSpacing: 0,
      title: Row(
        children: [
          // The coach's face, with a green "online" dot on its corner.
          Stack(
            clipBehavior: Clip.none,
            children: [
              _aiLogo(context, 11.w),
              PositionedDirectional(
                end: -0.4.w,
                bottom: -0.4.w,
                child: Container(
                  width: 3.4.w,
                  height: 3.4.w,
                  decoration: BoxDecoration(
                    color: Hp.good,
                    shape: BoxShape.circle,
                    border: Border.all(color: Hp.surface, width: 2),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'nexus_ai_coach'.tr(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                    letterSpacing: -0.3,
                  ),
                ),
                SizedBox(height: 0.2.h),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    status,
                    key: ValueKey(_isTyping),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        Padding(
          padding: EdgeInsetsDirectional.only(end: 3.w),
          child: _roundButton(PhosphorIconsDuotone.slidersHorizontal, _showChatMenu),
        ),
      ],
      // One soft line under the white header, so it sits above the grey page.
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: Hp.line),
      ),
    );
  }

  Widget _buildDateDivider(Map<String, dynamic> msg) {
    // Localised and numeric: was "Today · Sep 27" on an Arabic screen.
    var text = (msg['text'] ?? '').toString();
    final day = DateTime.tryParse((msg['day'] ?? '').toString());
    if (day != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final ago = today.difference(DateTime(day.year, day.month, day.day)).inDays;
      final date = '\u2066${DateFormat('d/M').format(day)}\u2069';
      text = switch (ago) {
        0 => '${L.t('Today', 'اليوم')} · $date',
        1 => '${L.t('Yesterday', 'أمس')} · $date',
        _ => date,
      };
    }
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 1.6.h),
      child: Center(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.5.h),
          decoration: BoxDecoration(
            color: Hp.surface,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: Hp.line),
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              color: Hp.muted,
            ),
          ),
        ),
      ),
    );
  }

  BorderRadius _bubbleRadius({required bool mine}) {
    return BorderRadiusDirectional.only(
      topStart: Radius.circular(mine ? 20 : 6),
      topEnd: Radius.circular(mine ? 6 : 20),
      bottomStart: const Radius.circular(20),
      bottomEnd: const Radius.circular(20),
    ).resolve(Directionality.of(context));
  }

  Widget _timeLabel(Object? time) {
    return Text(
      // Isolated LTR: "PM 6:34" read backwards in Arabic.
      '\u2066${time ?? ''}\u2069',
      style: TextStyle(
        fontSize: 11.5.sp,
        fontWeight: FontWeight.w600,
        color: Hp.muted,
      ),
    );
  }

  Widget _buildBotMessage(Map<String, dynamic> msg) {
    final chips = (msg['chips'] as List?)?.cast<String>();
    final text = (msg['text'] ?? '').toString();
    // The cards wait for the text: a video popping in under half a sentence
    // reads as a glitch.
    final revealing = msg['reveal'] == true;

    return Padding(
      padding: EdgeInsets.only(bottom: 2.h),
      child: Row(
        // The face sits by the top of the reply, not under the chips.
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _aiLogo(context, 8.5.w),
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
                    color: Hp.surface,
                    borderRadius: _bubbleRadius(mine: false),
                    boxShadow: [
                      BoxShadow(
                        color: Hp.ink.withValues(alpha: 0.05),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: revealing
                      ? _RevealText(
                          text: text,
                          builder: _parseBoldText,
                          // Follow the growing reply down, as the full one
                          // used to be scrolled into view when it landed.
                          onGrow: () => _scrollToBottom(jump: true),
                          onDone: () {
                            if (!mounted) return;
                            _rebuild(() => msg.remove('reveal'));
                            _scrollToBottom();
                          },
                        )
                      : _parseBoldText(text),
                ),

                // Attachments, when the reply earned one.
                if (!revealing) ...[
                  if (msg['exercise'] != null)
                    ChatVideoCard(exerciseName: msg['exercise'] as String),
                  if (msg['score'] == true) const ChatScoreCard(),
                  if (msg['swap'] != null)
                    ChatSwapCard(
                      swap: msg['swap'] as PlanSwap,
                      state: msg['swapState'] as String?,
                      onConfirm: () => _confirmSwap(msg),
                      onCancel: () => _rebuild(() => msg['swapState'] = 'no'),
                    ),
                  if (msg['newPlan'] == true)
                    ChatNewPlanCard(onTap: _startNewPlan),
                  // A confirmed swap's note shows once the card is gone (a
                  // conversation brought back from the phone).
                  if (msg['note'] != null && msg['swap'] == null)
                    ChatActionNote(text: msg['note'] as String),
                ],

                SizedBox(height: 0.6.h),
                Padding(
                  padding: EdgeInsetsDirectional.only(start: 2.w),
                  child: _timeLabel(msg['time']),
                ),
                if (chips != null && chips.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: 1.h),
                    child: Wrap(
                      spacing: 2.w,
                      runSpacing: 1.h,
                      children: chips.map(_buildChip).toList(),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: 12.w),
        ],
      ),
    );
  }

  Widget _parseBoldText(String text) {
    final parts = text.split('**');
    final spans = <TextSpan>[];
    for (int i = 0; i < parts.length; i++) {
      spans.add(
        TextSpan(
          text: parts[i],
          style: TextStyle(
            // w500, not w400. Tajawal's regular is light enough that body
            // text read as disabled.
            fontWeight: i.isOdd ? FontWeight.w900 : FontWeight.w500,
            fontSize: 16.sp,
            color: Hp.ink,
            height: 1.6,
          ),
        ),
      );
    }
    return RichText(text: TextSpan(children: spans));
  }

  Widget _buildUserMessage(Map<String, dynamic> msg) {
    return Padding(
      padding: EdgeInsets.only(bottom: 2.h),
      child: Row(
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
                  decoration: BoxDecoration(
                    // Indigo, the home screen's accent: "this side is you".
                    // White on it is 6.3:1.
                    color: Hp.orange,
                    borderRadius: _bubbleRadius(mine: true),
                    boxShadow: [
                      BoxShadow(
                        color: Hp.orange.withValues(alpha: 0.22),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Text(
                    (msg['text'] ?? '').toString(),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w600,
                      color: Hp.onOrange,
                      height: 1.5,
                    ),
                  ),
                ),
                SizedBox(height: 0.6.h),
                Padding(
                  padding: EdgeInsetsDirectional.only(end: 2.w),
                  child: _timeLabel(msg['time']),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypingIndicator() {
    return Padding(
      padding: EdgeInsets.only(bottom: 2.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _aiLogo(context, 8.5.w),
          SizedBox(width: 2.w),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.8.h),
            decoration: BoxDecoration(
              color: Hp.surface,
              borderRadius: _bubbleRadius(mine: false),
              boxShadow: [
                BoxShadow(
                  color: Hp.ink.withValues(alpha: 0.05),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: _TypingDots(size: 1.6.w),
          ),
        ],
      ),
    );
  }

  // The coach's face: the app's colour mark on its own, no tile.
  Widget _aiLogo(BuildContext context, double size) {
    return Image.asset(
      'assets/images/nexus_logo_circle.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      cacheWidth: decodePx(context, size),
    );
  }

  Widget _buildChip(String label) {
    return Pressable(
      onTap: () => _sendMessage(label),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.1.h),
        decoration: BoxDecoration(
          color: Hp.orangeBg,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w800,
            color: Hp.orangeText,
          ),
        ),
      ),
    );
  }

  /// The bottom panel: quick questions over the message field.
  Widget _buildComposer(BuildContext context) {
    return Container(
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
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildQuickActionsBar(),
            _buildInputBar(context),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionsBar() {
    // Material icons instead of emoji (app rule: no emoji). Same labels are
    // still what get sent to _sendMessage.
    final actions = [
      (PhosphorIconsDuotone.leaf, L.t('Nutrition', 'التغذية')),
      (PhosphorIconsDuotone.barbell, L.t('Today\'s workout', 'تمرين اليوم')),
      (PhosphorIconsDuotone.chartLine, L.t('Progress', 'تقدّمي')),
      (PhosphorIconsDuotone.bandaids, L.t('Injury or pain', 'إصابة أو ألم')),
      (PhosphorIconsDuotone.videoCamera, L.t('Form check', 'فحص الأداء')),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(4.w, 1.4.h, 4.w, 0.4.h),
      child: Row(
        children: [
          for (final (icon, label) in actions)
            Padding(
              padding: EdgeInsetsDirectional.only(end: 2.w),
              child: Pressable(
                onTap: () => _sendMessage(label),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 3.6.w,
                    vertical: 1.h,
                  ),
                  decoration: BoxDecoration(
                    color: Hp.surface,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: Hp.line),
                  ),
                  child: Row(
                    children: [
                      AppGlyph(icon, size: 16.sp, color: Hp.orange),
                      SizedBox(width: 1.6.w),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 13.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInputBar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(3.w, 1.h, 3.w, 1.4.h),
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
                textInputAction: TextInputAction.send,
                onSubmitted: (t) => _sendMessage(t),
                decoration: InputDecoration(
                  hintText: 'ask_your_ai_coach'.tr(context),
                  hintStyle: TextStyle(
                    color: Hp.muted,
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w600,
                  ),
                  // MUST stay false. AppTheme's global inputDecorationTheme
                  // sets `filled: true` with a WHITE fillColor, which would
                  // paint a block over this field's own pill.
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
                  final ready = value.text.trim().isNotEmpty && !_isTyping;
                  return Pressable(
                    onTap: () => _sendMessage(_controller.text),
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
                        // send_rounded does not, and pointed left in Arabic.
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
    );
  }
}
