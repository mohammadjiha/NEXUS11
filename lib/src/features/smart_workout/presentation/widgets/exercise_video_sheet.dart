import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/ad_native_widget.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../gym/data/exercises_repository.dart';
import '../../../gym/models/exercise_model.dart';

class ExerciseVideoSheet extends ConsumerStatefulWidget {
  final String exerciseName;
  const ExerciseVideoSheet({super.key, required this.exerciseName});

  static void show(BuildContext context, String exerciseName) {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ExerciseVideoSheet(exerciseName: exerciseName),
    );
  }

  @override
  ConsumerState<ExerciseVideoSheet> createState() => _ExerciseVideoSheetState();
}

class _ExerciseVideoSheetState extends ConsumerState<ExerciseVideoSheet> {
  YoutubePlayerController? _ytController;
  bool _isYouTube = false;
  bool _isWebViewSupported = false;
  bool _isVideoVisible = false;
  ExerciseModel? _foundExercise;
  bool _searched = false;

  /// True once the WebView player has actually reported itself ready.
  bool _playerReady = false;

  /// Whether to offer the "watch in browser" escape hatch.
  ///
  /// The link used to be permanently visible under the video. It exists
  /// because a WebView player can fail to start and leave a dead black frame —
  /// exactly what App Review hit on iPad — but on the overwhelming majority of
  /// devices the video plays fine and the link is just clutter under it.
  ///
  /// So it is no longer permanent: it appears only if the player has not
  /// signalled readiness within [_playerReadyGrace]. A working player hides it
  /// forever; a broken one still gives the user a way out.
  bool _showBrowserFallback = false;
  Timer? _readyWatchdog;

  /// How long to let the player start before assuming it never will. Long
  /// enough not to flash on a slow connection, short enough that a stuck
  /// player doesn't feel like a dead end.
  static const Duration _playerReadyGrace = Duration(seconds: 6);

