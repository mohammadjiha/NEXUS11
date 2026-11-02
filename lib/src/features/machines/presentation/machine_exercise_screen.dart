import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/utils/image_decode.dart';
import '../../gym/models/exercise_model.dart';
import '../../smart_workout/presentation/widgets/exercise_video_sheet.dart';
import '../../smart_workout/presentation/widgets/plan_suggestions_panel.dart'
    show muscleLabel;
import '../../smart_workout/providers/exercise_media_provider.dart';
import '../data/machines_repository.dart';
import '../models/machine_models.dart';

/// One exercise on a scanned machine, outside any session: the coach's own
/// video (or the library's — the same sheet the session opens), the target,
/// the coach's notes and the library's form tips.
class MachineExerciseScreen extends ConsumerWidget {
  const MachineExerciseScreen({
    super.key,
    required this.machine,
    required this.exercise,
    this.onStart,
  });

  final GymMachine machine;
  final String exercise;

  /// «ابدأ» — a stand-alone workout of it; null hides the button.
  final VoidCallback? onStart;

  static Future<void> open(
    BuildContext context,
    GymMachine machine,
    String exercise, {
    VoidCallback? onStart,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MachineExerciseScreen(
        machine: machine,
        exercise: exercise,
        onStart: onStart,
      ),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = Localizations.localeOf(context).languageCode;
    final ex = ref.watch(exerciseByNameProvider(exercise));
    final detail = machine.detailOf(exercise);
    final name = ex?.localizedName(lang) ?? cleanExerciseName(exercise);
    final type = machineTypeOf(
      ref.watch(machineTypesProvider).asData?.value,
      machine.typeId,
    );
    final howTo = machine.howTo.isNotEmpty
        ? machine.howTo
        : (type == null ? '' : (L.isAr ? type.howToAr : type.howToEn));
    final libraryVideo =
        ex != null && ex.videoLink.isNotEmpty && ex.videoLink != 'None';
    final coachVideo = detail?.videoUrl ?? '';
    final sets = (detail?.sets ?? 0) > 0 ? detail!.sets : 3;
    final reps = (detail?.reps ?? '').isNotEmpty ? detail!.reps : '8-12';
    final rest = (detail?.restSec ?? 0) > 0 ? detail!.restSec : 90;
    final warnings = ex?.localizedWarnings(lang) ?? '';

    Widget card(DuoIcon icon, String title, Widget child) => Container(
      width: double.infinity,
      margin: EdgeInsets.only(top: 1.8.h),
      padding: EdgeInsets.all(4.w),
      decoration: Ax.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9.w,
                height: 9.w,
                decoration: BoxDecoration(
                  color: Ax.orangeBg,
                  borderRadius: BorderRadius.circular(2.8.w),
                ),
                child: AppGlyph(icon, size: 15.sp, color: Ax.orangeText),
              ),
              SizedBox(width: 2.8.w),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.ink,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.2.h),
          child,
        ],
      ),
    );

    TextStyle body() => TextStyle(
      fontSize: 14.sp,
      fontWeight: FontWeight.w500,
      color: Ax.inkSoft,
      height: 1.6,
    );

    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        foregroundColor: Ax.ink,
        elevation: 0,
        title: Text(
          '${machine.name} · ${machine.code}',
          style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 0.5.h, 4.w, 6.h),
        children: [
          Text(
            name,
            style: TextStyle(
              fontSize: 21.sp,
              fontWeight: FontWeight.w900,
              color: Ax.ink,
              height: 1.2,
            ),
          ),
          SizedBox(height: 0.8.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 0.6.h,
            children: [
              if ((ex?.targetMuscleGroup ?? '').isNotEmpty)
                Chip(
                  label: Text(
                    muscleLabel(ex!.targetMuscleGroup),
                    style: TextStyle(fontSize: 12.sp),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              if (coachVideo.isNotEmpty || (detail?.tips ?? '').isNotEmpty)
                Chip(
                  avatar: AppGlyph(
                    PhosphorIconsDuotone.sealCheck,
                    size: 14.sp,
                    color: Ax.goodText,
                  ),
                  label: Text(
                    L.t('Set by your coach', 'من مدرب النادي'),
                    style: TextStyle(fontSize: 12.sp),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          SizedBox(height: 1.4.h),

          // ── The video ──
          ClipRRect(
            borderRadius: BorderRadius.circular(5.w),
            child: Container(
              color: Ax.hero,
              child: coachVideo.isNotEmpty
                  ? CoachVideoPlayer(url: coachVideo)
                  : _LibraryVideoTile(
                      exercise: exercise,
                      available: libraryVideo,
                    ),
            ),
          ),
          if (coachVideo.isNotEmpty && libraryVideo)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => ExerciseVideoSheet.show(context, exercise),
                icon: const AppGlyph(PhosphorIconsDuotone.monitorPlay),
                label: Text(
                  L.t('NEXUS library video', 'فيديو مكتبة NEXUS'),
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),

          // ── The target, as the session states it ──
          card(
            PhosphorIconsDuotone.flag,
            L.t('Target', 'الهدف'),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '\u2066$sets × $reps\u2069',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      color: Ax.ink,
                    ),
                  ),
                  TextSpan(text: '  ${'sets'.tr(context)}'),
                  TextSpan(
                    text: L.t('  ·  rest ${rest}s', '  ·  راحة $rest ث'),
                  ),
                ],
              ),
              style: body(),
            ),
          ),

          if ((detail?.tips ?? '').isNotEmpty)
            card(
              PhosphorIconsDuotone.microphone,
              L.t("Coach's notes", 'ملاحظات المدرب'),
              Text(detail!.tips, style: body()),
            ),

          card(
            PhosphorIconsDuotone.lightbulb,
            'tips'.tr(context),
            Text(
              warnings.isNotEmpty && warnings != 'None'
                  ? warnings
                  : 'form_focus_fallback'.tr(context),
              style: body(),
            ),
          ),

          if (howTo.isNotEmpty)
            card(
              PhosphorIconsDuotone.gear,
              L.t('Setting up the machine', 'طريقة استخدام الجهاز'),
              Text(howTo, style: body()),
            ),

          if (onStart != null) ...[
            SizedBox(height: 2.4.h),
            FilledButton.icon(
              onPressed: onStart,
              style: FilledButton.styleFrom(
                backgroundColor: Ax.orange,
                padding: EdgeInsets.symmetric(vertical: 1.7.h),
              ),
              icon: const AppGlyph(PhosphorIconsDuotone.play, color: Ax.onOrange),
              label: Text(
                L.t('Start this exercise', 'ابدأ هالتمرين'),
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.onOrange,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// No coach video: the library's, opened in the very sheet the session uses.
class _LibraryVideoTile extends ConsumerWidget {
  const _LibraryVideoTile({required this.exercise, required this.available});
  final String exercise;
  final bool available;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hero = ref.watch(exerciseHeroProvider(exercise));
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: GestureDetector(
        onTap: () => ExerciseVideoSheet.show(context, exercise),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              hero.assetPath,
              fit: BoxFit.cover,
              cacheWidth: 1000,
              errorBuilder: (c, e, st) => hero.thumbnailUrl == null
                  ? const SizedBox.shrink()
                  : Image(
                      image: netImage(hero.thumbnailUrl!, cacheWidth: 1000),
                      fit: BoxFit.cover,
                      errorBuilder: (c, e, st) => const SizedBox.shrink(),
                    ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(color: Ax.ink.withValues(alpha: 0.35)),
            ),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: EdgeInsets.all(3.4.w),
                    decoration: const BoxDecoration(
                      color: Ax.orange,
                      shape: BoxShape.circle,
                    ),
                    child: AppGlyph(
                      available
                          ? PhosphorIconsDuotone.play
                          : PhosphorIconsDuotone.info,
                      color: Ax.onOrange,
                      size: 26.sp,
                    ),
                  ),
                  SizedBox(height: 1.h),
                  Text(
                    available
                        ? L.t('Watch form', 'شاهد الأداء')
                        : L.t('No video yet', 'ما في فيديو لسا'),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The coach's video, played in the page: an uploaded file with the
/// platform player, a YouTube link with the YouTube player, anything else
/// opened outside the app.
class CoachVideoPlayer extends StatefulWidget {
  const CoachVideoPlayer({super.key, required this.url});
  final String url;

  @override
  State<CoachVideoPlayer> createState() => _CoachVideoPlayerState();
}

class _CoachVideoPlayerState extends State<CoachVideoPlayer> {
  VideoPlayerController? _file;
  YoutubePlayerController? _yt;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final ytId = YoutubePlayer.convertUrlToId(widget.url);
    if (ytId != null) {
      // Muted to start: iOS won't autoplay sound without a tap (see
      // ExerciseVideoSheet).
      _yt = YoutubePlayerController(
        initialVideoId: ytId,
        flags: const YoutubePlayerFlags(autoPlay: false, mute: true),
      );
      return;
    }
    final uri = Uri.tryParse(widget.url);
    if (uri == null || uri.scheme != 'https') {
      _failed = true;
      return;
    }
    _file = VideoPlayerController.networkUrl(uri)
      ..setLooping(true)
      ..initialize()
          .then((_) {
            if (mounted) setState(() {});
          })
          .catchError((Object _) {
            if (mounted) setState(() => _failed = true);
          });
  }

  @override
  void dispose() {
    _file?.dispose();
    _yt?.dispose();
    super.dispose();
  }

  Future<void> _openOutside() async {
    final u = Uri.tryParse(widget.url);
    if (u == null || !(u.scheme == 'https' || u.scheme == 'http')) return;
    await launchUrl(u, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    if (_yt != null) {
      return YoutubePlayer(
        controller: _yt!,
        showVideoProgressIndicator: true,
        progressIndicatorColor: Ax.orange,
        progressColors: const ProgressBarColors(
          playedColor: Ax.orange,
          handleColor: Ax.orange,
        ),
      );
    }
    final c = _file;
    if (_failed || c == null) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: Center(
          child: TextButton.icon(
            onPressed: _openOutside,
            icon: const AppGlyph(PhosphorIconsDuotone.arrowSquareOut, color: Colors.white),
            label: Text(
              L.t('Open the video', 'افتح الفيديو'),
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ),
      );
    }
    if (!c.value.isInitialized) {
      return const AspectRatio(
        aspectRatio: 16 / 9,
        child: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }
    final ratio = c.value.aspectRatio;
    return AspectRatio(
      // A phone video shot upright would fill the screen: capped at square.
      aspectRatio: ratio < 1 ? 1 : ratio,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Center(
            child: AspectRatio(aspectRatio: ratio, child: VideoPlayer(c)),
          ),
          Positioned.fill(
            child: GestureDetector(
              onTap: () =>
                  setState(() => c.value.isPlaying ? c.pause() : c.play()),
              child: AnimatedOpacity(
                opacity: c.value.isPlaying ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                child: Container(
                  color: Colors.black26,
                  alignment: Alignment.center,
                  child: Container(
                    padding: EdgeInsets.all(3.4.w),
                    decoration: const BoxDecoration(
                      color: Ax.orange,
                      shape: BoxShape.circle,
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.play,
                      color: Ax.onOrange,
                      size: 26.sp,
                    ),
                  ),
                ),
              ),
            ),
          ),
          VideoProgressIndicator(
            c,
            allowScrubbing: true,
            colors: const VideoProgressColors(
              playedColor: Ax.orange,
              bufferedColor: Colors.white38,
              backgroundColor: Colors.white12,
            ),
          ),
        ],
      ),
    );
  }
}
