part of '../coach_monitoring_screen.dart';

extension _CoachMonitoringScreenStateNutHero on _CoachMonitoringScreenState {
  Widget _buildNutHero(int cKcal, int tKcal, int cP, int cC, int cF, BuildContext context, {double waterMl = 0}) {
    int pct = tKcal > 0 ? ((cKcal / tKcal) * 100).clamp(0, 100).toInt() : 0;
    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Hp.hero, Hp.heroRaised],
        ),
        borderRadius: NxRadius.lgAll,
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TODAY · NUTRITION',
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: Colors.white.withValues(alpha: 0.5),
              letterSpacing: 0.5,
            ),
          ),
          SizedBox(height: 1.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$cKcal',
                    style: TextStyle(
                      fontSize: 34.sp,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      height: 1,
                    ),
                  ),
                  Text(
                    '${'coach_of_kcal_target'.tr(context)} $tKcal ${'coach_kcal'.tr(context)}',
                    style: TextStyle(
                      fontSize: 15.sp,
                      color: Colors.white.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
              Container(
                width: 20.w,
                height: 20.w,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Hp.good, width: 4),
                ),
                alignment: Alignment.center,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$pct%',
                      style: TextStyle(
                        fontSize: 18.sp,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'coach_eaten'.tr(context),
                      style: TextStyle(
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.5),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),
          Container(
            padding: EdgeInsets.only(top: 1.5.h),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
              ),
            ),
            child: Row(
              children: [
                _buildHeroStat(
                  '${cP}g',
                  'protein_upper'.tr(context),
                  valColor: const Color(0xFF5BA8FF),
                ),
                _buildHeroStatDivider(),
                _buildHeroStat(
                  '${cC}g',
                  'carbs_upper'.tr(context),
                  valColor: const Color(0xFFFFB347),
                ),
                _buildHeroStatDivider(),
                _buildHeroStat(
                  '${cF}g',
                  'fat_upper'.tr(context),
                  valColor: const Color(0xFFFF6B6B),
                ),
                _buildHeroStatDivider(),
                _buildHeroStat(
                  '${(waterMl / 1000).toStringAsFixed(1)}L',
                  'water_upper'.tr(context),
                  valColor: const Color(0xFF5BA8FF),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // TAB 4: PROGRESS
  // =========================================================================
  Widget _buildProgressTab(
    UserModel player,
    AsyncValue<BodyMetrics> metricsAsync,
    AsyncValue<List<CompletedSession>> historyAsync,
  ) {
    return metricsAsync.when(
      data: (metrics) {
        final history = historyAsync.value ?? [];
        return Column(
          children: [
            _buildProgressHero(player, metrics, history),
            _buildCard(
              title: 'body_metrics'.tr(context),
              icon: '⚖️',
              iconBg: Hp.blueBg,
              children: [
                _buildInfoRow(
                  'weight_label'.tr(context),
                  '${metrics.weight} kg',
                  color: Hp.good,
                ),
                _buildInfoRow(
                  'body_fat_label'.tr(context),
                  '${metrics.bodyFat}%',
                  color: Hp.good,
                ),
                _buildInfoRow(
                  'muscle_mass_label'.tr(context),
                  '${metrics.muscleMass} kg',
                  color: Hp.good,
                ),
              ],
            ),
            _buildCard(
              title: 'adherence'.tr(context),
              icon: '💪',
              iconBg: Hp.goodBg,
              children: [
                _buildProgressBarRow(
                  '✅',
                  'total_sessions_completed'.tr(context),
                  100,
                  Hp.good,
                  valText: '${history.length}',
                ),
              ],
            ),
            _buildCard(
              title: 'coach_notes'.tr(context),
              icon: '📝',
              iconBg: Hp.blueBg,
              children: [
                Padding(
                  padding: EdgeInsets.all(4.w),
                  child: Text(
                    'coach_keep_pushing_forward'.tr(context),
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: Hp.inkSoft,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
      loading: () => const SkeletonListPage(count: 5),
      error: (e, st) => Center(child: Text('${'error_prefix'.tr(context)}$e')),
    );
  }

  Widget _buildProgressHero(
    UserModel player,
    BodyMetrics metrics,
    List<CompletedSession> history,
  ) {
    final weightDiff = metrics.weight - metrics.initialWeight;
    final isLoss = weightDiff <= 0;

    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Hp.hero, Hp.heroRaised],
        ),
        borderRadius: NxRadius.lgAll,
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'coach_progress_overview'.tr(context),
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: Colors.white.withValues(alpha: 0.5),
              letterSpacing: 0.5,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            _displayName(player),
            style: TextStyle(
              fontSize: 20.sp,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: -0.4,
            ),
          ),
          SizedBox(height: 2.h),
          Row(
            children: [
              _buildHeroStat(
                '${isLoss ? weightDiff.toStringAsFixed(1) : "+${weightDiff.toStringAsFixed(1)}"} kg',
                'weight_change_upper'.tr(context),
              ),
              _buildHeroStat('${metrics.bodyFat}%', 'body_fat_upper'.tr(context)),
              _buildHeroStat('${metrics.muscleMass} kg', 'muscle_mass_upper'.tr(context)),
              _buildHeroStat('${history.length}', 'sessions_upper'.tr(context)),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _exportProgressReport(
    BuildContext context,
    UserModel player,
    BodyMetrics metrics,
    List<CompletedSession> history,
  ) async {
    _showToast('generating_pdf'.tr(context));
    final pdf = pw.Document();

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context pdfContext) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'NEXUS - ${'player_progress_report'.tr(context)}',
                style: pw.TextStyle(
                  fontSize: 24,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 20),
              pw.Text(
                '${'coach_player'.tr(context)}: ${_displayName(player)}',
                style: const pw.TextStyle(fontSize: 18),
              ),
              pw.Text(
                '${'date'.tr(context)}: ${AppIntl.date(context, DateTime.now())}',
                style: const pw.TextStyle(fontSize: 14),
              ),
              pw.SizedBox(height: 30),
              pw.Text(
                'body_metrics'.tr(context),
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Divider(),
              pw.Text(
                '${'weight'.tr(context)}: ${metrics.weight > 0 ? metrics.weight : "N/A"} ${'kg'.tr(context)}',
              ),
              pw.Text(
                '${'initial_weight'.tr(context)}: ${metrics.initialWeight > 0 ? metrics.initialWeight : "N/A"} ${'kg'.tr(context)}',
              ),
              pw.Text(
                '${'body_fat'.tr(context)}: ${metrics.bodyFat > 0 ? metrics.bodyFat : "N/A"} %',
              ),
              pw.Text(
                '${'muscle_mass'.tr(context)}: ${metrics.muscleMass > 0 ? metrics.muscleMass : "N/A"} ${'kg'.tr(context)}',
              ),
              pw.SizedBox(height: 20),
              pw.Text(
                'training_data'.tr(context),
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Divider(),
              pw.Text(
                '${'total_sessions_completed'.tr(context)}: ${history.length}',
              ),
            ],
          );
        },
      ),
    );

    await Printing.sharePdf(
      bytes: await pdf.save(),
      filename: '${_displayName(player).replaceAll(" ", "_")}_progress.pdf',
    );
  }

  // =========================================================================
  // SHARED UI
  // =========================================================================

  Widget _buildFeedbackForm(
    UserModel player,
    String id,
    String title,
    TextEditingController controller,
    String selected,
    void Function(String) onSelect, {
    List<String>? opts,
  }) {
    final options =
        opts ??
        [
          '💬 General',
          '✅ Plan',
          '🍗 Nutrition',
          '🏆 Motivation',
          '⚠️ Warning',
        ];
    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, 2.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EmojiLabel(
            title,
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w800,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 1.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: options.map((opt) {
              final sel = selected == opt;
              return GestureDetector(
                onTap: () => onSelect(opt),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 0.8.h,
                  ),
                  decoration: BoxDecoration(
                    color: sel
                        ? Hp.ink
                        : Hp.fill,
                    borderRadius: BorderRadius.circular(4.w),
                    border: Border.all(
                      color: sel
                          ? Hp.ink
                          : Hp.line,
                    ),
                  ),
                  child: EmojiLabel(
                    opt,
                    color: sel ? Colors.white : null,
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: sel ? Colors.white : Hp.muted,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          SizedBox(height: 1.5.h),
          TextField(
            controller: controller,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'write_feedback_to'.trP(context, {'name': _displayName(player)}),
              hintStyle: TextStyle(
                color: Hp.faint,
                fontSize: 14.sp,
              ),
              filled: true,
              fillColor: Hp.fill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(3.w),
                borderSide: const BorderSide(color: Hp.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(3.w),
                borderSide: const BorderSide(color: Hp.line),
              ),
            ),
          ),
          SizedBox(height: 1.5.h),
          GestureDetector(
            onTap: _sendingFeedback.contains(controller) ? null : () async {
              final text = controller.text.trim();
              if (text.isEmpty) {
                _showToast('please_write_message_first'.tr(context));
                return;
              }
              _rebuild(() => _sendingFeedback.add(controller));
              try {
                await ref.read(coachRepositoryProvider).sendAlert(
                  player.uid, selected, text, type: 'feedback',
                );
                if (!mounted) return;
                if (controller.text.trim() == text) controller.clear();
                _showToast('feedback_sent_to'.trP(context, {'name': _displayName(player)}));
              } catch (error, stack) {
                reportSilentError(error, stack, 'coach.monitoring.sendFeedback');
                if (mounted) {
                  _showToast(L.t('Could not send. Your message is kept; try again.',
                      'تعذّر الإرسال. رسالتك محفوظة بالخانة؛ حاول مرة ثانية.'));
                }
              } finally {
                if (mounted) _rebuild(() => _sendingFeedback.remove(controller));
              }
            },
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(vertical: 1.5.h),
              decoration: BoxDecoration(
                color: Hp.blueText,
                borderRadius: BorderRadius.circular(3.w),
              ),
              alignment: Alignment.center,
              child: Text(
                'coach_send_feedback'.tr(context),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard({
    required String title,
    required String icon,
    Color? iconBg,
    String? actionText,
    VoidCallback? onAction,
    required List<Widget> children,
  }) {
    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, 2.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.h),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    if (iconBg != null)
                      Container(
                        width: 10.w,
                        height: 10.w,
                        decoration: BoxDecoration(
                          color: iconBg,
                          borderRadius: BorderRadius.circular(2.w),
                        ),
                        alignment: Alignment.center,
                        child: AppGlyph.emoji(icon, size: 18.sp),
                      ),
                    if (iconBg != null) SizedBox(width: 2.w),
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                  ],
                ),
                if (actionText != null && onAction != null)
                  GestureDetector(
                    onTap: onAction,
                    child: Text(
                      actionText,
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.blueText,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }

  Widget _buildInfoRow(String key, String value, {Color? color}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Hp.fill, width: 0.5)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            key,
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w500,
              color: Hp.muted,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: color ?? Hp.ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressBarRow(
    String icon,
    String title,
    int percentage,
    Color color, {
    String? valText,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Hp.fill, width: 0.5)),
      ),
      child: Row(
        children: [
          AppGlyph.emoji(icon, size: 22.sp),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.ink,
                  ),
                ),
                SizedBox(height: 0.5.h),
                Container(
                  height: 0.8.h,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(1.h),
                  ),
                  child: FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: percentage / 100,
                    child: Container(
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(1.h),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 3.w),
          SizedBox(
            width: 10.w,
            child: Text(
              valText ?? '$percentage%',
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showToast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  String _displayName(UserModel? player) {
    if (player == null) return 'player_label'.tr(context);
    final name = [
      player.firstName,
      player.lastName,
    ].where((p) => p != null && p.trim().isNotEmpty).join(' ');
    return name.isEmpty ? 'player_label'.tr(context) : name;
  }
}
