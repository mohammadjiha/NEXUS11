import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/providers/pro_features_provider.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/pro_lock_sheet.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../../smart_workout/providers/workout_history_provider.dart';
import '../../../wearables/services/health_sync_service.dart';
import '../../data/ai_tracking_repository.dart';
import '../../models/ai_tracking_models.dart';
import '../../providers/followed_plan_provider.dart';
import '../../services/ai_tracking_service.dart';
import '../widgets/ai_review_sheet.dart';
import 'ai_workout_player_screen.dart';

// Read-only stream of the player's synced health metrics (HR / sleep).
final _healthMetricsProvider =
    StreamProvider.autoDispose<Map<String, dynamic>?>((ref) {
  return HealthSyncService.myMetricsStream();
});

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

  // Every colour now comes from NexusPalette.
  //
  // This screen was the last one still running its own scheme: a #8E2DE2
  // purple accent that appears nowhere else in the app, plus the four iOS
  // system colours at full saturation. The purple did not read as "AI" — it
  // read as a different app, opened by accident, in the middle of this one.
  //
  // Orange is what the app uses when the app itself is speaking, which is
  // exactly what an analysis is.
  static const _card = NexusPalette.fill;
  static const _ink = NexusPalette.ink;
  static const _gray = NexusPalette.muted;
  static const _accent = NexusPalette.brand;
  static const _green = NexusPalette.good;
  static const _orange = NexusPalette.carbs;
  static const _red = NexusPalette.bad;
  static const _blue = NexusPalette.protein;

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
        if (mounted) Navigator.of(context).maybePop();
      });
      return;
    }
    // Daily auto-analysis: cheap no-op if today's analysis already exists.
    WidgetsBinding.instance.addPostFrameCallback((_) => _runDaily());
  }

  Future<void> _runDaily() async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null || !mounted) return;
    final lang = Localizations.localeOf(context).languageCode;
    await ref.read(aiTrackingServiceProvider).runDailyIfNeeded(
          user.uid,
          languageCode: lang,
          followedPlan: ref.read(followedWeeklyPlanProvider),
        );
  }

  Future<void> _analyzeNow() async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null || _analyzing) return;
    setState(() => _analyzing = true);
    final lang = Localizations.localeOf(context).languageCode;
    final outcome = await ref.read(aiTrackingServiceProvider).analyzeNow(
          user.uid,
          languageCode: lang,
          followedPlan: ref.read(followedWeeklyPlanProvider),
        );
    if (!mounted) return;
    setState(() => _analyzing = false);
    if (outcome.status == AiAnalyzeStatus.noData) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ai_no_data'.tr(context))),
      );
    } else if (outcome.status == AiAnalyzeStatus.failed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ai_analysis_failed'.tr(context))),
      );
    }
  }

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
      return const Scaffold(backgroundColor: Colors.white, body: SizedBox());
    }

    final analysisAsync = ref.watch(latestAiAnalysisProvider);
    final analysis = analysisAsync.asData?.value;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          _header(context),
          Expanded(
        child: SingleChildScrollView(
          padding: EdgeInsetsDirectional.only(
              start: 5.w, end: 5.w, top: 2.2.h, bottom: 15.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _overviewSection(context, analysis),
              SizedBox(height: 3.h),
              if (_analyzing) ...[
                _analyzingCard(context),
                SizedBox(height: 3.h),
              ],
              if (analysis != null) ...[
                _summaryCard(context, analysis),
                SizedBox(height: 3.h),
                if (analysis.alerts.isNotEmpty) ...[
                  _sectionTitle('ai_alerts'.tr(context)),
                  SizedBox(height: 1.5.h),
                  ...analysis.alerts
                      .map((a) => _insightCard(context, a, isAlert: true)),
                  SizedBox(height: 3.h),
                ],
                if (analysis.insights.isNotEmpty) ...[
                  _sectionTitle('ai_smart_links'.tr(context)),
                  SizedBox(height: 1.5.h),
                  ...analysis.insights.map((i) => _insightCard(context, i)),
                  SizedBox(height: 3.h),
                ],
                if (analysis.suggestions.isNotEmpty) ...[
                  _sectionTitle('ai_suggestions'.tr(context)),
                  SizedBox(height: 1.5.h),
                  ...analysis.suggestions
                      .map((s) => _suggestionCard(context, analysis, s)),
                  SizedBox(height: 3.h),
                ],
              ] else if (!_analyzing) ...[
                _emptyCard(context),
                SizedBox(height: 3.h),
              ],
              Row(
                children: [
                  Expanded(child: _sectionTitle('ai_plan_title'.tr(context))),
                  _generatePlanButton(context),
                ],
              ),
              SizedBox(height: 1.5.h),
              _aiPlanSection(context),
              SizedBox(height: 3.h),
              Row(
                children: [
                  Expanded(
                      child:
                          _sectionTitle('ai_meal_plan_title'.tr(context))),
                  _generateMealsButton(context),
                ],
              ),
              SizedBox(height: 1.5.h),
              _aiMealPlanSection(context),
              SizedBox(height: 3.h),
              _recentAiSessionsSection(context),
            ],
          ),
        ),
          ),
        ],
      ),
      ),
    );
  }

  // ── Header ────────────────────────────────────────────────────────────────

  Widget _header(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;

    return Container(
      width: double.infinity,
      padding: EdgeInsetsDirectional.only(
        top: topInset + 1.2.h,
        start: 5.w,
        end: 5.w,
        bottom: 3.h,
      ),
      decoration: BoxDecoration(
        color: NexusPalette.ink,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(8.w)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _panelButton(
                icon: PhosphorIconsDuotone.arrowLeft,
                onTap: () => Navigator.of(context).maybePop(),
              ),
              const Spacer(),
              // The refresh control, as a button rather than a bare glyph in
              // an app bar — it is the one thing on this page that costs a
              // model call, so it should look like something you press.
              _panelButton(
                icon: PhosphorIconsDuotone.arrowsClockwise,
                onTap: _analyzing ? null : _analyzeNow,
                busy: _analyzing,
                filled: true,
              ),
            ],
          ),
          SizedBox(height: 2.h),
          Text(
            'ai_tracking'.tr(context),
            style: TextStyle(
              fontSize: 23.sp,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.5,
              height: 1.2,
            ),
            strutStyle: StrutStyle(
              fontSize: 23.sp,
              height: 1.2,
              forceStrutHeight: true,
            ),
          ),
          SizedBox(height: 0.6.h),
          Text(
            'ai_isolated_note'.tr(context),
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w500,
              color: Colors.white.withValues(alpha: 0.6),
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _panelButton({
    required DuoIcon icon,
    required VoidCallback? onTap,
    bool busy = false,
    bool filled = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: BoxDecoration(
          color: filled ? NexusPalette.brand : const Color(0xFF26262C),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: busy
            ? SizedBox(
                width: 4.5.w,
                height: 4.5.w,
                child: const CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              )
            : AppGlyph(icon, color: Colors.white, size: 18.sp),
      ),
    );
  }

  // ── Pieces ──────────────────────────────────────────────────────────────────

  /// Was `title.toUpperCase()` in grey with 1.2 letter-spacing.
  ///
  /// Arabic has no upper case, so toUpperCase() did nothing to the Arabic
  /// strings and stretched only the Latin ones — the headings on this page
  /// were inconsistent by language. And letter-spacing on Arabic pulls the
  /// joined letters apart, which is why the headings looked broken.
  Widget _sectionTitle(String title) => Text(
        title,
        style: TextStyle(
          fontSize: 15.sp,
          fontWeight: FontWeight.w800,
          color: _ink,
          letterSpacing: -0.2,
        ),
      );

  /// Flat grey card on a white page — no border, no shadow.
  ///
  /// The old white-card-on-grey-page with a drop shadow is the pattern the
  /// rest of the redesign dropped: on a grey page a white card needs the
  /// shadow to separate, and once the page is white the card separates by
  /// tone alone and the shadow is just soot.
  BoxDecoration get _cardDeco => BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(5.w),
      );

  Widget _overviewSection(BuildContext context, AiTrackingAnalysis? analysis) {
    final workouts = ref.watch(workoutHistoryProvider);
    final body = ref.watch(bodyMetricsProvider).asData?.value;
    final health = ref.watch(_healthMetricsProvider).asData?.value;

    final weekCutoff = DateTime.now().subtract(const Duration(days: 7));
    final workouts7d = workouts.where((w) {
      final t = w.timestamp;
      return t != null && t.isAfter(weekCutoff);
    }).length;

    final weightDelta = (body != null && body.weight > 0)
        ? body.weight - body.previousWeight
        : null;
    final hr = health?['heartRateBpm'];

    Widget chip(String label, String value, DuoIcon icon, Color color) {
      return Expanded(
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.8.h, horizontal: 2.w),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(4.w),
          ),
          child: Column(
            children: [
              AppGlyph(icon, color: color, size: 20.sp),
              SizedBox(height: 0.8.h),
              Text(
                value,
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w800,
                  color: _ink,
                ),
              ),
              SizedBox(height: 0.3.h),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.sp,
                  color: _gray,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      children: [
        chip(
          'ai_readiness_score'.tr(context),
          analysis != null ? '${analysis.score}' : '—',
          PhosphorIconsDuotone.gauge,
          _accent,
        ),
        SizedBox(width: 2.5.w),
        chip(
          'ai_workouts_7d'.tr(context),
          '$workouts7d',
          PhosphorIconsDuotone.barbell,
          _blue,
        ),
        SizedBox(width: 2.5.w),
        chip(
          'ai_weight_change'.tr(context),
          weightDelta != null
              ? '${weightDelta >= 0 ? '+' : ''}${weightDelta.toStringAsFixed(1)}'
              : '—',
          PhosphorIconsDuotone.scales,
          _green,
        ),
        SizedBox(width: 2.5.w),
        chip(
          'ai_latest_hr'.tr(context),
          hr != null ? '$hr' : '—',
          PhosphorIconsDuotone.heart,
          _red,
        ),
      ],
    );
  }

  Widget _analyzingCard(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(5.w),
      decoration: _cardDeco,
      child: Row(
        children: [
          SizedBox(
            width: 6.w,
            height: 6.w,
            child:
                const CircularProgressIndicator(strokeWidth: 2, color: _accent),
          ),
          SizedBox(width: 4.w),
          Expanded(
            child: Text(
              'ai_analyzing'.tr(context),
              style: TextStyle(
                fontSize: 14.sp,
                color: _ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyCard(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(6.w),
      decoration: _cardDeco,
      child: Column(
        children: [
          AppGlyph(PhosphorIconsDuotone.chartLineUp, color: _accent, size: 30.sp),
          SizedBox(height: 1.5.h),
          Text(
            'ai_no_analysis'.tr(context),
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w800,
              color: _ink,
            ),
          ),
          SizedBox(height: 0.8.h),
          Text(
            'ai_no_analysis_desc'.tr(context),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.sp, color: _gray),
          ),
          SizedBox(height: 2.h),
          ElevatedButton.icon(
            onPressed: _analyzeNow,
            style: ElevatedButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99)),
              padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 1.5.h),
            ),
            icon: const AppGlyph(PhosphorIconsDuotone.sparkle, size: 18),
            label: Text(
              'ai_analyze_now'.tr(context),
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard(BuildContext context, AiTrackingAnalysis analysis) {
    return Container(
      padding: EdgeInsets.all(5.w),
      // Flat ink, not a two-stop purple gradient. The gradient was the
      // loudest thing on the page and it marked the one block that is just
      // prose; ink gives the summary the same weight without the shouting.
      decoration: BoxDecoration(
        color: NexusPalette.ink,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppGlyph(PhosphorIconsDuotone.sparkle,
                  color: Colors.white, size: 18),
              SizedBox(width: 2.w),
              Text(
                '${'ai_last_updated'.tr(context)} · ${analysis.dateStr}',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.2.h),
          Text(
            analysis.summary,
            style: TextStyle(
              color: Colors.white,
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  DuoIcon _categoryIcon(String category) {
    switch (category) {
      case 'nutrition':
        return PhosphorIconsDuotone.forkKnife;
      case 'performance':
        return PhosphorIconsDuotone.barbell;
      case 'heart':
        return PhosphorIconsDuotone.heart;
      case 'body':
        return PhosphorIconsDuotone.scales;
      case 'recovery':
        return PhosphorIconsDuotone.moon;
      default:
        return PhosphorIconsDuotone.link;
    }
  }

  Color _severityColor(String severity) {
    switch (severity) {
      case 'critical':
        return _red;
      case 'warning':
        return _orange;
      default:
        return _blue;
    }
  }

  Widget _insightCard(BuildContext context, AiInsight insight,
      {bool isAlert = false}) {
    final color = isAlert ? _severityColor(insight.severity) : _accent;
    return Container(
      margin: EdgeInsets.only(bottom: 1.5.h),
      padding: EdgeInsets.all(4.w),
      decoration: _cardDeco,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 11.w,
            height: 11.w,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: AppGlyph(_categoryIcon(insight.category),
                color: color, size: 17.sp),
          ),
          SizedBox(width: 3.5.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  insight.title,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  insight.body,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    color: _gray,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _suggestionCard(BuildContext context, AiTrackingAnalysis analysis,
      AiSuggestion suggestion) {
    final user = ref.read(authStateProvider).asData?.value;

    final applying = _applyingSuggestionId == suggestion.id;

    Future<void> respond(bool accept) async {
      if (user == null || _applyingSuggestionId != null) return;
      final service = ref.read(aiTrackingServiceProvider);
      if (accept) {
        setState(() => _applyingSuggestionId = suggestion.id);
        final ok = await service.acceptSuggestion(
          uid: user.uid,
          analysis: analysis,
          suggestion: suggestion,
          seedPlan: ref.read(followedWeeklyPlanProvider),
          languageCode: Localizations.localeOf(context).languageCode,
        );
        if (!mounted) return;
        setState(() => _applyingSuggestionId = null);
        final msg = !ok
            ? 'ai_apply_failed'
            : suggestion.type == 'nutrition'
                ? 'ai_suggestion_applied_meals'
                : 'ai_suggestion_applied';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg.tr(context))),
        );
      } else {
        await service.rejectSuggestion(
            uid: user.uid, analysis: analysis, suggestion: suggestion);
      }
    }

    final typeIcon = suggestion.type == 'exercise_swap'
        ? PhosphorIconsDuotone.arrowsLeftRight
        : suggestion.type == 'nutrition'
            ? PhosphorIconsDuotone.forkKnife
            : PhosphorIconsDuotone.slidersHorizontal;

    return Container(
      margin: EdgeInsets.only(bottom: 1.5.h),
      padding: EdgeInsets.all(4.w),
      decoration: _cardDeco,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: AppGlyph(typeIcon, color: _green, size: 17.sp),
              ),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      suggestion.title,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                    SizedBox(height: 0.5.h),
                    Text(
                      suggestion.reason,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: _gray,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (suggestion.advice != null &&
                        suggestion.advice!.isNotEmpty) ...[
                      SizedBox(height: 0.8.h),
                      Text(
                        suggestion.advice!,
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          color: _ink,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (suggestion.type == 'exercise_swap' &&
                        suggestion.newExercise != null) ...[
                      SizedBox(height: 0.8.h),
                      Text(
                        '${suggestion.oldExerciseName ?? ''} → '
                        '${suggestion.newExercise!.name} '
                        '(${suggestion.newExercise!.sets}x${suggestion.newExercise!.reps})'
                        '${suggestion.day != null ? ' · ${suggestion.day}' : ''}',
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          color: _accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.5.h),
          if (suggestion.isPending)
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: applying ? null : () => respond(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _green,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: EdgeInsets.symmetric(vertical: 1.5.h),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99)),
                    ),
                    child: applying
                        ? SizedBox(
                            width: 4.5.w,
                            height: 4.5.w,
                            child: const CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : Text(
                            'ai_accept'.tr(context),
                            style: TextStyle(
                                fontSize: 13.sp, fontWeight: FontWeight.w700),
                          ),
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: OutlinedButton(
                    onPressed: applying ? null : () => respond(false),
                    // Filled with a tint rather than outlined: a hairline
                    // border is the only thing on this page that draws one,
                    // and next to a solid green button it read as disabled.
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _red,
                      backgroundColor: _red.withValues(alpha: 0.09),
                      side: BorderSide.none,
                      padding: EdgeInsets.symmetric(vertical: 1.5.h),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99)),
                    ),
                    child: Text(
                      'ai_reject'.tr(context),
                      style: TextStyle(
                          fontSize: 13.sp, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            )
          else
            Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.7.h),
              decoration: BoxDecoration(
                color: (suggestion.isAccepted ? _green : _red)
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                (suggestion.isAccepted ? 'ai_accepted' : 'ai_rejected')
                    .tr(context),
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w700,
                  color: suggestion.isAccepted ? _green : _red,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── AI plan + in-page player ────────────────────────────────────────────────

  static const _dayOrder = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

  Future<void> _generatePlan() async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null || _generatingPlan) return;
    setState(() => _generatingPlan = true);
    final lang = Localizations.localeOf(context).languageCode;
    final ok = await ref.read(aiTrackingServiceProvider).generateWeeklyPlan(
          user.uid,
          languageCode: lang,
          followedPlan: ref.read(followedWeeklyPlanProvider),
        );
    if (!mounted) return;
    setState(() => _generatingPlan = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text((ok ? 'ai_plan_generated' : 'ai_generation_failed')
              .tr(context))),
    );
  }

  Future<void> _generateMeals() async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null || _generatingMeals) return;
    setState(() => _generatingMeals = true);
    final lang = Localizations.localeOf(context).languageCode;
    final ok = await ref
        .read(aiTrackingServiceProvider)
        .generateMealPlan(user.uid, languageCode: lang);
    if (!mounted) return;
    setState(() => _generatingMeals = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(
              (ok ? 'ai_meals_generated' : 'ai_generation_failed')
                  .tr(context))),
    );
  }

  Widget _generateChip(BuildContext context,
      {required bool busy, required VoidCallback onTap, required String label}) {
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.7.h),
        decoration: BoxDecoration(
          color: _accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            busy
                ? SizedBox(
                    width: 3.5.w,
                    height: 3.5.w,
                    child: const CircularProgressIndicator(
                        strokeWidth: 2, color: _accent),
                  )
                : const AppGlyph(PhosphorIconsDuotone.sparkle,
                    color: _accent, size: 15),
            SizedBox(width: 1.5.w),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
                color: _accent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _generatePlanButton(BuildContext context) => _generateChip(
        context,
        busy: _generatingPlan,
        onTap: _generatePlan,
        label: 'ai_generate_plan'.tr(context),
      );

  Widget _generateMealsButton(BuildContext context) => _generateChip(
        context,
        busy: _generatingMeals,
        onTap: _generateMeals,
        label: 'ai_generate_meals'.tr(context),
      );

  Widget _aiPlanSection(BuildContext context) {
    final planAsync = ref.watch(aiPlanProvider);
    final plan = planAsync.asData?.value ?? const AiPlan();

    if (plan.isEmpty) {
      return Container(
        padding: EdgeInsets.all(5.w),
        decoration: _cardDeco,
        child: Row(
          children: [
            const AppGlyph(PhosphorIconsDuotone.calendar, color: _gray),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                'ai_plan_empty'.tr(context),
                style: TextStyle(
                  fontSize: 13.sp,
                  color: _gray,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final days = _dayOrder.where(plan.days.containsKey).toList();

    // Only TODAY's workout is playable, and only ONCE per day — no doubles.
    final now = DateTime.now();
    final todayCode = _dayOrder[now.weekday - 1];
    final todayKey = AiTrackingRepository.dateKey(now);
    final sessions = ref.watch(recentAiSessionsProvider).asData?.value ?? const [];
    final trainedToday = sessions.any((s) =>
        (s['timestampIso'] as String?)?.startsWith(todayKey) ?? false);

    return Column(
      children: days.map((day) {
        final routine = plan.days[day]!;
        final isToday = day == todayCode;
        return Container(
          margin: EdgeInsets.only(bottom: 1.5.h),
          padding: EdgeInsets.all(4.w),
          decoration: _cardDeco,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: 2.5.w, vertical: 0.5.h),
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      day,
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w800,
                        color: _accent,
                      ),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Text(
                      routine.routineName,
                      style: TextStyle(
                        fontSize: 14.5.sp,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.h),
              Text(
                routine.exercises
                    .map((e) => '${e.name} ${e.sets}x${e.reps}')
                    .join(' · '),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  color: _gray,
                  height: 1.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(height: 1.5.h),
              SizedBox(
                width: double.infinity,
                child: !isToday
                    ? Container(
                        padding: EdgeInsets.symmetric(vertical: 1.3.h),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AppGlyph(PhosphorIconsDuotone.lockKey,
                                color: _gray, size: 16.sp),
                            SizedBox(width: 2.w),
                            Text(
                              'ai_not_today'.tr(context),
                              style: TextStyle(
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w700,
                                color: _gray,
                              ),
                            ),
                          ],
                        ),
                      )
                    : trainedToday
                        ? Container(
                            padding: EdgeInsets.symmetric(vertical: 1.3.h),
                            decoration: BoxDecoration(
                              color: _green.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AppGlyph(PhosphorIconsDuotone.checkCircle,
                                    color: _green, size: 16.sp),
                                SizedBox(width: 2.w),
                                Text(
                                  'ai_done_today'.tr(context),
                                  style: TextStyle(
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w700,
                                    color: _green,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : ElevatedButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => AiWorkoutPlayerScreen(
                                      routine: routine, day: day),
                                ),
                              );
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _accent,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(99)),
                              padding: EdgeInsets.symmetric(vertical: 1.5.h),
                            ),
                            icon: const AppGlyph(PhosphorIconsDuotone.play),
                            label: Text(
                              'ai_start_workout'.tr(context),
                              style: TextStyle(
                                  fontSize: 13.5.sp,
                                  fontWeight: FontWeight.w700),
                            ),
                          ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  // ── AI meal schedule (ticked inside this page ONLY) ─────────────────────────

  Widget _aiMealPlanSection(BuildContext context) {
    final plan = ref.watch(aiMealPlanProvider).asData?.value ?? const AiMealPlan();
    final ticks = ref.watch(todayAiMealTicksProvider).asData?.value ?? const <int>[];
    final user = ref.read(authStateProvider).asData?.value;

    if (plan.isEmpty) {
      return Container(
        padding: EdgeInsets.all(5.w),
        decoration: _cardDeco,
        child: Row(
          children: [
            const AppGlyph(PhosphorIconsDuotone.forkKnife, color: _gray),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                'ai_meal_plan_empty'.tr(context),
                style: TextStyle(
                  fontSize: 13.sp,
                  color: _gray,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: _cardDeco,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.5.h),
                decoration: BoxDecoration(
                  color: _orange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${plan.totalCalories} kcal',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w800,
                    color: _orange,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.5.h),
                decoration: BoxDecoration(
                  color: _blue.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${plan.totalProtein}g ${'ai_protein'.tr(context)}',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w800,
                    color: _blue,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                '${ticks.length}/${plan.meals.length}',
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: _green,
                ),
              ),
            ],
          ),
          if (plan.note.isNotEmpty) ...[
            SizedBox(height: 1.h),
            Text(
              plan.note,
              style: TextStyle(
                fontSize: 12.sp,
                color: _gray,
                fontWeight: FontWeight.w500,
                height: 1.4,
              ),
            ),
          ],
          SizedBox(height: 1.5.h),
          ...List.generate(plan.meals.length, (i) {
            final meal = plan.meals[i];
            final done = ticks.contains(i);
            return GestureDetector(
              onTap: user == null
                  ? null
                  : () async {
                      // Ticking the LAST meal of the day → ask for a quick
                      // review (energy, hunger, issues). It is stored on
                      // today's mealtrack doc and feeds the next analysis.
                      final willComplete = !done &&
                          ticks.length + 1 == plan.meals.length;
                      final repo = ref.read(aiTrackingRepositoryProvider);
                      await repo.toggleAiMeal(
                        uid: user.uid,
                        mealIndex: i,
                        totalMeals: plan.meals.length,
                      );
                      if (willComplete && mounted) {
                        final review = await showAiReviewSheet(
                          context,
                          title: 'ai_review_meals_title'.tr(context),
                        );
                        if (review != null) {
                          await repo.setMealDayReview(
                            uid: user.uid,
                            rating: review['rating'] as int?,
                            review: review['review'] as String?,
                          );
                        }
                      }
                    },
              child: Container(
                margin: EdgeInsets.only(bottom: 1.h),
                padding: EdgeInsets.all(3.w),
                // White inside a grey card, not grey on grey. The row used
                // to reuse the page background, which was the same value as
                // the card it sits in — so the meals had no edges at all.
                decoration: BoxDecoration(
                  color: done ? _green.withValues(alpha: 0.10) : Colors.white,
                  borderRadius: BorderRadius.circular(4.w),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 8.w,
                      height: 8.w,
                      decoration: BoxDecoration(
                        color: done ? _green : _gray.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: AppGlyph(
                        PhosphorIconsDuotone.check,
                        size: 15.sp,
                        color: done ? Colors.white : _gray,
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  meal.name,
                                  style: TextStyle(
                                    fontSize: 13.5.sp,
                                    fontWeight: FontWeight.w800,
                                    color: _ink,
                                  ),
                                ),
                              ),
                              Text(
                                meal.time,
                                style: TextStyle(
                                  fontSize: 11.5.sp,
                                  color: _gray,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 0.3.h),
                          Text(
                            meal.items,
                            style: TextStyle(
                              fontSize: 12.sp,
                              color: _gray,
                              height: 1.4,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SizedBox(height: 0.3.h),
                          Text(
                            '${meal.calories} kcal · ${meal.protein}g',
                            style: TextStyle(
                              fontSize: 11.5.sp,
                              color: _orange,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _recentAiSessionsSection(BuildContext context) {
    final sessionsAsync = ref.watch(recentAiSessionsProvider);
    final sessions = sessionsAsync.asData?.value ?? const [];
    if (sessions.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('ai_recent_sessions'.tr(context)),
        SizedBox(height: 1.5.h),
        Container(
          decoration: _cardDeco,
          child: Column(
            children: sessions.take(5).map((s) {
              final date =
                  (s['timestampIso'] as String?)?.split('T').first ?? '';
              return ListTile(
                dense: true,
                leading: Container(
                  width: 10.w,
                  height: 10.w,
                  decoration: BoxDecoration(
                    color: _accent.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const AppGlyph(PhosphorIconsDuotone.check,
                      color: _accent, size: 18),
                ),
                title: Text(
                  '${s['routineName'] ?? ''}',
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
                subtitle: Text(
                  '$date · ${s['completedSets'] ?? 0}/${s['totalSets'] ?? 0} · ${s['durationMinutes'] ?? 0}min',
                  style: TextStyle(fontSize: 12.sp, color: _gray),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}
