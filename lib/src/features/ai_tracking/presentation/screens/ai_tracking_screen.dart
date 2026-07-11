import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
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

  static const _bg = Color(0xFFF5F5F7);
  static const _ink = Color(0xFF1C1C1E);
  static const _gray = Color(0xFF8E8E93);
  static const _accent = Color(0xFF8E2DE2);
  static const _green = Color(0xFF34C759);
  static const _orange = Color(0xFFFF9500);
  static const _red = Color(0xFFFF3B30);
  static const _blue = Color(0xFF007AFF);

  @override
  void initState() {
    super.initState();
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
    final analysisAsync = ref.watch(latestAiAnalysisProvider);
    final analysis = analysisAsync.asData?.value;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        iconTheme: const IconThemeData(color: _ink),
        title: Text(
          'ai_tracking'.tr(context),
          style: TextStyle(
            color: _ink,
            fontWeight: FontWeight.w800,
            fontSize: 18.sp,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'ai_analyze_now'.tr(context),
            onPressed: _analyzing ? null : _analyzeNow,
            icon: _analyzing
                ? SizedBox(
                    width: 5.w,
                    height: 5.w,
                    child: const CircularProgressIndicator(
                        strokeWidth: 2, color: _accent),
                  )
                : const Icon(Icons.autorenew_rounded, color: _accent),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsetsDirectional.only(
              start: 5.w, end: 5.w, top: 1.h, bottom: 15.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _isolationNote(context),
              SizedBox(height: 2.h),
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
    );
  }

  // ── Pieces ──────────────────────────────────────────────────────────────────

  Widget _sectionTitle(String title) => Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 14.sp,
          fontWeight: FontWeight.w800,
          color: _gray,
          letterSpacing: 1.2,
        ),
      );

  BoxDecoration get _cardDeco => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.5.w),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      );

  Widget _isolationNote(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Row(
        children: [
          const Icon(Icons.lock_outline_rounded, color: _accent, size: 18),
          SizedBox(width: 2.5.w),
          Expanded(
            child: Text(
              'ai_isolated_note'.tr(context),
              style: TextStyle(
                fontSize: 12.5.sp,
                color: _accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _overviewSection(BuildContext context, AiTrackingAnalysis? analysis) {
    final workouts = ref.watch(workoutHistoryProvider);
    final body = ref.watch(bodyMetricsProvider).asData?.value;
    final health = ref.watch(_healthMetricsProvider).asData?.value;

    final weekCutoff = DateTime.now().subtract(const Duration(days: 7));
    final workouts7d = workouts.where((w) {
      final t = DateTime.tryParse(w.timestampIso ?? '');
      return t != null && t.isAfter(weekCutoff);
    }).length;

    final weightDelta = (body != null && body.weight > 0)
        ? body.weight - body.previousWeight
        : null;
    final hr = health?['heartRateBpm'];

    Widget chip(String label, String value, IconData icon, Color color) {
      return Expanded(
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.8.h, horizontal: 2.w),
          decoration: _cardDeco,
          child: Column(
            children: [
              Icon(icon, color: color, size: 20.sp),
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
          Icons.speed_rounded,
          _accent,
        ),
        SizedBox(width: 2.5.w),
        chip(
          'ai_workouts_7d'.tr(context),
          '$workouts7d',
          Icons.fitness_center_rounded,
          _blue,
        ),
        SizedBox(width: 2.5.w),
        chip(
          'ai_weight_change'.tr(context),
          weightDelta != null
              ? '${weightDelta >= 0 ? '+' : ''}${weightDelta.toStringAsFixed(1)}'
              : '—',
          Icons.monitor_weight_rounded,
          _green,
        ),
        SizedBox(width: 2.5.w),
        chip(
          'ai_latest_hr'.tr(context),
          hr != null ? '$hr' : '—',
          Icons.favorite_rounded,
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
          Icon(Icons.insights_rounded, color: _accent, size: 30.sp),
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
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(3.w)),
              padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 1.4.h),
            ),
            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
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
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF8E2DE2), Color(0xFF4A00E0)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(4.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_rounded,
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

  IconData _categoryIcon(String category) {
    switch (category) {
      case 'nutrition':
        return Icons.restaurant_rounded;
      case 'performance':
        return Icons.fitness_center_rounded;
      case 'heart':
        return Icons.favorite_rounded;
      case 'body':
        return Icons.monitor_weight_rounded;
      case 'recovery':
        return Icons.bedtime_rounded;
      default:
        return Icons.link_rounded;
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
            child: Icon(_categoryIcon(insight.category),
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
        ? Icons.swap_horiz_rounded
        : suggestion.type == 'nutrition'
            ? Icons.restaurant_rounded
            : Icons.tune_rounded;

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
                child: Icon(typeIcon, color: _green, size: 17.sp),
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
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w)),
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
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _red,
                      side: BorderSide(color: _red.withValues(alpha: 0.4)),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w)),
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
                    .withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(2.w),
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
          color: _accent.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(2.5.w),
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
                : const Icon(Icons.auto_awesome_rounded,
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
            const Icon(Icons.calendar_month_rounded, color: _gray),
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
        (s['timestampIso'] as String?)?.startsWith(todayKey) == true);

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
                      color: _accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(2.w),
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
                          color: _gray.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.lock_clock_rounded,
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
                              color: _green.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(3.w),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.check_circle_rounded,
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
                                  borderRadius: BorderRadius.circular(3.w)),
                              padding: EdgeInsets.symmetric(vertical: 1.3.h),
                            ),
                            icon: const Icon(Icons.play_arrow_rounded),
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
            const Icon(Icons.restaurant_rounded, color: _gray),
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
                  color: _orange.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(2.w),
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
                  color: _blue.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(2.w),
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
                decoration: BoxDecoration(
                  color: done
                      ? _green.withValues(alpha: 0.07)
                      : _bg,
                  borderRadius: BorderRadius.circular(3.w),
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
                      child: Icon(
                        Icons.check_rounded,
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
                  child: const Icon(Icons.check_rounded,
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
