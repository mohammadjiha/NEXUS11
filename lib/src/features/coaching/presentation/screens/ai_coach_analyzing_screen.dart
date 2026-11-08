import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../providers/ai_coach_provider.dart';
import '../../services/form_keyframes.dart';
import '../../services/pose_track.dart';
import 'ai_coach_report_screen.dart';

class AICoachAnalyzingScreen extends ConsumerStatefulWidget {
  /// The points tracked during the set (no video is recorded).
  final PoseTrack track;

  /// Small grey frames from the set, and how far to turn them upright.
  final KeyFrameBuffer? keyFrames;
  final int rotationDeg;
  final String exerciseName;

  const AICoachAnalyzingScreen({
    super.key,
    required this.track,
    this.keyFrames,
    this.rotationDeg = 0,
    required this.exerciseName,
  });

  @override
  ConsumerState<AICoachAnalyzingScreen> createState() =>
      _AICoachAnalyzingScreenState();
}

class _AICoachAnalyzingScreenState
    extends ConsumerState<AICoachAnalyzingScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref
          .read(aiCoachProvider.notifier)
          .analyzeMovement(
            widget.track,
            widget.exerciseName,
            keyFrames: widget.keyFrames,
            rotationDeg: widget.rotationDeg,
          );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(aiCoachProvider);

    ref.listen<AICoachState>(aiCoachProvider, (previous, next) {
      if (next.status == AICoachStateStatus.success && next.report != null) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute<void>(
            builder: (_) => AICoachReportScreen(report: next.report!),
          ),
        );
      }
      // Error is shown inline — no pop so the user can retry without losing context.
    });

    // ── Error state — show retry UI ───────────────────────────────────────────
    if (state.status == AICoachStateStatus.error) {
      return _buildErrorView(context, state.errorMessage);
    }

    // ── Analyzing state ───────────────────────────────────────────────────────
    final pct = state.progress.clamp(0.0, 1.0);
    return _page(
      context,
      children: [
        Center(
          child: SizedBox(
            width: 26.w,
            height: 26.w,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: pct < 0.1 ? null : pct,
                    strokeWidth: 5,
                    strokeCap: StrokeCap.round,
                    color: Hp.orange,
                    backgroundColor: Hp.orangeBg,
                  ),
                ),
                Container(
                  width: 18.w,
                  height: 18.w,
                  decoration: BoxDecoration(color: Hp.orangeBg, borderRadius: BorderRadius.circular(6.w)),
                  alignment: Alignment.center,
                  child: AppGlyph(PhosphorIconsDuotone.sparkle, color: Hp.orange, size: 26.sp),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 2.4.h),
        Text(
          'ai_coach_analyzing'.tr(context),
          textAlign: TextAlign.center,
          style: TextStyle(color: Hp.ink, fontSize: 19.sp, fontWeight: FontWeight.w900, letterSpacing: -0.3),
        ),
        SizedBox(height: 0.8.h),
        Text(
          "${'processing_video_prefix'.tr(context)} ${widget.exerciseName.toLowerCase()} ${'processing_video_suffix'.tr(context)}",
          textAlign: TextAlign.center,
          style: TextStyle(color: Hp.muted, fontSize: 12.5.sp, height: 1.5),
        ),
        SizedBox(height: 2.4.h),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: pct.clamp(0.1, 1.0),
            minHeight: 0.9.h,
            color: Hp.orange,
            backgroundColor: Hp.orangeBg,
          ),
        ),
        SizedBox(height: 1.h),
        Row(
          children: [
            Expanded(
              child: Text(
                'detecting_joint_angles'.tr(context),
                style: TextStyle(color: Hp.muted, fontSize: 12.sp, fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              '${(pct * 100).toInt()}%',
              textDirection: TextDirection.ltr,
              style: TextStyle(color: Hp.orange, fontSize: 12.5.sp, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        SizedBox(height: 2.6.h),
        _buildStepRow('video_uploaded_successfully'.tr(context), state.progress > 0.1, state.progress >= 0.3),
        SizedBox(height: 1.h),
        _buildStepRow('pose_landmarks_extracted'.tr(context), state.progress >= 0.3, state.progress >= 0.6),
        SizedBox(height: 1.h),
        _buildStepRow('gemini_vision_analyzing_form'.tr(context), state.progress >= 0.6, false),
      ],
    );
  }

  /// Light page in the home palette: a round white back button and one
  /// white card in the middle.
  Widget _page(BuildContext context, {required List<Widget> children}) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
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
                        'form_check_title'.tr(context),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w800, color: Hp.ink, letterSpacing: -0.3),
                      ),
                    ),
                    SizedBox(width: 12.w),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
                    child: Container(
                      padding: EdgeInsets.fromLTRB(5.w, 3.5.h, 5.w, 2.6.h),
                      decoration: BoxDecoration(
                        color: Hp.surface,
                        borderRadius: BorderRadius.circular(6.w),
                        boxShadow: Hp.cardShadow,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: children,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Error view ──────────────────────────────────────────────────────────────

  Widget _buildErrorView(BuildContext context, String? errorMessage) {
    String msg = errorMessage ?? 'unknown_error'.tr(context);
    if (msg.contains('Exception: ')) msg = msg.replaceAll('Exception: ', '');

    return _page(
      context,
      children: [
        Center(
          child: Container(
            width: 22.w,
            height: 22.w,
            decoration: BoxDecoration(color: Hp.dangerBg, borderRadius: BorderRadius.circular(7.w)),
            alignment: Alignment.center,
            child: AppGlyph(PhosphorIconsDuotone.warningCircle, color: Hp.danger, size: 28.sp),
          ),
        ),
        SizedBox(height: 2.4.h),
        Text(
          'analysis_failed'.tr(context),
          textAlign: TextAlign.center,
          style: TextStyle(color: Hp.ink, fontSize: 19.sp, fontWeight: FontWeight.w900, letterSpacing: -0.3),
        ),
        SizedBox(height: 1.4.h),
        Container(
          padding: EdgeInsets.all(3.5.w),
          decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(4.w)),
          child: Text(
            msg,
            textAlign: TextAlign.center,
            style: TextStyle(color: Hp.inkSoft, fontSize: 12.sp, height: 1.5),
          ),
        ),
        SizedBox(height: 2.8.h),
        Container(
          height: 6.4.h,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(4.w), boxShadow: Hp.orangeShadow),
          child: ElevatedButton.icon(
            onPressed: () {
              ref.read(aiCoachProvider.notifier).analyzeMovement(
                    widget.track,
                    widget.exerciseName,
                    keyFrames: widget.keyFrames,
                    rotationDeg: widget.rotationDeg,
                  );
            },
            icon: AppGlyph(PhosphorIconsDuotone.arrowClockwise, size: 15.sp, color: Hp.onOrange),
            label: Text('retry'.tr(context), style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.onOrange)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Hp.orange,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
            ),
          ),
        ),
        SizedBox(height: 1.2.h),
        SizedBox(
          height: 6.2.h,
          child: TextButton(
            onPressed: () => Navigator.pop(context),
            style: TextButton.styleFrom(
              foregroundColor: Hp.orange,
              backgroundColor: Hp.orangeBg,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
            ),
            child: Text('go_back'.tr(context), style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w800)),
          ),
        ),
      ],
    );
  }

  /// One step of the analysis: grey until it starts, an indigo spinner while
  /// it runs, a green tick once the next one has begun.
  Widget _buildStepRow(String text, bool started, bool done) {
    final Widget mark;
    if (done) {
      mark = Container(
        width: 8.w,
        height: 8.w,
        decoration: const BoxDecoration(color: Hp.goodBg, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: AppGlyph(PhosphorIconsDuotone.check, color: Hp.goodText, size: 13.sp),
      );
    } else if (started) {
      mark = SizedBox(
        width: 8.w,
        height: 8.w,
        child: Padding(
          padding: EdgeInsets.all(1.5.w),
          child: const CircularProgressIndicator(strokeWidth: 2.5, color: Hp.orange),
        ),
      );
    } else {
      mark = Container(
        width: 8.w,
        height: 8.w,
        decoration: const BoxDecoration(color: Hp.fill, shape: BoxShape.circle),
      );
    }
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.2.h),
      decoration: BoxDecoration(
        color: started ? Hp.fill : Hp.surface,
        borderRadius: BorderRadius.circular(4.w),
        border: started ? null : Border.all(color: Hp.line),
      ),
      child: Row(
        children: [
          mark,
          SizedBox(width: 3.w),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: started ? Hp.ink : Hp.muted,
                fontSize: 13.sp,
                fontWeight: started ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
