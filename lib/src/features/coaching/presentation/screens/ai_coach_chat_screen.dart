import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/services/gemini_proxy_service.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../core/widgets/pressable.dart';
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
import '../../services/ai_chat_store.dart';
import '../../services/ai_coach_service.dart';
import '../../services/chat_actions.dart';
import '../../services/player_file.dart';
import '../widgets/chat_attachments.dart';

part 'ai_coach_chat_screen/tone_directive.dart';
part 'ai_coach_chat_screen/app_bar.dart';
part 'ai_coach_chat_screen/reveal_text.dart';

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

  @override
  void dispose() {
    AiChatStore.replyPending.removeListener(_onPendingChanged);
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: _buildAppBar(),
      body: _isInitializing
          // Chat-shaped placeholder rows instead of a lone spinner.
          ? const SkeletonListPage(count: 6)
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

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
