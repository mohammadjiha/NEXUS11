import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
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
import '../../services/ai_coach_service.dart';
import '../../services/chat_actions.dart';
import '../../services/player_file.dart';
import '../widgets/chat_attachments.dart';
import '../../../../core/design/nexus_athletic.dart';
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

  final List<Map<String, dynamic>> _messages = [
    {
      'type': 'date',
      // Localised and numeric: was "Today · Sep 27" on an Arabic screen.
      'text': '${L.t('Today', 'اليوم')} · \u2066${DateFormat('d/M').format(DateTime.now())}\u2069',
    },
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initChat());
  }
  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }


  Future<void> _initChat() async {
    try {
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

      setState(() {
        _isInitializing = false;
        _messages.add({
          'type': 'bot',
          'text': L.t(
              'Good morning $name! 💪\n\nYour **Recovery Score is $recovery%** today. I\'m NEXUS AI, ready to help you crush your goals.\n\nWhat can I help you with?',
              'صباح الخير $name! 💪\n\n**درجة تعافيك $recovery%** اليوم. أنا NEXUS AI، جاهز أساعدك تحقق أهدافك.\n\nكيف أقدر أساعدك؟'),
          'time': DateFormat('h:mm a').format(DateTime.now()),
          'chips': [
            L.t('📋 Today\'s workout', '📋 تمرين اليوم'),
            L.t('🍗 Nutrition', '🍗 التغذية'),
            L.t('📊 Progress', '📊 التقدّم'),
          ],
        });
      });
    } catch (e) {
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
          required IconData icon,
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
                    color: Ax.orangeBg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: Ax.orangeText, size: NxIconSize.sm),
                ),
                SizedBox(width: NxSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: Ax.heading),
                      if (subtitle != null)
                        Text(subtitle, style: Ax.caption),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: NxIconSize.xs * 0.8,
                  color: Ax.faint,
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
                    color: Ax.line,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              SizedBox(height: NxSpace.xs),
              row(
                icon: Icons.add_comment_rounded,
                title: 'ai_chat_new'.tr(sheetCtx),
                subtitle: 'ai_chat_new_desc'.tr(sheetCtx),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _newChat();
                },
              ),
              row(
                icon: Icons.ios_share_rounded,
                title: 'ai_chat_share'.tr(sheetCtx),
                subtitle: 'ai_chat_share_desc'.tr(sheetCtx),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _shareChat();
                },
              ),
              row(
                icon: Icons.record_voice_over_rounded,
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
                      color: Ax.fill,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      'cancel'.tr(sheetCtx),
                      style: Ax.heading.copyWith(color: Ax.inkSoft),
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
        Widget option(String key, IconData icon, Color color) => ListTile(
              leading: Icon(icon, color: color),
              title: Text('ai_tone_$key'.tr(sheetCtx),
                  style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight:
                          _tone == key ? FontWeight.w800 : FontWeight.w600)),
              trailing: _tone == key
                  ? Icon(Icons.check_rounded, color: color)
                  : null,
              onTap: () {
                setState(() => _tone = key);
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
              option('friendly', Icons.sentiment_satisfied_rounded,
                  Ax.goodText),
              option('motivational', Icons.local_fire_department_rounded,
                  Ax.orangeText),
              option('strict', Icons.gavel_rounded, Ax.danger),
              SizedBox(height: 1.h),
            ],
          ),
        );
      },
    );
  }

  /// Clears the conversation and shows a fresh greeting.
  void _newChat() {
    setState(() {
      _messages
        ..clear()
        ..add({
          'type': 'date',
          // Localised and numeric: was "Today · Sep 27" on an Arabic screen.
      'text': '${L.t('Today', 'اليوم')} · \u2066${DateFormat('d/M').format(DateTime.now())}\u2069',
        });
      _isTyping = false;
      _error = '';
      _isInitializing = true;
    });
    _initChat();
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

    try {
      final aiService = ref.read(aiCoachServiceProvider);
      final playerFile = await (_playerFile ?? Future.value(''))
          .timeout(const Duration(seconds: 3), onTimeout: () => '');
      final reply = await aiService.sendChatMessage(
        userContext: _userContext! + playerFile + _toneDirective(),
        history: history,
        message: userMsg,
        languageCode: ref.read(localeProvider).languageCode,
        actions: chatActionsBlock(
          plan: canEdit ? ownPlanRoutines(ref) : const [],
          canEdit: canEdit,
          coachPlan: coachPlan,
        ),
      );
      if (mounted) {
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
    }
  }

  /// Saves the swap the player confirmed on [msg]'s card.
  void _confirmSwap(Map<String, dynamic> msg) {
    final saved = applyPlanSwap(ref, msg['swap'] as PlanSwap);
    setState(() => msg['swapState'] = saved ? 'done' : 'stale');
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
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: _buildAppBar(),
      body: _isInitializing
          ? const Center(
              child: CircularProgressIndicator(color: kBrandOrange),
            )
          : _error.isNotEmpty
          ? Center(
              child: Text(
                _error,
                style: TextStyle(color: Colors.red, fontSize: 12.5.sp),
                textAlign: TextAlign.center,
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: EdgeInsets.symmetric(
                      horizontal: 4.w,
                      vertical: 2.h,
                    ),
                    itemCount: _messages.length + (_isTyping ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == _messages.length && _isTyping) {
                        return _buildTypingIndicator();
                      }
                      final msg = _messages[index];
                      if (msg['type'] == 'date') {
                        return _buildDateDivider(msg['text']);
                      }
                      if (msg['type'] == 'bot') return _buildBotMessage(msg);
                      if (msg['type'] == 'user') return _buildUserMessage(msg);
                      return const SizedBox.shrink();
                    },
                  ),
                ),
                _buildQuickActionsBar(),
                _buildInputBar(context),
              ],
            ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 8.h,
      leadingWidth: 13.w,
      leading: Center(
        child: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(
            width: 10.w,
            height: 10.w,
            decoration: const BoxDecoration(
              color: Ax.fill,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              // Carries matchTextDirection and flips in Arabic. The old
              // arrow_back_ios_new_rounded does NOT.
              Icons.arrow_back_rounded,
              color: Ax.ink,
              size: 18.sp,
            ),
          ),
        ),
      ),
      titleSpacing: 0,
      title: Row(
        children: [
          _aiLogo(context, 10.5.w),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'nexus_ai_coach'.tr(context),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.ink,
                    letterSpacing: -0.3,
                  ),
                ),
                SizedBox(height: 0.1.h),
                Row(
                  children: [
                    Container(
                      width: 2.w,
                      height: 2.w,
                      decoration: const BoxDecoration(
                        color: Ax.goodText,
                        shape: BoxShape.circle,
                      ),
                    ),
                    SizedBox(width: 1.5.w),
                    Flexible(
                      child: Text(
                        L.t('Online — always here for you',
                            'متصل — دائماً هنا لأجلك'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Ax.goodText,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        Padding(
          padding: EdgeInsetsDirectional.only(end: 3.w),
          child: GestureDetector(
            onTap: _showChatMenu,
            child: Container(
              width: 10.w,
              height: 10.w,
              decoration: const BoxDecoration(
                color: Ax.fill,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(Icons.tune_rounded,
                  color: Ax.ink, size: 18.sp),
            ),
          ),
        ),
      ],
      // The hairline under the header is gone. Nothing else in the redesign
      // separates a header from its body with a rule.
    );
  }

  Widget _buildDateDivider(String text) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 2.h),
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w600,
            color: Ax.muted,
          ),
        ),
      ),
    );
  }

  Widget _buildBotMessage(Map<String, dynamic> msg) {
    final chips = msg['chips'] as List<String>?;

    return Padding(
      padding: EdgeInsets.only(bottom: 2.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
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
                    vertical: 1.6.h,
                  ),
                  decoration: BoxDecoration(
                    // Fill, no border. The page is white now, so a white
                    // bubble with a hairline was a rectangle drawn on nothing.
                    color: Ax.fill,
                    borderRadius: const BorderRadiusDirectional.only(
                      topStart: Radius.circular(6),
                      topEnd: Radius.circular(20),
                      bottomStart: Radius.circular(20),
                      bottomEnd: Radius.circular(20),
                    ).resolve(Directionality.of(context)),
                  ),
                  child: _parseBoldText(msg['text']),
                ),

                // Attachments, when the reply earned one.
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
                if (msg['note'] != null)
                  ChatActionNote(text: msg['note'] as String),

                SizedBox(height: 0.6.h),
                Padding(
                  padding: EdgeInsetsDirectional.only(start: 2.w),
                  child: Text(
                    // Isolated LTR: "PM 6:34" read backwards in Arabic.
                    '\u2066${msg['time']}\u2069',
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      color: Ax.faint,
                    ),
                  ),
                ),
                if (chips != null && chips.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: 1.h),
                    child: Wrap(
                      spacing: 2.w,
                      runSpacing: 1.h,
                      children: chips
                          .map(
                            (c) => _buildChip(c, isPrimary: c.startsWith('+')),
                          )
                          .toList(),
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

  Widget _parseBoldText(String text) {
    final parts = text.split('**');
    final spans = <TextSpan>[];
    for (int i = 0; i < parts.length; i++) {
      if (i % 2 == 1) {
        spans.add(
          TextSpan(
            text: parts[i],
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 16.sp,
              color: Ax.ink,
              height: 1.6,
            ),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: parts[i],
            style: TextStyle(
              // w500, not w400. Tajawal's regular is light enough that body
              // text on a grey fill read as disabled.
              fontWeight: FontWeight.w500,
              fontSize: 16.sp,
              color: Ax.ink,
              height: 1.6,
            ),
          ),
        );
      }
    }
    return RichText(text: TextSpan(children: spans));
  }

  Widget _buildUserMessage(Map<String, dynamic> msg) {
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
                    // Ink, not the old #FA4D5E red — and not brand orange
                    // either. Orange is what the app uses to speak; a dark
                    // bubble against a light one is the clearer signal for
                    // "this side is you", and it's what the reference does.
                    color: Ax.ink,
                    borderRadius: const BorderRadiusDirectional.only(
                      topStart: Radius.circular(20),
                      topEnd: Radius.circular(6),
                      bottomStart: Radius.circular(20),
                      bottomEnd: Radius.circular(20),
                    ).resolve(Directionality.of(context)),
                  ),
                  child: Text(
                    msg['text'],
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
                  child: Text(
                    // Isolated LTR: "PM 6:34" read backwards in Arabic.
                    '\u2066${msg['time']}\u2069',
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      color: Ax.faint,
                    ),
                  ),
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
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _aiLogo(context, 8.5.w),
          SizedBox(width: 2.w),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.8.h),
            decoration: BoxDecoration(
              color: Ax.fill,
              borderRadius: const BorderRadiusDirectional.only(
                topStart: Radius.circular(6),
                topEnd: Radius.circular(20),
                bottomStart: Radius.circular(20),
                bottomEnd: Radius.circular(20),
              ).resolve(Directionality.of(context)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildDot(),
                SizedBox(width: 1.w),
                _buildDot(),
                SizedBox(width: 1.w),
                _buildDot(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // AI avatar = the app logo on the SAME grey rounded square as the header
  // buttons, so the whole header reads as one consistent set.
  Widget _aiLogo(BuildContext context, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        // The brand tile: navy with the white mark — the same tile as the app
        // icon and the login screen, so the assistant speaks as the app.
        color: Ax.hero,
        borderRadius: BorderRadius.circular(size * 0.30),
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

  Widget _buildDot() {
    return Container(
      width: 1.5.w,
      height: 1.5.w,
      decoration: const BoxDecoration(
        color: Ax.line,
        shape: BoxShape.circle,
      ),
    );
  }

  Widget _buildChip(String label, {bool isPrimary = false}) {
    return Pressable(
      onTap: () => _sendMessage(label),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
        // Outlined: a white chip on a white page had no edge at all, and
        // the suggestions under the greeting read as loose text.
        decoration: BoxDecoration(
          color: isPrimary ? kBrandOrange : Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: isPrimary ? kBrandOrange : Ax.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w800,
            color: isPrimary ? Ax.onOrange : Ax.ink,
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActionsBar() {
    // Material icons instead of emoji (app rule: no emoji). Same labels are
    // still what get sent to _sendMessage — logic unchanged.
    final actions = [
      {'icon': Icons.eco_rounded, 'label': L.t('Nutrition', 'التغذية')},
      {
        'icon': Icons.fitness_center_rounded,
        'label': L.t('Today\'s workout', 'تمرين اليوم')
      },
      {'icon': Icons.show_chart_rounded, 'label': L.t('Progress', 'تقدّمي')},
      {'icon': Icons.healing_rounded, 'label': L.t('Injury or pain', 'إصابة أو ألم')},
      {'icon': Icons.videocam_outlined, 'label': L.t('Form check', 'فحص الأداء')},
    ];

    return Container(
      padding: EdgeInsets.only(top: 1.2.h, bottom: 0.4.h),
      color: Colors.white,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 4.w),
        child: Row(
          children: actions
              .map(
                (a) => Padding(
                  padding: EdgeInsetsDirectional.only(end: 2.w),
                  child: GestureDetector(
                    onTap: () => _sendMessage(a['label']! as String),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 4.w,
                        vertical: 1.2.h,
                      ),
                      decoration: BoxDecoration(
                        color: Ax.fill,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        children: [
                          Icon(a['icon']! as IconData,
                              size: 18.sp, color: Ax.orangeText),
                          SizedBox(width: 1.8.w),
                          Text(
                            a['label']! as String,
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w800,
                              color: Ax.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  Widget _buildInputBar(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
      padding: EdgeInsets.fromLTRB(3.w, 1.h, 3.w, 1.5.h),
      decoration: const BoxDecoration(color: Colors.white),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Field with send button inside (trailing).
          Expanded(
            child: Container(
              padding: EdgeInsetsDirectional.only(start: 4.w, end: 1.2.w),
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(99),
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
                        hintText: 'ask_your_ai_coach'.tr(context),
                        hintStyle: TextStyle(
                          color: Ax.faint,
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
                        color: Ax.ink,
                      ),
                    ),
                  ),
                  SizedBox(width: 1.5.w),
                  Padding(
                    padding: EdgeInsets.only(bottom: 0.9.h),
                    child: GestureDetector(
                      onTap: () => _sendMessage(_controller.text),
                      child: Container(
                        width: 12.w,
                        height: 12.w,
                        decoration: const BoxDecoration(
                          // The reference's send button is blue; orange is the
                          // brand, and blue appears nowhere else in the app.
                          color: kBrandOrange,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          // Mirrors itself under an RTL Directionality —
                          // send_rounded does not, and pointed left in Arabic.
                          Icons.arrow_forward_rounded,
                          // Navy on orange (6:1); white was 2.8:1.
                          color: Ax.onOrange,
                          size: 20.sp,
                        ),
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
