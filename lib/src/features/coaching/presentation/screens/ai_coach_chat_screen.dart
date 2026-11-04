import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../player/presentation/screens/player_dashboard_screen.dart'
    show bottomNavIndexProvider, todaysRoutineProvider;
import '../../../player/providers/dashboard_providers.dart'
    show nutritionTodayProvider;
import '../../../profile/providers/body_metrics_provider.dart';
import '../../../smart_workout/presentation/screens/smart_workout_home_screen.dart'
    show trainedThisPlanWeek;
import '../../../smart_workout/providers/coach_plan_provider.dart';
import '../../../smart_workout/providers/split_setup_provider.dart';
import '../../../smart_workout/providers/workout_history_provider.dart';
import '../../../../core/services/gemini_proxy_service.dart';
import '../../services/ai_chat_store.dart';
import '../../services/ai_coach_service.dart';
import '../../services/chat_actions.dart';
import '../../services/player_file.dart';
import '../widgets/chat_attachments.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/pressable.dart';

class AiCoachChatScreen extends ConsumerStatefulWidget {
  const AiCoachChatScreen({super.key});

  @override
  ConsumerState<AiCoachChatScreen> createState() => _AiCoachChatScreenState();
}

class _AiCoachChatScreenState extends ConsumerState<AiCoachChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  String? _userContext;

  /// The full player file (player_file.dart), loading in the background from
  /// the moment the chat opens; a message sent before it is ready waits a
  /// moment for it, then goes with the short context alone.
  Future<String>? _playerFile;
  bool _isInitializing = true;
  bool _isTyping = false;
  String _error = '';

  /// Coach personality for the AI replies: 'friendly' (default) | 'strict'
  /// | 'motivational'. Injected into the context sent with each message.
  String _tone = 'friendly';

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

  /// The conversation. Kept on the phone (ai_chat_store.dart) after every
  /// change, so leaving the chat and coming back shows it as it was.
  final List<Map<String, dynamic>> _messages = [];

  /// Whose conversation this is; null before sign-in (nothing is kept).
  String? _uid;

  static String _dayKey(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  /// A date line for today. Its text is worked out when drawn (from 'day'),
  /// so a conversation kept from yesterday says «أمس», not «اليوم».
  static Map<String, dynamic> _todayDivider() =>
      {'type': 'date', 'day': _dayKey(DateTime.now())};

  @override
  void initState() {
    super.initState();
    // Wake NEXUS's own model now, while the player reads and types, so the
    // first message doesn't also wait for the server's cold start.
    GeminiProxy.warmUp();
    AiChatStore.replyPending.addListener(_onPendingChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initChat());
  }

  /// Set when this screen opened on a reply that an earlier, closed chat
  /// screen is still waiting for.
  bool _waitingForEarlier = false;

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
    setState(() {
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
    if (lastDay != _dayKey(DateTime.now())) _messages.add(_todayDivider());
  }

  @override
  void dispose() {
    AiChatStore.replyPending.removeListener(_onPendingChanged);
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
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
        setState(() {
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
      setState(() {
        if (tone != null) _tone = tone;
        _isInitializing = false;
        _messages
          ..clear()
          ..add(_todayDivider())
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
      setState(() {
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
                setState(() => _tone = key);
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
    setState(() {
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

    setState(() {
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

        setState(() {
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
        setState(() {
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
    setState(() {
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: _buildAppBar(),
      body: _isInitializing
          ? const Center(
              child: CircularProgressIndicator(color: Hp.orange),
            )
          : _error.isNotEmpty
          ? Center(
              child: Padding(
                padding: EdgeInsets.all(NxSpace.gutter),
                child: Text(
                  _error,
                  style: Hp.body.copyWith(color: Hp.danger),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
                    itemCount: _messages.length + (_isTyping ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == _messages.length && _isTyping) {
                        return _buildTypingIndicator();
                      }
                      final msg = _messages[index];
                      if (msg['type'] == 'date') return _buildDateDivider(msg);
                      if (msg['type'] == 'bot') return _buildBotMessage(msg);
                      if (msg['type'] == 'user') return _buildUserMessage(msg);
                      return const SizedBox.shrink();
                    },
                  ),
                ),
                _buildComposer(context),
              ],
            ),
    );
  }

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
      final date = '⁦${DateFormat('d/M').format(day)}⁩';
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
      '⁦${time ?? ''}⁩',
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
                            setState(() => msg.remove('reveal'));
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
                      onCancel: () => setState(() => msg['swapState'] = 'no'),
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

  // The coach's face: the app's white mark on an indigo tile (the new
  // colour), as on the plan setup's «المدرب الذكي» card.
  Widget _aiLogo(BuildContext context, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF6366F1), Hp.orange],
        ),
        borderRadius: BorderRadius.circular(size * 0.30),
        boxShadow: [
          BoxShadow(
            color: Hp.orange.withValues(alpha: 0.25),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      padding: EdgeInsets.all(size * 0.24),
      child: Image.asset(
        'assets/images/nexus_logo_white.png',
        fit: BoxFit.contain,
        // The padding leaves roughly half the box to the mark itself.
        cacheWidth: decodePx(context, size * 0.52),
        // The white logo is a generated recolour and may not ship in every
        // build; the tinted original is the same mark.
        errorBuilder: (_, _, _) => Image.asset(
          'assets/images/nexus_logo.png',
          fit: BoxFit.contain,
          color: Colors.white,
          cacheWidth: decodePx(context, size * 0.52),
        ),
      ),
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

/// Three indigo dots rising in turn while the coach writes.
/// Shows a reply word by word instead of all at once.
///
/// The model answers in one piece (the Cloud Function returns the whole
/// text), so the wait itself can't get shorter. What changes is that the
/// player starts reading the first line right away instead of facing a wall
/// of text, which is most of what streaming buys. Capped at ~2.5 s however
/// long the reply, and skipped entirely when the phone asks for reduced
/// motion. A tap shows the rest at once.
class _RevealText extends StatefulWidget {
  const _RevealText({
    required this.text,
    required this.builder,
    required this.onDone,
    this.onGrow,
  });

  final String text;
  final Widget Function(String) builder;
  final VoidCallback onDone;

  /// Called whenever more words appear.
  final VoidCallback? onGrow;

  @override
  State<_RevealText> createState() => _RevealTextState();
}

class _RevealTextState extends State<_RevealText>
    with SingleTickerProviderStateMixin {
  /// Each word with the space after it, so joining a prefix keeps the
  /// original spacing and line breaks.
  late final List<String> _words = RegExp(
    r'\S+\s*|\s+',
  ).allMatches(widget.text).map((m) => m.group(0)!).toList();

  late final AnimationController _c =
      AnimationController(
        vsync: this,
        duration: Duration(milliseconds: (_words.length * 35).clamp(300, 2500)),
      )
      ..addListener(() {
        final n = (_words.length * _c.value).ceil();
        if (n != _shown) {
          _shown = n;
          widget.onGrow?.call();
        }
      })
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onDone();
      });

  int _shown = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isAnimating || _c.isCompleted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      // After this frame: completing fires onDone, which calls setState on
      // the chat screen, and that may not happen mid-build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _c.value = 1;
      });
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _c.value = 1,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final n = MediaQuery.disableAnimationsOf(context)
              ? _words.length
              : (_words.length * _c.value).ceil();
          return widget.builder(_words.take(n).join());
        },
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots({required this.size});

  final double size;

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) SizedBox(width: widget.size * 0.7),
            Builder(builder: (context) {
              // Each dot peaks a third of a beat after the one before.
              final t = still ? 0.0 : ((_c.value - i * 0.18) % 1.0);
              final lift = t < 0.4 ? (t < 0.2 ? t / 0.2 : (0.4 - t) / 0.2) : 0.0;
              return Transform.translate(
                offset: Offset(0, -lift * widget.size * 0.6),
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    color: Hp.orange.withValues(alpha: 0.35 + 0.65 * lift),
                    shape: BoxShape.circle,
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
