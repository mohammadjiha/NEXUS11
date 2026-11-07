part of '../ai_tracking_screen.dart';

extension _AiTrackingScreenStateRunDaily on _AiTrackingScreenState {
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
    if (pending) _rebuild(() => _analyzing = true);
    await service.runDailyIfNeeded(
      user.uid,
      languageCode: lang,
      followedPlan: ref.read(followedWeeklyPlanProvider),
    );
    if (mounted && pending) _rebuild(() => _analyzing = false);
  }

  Future<void> _analyzeNow() async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null || _analyzing) return;
    _rebuild(() => _analyzing = true);
    final lang = Localizations.localeOf(context).languageCode;
    final outcome = await ref.read(aiTrackingServiceProvider).analyzeNow(
          user.uid,
          languageCode: lang,
          followedPlan: ref.read(followedWeeklyPlanProvider),
        );
    if (!mounted) return;
    _rebuild(() => _analyzing = false);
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

  Widget _content(String text, TextStyle style, {int? maxLines}) => SizedBox(
        width: double.infinity,
        child: Text(
          text,
          textDirection: _AiTrackingScreenState._dirOf(text),
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
          style: style,
        ),
      );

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
                  _AiTrackingScreenState._tTitle,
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
                  _AiTrackingScreenState._tSubtitle,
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
                      _AiTrackingScreenState._tReadiness,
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
              _AiTrackingScreenState._tNotice,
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
}