  @override
  void initState() {
    super.initState();
    _isWebViewSupported =
        kIsWeb ||
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  void _initPlayer(ExerciseModel exercise) {
    if (_ytController != null) return;

    final videoId = YoutubePlayer.convertUrlToId(exercise.videoLink);
    if (videoId != null && _isWebViewSupported) {
      _isYouTube = true;
      _ytController = YoutubePlayerController(
        initialVideoId: videoId,
        // iOS/iPadOS WKWebView refuses to autoplay audio without a user
        // gesture, which left the player sitting on a black frame after the
        // thumbnail was tapped (App Review 2.1(a): "tapping the thumbnail did
        // not return any action"). Starting muted is allowed, so playback
        // actually begins; the user can unmute from the player controls.
        flags: const YoutubePlayerFlags(
          mute: true,
        ),
      );

      // Start the countdown that reveals the browser link if the player never
      // comes up. Cancelled in onReady below.
      _readyWatchdog = Timer(_playerReadyGrace, () {
        if (!mounted || _playerReady) return;
        setState(() => _showBrowserFallback = true);
      });
    }
  }

  @override
  void dispose() {
    _readyWatchdog?.cancel();
    _ytController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allExercisesAsync = ref.watch(allExercisesProvider);
    final locale = Localizations.localeOf(context).languageCode;

    return Container(
      height: 78.h,
      decoration: BoxDecoration(
        color: Hp.ground,
        borderRadius: BorderRadius.vertical(top: Radius.circular(7.w)),
      ),
      child: Column(
        children: [
          // Drag Handle
          Center(
            child: Container(
              margin: EdgeInsets.only(top: 1.5.h, bottom: 2.h),
              width: 12.w,
              height: 5,
              decoration: BoxDecoration(
                color: Hp.line,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),

          // Header — the exercise is the title; "Exercise video" is the
          // small line above it, not the other way round.
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 5.w),
            child: Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: Hp.orange,
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                  child: AppGlyph(
                    PhosphorIconsDuotone.play,
                    size: 20.sp,
                    // White on indigo: 6.3:1.
                    color: Hp.onOrange,
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'exercise_video'.tr(context),
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: Hp.muted,
                        ),
                      ),
                      Text(
                        _foundExercise?.localizedName(locale) ??
                            widget.exerciseName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.ink,
                          letterSpacing: -0.3,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 2.w),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 10.w,
                    height: 10.w,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: Hp.cardShadow,
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.x,
                      size: 16.sp,
                      color: Hp.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 3.h),

          // Content
          Expanded(
            child: allExercisesAsync.when(
              data: (muscleGroups) {
                if (!_searched) {
                  // Find the exercise
                  final searchName = widget.exerciseName.toLowerCase();
                  for (var mg in muscleGroups) {
                    for (var ex in mg.exercises) {
                      if (ex.name.toLowerCase().contains(searchName) ||
                          searchName.contains(ex.name.toLowerCase())) {
                        _foundExercise = ex;
                        break;
                      }
                    }
                    if (_foundExercise != null) break;
                  }

                  if (_foundExercise != null &&
                      _foundExercise!.videoLink.isNotEmpty &&
                      _foundExercise!.videoLink != 'None') {
                    _initPlayer(_foundExercise!);
                  }
                  _searched = true;
                  // Refresh so the header shows the Arabic name once found.
                  if (_foundExercise != null) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() {});
                    });
                  }
                }

                if (_foundExercise == null) {
                  return _buildNotFound(context);
                }

                if (_foundExercise!.videoLink.isEmpty ||
                    _foundExercise!.videoLink == 'None') {
                  return _buildNoVideo(context);
                }

                return SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Video Player
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(5.w),
                          boxShadow: Hp.heroShadow,
                        ),
                        child: ClipRRect(
                        borderRadius: BorderRadius.circular(5.w),
                        child: Container(
                          width: double.infinity,
                          height: 25.h,
                          color: Hp.hero,
                          child: _isYouTube && _ytController != null
                              ? (!_isVideoVisible
                                    ? GestureDetector(
                                        onTap: () => setState(
                                          () => _isVideoVisible = true,
                                        ),
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            Image(
                                              // YouTube maxres thumbnails are
                                              // 1280px wide; this box is a
                                              // fraction of that.
                                              image: netImage(
                                                YoutubePlayer.getThumbnail(
                                                  videoId: _ytController!
                                                      .initialVideoId,
                                                ),
                                                cacheWidth: 720,
                                              ),
                                              fit: BoxFit.cover,
                                            ),
                                            // A navy wash so the play disc
                                            // reads on any thumbnail.
                                            DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: Hp.ink.withValues(
                                                  alpha: 0.25,
                                                ),
                                              ),
                                            ),
                                            Center(
                                              child: Container(
                                                padding: EdgeInsets.all(3.4.w),
                                                decoration: BoxDecoration(
                                                  color: Hp.orange,
                                                  shape: BoxShape.circle,
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Hp.orange
                                                          .withValues(
                                                            alpha: 0.5,
                                                          ),
                                                      blurRadius: 24,
                                                    ),
                                                  ],
                                                ),
                                                child: AppGlyph(
                                                  PhosphorIconsDuotone.play,
                                                  color: Hp.onOrange,
                                                  size: 28.sp,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    : YoutubePlayer(
                                        controller: _ytController!,
                                        onReady: () {
                                          // The player came up — the escape
                                          // hatch is not needed on this device.
                                          _readyWatchdog?.cancel();
                                          if (!mounted) return;
                                          _playerReady = true;
                                          if (_showBrowserFallback) {
                                            setState(
                                              () => _showBrowserFallback = false,
                                            );
                                          }
                                        },
                                        showVideoProgressIndicator: true,
                                        progressIndicatorColor: Hp.orange,
                                        progressColors: const ProgressBarColors(
                                          playedColor: Hp.orange,
                                          handleColor: Hp.orange,
                                        ),
                                      ))
                              : Center(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      AppGlyph(
                                        PhosphorIconsDuotone.monitorPlay,
                                        color: Colors.white54,
                                        size: 30.sp,
                                      ),
                                      SizedBox(height: 1.h),
                                      Text(
                                        'video_preview_not_supported'.tr(
                                          context,
                                        ),
                                        style: TextStyle(
                                          color: Hp.onHeroMuted,
                                          fontSize: 12.sp,
                                        ),
                                      ),
                                      SizedBox(height: 1.5.h),
                                      ElevatedButton.icon(
                                        onPressed: () async {
                                          final url = Uri.parse(
                                            _foundExercise!.videoLink,
                                          );
                                          if (await canLaunchUrl(url)) {
                                            await launchUrl(url);
                                          }
                                        },
                                        icon: const AppGlyph(PhosphorIconsDuotone.arrowSquareOut),
                                        label: Text(
                                          'watch_in_browser'.tr(context),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Hp.orange,
                                          foregroundColor: Hp.onOrange,
                                          elevation: 0,
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 5.w,
                                            vertical: 1.5.h,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              3.w,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                      ),

                      // AD CARD — directly under the exercise video, styled to
                      // match the app (white rounded card, blue CTA).
                      SizedBox(height: 2.h),
                      const Center(child: AdNativeWidget()),

                      // Escape hatch, shown only when the inline player failed
                      // to start (see [_showBrowserFallback]). The player is a
                      // WebView and can silently die on some devices; without
                      // a way out the video area is a dead end, which is what
                      // App Review hit on iPad. Opening YouTube always works.
                      if (_showBrowserFallback) ...[
                      SizedBox(height: 1.5.h),
                      Center(
                        child: TextButton.icon(
                          onPressed: () async {
                            final link = _foundExercise?.videoLink ?? '';
                            if (link.isEmpty || link == 'None') return;
                            final url = Uri.parse(link);
                            if (await canLaunchUrl(url)) {
                              await launchUrl(
                                url,
                                mode: LaunchMode.externalApplication,
                              );
                            }
                          },
                          icon: AppGlyph(PhosphorIconsDuotone.arrowSquareOut, size: 15.sp),
                          label: Text(
                            'watch_in_browser'.tr(context),
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: Hp.orangeText,
                          ),
                        ),
                      ),
                      ],
                      SizedBox(height: 2.4.h),
                      // Form notes, as a card with its own mark — they are
                      // what to watch for while doing the movement.
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(4.w),
                        decoration: Hp.card,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 9.w,
                                  height: 9.w,
                                  decoration: BoxDecoration(
                                    color: Hp.orangeBg,
                                    borderRadius: BorderRadius.circular(2.8.w),
                                  ),
                                  child: AppGlyph(
                                    PhosphorIconsDuotone.lightbulb,
                                    size: 15.sp,
                                    color: Hp.orangeText,
                                  ),
                                ),
                                SizedBox(width: 2.8.w),
                                Text(
                                  'tips'.tr(context),
                                  style: TextStyle(
                                    fontSize: 15.sp,
                                    fontWeight: FontWeight.w900,
                                    color: Hp.ink,
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 1.4.h),
                            Text(
                              (_foundExercise!
                                          .localizedWarnings(locale)
                                          .isNotEmpty &&
                                      _foundExercise!.localizedWarnings(
                                            locale,
                                          ) !=
                                          'None')
                                  ? _foundExercise!.localizedWarnings(locale)
                                  : 'form_focus_fallback'.tr(context),
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w500,
                                color: Hp.inkSoft,
                                height: 1.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: 4.h),
                    ],
                  ),
                );
              },
              loading: () => const SkeletonListPage(count: 5),
              error: (e, st) => Center(
                child: Text(
                  'error_loading_data'.tr(context),
                  style: TextStyle(color: Hp.danger, fontSize: 13.sp),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotFound(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 20.w,
            height: 20.w,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: Hp.cardShadow,
            ),
            child: AppGlyph(PhosphorIconsDuotone.magnifyingGlass, size: 26.sp, color: Hp.orangeText),
          ),
          SizedBox(height: 2.h),
          Text(
            'video_not_found'.tr(context).tr(context),
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            'could_not_find_video'.tr(context).tr(context),
            style: TextStyle(fontSize: 13.sp, color: Hp.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildNoVideo(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 20.w,
            height: 20.w,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: Hp.cardShadow,
            ),
            child: AppGlyph(PhosphorIconsDuotone.videoCameraSlash, size: 26.sp, color: Hp.orangeText),
          ),
          SizedBox(height: 2.h),
          Text(
            'no_video_available'.tr(context).tr(context),
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            'no_attached_video'.tr(context).tr(context),
            style: TextStyle(fontSize: 13.sp, color: Hp.muted),
          ),
        ],
      ),
    );
  }
}
