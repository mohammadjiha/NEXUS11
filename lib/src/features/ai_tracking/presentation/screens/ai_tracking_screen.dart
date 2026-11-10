import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/providers/pro_features_provider.dart';
import '../../../../core/widgets/pro_lock_sheet.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../../smart_workout/presentation/screens/active_session_screen.dart';
import '../../../smart_workout/providers/workout_history_provider.dart';
import '../../../wearables/services/health_sync_service.dart';
import '../../data/ai_tracking_repository.dart';
import '../../models/ai_tracking_models.dart';
import '../../providers/followed_plan_provider.dart';
import '../../services/ai_model_plan.dart';
import '../../services/ai_tracking_service.dart';
import '../widgets/ai_plan_inputs_sheet.dart';
import '../widgets/ai_review_sheet.dart';

part 'ai_tracking_screen/run_daily.dart';
part 'ai_tracking_screen/suggestion_card.dart';
part 'ai_tracking_screen/ai_meal_plan_section.dart';
part 'ai_tracking_screen/health_metrics_provider.dart';

/// ─── AI Tracking ──────────────────────────────────────────────────────────────
/// One page that links the player's workouts, nutrition, heart rate and body
/// data through AI. Everything it writes lives under `aiTracking/*` only —
/// accepting a suggestion NEVER touches the coach plan or any other page.
class AiTrackingScreen extends ConsumerStatefulWidget {
  const AiTrackingScreen({super.key});

  @override
  ConsumerState<AiTrackingScreen> createState() => _AiTrackingScreenState();
}

class _AiTrackingScreenState extends ConsumerState<AiTrackingScreen> {
  bool _analyzing = false;

  bool _generatingPlan = false;

  bool _generatingMeals = false;

  String? _applyingSuggestionId;

  // The home palette (Hp): navy ink, indigo accent, white cards on #F8F9FC —
  // the colours of the home screen and the supplements page. This screen was
  // still black and orange.
  static const _ink = Hp.ink;

  static const _gray = Hp.muted;

  static const _accent = Hp.orange; // indigo

  static const _green = Hp.good;

  /// Pro gate, evaluated before anything else runs.
  ///
  /// This screen had NO gate while ai_coach_live_screen — the same camera and
  /// the same pose analysis — had one. It is reachable from the hub and from a
  /// push notification whose route is on the allowlist, so a widget-level
  /// check would not have been enough even once it existed.
  ///
  /// _runDaily is skipped when locked: it bills an AI analysis, and a locked
  /// player must not cost anything.
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    _locked = !ref.read(proFeatureProvider(ProFeature.formCheck));
    if (_locked) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await ProLockSheet.show(context, ProFeature.formCheck);
        if (mounted) unawaited(Navigator.of(context).maybePop());
      });
      return;
    }
    // Daily auto-analysis: cheap no-op if today's analysis already exists.
    WidgetsBinding.instance.addPostFrameCallback((_) => _runDaily());
  }

  // ── Names on this page ──────────────────────────────────────────────────────
  //
  // The shared keys ('ai_smart_links', 'ai_alerts', 'AI Plan'…) said what the
  // feature is called internally, not what the player is looking at. These
  // are the names this page shows; the hub tile keeps 'ai_tracking'.
  static String get _tTitle => L.t('Smart analysis', 'التحليل الذكي');

  static String get _tSubtitle => L.t(
      'Your training, food, heart and body — read together',
      'تمرينك وأكلك ونبضك وجسمك… بقراءة وحدة');

  static String get _tNotice => L.t(
      "Nothing here changes your coach's plan",
      'ولا شي هون بيغيّر خطة مدربك');

  static String get _tReadiness => L.t('Readiness today', 'جاهزيتك اليوم');

  static String get _tAlerts => L.t('Needs attention', 'بدها انتباهك');

  static String get _tLinks => L.t('What we noticed', 'شو لاحظنا');

  static String get _tSuggestions => L.t('Suggested for you', 'اقتراحات إلك');

  static String get _tPlan => L.t('Your AI week', 'أسبوعك الذكي');

  static String get _tMeals => L.t('Meals today', 'وجبات اليوم');

  static String get _tSessions => L.t('Recent sessions', 'آخر الجلسات');

  static String _dayName(String code) => switch (code) {
        'MON' => L.t('Mon', 'الإثنين'),
        'TUE' => L.t('Tue', 'الثلاثاء'),
        'WED' => L.t('Wed', 'الأربعاء'),
        'THU' => L.t('Thu', 'الخميس'),
        'FRI' => L.t('Fri', 'الجمعة'),
        'SAT' => L.t('Sat', 'السبت'),
        'SUN' => L.t('Sun', 'الأحد'),
        _ => code,
      };

  /// The analysis is written in whatever language the app was in when it
  /// ran, which is not always the language it is in now. Lay each piece of
  /// model text out by its own script, so Arabic stays right-aligned in an
  /// English app and the other way round.
  static final _arabic = RegExp(r'[؀-ۿ]');

  static TextDirection _dirOf(String s) =>
      _arabic.hasMatch(s) ? TextDirection.rtl : TextDirection.ltr;

  @override
  Widget build(BuildContext context) {
    // Locked: render an empty page, not the real one.
    //
    // initState pops this screen a frame after it opens, but between those two
    // frames build still runs. Without this the player would see the analysis
    // screen flash past behind the lock sheet — and, worse, ref.watch below
    // would subscribe to the analysis provider on the way through, so a locked
    // player's device would still fetch the thing they are locked out of.
    if (_locked) {
      return const Scaffold(backgroundColor: Hp.ground, body: SizedBox());
    }

    final analysisAsync = ref.watch(latestAiAnalysisProvider);
    final analysis = analysisAsync.asData?.value;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _header(context),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 15.h),
                  children: [
                    _heroCard(context, analysis),
                    SizedBox(height: 1.6.h),
                    _statsRow(context),
                    if (analysis != null) ...[
                      if (analysis.alerts.isNotEmpty) ...[
                        _sectionTitle(_tAlerts,
                            icon: PhosphorIconsDuotone.warningCircle,
                            count: analysis.alerts.length),
                        ...analysis.alerts
                            .map((a) => _insightCard(context, a, isAlert: true)),
                      ],
                      if (analysis.insights.isNotEmpty) ...[
                        _sectionTitle(_tLinks,
                            icon: PhosphorIconsDuotone.lightbulb,
                            count: analysis.insights.length),
                        ...analysis.insights.map((i) => _insightCard(context, i)),
                      ],
                      if (analysis.suggestions.isNotEmpty) ...[
                        _sectionTitle(_tSuggestions,
                            icon: PhosphorIconsDuotone.sparkle,
                            count: analysis.suggestions.length),
                        ...analysis.suggestions
                            .map((s) => _suggestionCard(context, analysis, s)),
                      ],
                    ],
                    _sectionTitle(_tPlan,
                        icon: PhosphorIconsDuotone.calendarCheck,
                        trailing: _generatePlanButton(context)),
                    _aiPlanSection(context),
                    _sectionTitle(_tMeals,
                        icon: PhosphorIconsDuotone.forkKnife,
                        trailing: _generateMealsButton(context)),
                    _aiMealPlanSection(context),
                    _recentAiSessionsSection(context),
                    SizedBox(height: 2.5.h),
                    _notice(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Header ────────────────────────────────────────────────────────────────

  static const _dayOrder = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
