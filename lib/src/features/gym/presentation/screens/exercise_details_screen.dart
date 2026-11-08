import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/services/ad_manager.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/ad_native_widget.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../features/coaching/presentation/screens/ai_coach_live_screen.dart';
import '../../../../features/plan/providers/my_plan_provider.dart';
import '../../../smart_workout/providers/exercise_media_provider.dart';
import '../../models/exercise_model.dart';

part 'exercise_details_screen/has_video.dart';
part 'exercise_details_screen/steps.dart';

class ExerciseDetailsScreen extends ConsumerStatefulWidget {
  final ExerciseModel exercise;

  const ExerciseDetailsScreen({super.key, required this.exercise});

  @override
  ConsumerState<ExerciseDetailsScreen> createState() =>
      _ExerciseDetailsScreenState();
}

//+962796598748
class _ExerciseDetailsScreenState extends ConsumerState<ExerciseDetailsScreen> {
  // ── Type scale ────────────────────────────────────────────────────────────
  //
  // Raised as a set, keeping the steps between tiers. Bumping one size alone
  // flattens the very hierarchy this table exists to hold, so every tier moved.
  //
  // The two that actually needed it:20
  //
  //   _kSubtitle  13.5 → 14.5, and its weight w500 → w600. Against a 22 pt
  //   bold title it read as a caption rather than the second line of a
  //   heading — the ratio was 1.63, wide enough that the eye stops reading
  //   after the name. At 1.52 with more weight the two hold together as one
  //   block, which is what a title and subtitle are.
  //
  //   _kCardLabel 11.5 → 12.5, muted → ink at 60%. "Mechanics" and "Force
  //   Type" were the smallest AND the faintest text on the page, and they are
  //   the labels that say what the number beside them means. A caption you
  //   have to lean in for is a caption nobody reads.
  static const double _kTitle = 22.0; // exercise name

  static const double _kSubtitle = 14.5; // muscle • guide

  static const double _kSection = 16.0; // "Steps", "Tips & warnings"

  static const double _kBody = 14.5; // step text, warning text

  static const double _kChip = 13.0; // tag pills

  static const double _kCardLabel = 12.5; // info-grid caption

  static const double _kCardValue = 15.0; // info-grid value

  static const double _kButton = 15.5; // CTA labels

  /// The soft warm tint the warning panel sits on. Derived from the palette's
  /// carbs amber rather than picked separately, so it belongs to the same
  /// family as everything else on the page.
  static const _kWarnTint = Hp.warnBg;

  YoutubePlayerController? _ytController;

  bool _isWebViewSupported = false;

  bool _isYouTube = false;

  bool _isVideoVisible = false;

  @override
  void initState() {
    super.initState();

    // Every third exercise opened carries an interstitial; the two in between
    // open clean. Counted in AdManager, not here, so the cadence survives this
    // screen being disposed and rebuilt on every open.
    //
    // After the first frame, so the ad goes up over a screen that has already
    // drawn — not over a white flash mid-transition.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AdManager().showInterstitialOnExerciseOpen();
    });

    _isWebViewSupported =
        kIsWeb ||
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;

    final videoId = YoutubePlayer.convertUrlToId(widget.exercise.videoLink);
    if (videoId != null && _isWebViewSupported) {
      _isYouTube = true;
      _ytController = YoutubePlayerController(
        initialVideoId: videoId,
        // Muted autoplay — iOS/iPadOS WKWebView blocks unmuted autoplay, which
        // leaves the player on a black frame after the thumbnail is tapped.
        flags: const YoutubePlayerFlags(
          mute: true,
        ),
      );
    }
  }

  @override
  void dispose() {
    _ytController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final exercise = widget.exercise;
    final locale = Localizations.localeOf(context).languageCode;
    final name = exercise.localizedName(locale);
    final targetMuscle = exercise.localizedTargetMuscleGroup(locale);
    final exerciseType = exercise.localizedExerciseType(locale);
    final equipment = exercise.localizedEquipmentRequired(locale);
    final mechanics = exercise.localizedMechanics(locale);
    final forceType = exercise.localizedForceType(locale);
    final experienceLevel = exercise.localizedExperienceLevel(locale);
    final secondaryMuscles = exercise.localizedSecondaryMuscles(locale);
    final warnings = exercise.localizedWarnings(locale);
    final steps = exercise.localizedSteps(locale);
    final isSaved = ref
        .watch(myPlanProvider.notifier)
        .isFavorite(exercise.name);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The top of the screen is white now that the controls sit above the
      // video, so the clock and battery have to be dark to be seen at all.
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.white,
        // The hero sits OUTSIDE the scroll view, so it holds the top of the
        // screen while everything under it moves. Scrolling a playing video
        // off the screen also tears down its WebView surface, which is why a
        // pinned player is worth the fixed height it costs.
        body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _hero(context),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsetsDirectional.only(
                      start: 5.5.w,
                      end: 5.5.w,
                      top: 2.h,
                      bottom: 5.h,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_hasVideo) ...[
                          const Center(child: AdNativeWidget()),
                          SizedBox(height: 2.4.h),
                        ],
                        Text(
                          name,
                          style: TextStyle(
                            fontSize: _kTitle.sp,
                            fontWeight: FontWeight.w800,
                            color: Hp.ink,
                            letterSpacing: -0.4,
                            height: 1.25,
                          ),
                        ),
                        SizedBox(height: 0.4.h),
                        Text(
                          '$targetMuscle • ${'exercise_guide'.tr(context)}',
                          style: TextStyle(
                            fontSize: _kSubtitle.sp,
                            color: Hp.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 2.h),

                        // The identity of the exercise: what it trains, what
                        // it needs, what kind of movement it is.
                        //
                        // Force type and level used to be here AND in the grid
                        // below — the same two words printed twice, a few
                        // centimetres apart. The chips keep identity, the grid
                        // keeps detail, and nothing is said twice.
                        Wrap(
                          spacing: 2.w,
                          runSpacing: 1.2.h,
                          children: [
                            _chip(targetMuscle, accent: true),
                            _chip(equipment),
                            _chip(exerciseType),
                          ],
                        ),
                        SizedBox(height: 2.6.h),

                        _formCheckButton(context, exercise),
                        SizedBox(height: 2.6.h),

                        _infoGrid(
                          context,
                          mechanics: mechanics,
                          forceType: forceType,
                          level: experienceLevel,
                          secondaryMuscles: secondaryMuscles,
                        ),

                        if (steps.isNotEmpty) ...[
                          SizedBox(height: 3.2.h),
                          _sectionHeader(
                            PhosphorIconsDuotone.listNumbers,
                            'steps'.tr(context),
                          ),
                          SizedBox(height: 1.8.h),
                          _steps(steps),
                        ],

                        if (warnings.isNotEmpty && warnings != 'None') ...[
                          SizedBox(height: 3.2.h),
                          _warningPanel(context, warnings),
                        ],

                        SizedBox(height: 3.2.h),
                        _addToPlanButton(context, exercise, isSaved),
                      ],
                    ),
                  ),
                ),
              ],
            ),
      ),
    );
  }

  // ── Hero ──────────────────────────────────────────────────────────────────

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
