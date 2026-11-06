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
    final service = ref.read(aiTrackingServiceProvider);
    // Show "analysing…" only when the model is actually called: no analysis
    // yet today, or today's is in the other language.
    bool pending = false;
    try {
      pending = await service.dailyRunPending(user.uid, lang);
    } catch (e, st) {
      reportSilentError(e, st, 'aiTracking.dailyRunPending');
    }
    if (!mounted) return;
    if (pending) setState(() => _analyzing = true);
    await service.runDailyIfNeeded(
      user.uid,
      languageCode: lang,
      followedPlan: ref.read(followedWeeklyPlanProvider),
    );
    if (mounted && pending) setState(() => _analyzing = false);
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

  Widget _content(String text, TextStyle style, {int? maxLines}) => SizedBox(
        width: double.infinity,
        child: Text(
          text,
          textDirection: _dirOf(text),
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
          style: style,
        ),
      );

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

  /// Round chips and a centred title on the page itself, as on the
  /// supplements and health screens — no black slab across the top.
  Widget _header(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 0),
      child: Row(
        children: [
          _chip(
            label: MaterialLocalizations.of(context).backButtonTooltip,
            icon: PhosphorIconsDuotone.arrowLeft,
            onTap: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Column(
              children: [
                Text(
                  _tTitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                    letterSpacing: -0.3,
                  ),
                ),
                SizedBox(height: 0.2.h),
                Text(
                  _tSubtitle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.muted,
                  ),
                ),
              ],
            ),
          ),
          // The one control on this page that costs a model call, so it is
          // the filled one.
          _chip(
            label: 'ai_analyze_now'.tr(context),
            icon: PhosphorIconsDuotone.arrowsClockwise,
            onTap: _analyzing ? null : _analyzeNow,
            busy: _analyzing,
            filled: true,
          ),
        ],
      ),
    );
  }

  Widget _chip({
    required String label,
    required DuoIcon icon,
    required VoidCallback? onTap,
    bool busy = false,
    bool filled = false,
  }) {
    final fg = filled ? Hp.onOrange : Hp.ink;
    return Semantics(
      button: true,
      label: label,
      child: SizedBox(
        width: 12.w,
        height: 12.w,
        child: Material(
          color: filled ? Hp.orange : Hp.surface,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Center(
              child: busy
                  ? SizedBox(
                      width: 4.5.w,
                      height: 4.5.w,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: fg),
                    )
                  : AppGlyph(icon, size: 16.sp, color: fg),
            ),
          ),
        ),
      ),
    );
  }

  // ── Pieces ──────────────────────────────────────────────────────────────────

  /// Icon, title, and either a count or an action on the far side.
  /// No toUpperCase and no letter-spacing: neither works on Arabic.
  Widget _sectionTitle(String title,
      {required DuoIcon icon, int? count, Widget? trailing}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(1.w, 3.h, 1.w, 1.2.h),
      child: Row(
        children: [
          AppGlyph(icon, size: 16.sp, color: Hp.orange),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w800,
                color: Hp.ink,
                letterSpacing: -0.3,
              ),
            ),
          ),
          if (trailing != null)
            trailing
          else if (count != null)
            Text(
              '$count',
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w800,
                color: Hp.muted,
              ),
            ),
        ],
      ),
    );
  }

  /// White card with the home shadow, on the #F8F9FC page.
  BoxDecoration get _cardDeco => BoxDecoration(
        color: Hp.surface,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
      );

  /// A rounded-square icon tile, as on the supplements rows.
  Widget _iconTile(DuoIcon icon, Color fg, Color bg, {double? size}) =>
      Container(
        width: size ?? 11.5.w,
        height: size ?? 11.5.w,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(3.5.w),
        ),
        alignment: Alignment.center,
        child: AppGlyph(icon, color: fg, size: 17.sp),
      );

  /// The navy card at the top: readiness ring, the date of the analysis and
  /// its summary. Also where "analysing…" and "no analysis yet" live, so the
  /// top of the page never jumps between three different blocks.
  Widget _heroCard(BuildContext context, AiTrackingAnalysis? analysis) {
    final score = analysis?.score.clamp(0, 100);
    final ringColor = score == null
        ? Hp.onHeroAccent
        : score >= 70
            ? Hp.goodOnHero
            : score >= 40
                ? Hp.onHeroAccent
                : const Color(0xFFFCA5A5);

    Widget body;
    if (_analyzing) {
      body = Row(
        children: [
          SizedBox(
            width: 5.w,
            height: 5.w,
            child: const CircularProgressIndicator(
                strokeWidth: 2, color: Hp.onHeroAccent),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Text(
              'ai_analyzing'.tr(context),
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ],
      );
    } else if (analysis == null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ai_no_analysis'.tr(context),
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 0.6.h),
          Text(
            'ai_no_analysis_desc'.tr(context),
            style: TextStyle(
              fontSize: 12.5.sp,
              color: Hp.onHeroMuted,
              height: 1.45,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 1.8.h),
          ElevatedButton.icon(
            onPressed: _analyzeNow,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Hp.ink,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99)),
              padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.3.h),
            ),
            icon: const AppGlyph(PhosphorIconsDuotone.sparkle,
                size: 18, color: Hp.orange),
            label: Text(
              'ai_analyze_now'.tr(context),
              style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      );
    } else {
      body = _content(
        analysis.summary,
        TextStyle(
          color: Colors.white,
          fontSize: 13.5.sp,
          fontWeight: FontWeight.w500,
          height: 1.55,
        ),
      );
    }

    return Container(
      padding: EdgeInsets.all(5.w),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.circular(6.w),
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 17.w,
                height: 17.w,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: (score ?? 0) / 100),
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, _) => CircularProgressIndicator(
                          value: v,
                          strokeWidth: 5,
                          strokeCap: StrokeCap.round,
                          backgroundColor: Hp.heroRaised,
                          color: ringColor,
                        ),
                      ),
                    ),
                    score == null
                        ? AppGlyph(PhosphorIconsDuotone.gauge,
                            size: 20.sp, color: Hp.onHeroAccent)
                        : Text(
                            '$score',
                            style: TextStyle(
                              fontSize: 18.sp,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                  ],
                ),
              ),
              SizedBox(width: 4.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _tReadiness,
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: 0.4.h),
                    Row(
                      children: [
                        AppGlyph(PhosphorIconsDuotone.sparkle,
                            size: 12.sp, color: Hp.onHeroAccent),
                        SizedBox(width: 1.5.w),
                        Flexible(
                          child: Text(
                            analysis == null
                                ? L.t('Powered by AI', 'بالذكاء الاصطناعي')
                                : '${'ai_last_updated'.tr(context)} · ${analysis.dateStr}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w600,
                              color: Hp.onHeroMuted,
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
          SizedBox(height: 2.h),
          Container(height: 1, color: Hp.heroRaised),
          SizedBox(height: 2.h),
          body,
        ],
      ),
    );
  }

  /// Three measured numbers. These come straight from the player's data,
  /// not from the model — readiness, the model's number, is on the hero.
  Widget _statsRow(BuildContext context) {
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

    Widget stat(String label, String value, String? unit, DuoIcon icon,
        Color fg, Color bg) {
      return Expanded(
        child: Container(
          padding: EdgeInsets.all(3.2.w),
          decoration: _cardDeco,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _iconTile(icon, fg, bg, size: 9.w),
              SizedBox(height: 1.2.h),
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: value,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.ink,
                    ),
                  ),
                  if (unit != null)
                    TextSpan(
                      text: ' $unit',
                      style: TextStyle(
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w700,
                        color: Hp.muted,
                      ),
                    ),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              SizedBox(height: 0.2.h),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.sp,
                  color: Hp.muted,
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
        stat(
          L.t('Workouts · 7d', 'تمارين · ٧ أيام'),
          '$workouts7d',
          null,
          PhosphorIconsDuotone.barbell,
          Hp.orange,
          Hp.orangeBg,
        ),
        SizedBox(width: 2.5.w),
        stat(
          L.t('Weight change', 'تغيّر الوزن'),
          weightDelta != null
              ? '${weightDelta >= 0 ? '+' : ''}${weightDelta.toStringAsFixed(1)}'
              : '—',
          weightDelta != null ? L.t('kg', 'كغ') : null,
          PhosphorIconsDuotone.scales,
          Hp.goodText,
          Hp.goodBg,
        ),
        SizedBox(width: 2.5.w),
        stat(
          L.t('Heart rate', 'النبض'),
          hr != null ? '$hr' : '—',
          hr != null ? L.t('bpm', 'ن/د') : null,
          PhosphorIconsDuotone.heartbeat,
          Hp.danger,
          Hp.dangerBg,
        ),
      ],
    );
  }

  /// Small line at the foot of the page: the reassurance the old header
  /// shouted in its subtitle.
  Widget _notice() => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AppGlyph(PhosphorIconsDuotone.shieldCheck,
              size: 13.sp, color: Hp.muted),
          SizedBox(width: 1.5.w),
          Flexible(
            child: Text(
              _tNotice,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5.sp,
                color: Hp.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      );

  DuoIcon _categoryIcon(String category) {
    switch (category) {
      case 'nutrition':
        return PhosphorIconsDuotone.forkKnife;
      case 'performance':
        return PhosphorIconsDuotone.barbell;
      case 'heart':
        return PhosphorIconsDuotone.heartbeat;
      case 'body':
        return PhosphorIconsDuotone.scales;
      case 'recovery':
        return PhosphorIconsDuotone.moon;
      default:
        return PhosphorIconsDuotone.link;
    }
  }

  (Color, Color) _severityColors(String severity) {
    switch (severity) {
      case 'critical':
        return (Hp.danger, Hp.dangerBg);
      case 'warning':
        return (Hp.warn, Hp.warnBg);
      default:
        return (Hp.orange, Hp.orangeBg);
    }
  }

  Widget _insightCard(BuildContext context, AiInsight insight,
      {bool isAlert = false}) {
    final (fg, bg) = isAlert
        ? _severityColors(insight.severity)
        : (Hp.orange, Hp.orangeBg);
    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.all(4.w),
      decoration: _cardDeco,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _iconTile(_categoryIcon(insight.category), fg, bg),
          SizedBox(width: 3.5.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _content(
                  insight.title,
                  TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                    height: 1.3,
                  ),
                ),
                SizedBox(height: 0.5.h),
                _content(
                  insight.body,
                  TextStyle(
                    fontSize: 12.5.sp,
                    color: Hp.muted,
                    height: 1.5,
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
        if (!mounted || !context.mounted) return;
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
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.all(4.w),
      decoration: _cardDeco,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _iconTile(typeIcon, Hp.orange, Hp.orangeBg),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _content(
                      suggestion.title,
                      TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                        height: 1.3,
                      ),
                    ),
                    SizedBox(height: 0.5.h),
                    _content(
                      suggestion.reason,
                      TextStyle(
                        fontSize: 12.5.sp,
                        color: Hp.muted,
                        height: 1.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (suggestion.advice != null &&
                        suggestion.advice!.isNotEmpty) ...[
                      SizedBox(height: 1.h),
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(3.w),
                        decoration: BoxDecoration(
                          color: Hp.fill,
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        child: _content(
                          suggestion.advice!,
                          TextStyle(
                            fontSize: 12.5.sp,
                            color: Hp.inkSoft,
                            height: 1.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    if (suggestion.type == 'exercise_swap' &&
                        suggestion.newExercise != null) ...[
                      SizedBox(height: 1.h),
                      Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 3.w, vertical: 0.8.h),
                        decoration: BoxDecoration(
                          color: Hp.orangeBg,
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        child: Text(
                          // Exercise names are English in the data, so
                          // this line reads left to right whatever the app
                          // language is.
                          '${suggestion.oldExerciseName ?? ''} → '
                          '${suggestion.newExercise!.name} '
                          '(${suggestion.newExercise!.sets}x${suggestion.newExercise!.reps})',
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            color: Hp.orangeText,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (suggestion.day != null) ...[
                        SizedBox(height: 0.5.h),
                        Text(
                          _dayName(suggestion.day!),
                          style: TextStyle(
                            fontSize: 11.5.sp,
                            color: Hp.muted,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.6.h),
          if (suggestion.isPending)
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: applying ? null : () => respond(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Hp.orange,
                      foregroundColor: Hp.onOrange,
                      elevation: 0,
                      padding: EdgeInsets.symmetric(vertical: 1.4.h),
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
                                fontSize: 13.sp, fontWeight: FontWeight.w800),
                          ),
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: TextButton(
                    onPressed: applying ? null : () => respond(false),
                    style: TextButton.styleFrom(
                      foregroundColor: Hp.inkSoft,
                      backgroundColor: Hp.fill,
                      padding: EdgeInsets.symmetric(vertical: 1.4.h),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99)),
                    ),
                    child: Text(
                      'ai_reject'.tr(context),
                      style: TextStyle(
                          fontSize: 13.sp, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            )
          else
            Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.7.h),
              decoration: BoxDecoration(
                color: suggestion.isAccepted ? Hp.goodBg : Hp.fill,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppGlyph(
                    suggestion.isAccepted
                        ? PhosphorIconsDuotone.checkCircle
                        : PhosphorIconsDuotone.x,
                    size: 13.sp,
                    color: suggestion.isAccepted ? Hp.goodText : Hp.muted,
                  ),
                  SizedBox(width: 1.5.w),
                  Text(
                    (suggestion.isAccepted ? 'ai_accepted' : 'ai_rejected')
                        .tr(context),
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w800,
                      color: suggestion.isAccepted ? Hp.goodText : Hp.muted,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ── AI plan + in-page player ────────────────────────────────────────────────

  static const _dayOrder = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

  /// «ولّد خطة AI»: NEXUS's own model builds the week from the player's
  /// training profile (ai_model_plan.dart). What the app doesn't know, it
  /// asks for first.
  Future<void> _generatePlan() async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null || _generatingPlan) return;
    setState(() => _generatingPlan = true);
    final builder = ref.read(aiModelPlanBuilderProvider);
    AiPlanAnswers? answers;
    try {
      final asks = await builder.missing();
      if (!mounted) return;
      if (asks.isNotEmpty) {
        answers = await showAiPlanInputsSheet(context, asks);
        if (answers == null) return; // closed: nothing to build
      }
      final status = await builder.build(answers: answers);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch (status) {
            AiModelPlanStatus.ok => 'ai_plan_generated'.tr(context),
            AiModelPlanStatus.needsInput => L.t(
                'A few details are still missing — try again.',
                'لسا في معلومات ناقصة، جرّب كمان مرة.'),
            AiModelPlanStatus.failed => 'ai_generation_failed'.tr(context),
          }),
        ),
      );
    } finally {
      if (mounted) setState(() => _generatingPlan = false);
    }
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
                      color: isToday ? _accent : Hp.orangeBg,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      _dayName(day),
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w800,
                        color: isToday ? Hp.onOrange : _accent,
                      ),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: _content(
                      routine.routineName,
                      TextStyle(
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
                textDirection: _dirOf(routine.exercises
                    .map((e) => e.name)
                    .join(' ')),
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
                          color: Hp.fill,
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
                              color: Hp.goodBg,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AppGlyph(PhosphorIconsDuotone.checkCircle,
                                    color: Hp.goodText, size: 16.sp),
                                SizedBox(width: 2.w),
                                Text(
                                  'ai_done_today'.tr(context),
                                  style: TextStyle(
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w700,
                                    color: Hp.goodText,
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
                                  // The app's own workout screen: video,
                                  // how-to, rest timer, last week's numbers.
                                  builder: (_) => ActiveSessionScreen(
                                    routine: routine,
                                    aiTrackingDay: day,
                                  ),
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
                  color: Hp.warnBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${plan.totalCalories} ${L.t('kcal', 'سعرة')}',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.warn,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.5.h),
                decoration: BoxDecoration(
                  color: Hp.orangeBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${plan.totalProtein}${L.t('g', 'غ')} ${'ai_protein'.tr(context)}',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.orangeText,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                '${ticks.length}/${plan.meals.length}',
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: ticks.length == plan.meals.length
                      ? Hp.goodText
                      : Hp.muted,
                ),
              ),
            ],
          ),
          if (plan.note.isNotEmpty) ...[
            SizedBox(height: 1.h),
            Text(
              plan.note,
              textDirection: _dirOf(plan.note),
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
                      if (willComplete && mounted && context.mounted) {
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
                  color: done ? Hp.goodBg : Hp.fill,
                  borderRadius: BorderRadius.circular(4.w),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 8.w,
                      height: 8.w,
                      decoration: BoxDecoration(
                        color: done ? _green : Hp.surface,
                        shape: BoxShape.circle,
                        border: done
                            ? null
                            : Border.all(color: Hp.faint, width: 2),
                      ),
                      child: AppGlyph(
                        PhosphorIconsDuotone.check,
                        size: 15.sp,
                        color: done ? Colors.white : Colors.transparent,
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
                                  textDirection: _dirOf(meal.name),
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
                            textDirection: _dirOf(meal.items),
                            style: TextStyle(
                              fontSize: 12.sp,
                              color: _gray,
                              height: 1.4,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SizedBox(height: 0.3.h),
                          Text(
                            '${meal.calories} ${L.t('kcal', 'سعرة')} · ${meal.protein}${L.t('g', 'غ')} ${'ai_protein'.tr(context)}',
                            style: TextStyle(
                              fontSize: 11.5.sp,
                              color: Hp.warn,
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
        _sectionTitle(_tSessions,
            icon: PhosphorIconsDuotone.clockCounterClockwise,
            count: sessions.length > 5 ? 5 : sessions.length),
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
                    color: Hp.goodBg,
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  child: const AppGlyph(PhosphorIconsDuotone.check,
                      color: Hp.goodText, size: 18),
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
                  '$date · ${s['completedSets'] ?? 0}/${s['totalSets'] ?? 0} · ${s['durationMinutes'] ?? 0} ${L.t('min', 'د')}',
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
