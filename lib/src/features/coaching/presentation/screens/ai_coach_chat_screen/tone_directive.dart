part of '../ai_coach_chat_screen.dart';

extension _AiCoachChatScreenStateToneDirective on _AiCoachChatScreenState {
  String _toneDirective() {
    switch (_tone) {
      case 'strict':
        return '\nCOACH TONE: Be a strict, no-nonsense coach. Direct, '
            'demanding, hold the user accountable. Minimal fluff.';
      case 'motivational':
        return '\nCOACH TONE: Be highly motivational and energetic — hype the '
            'user up, celebrate wins, use lots of encouragement and emojis.';
      default:
        return '\nCOACH TONE: Be friendly, warm and supportive like a helpful '
            'training buddy.';
    }
  }

  void _onPendingChanged() {
    if (AiChatStore.replyPending.value || !_waitingForEarlier) return;
    _waitingForEarlier = false;
    _reloadKept();
  }

  /// Shows what is kept on the phone (the reply a closed screen wrote down).
  Future<void> _reloadKept() async {
    final uid = _uid;
    if (uid == null) return;
    final kept = await AiChatStore.load(uid);
    if (!mounted) return;
    _rebuild(() {
      _isTyping = false;
      if (kept.isNotEmpty) {
        _messages
          ..clear()
          ..addAll(kept);
        _ensureTodayDivider();
      }
    });
    _scrollToBottom();
  }

  /// A new day gets its own date line under the earlier talk.
  void _ensureTodayDivider() {
    final lastDay = _messages.lastWhere(
      (m) => m['type'] == 'date',
      orElse: () => const {},
    )['day'];
    if (lastDay != _AiCoachChatScreenState._dayKey(DateTime.now())) _messages.add(_AiCoachChatScreenState._todayDivider());
  }

  void _save() {
    final uid = _uid;
    if (uid != null) AiChatStore.save(uid, _messages);
  }

  /// Builds the context sent with each message, then shows the kept
  /// conversation, or a greeting when there is none (or [fresh]).
  Future<void> _initChat({bool fresh = false}) async {
    try {
      _uid = ref.read(authStateProvider).asData?.value?.uid;
      final name =
          ref.read(currentUserFirstNameProvider) ?? 'there'.tr(context);
      final metrics = ref.read(bodyMetricsProvider).value;
      final nutrition = ref.read(nutritionTodayProvider);
      final routine = ref.read(todaysRoutineProvider);
      final recovery = ref.read(
        recoveryScoreProvider(routine?.category ?? 'General'),
      );

      String contextStr = 'User Name: $name\n';
      contextStr += 'Recovery Score: $recovery%\n';
      if (metrics != null) {
        contextStr +=
            'Weight: ${metrics.weight}kg, Height: ${metrics.height}cm, Goal: ${metrics.goal}\n';
      }
      contextStr +=
          'Calories consumed today: ${nutrition['cKcal']} / Target: ${nutrition['tKcal']}\n';
      if (routine != null) {
        contextStr +=
            'Today\'s Workout: ${routine.category} - ${routine.routineName} (${routine.exercises.length} exercises)\n';
      } else {
        contextStr += 'Today\'s Workout: Rest day / No workout scheduled.\n';
      }

      _userContext = contextStr;
      _playerFile = buildPlayerFile(ref).catchError((Object _) => '');

      final uid = _uid;
      final kept = (uid == null || fresh)
          ? const <Map<String, dynamic>>[]
          : await AiChatStore.load(uid);
      final tone = uid == null ? null : await AiChatStore.loadTone(uid);
      if (!mounted) return;
      final hasTalk =
          kept.any((m) => m['type'] == 'user' || m['type'] == 'bot');

      if (hasTalk) {
        _rebuild(() {
          if (tone != null) _tone = tone;
          _messages
            ..clear()
            ..addAll(kept);
          _ensureTodayDivider();
          _isInitializing = false;
          if (AiChatStore.replyPending.value) {
            _isTyping = true;
            _waitingForEarlier = true;
          }
        });
        _scrollToBottom(jump: true);
        return;
      }

      final hour = DateTime.now().hour;
      final hello = hour < 12
          ? L.t('Good morning', 'صباح الخير')
          : L.t(hour < 18 ? 'Good afternoon' : 'Good evening', 'مساء الخير');
      _rebuild(() {
        if (tone != null) _tone = tone;
        _isInitializing = false;
        _messages
          ..clear()
          ..add(_AiCoachChatScreenState._todayDivider())
          ..add({
            'type': 'bot',
            'text': L.t(
                '$hello $name!\n\nYour **Recovery Score is $recovery%** today. I\'m NEXUS AI, ready to help you crush your goals.\n\nWhat can I help you with?',
                '$hello $name!\n\n**درجة تعافيك $recovery%** اليوم. أنا NEXUS AI، جاهز أساعدك تحقق أهدافك.\n\nكيف أقدر أساعدك؟'),
            'time': DateFormat('h:mm a').format(DateTime.now()),
            'chips': [
              L.t('Today\'s workout', 'تمرين اليوم'),
              L.t('Nutrition', 'التغذية'),
              L.t('Progress', 'التقدّم'),
            ],
          });
      });
      _save();
    } catch (e) {
      if (!mounted) return;
      _rebuild(() {
        _error = e.toString();
        _isInitializing = false;
      });
    }
  }

