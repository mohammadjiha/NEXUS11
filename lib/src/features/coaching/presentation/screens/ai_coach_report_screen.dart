import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../smart_workout/presentation/widgets/exercise_feedback_sheet.dart';
import '../../domain/models/ai_coach_report.dart';
import 'ai_coach_live_screen.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

/// The form check's result, in the home palette: light page, white cards,
/// indigo for the score and anything you press.
class AICoachReportScreen extends StatelessWidget {
  final AICoachReport report;

  const AICoachReportScreen({super.key, required this.report});

  bool _isCritical(CoachIssue i) => i.severity.toLowerCase() == 'critical';

  @override
  Widget build(BuildContext context) {
    final criticalCount = report.issues.where(_isCritical).length;
    final warningCount = report.issues.length - criticalCount;
    final hasAlternative = report.recommendedAlternative != null && report.recommendedAlternative!.isNotEmpty;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: SafeArea(
          child: Column(
            children: [
              _topBar(context),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _scoreCard(context, criticalCount, warningCount),
                      SizedBox(height: 2.h),
                      if (report.coachFeedback.trim().isNotEmpty) ...[
                        _coachCard(context),
                        SizedBox(height: 2.h),
                      ],
                      if (hasAlternative) ...[
                        _alternativeCard(context),
                        SizedBox(height: 2.h),
                      ],
                      if (report.issues.isNotEmpty) ...[
                        _sectionTitle('issues_found'.tr(context), report.issues.length),
                        ...report.issues.map((issue) => _issueCard(context, issue)),
                        SizedBox(height: 0.8.h),
                      ],
                      if (report.goodPoints.isNotEmpty) ...[
                        _sectionTitle('what_you_did_well'.tr(context), report.goodPoints.length),
                        _goodPointsCard(),
                        SizedBox(height: 2.4.h),
                      ],
                      _tryAgainButton(context),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Top bar ────────────────────────────────────────────────────────────────

  Widget _topBar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 0),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: MaterialLocalizations.of(context).backButtonTooltip,
            child: Container(
              width: 12.w,
              height: 12.w,
              decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: Hp.cardShadow),
              child: Material(
                color: Hp.surface,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.of(context).maybePop(),
                  // AppGlyph mirrors arrowLeft in Arabic on its own.
                  child: Center(child: AppGlyph(PhosphorIconsDuotone.arrowLeft, size: 16.sp, color: Hp.ink)),
                ),
              ),
            ),
          ),
          Expanded(
            child: Text(
              'ai_coach_report'.tr(context),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w800, color: Hp.ink, letterSpacing: -0.3),
            ),
          ),
          SizedBox(width: 12.w),
        ],
      ),
    );
  }

  // ── Score ──────────────────────────────────────────────────────────────────

  Color _scoreColor(int score) {
    if (score >= 80) return Hp.good;
    if (score >= 50) return Hp.orange;
    return Hp.danger;
  }

  String _scoreVerdictKey(int score) {
    if (score >= 80) return 'form_verdict_great';
    if (score >= 50) return 'form_verdict_ok';
    return 'form_verdict_work';
  }

  Widget _scoreCard(BuildContext context, int criticalCount, int warningCount) {
    final score = report.formScore.clamp(0, 100);
    final color = _scoreColor(score);
    return Container(
      padding: EdgeInsets.all(5.w),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(6.w), boxShadow: Hp.cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 28.w,
                height: 28.w,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: score / 100),
                        duration: const Duration(milliseconds: 900),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, _) => CircularProgressIndicator(
                          value: v,
                          strokeWidth: 9,
                          strokeCap: StrokeCap.round,
                          color: color,
                          backgroundColor: Hp.fill,
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$score',
                          style: TextStyle(color: Hp.ink, fontSize: 26.sp, fontWeight: FontWeight.w900, letterSpacing: -1, height: 1),
                        ),
                        Text('/100', style: TextStyle(color: Hp.muted, fontSize: 11.sp, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(width: 5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      report.exerciseName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Hp.ink, fontSize: 18.sp, fontWeight: FontWeight.w900, letterSpacing: -0.3),
                    ),
                    SizedBox(height: 0.4.h),
                    Text(
                      _scoreVerdictKey(score).tr(context),
                      style: TextStyle(color: color == Hp.good ? Hp.goodText : color, fontSize: 12.5.sp, fontWeight: FontWeight.w800),
                    ),
                    SizedBox(height: 1.4.h),
                    Text('form_score'.tr(context), style: TextStyle(color: Hp.muted, fontSize: 11.5.sp, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 2.2.h),
          Row(
            children: [
              Expanded(
                child: _statTile(
                  icon: PhosphorIconsDuotone.repeat,
                  color: Hp.orange,
                  bg: Hp.orangeBg,
                  value: '${report.correctReps}/${report.totalReps}',
                  label: 'form_correct_reps'.tr(context),
                ),
              ),
              SizedBox(width: 2.5.w),
              Expanded(
                child: _statTile(
                  icon: PhosphorIconsDuotone.warning,
                  color: report.issues.isEmpty ? Hp.muted : Hp.danger,
                  bg: report.issues.isEmpty ? Hp.fill : Hp.dangerBg,
                  value: '${report.issues.length}',
                  label: criticalCount > 0
                      ? '$criticalCount ${'errors'.tr(context)} · $warningCount ${'warning'.tr(context)}'
                      : 'form_notes'.tr(context),
                ),
              ),
              SizedBox(width: 2.5.w),
              Expanded(
                child: _statTile(
                  icon: PhosphorIconsDuotone.checkCircle,
                  color: Hp.goodText,
                  bg: Hp.goodBg,
                  value: '${report.goodPoints.length}',
                  label: 'form_strengths'.tr(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statTile({
    required DuoIcon icon,
    required Color color,
    required Color bg,
    required String value,
    required String label,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 1.4.h),
      decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(4.w)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 7.w,
            height: 7.w,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(2.w)),
            alignment: Alignment.center,
            child: AppGlyph(icon, color: color, size: 12.sp),
          ),
          SizedBox(height: 0.9.h),
          Text(
            value,
            textDirection: TextDirection.ltr,
            style: TextStyle(color: Hp.ink, fontSize: 16.sp, fontWeight: FontWeight.w900, letterSpacing: -0.3),
          ),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Hp.muted, fontSize: 10.5.sp, fontWeight: FontWeight.w600, height: 1.3),
          ),
        ],
      ),
    );
  }

  // ── Coach ──────────────────────────────────────────────────────────────────

  Widget _coachCard(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(6.w), boxShadow: Hp.cardShadow),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _iconTile(PhosphorIconsDuotone.sparkle, Hp.orange, Hp.orangeBg),
          SizedBox(width: 3.5.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'form_coach_says'.tr(context),
                  style: TextStyle(color: Hp.orange, fontSize: 13.sp, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 0.6.h),
                Text(
                  report.coachFeedback,
                  style: TextStyle(color: Hp.ink, fontSize: 13.5.sp, height: 1.55, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Alternative ────────────────────────────────────────────────────────────

  Widget _alternativeCard(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: Hp.orange,
        borderRadius: BorderRadius.circular(6.w),
        boxShadow: Hp.orangeShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(3.5.w),
                ),
                alignment: Alignment.center,
                child: AppGlyph(PhosphorIconsDuotone.arrowsClockwise, color: Colors.white, size: 16.sp),
              ),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'suggested_alternative'.tr(context),
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 11.5.sp, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      "${'try_exercise'.tr(context)} ${report.recommendedAlternative}",
                      style: TextStyle(color: Colors.white, fontSize: 16.sp, fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          Text(
            'better_suited_mobility_form'.tr(context),
            style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 12.5.sp, height: 1.45),
          ),
          SizedBox(height: 1.8.h),
          SizedBox(
            height: 5.6.h,
            child: TextButton.icon(
              onPressed: () => _openSwapSheet(context),
              style: TextButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Hp.orange,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
              ),
              icon: AppGlyph(PhosphorIconsDuotone.arrowsLeftRight, color: Hp.orange, size: 14.sp),
              label: Text(
                'swap_leave_feedback'.tr(context),
                style: TextStyle(color: Hp.orange, fontSize: 13.5.sp, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openSwapSheet(BuildContext context) async {
    final result = await showModalBottomSheet<bool>(
      useSafeArea: true,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ExerciseFeedbackSheet(
        originalExercise: report.exerciseName,
        alternativeExercise: report.recommendedAlternative!,
      ),
    );
    if ((result ?? false) && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('feedback_saved_exercise_updated'.tr(context))),
      );
    }
  }

  // ── Issues and strengths ───────────────────────────────────────────────────

  Widget _sectionTitle(String title, int count) {
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 1.w, bottom: 1.2.h),
      child: Row(
        children: [
          Text(title, style: TextStyle(color: Hp.ink, fontSize: 15.sp, fontWeight: FontWeight.w900, letterSpacing: -0.2)),
          SizedBox(width: 2.w),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.2.h),
            decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(20)),
            child: Text('$count', style: TextStyle(color: Hp.muted, fontSize: 11.sp, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _iconTile(DuoIcon icon, Color color, Color bg) => Container(
        width: 11.w,
        height: 11.w,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(3.5.w)),
        alignment: Alignment.center,
        child: AppGlyph(icon, color: color, size: 16.sp),
      );

  Widget _issueCard(BuildContext context, CoachIssue issue) {
    final critical = _isCritical(issue);
    final color = critical ? Hp.danger : Hp.warn;
    final bg = critical ? Hp.dangerBg : Hp.warnBg;

    return Container(
      margin: EdgeInsets.only(bottom: 1.4.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(5.w), boxShadow: Hp.cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _iconTile(critical ? PhosphorIconsDuotone.warning : PhosphorIconsDuotone.info, color, bg),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.2.h),
                      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
                      child: Text(
                        (critical ? 'form_sev_critical' : 'form_sev_warning').tr(context),
                        style: TextStyle(color: color, fontSize: 10.5.sp, fontWeight: FontWeight.w800),
                      ),
                    ),
                    SizedBox(height: 0.6.h),
                    Text(
                      issue.title,
                      style: TextStyle(color: Hp.ink, fontSize: 14.5.sp, fontWeight: FontWeight.w800, height: 1.3),
                    ),
                    if (issue.description.isNotEmpty) ...[
                      SizedBox(height: 0.6.h),
                      Text(
                        issue.description,
                        style: TextStyle(color: Hp.muted, fontSize: 12.5.sp, height: 1.5),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (issue.fix.isNotEmpty) ...[
            SizedBox(height: 1.4.h),
            Container(
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(color: Hp.goodBg, borderRadius: BorderRadius.circular(3.5.w)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppIcon(AppIcons.splitAi, size: (15.sp) * 1.3),
                  SizedBox(width: 2.5.w),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${'form_fix'.tr(context)} ',
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                          TextSpan(text: issue.fix),
                        ],
                      ),
                      style: TextStyle(color: Hp.goodText, fontSize: 12.5.sp, fontWeight: FontWeight.w600, height: 1.45),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (issue.reps.isNotEmpty) ...[
            SizedBox(height: 1.2.h),
            Row(
              children: [
                AppGlyph(PhosphorIconsDuotone.repeat, color: Hp.muted, size: 12.sp),
                SizedBox(width: 1.5.w),
                Expanded(
                  child: Text(
                    '${'form_at_reps'.tr(context)} ${issue.reps.join('، ')}',
                    style: TextStyle(color: Hp.muted, fontSize: 11.5.sp, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _goodPointsCard() {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.6.h),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(5.w), boxShadow: Hp.cardShadow),
      child: Column(
        children: [
          for (var i = 0; i < report.goodPoints.length; i++) ...[
            Padding(
              padding: EdgeInsets.symmetric(vertical: 1.2.h),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 7.w,
                    height: 7.w,
                    decoration: const BoxDecoration(color: Hp.goodBg, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: AppGlyph(PhosphorIconsDuotone.check, color: Hp.goodText, size: 12.sp),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: 0.4.h),
                      child: Text(
                        report.goodPoints[i],
                        style: TextStyle(color: Hp.ink, fontSize: 13.sp, fontWeight: FontWeight.w600, height: 1.45),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (i < report.goodPoints.length - 1) const Divider(height: 1, thickness: 1, color: Hp.fill),
          ],
        ],
      ),
    );
  }

  // ── Again ──────────────────────────────────────────────────────────────────

  Widget _tryAgainButton(BuildContext context) {
    return Container(
      height: 6.4.h,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(4.w), boxShadow: Hp.orangeShadow),
      child: ElevatedButton.icon(
        onPressed: () => Navigator.pushReplacement(
          context,
          MaterialPageRoute<void>(builder: (_) => AICoachLiveScreen(exerciseName: report.exerciseName)),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: Hp.orange,
          foregroundColor: Hp.onOrange,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        ),
        icon: AppGlyph(PhosphorIconsDuotone.camera, size: 15.sp, color: Hp.onOrange),
        label: Text('form_try_again'.tr(context), style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.onOrange)),
      ),
    );
  }
}