  /// Opens the top-right (⋮) menu: new chat, share, and coach tone.
  void _showChatMenu() {
    showModalBottomSheet<void>(
      useSafeArea: true,
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(NxRadius.sheet),
        ),
      ),
      builder: (sheetCtx) {
        // One row shape for every option: icon in a tinted disc, title,
        // one quiet line under it. The old ListTiles had bare icons in three
        // colours (ink, iOS blue, ink) and subtitles too small to read.
        Widget row({
          required DuoIcon icon,
          required String title,
          String? subtitle,
          required VoidCallback onTap,
        }) => Pressable(
          scale: 0.98,
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: NxSpace.gutter,
              vertical: NxSpace.sm,
            ),
            child: Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: const BoxDecoration(
                    color: Hp.orangeBg,
                    shape: BoxShape.circle,
                  ),
                  child: AppGlyph(icon, color: Hp.orangeText, size: NxIconSize.sm),
                ),
                SizedBox(width: NxSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: Hp.heading),
                      if (subtitle != null)
                        Text(subtitle, style: Hp.caption),
                    ],
                  ),
                ),
                AppGlyph(
                  PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                  size: NxIconSize.xs * 0.8,
                  color: Hp.faint,
                ),
              ],
            ),
          ),
        );

        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: NxSpace.sm),
              Center(
                child: Container(
                  width: 12.w,
                  height: 1.2.w,
                  decoration: BoxDecoration(
                    color: Hp.line,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              SizedBox(height: NxSpace.xs),
              row(
                icon: PhosphorIconsDuotone.chatCircleText,
                title: 'ai_chat_new'.tr(sheetCtx),
                subtitle: 'ai_chat_new_desc'.tr(sheetCtx),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _newChat();
                },
              ),
              row(
                icon: PhosphorIconsDuotone.export,
                title: 'ai_chat_share'.tr(sheetCtx),
                subtitle: 'ai_chat_share_desc'.tr(sheetCtx),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _shareChat();
                },
              ),
              row(
                icon: PhosphorIconsDuotone.microphone,
                title: 'ai_chat_tone'.tr(sheetCtx),
                subtitle: 'ai_tone_$_tone'.tr(sheetCtx),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _pickTone();
                },
              ),
              // "Cancel" as a plain full-width text button, not a fourth
              // option dressed like the other three.
              Padding(
                padding: EdgeInsets.fromLTRB(
                  NxSpace.gutter,
                  NxSpace.xs,
                  NxSpace.gutter,
                  NxSpace.sm,
                ),
                child: Pressable(
                  onTap: () => Navigator.pop(sheetCtx),
                  child: Container(
                    width: double.infinity,
                    height: 12.w,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Hp.fill,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      'cancel'.tr(sheetCtx),
                      style: Hp.heading.copyWith(color: Hp.inkSoft),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Copies/shares the whole conversation as plain text.
  void _shareChat() {
    final buf = StringBuffer();
    for (final m in _messages) {
      final type = m['type'];
      if (type == 'user') {
        buf.writeln('🧑 ${m['text']}');
      } else if (type == 'bot') {
        buf.writeln('🤖 ${m['text']}');
      }
      if (type == 'user' || type == 'bot') buf.writeln();
    }
    final text = buf.toString().trim();
    if (text.isEmpty) return;
    SharePlus.instance.share(ShareParams(text: text));
  }

  /// Lets the user switch the AI coach's personality for future replies.
  void _pickTone() {
    showModalBottomSheet<void>(
      useSafeArea: true,
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        Widget option(String key, DuoIcon icon, Color color) => ListTile(
              leading: AppGlyph(icon, color: color),
              title: Text('ai_tone_$key'.tr(sheetCtx),
                  style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight:
                          _tone == key ? FontWeight.w800 : FontWeight.w600)),
              trailing: _tone == key
                  ? AppGlyph(PhosphorIconsDuotone.check, color: color)
                  : null,
              onTap: () {
                _rebuild(() => _tone = key);
                final uid = _uid;
                if (uid != null) AiChatStore.saveTone(uid, key);
                Navigator.pop(sheetCtx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('ai_tone_changed'.tr(context))),
                );
              },
            );
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 1.h),
              Text('ai_chat_tone'.tr(sheetCtx),
                  style:
                      TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800)),
              SizedBox(height: 1.h),
              option('friendly', PhosphorIconsDuotone.smiley,
                  Hp.goodText),
              option('motivational', PhosphorIconsDuotone.fire,
                  Hp.orangeText),
              option('strict', PhosphorIconsDuotone.gavel, Hp.danger),
              SizedBox(height: 1.h),
            ],
          ),
        );
      },
    );
  }

  /// Clears the conversation and shows a fresh greeting.
  void _newChat() {
    final uid = _uid;
    if (uid != null) AiChatStore.clear(uid);
    _rebuild(() {
      _messages.clear();
      _isTyping = false;
      _error = '';
      _isInitializing = true;
    });
    _initChat(fresh: true);
  }

  Future<void> _sendMessage(String text) async {
    if (text.trim().isEmpty || _userContext == null || _isTyping) return;

    final userMsg = text.trim();

    // Build the prior conversation history (excludes the new message, which is
    // sent separately). user -> 'user', bot -> 'model'.
    final history = <Map<String, String>>[];
    for (final m in _messages) {
      final type = m['type'];
      if (type == 'user' || type == 'bot') {
        history.add({
          'role': type == 'user' ? 'user' : 'model',
          'text': (m['text'] ?? '').toString(),
        });
      }
    }

    _rebuild(() {
      _messages.add({
        'type': 'user',
        'text': userMsg,
        'time': DateFormat('h:mm a').format(DateTime.now()),
      });
      _isTyping = true;
    });
    _controller.clear();
    _save();
    _scrollToBottom();

    // What the reply may ask the app to do (chat_actions.dart): open an
    // exercise always; swap one or start a new plan only on the player's own
    // plan, whose exercise names go with it.
    final prefs = ref.read(planSourceProvider).asData?.value;
    final canEdit = canEditPlanFromChat(
      prefs,
      ref.read(splitSetupStatusProvider).value ?? false,
    );
    final coachPlan =
        (prefs?.isCoach ?? false) || (prefs?.lockedByCoach ?? false);

    // Read before the wait: the player may leave while the coach thinks.
    final uid = _uid;
    final sorry = 'sorry_could_not_process'.tr(context);
    final aiService = ref.read(aiCoachServiceProvider);
    final languageCode = ref.read(localeProvider).languageCode;
    final actions = chatActionsBlock(
      plan: canEdit ? ownPlanRoutines(ref) : const [],
      canEdit: canEdit,
      coachPlan: coachPlan,
    );
    AiChatStore.replyPending.value = true;
    try {
      final playerFile = await (_playerFile ?? Future.value(''))
          .timeout(const Duration(seconds: 3), onTimeout: () => '');
      final reply = await aiService.sendChatMessage(
        userContext: _userContext! + playerFile + _toneDirective(),
        // A kept conversation can run long: the last 30 turns are plenty.
        history: history.length > 30
            ? history.sublist(history.length - 30)
            : history,
        message: userMsg,
        languageCode: languageCode,
        actions: actions,
      );
      if (!mounted) {
        // They left before the reply came: keep it as text, so it is there
        // when they come back (the cards need this screen to work out).
        final (shown, _) = splitChatAction(reply);
        if (uid != null) {
          _messages.add({
            'type': 'bot',
            'text': shown.isNotEmpty ? shown : sorry,
            'time': DateFormat('h:mm a').format(DateTime.now()),
          });
          await AiChatStore.save(uid, _messages);
        }
        return;
      }
      {
        final (shown, action) = splitChatAction(reply);
        final body =
            shown.isNotEmpty ? shown : 'sorry_could_not_process'.tr(context);

        // Attachments are extra KEYS on the same map the renderer already
        // reads — nothing about the message list, the history sent to Gemini,
        // or the service call changes. A message with neither key renders
        // exactly as it did before.
        //
        // Both are derived from the reply text on the client. The alternative
        // is asking the model for structured output, which means editing the
        // prompt and the Cloud Function, and a model that occasionally
        // forgets the format leaves a card silently missing.
        //
        // The action line is the exception: an exercise to open, a swap or a
        // new plan can't be told from the wording reliably. Without one, the
        // reply text decides as before.
        final exercise = switch (action) {
          OpenExercise(:final name) => libraryExerciseName(ref, name),
          _ => null,
        } ?? exerciseNamedIn(ref, body);
        final swap = action is SwapExercise && canEdit
            ? planSwapFor(ref, action)
            : null;

        _rebuild(() {
          _isTyping = false;
          _messages.add({
            'type': 'bot',
            'text': body,
            'time': DateFormat('h:mm a').format(DateTime.now()),
            // Shown word by word once, as it arrives. Not one of the keys
            // AiChatStore keeps, so a reopened chat shows it whole.
            'reveal': true,
            'exercise': ?exercise,
            'swap': ?swap,
            if (action is SwapExercise && swap == null)
              'note': canEdit
                  ? L.t(
                      'I couldn\'t find that exercise in your plan, or a fair swap for it.',
                      'ما لقيت هالتمرين بخطتك، أو بديل مناسب إله.')
                  : L.t('Your coach sets your plan: ask them to change it.',
                      'خطتك من الكوتش، اطلب منه يغيّرها.'),
            if (action is NewPlan)
              if (coachPlan)
                'note': L.t('Your coach sets your plan: ask them for a new one.',
                    'خطتك من الكوتش، اطلب منه خطة جديدة.')
              else
                'newPlan': true,
            // Only when no exercise was found: a reply that names a movement
            // gets its video, not a score chart it never mentioned.
            if (exercise == null && mentionsProgress(body)) 'score': true,
          });
        });
        _save();
        _scrollToBottom();
      }
    } catch (e) {
      debugPrint('Gemini Chat Error: $e');
      if (mounted) {
        _rebuild(() {
          _isTyping = false;
          _messages.add({
            'type': 'bot',
            'text': 'server_busy_try_again'.tr(context),
            'time': DateFormat('h:mm a').format(DateTime.now()),
          });
        });
        _scrollToBottom();
      }
    } finally {
      AiChatStore.replyPending.value = false;
    }
  }

  /// Saves the swap the player confirmed on [msg]'s card.
  void _confirmSwap(Map<String, dynamic> msg) {
    final saved = applyPlanSwap(ref, msg['swap'] as PlanSwap);
    _rebuild(() {
      msg['swapState'] = saved ? 'done' : 'stale';
      // Kept as a line under the reply: the card itself isn't stored.
      if (saved) msg['note'] = L.t('Plan updated ✅', 'تم تعديل الخطة ✅');
    });
    _save();
    if (saved) {
      AppSnackbar.success(context, L.t('Plan updated ✅', 'تم تعديل الخطة ✅'));
    }
  }

  /// Opens the plan setup from a new-plan card: the workout tab's "Edit plan",
  /// with the same refusal once the plan's first week has a session in it.
  void _startNewPlan() {
    if (trainedThisPlanWeek(ref)) {
      AppSnackbar.error(context, 'already_started_week'.tr(context));
      return;
    }
    ref.read(splitSetupStatusProvider.notifier).resetSetup();
    ref.read(bottomNavIndexProvider.notifier).setIndex(1);
    Navigator.of(context).pop();
  }

  void _scrollToBottom({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      if (jump) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        return;
      }
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  // ─── Layout ────────────────────────────────────────────────────────────────
  //
  // The home colours (home_palette.dart): the page on #F8F9FC, the coach's
  // bubbles white cards, the player's in indigo, navy text, and the app's
  // mark on an indigo tile as the coach's face.

  Widget _roundButton(DuoIcon icon, VoidCallback onTap) {
    return Pressable(
      onTap: onTap,
      child: Container(
        width: 10.w,
        height: 10.w,
        decoration: const BoxDecoration(
          color: Hp.fill,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: AppGlyph(icon, color: Hp.ink, size: 18.sp),
      ),
    );
  }
}
