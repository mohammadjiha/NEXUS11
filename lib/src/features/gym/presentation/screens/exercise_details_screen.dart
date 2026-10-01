import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/services/ad_manager.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/ad_native_widget.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../features/coaching/presentation/screens/ai_coach_live_screen.dart';
import '../../../../features/plan/providers/my_plan_provider.dart';
import '../../../smart_workout/providers/exercise_media_provider.dart';
import '../../models/exercise_model.dart';
import '../../../../core/design/nexus_athletic.dart';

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
  static const _kWarnTint = Ax.warnBg;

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

  bool get _hasVideo =>
      widget.exercise.videoLink.isNotEmpty &&
      widget.exercise.videoLink != 'None';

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
                            color: Ax.ink,
                            letterSpacing: -0.4,
                            height: 1.25,
                          ),
                        ),
                        SizedBox(height: 0.4.h),
                        Text(
                          '$targetMuscle • ${'exercise_guide'.tr(context)}',
                          style: TextStyle(
                            fontSize: _kSubtitle.sp,
                            color: Ax.muted,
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
                            Icons.format_list_numbered_rounded,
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

  /// The video, or — when an exercise has none — the muscle-group photo.
  ///
  /// The old layout dropped the whole video block when videoLink was empty,
  /// which left the page starting on a bare white app bar. Every exercise has
  /// a target muscle, so every exercise can have a hero.
  Widget _hero(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;

    return Column(
      children: [
        // The status bar area is a toolbar, not a margin.
        //
        // It exists because the video no longer runs up under the notch —
        // doing that cropped the top of every thumbnail with the clock and the
        // battery, and on a video the top edge is usually where the subject
        // is. That left a white band; putting the controls in it turns the
        // leftover into the header, and the video keeps a clean frame with
        // nothing floating on top of it.
        SizedBox(height: topInset),
        _topBar(context),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w),
          child: ClipRRect(
          borderRadius: BorderRadius.circular(6.w),
          child: _hasVideo
              // 16:9 exactly, because that is the shape of the thing being
              // shown. A fixed 28.h box was taller than the frame, so cover
              // cropped the top and bottom off the thumbnail — and once the
              // player started, the same box letterboxed it back with black
              // bars. Both were the box arguing with the video's own shape.
              ? AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ColoredBox(
                    color: Ax.ink,
                    child: _videoHero(context),
                  ),
                )
              // The muscle photos are portrait, so they keep a tall box.
              : SizedBox(
                  width: double.infinity,
                  height: 28.h,
                  child: ColoredBox(
                    color: Ax.ink,
                    child: _photoHero(context),
                  ),
                ),
        ),
        ),
      ],
    );
  }

  /// Back, favourite — on white, above the video.
  Widget _topBar(BuildContext context) {
    final isSaved = ref
        .watch(myPlanProvider.notifier)
        .isFavorite(widget.exercise.name);

    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: 4.w,
        end: 4.w,
        top: 0.6.h,
        bottom: 1.4.h,
      ),
      child: Row(
        children: [
          _barButton(
            icon: Icons.arrow_back_rounded,
            onTap: () => context.pop(),
          ),
          const Spacer(),
          _barButton(
            icon: isSaved
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            // Red only once it means something. An always-red outline is
            // decoration; red on a filled heart is a state.
            iconColor: isSaved ? Ax.danger : Ax.ink,
            onTap: () {
              ref.read(myPlanProvider.notifier).toggleFavorite(widget.exercise);
              setState(() {});
            },
          ),
        ],
      ),
    );
  }

  Widget _barButton({
    required IconData icon,
    required VoidCallback onTap,
    Color iconColor = Ax.ink,
  }) {
    return Pressable(
      onTap: onTap,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: const BoxDecoration(
          color: Ax.fill,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(icon, color: iconColor, size: 18.sp),
      ),
    );
  }

  Widget _photoHero(BuildContext context) {
    return Image.asset(
      'assets/images/muscles/${exerciseImageFor(widget.exercise)}.jpg',
      fit: BoxFit.cover,
      // Full-bleed, so the screen width IS the drawn width.
      cacheWidth: decodePx(context, 100.w),
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  }

  Widget _videoHero(BuildContext context) {
    if (!_isYouTube || _ytController == null) {
      return _unsupportedVideo(context);
    }
    if (_isVideoVisible) {
      return YoutubePlayer(
        controller: _ytController!,
        // Fills the 16:9 hero exactly rather than sizing itself and sitting
        // centred in whatever is left over.
        width: double.infinity,
        showVideoProgressIndicator: true,
        progressIndicatorColor: Ax.orange,
        progressColors: const ProgressBarColors(
          playedColor: Ax.orange,
          handleColor: Ax.orange,
        ),
      );
    }

    return Pressable(
      onTap: () => setState(() => _isVideoVisible = true),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image(
            // maxres thumbnails are 1280px wide.
            image: netImage(
              YoutubePlayer.getThumbnail(
                videoId: _ytController!.initialVideoId,
              ),
              cacheWidth: 720,
            ),
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => ColoredBox(
              color: Ax.ink,
              child: Center(
                child: Icon(
                  Icons.ondemand_video_rounded,
                  color: Colors.white.withValues(alpha: 0.2),
                  size: 40.sp,
                ),
              ),
            ),
          ),
          // Darkens the top of the frame so the floating buttons have
          // something to sit on whatever the thumbnail happens to be.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x730A0A0C), Color(0x000A0A0C)],
                stops: [0.0, 0.35],
              ),
            ),
          ),
          Center(
            child: Container(
              width: 16.w,
              height: 16.w,
              decoration: const BoxDecoration(
                color: Ax.orange,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.play_arrow_rounded,
                // Navy on orange (6:1); white was 2.8:1.
                color: Ax.onOrange,
                size: 26.sp,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _unsupportedVideo(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.ondemand_video_rounded,
            color: Colors.white.withValues(alpha: 0.35),
            size: 30.sp,
          ),
          SizedBox(height: 1.2.h),
          Text(
            'video_preview_not_supported'.tr(context),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.6),
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 2.h),
          Pressable(
            onTap: () async {
              final url = Uri.parse(widget.exercise.videoLink);
              if (await canLaunchUrl(url)) {
                await launchUrl(url);
              }
            },
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.3.h),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.open_in_new_rounded, size: 15.sp,
                      color: Colors.white),
                  SizedBox(width: 2.w),
                  Text(
                    'watch_in_browser'.tr(context),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Pieces ────────────────────────────────────────────────────────────────

  /// A tag pill.
  ///
  /// One accent, not five. The page used to carry a blue chip, a green chip, a
  /// grey chip, an amber chip and a red chip in a single row — five colours
  /// that each looked like they meant something, and none of which did. Only
  /// the muscle group is coloured now; the rest are quiet.
  Widget _chip(String label, {bool accent = false}) {
    if (label.isEmpty || label == 'None') return const SizedBox.shrink();
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.6.w, vertical: 0.85.h),
      decoration: BoxDecoration(
        color: accent
            ? Ax.orange.withValues(alpha: 0.12)
            : Ax.fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: _kChip.sp,
          fontWeight: FontWeight.w700,
          color: accent ? Ax.orangeText : Ax.ink,
        ),
      ),
    );
  }

  Widget _formCheckButton(BuildContext context, ExerciseModel exercise) {
    return Pressable(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AICoachLiveScreen(exerciseName: exercise.name),
          ),
        );
      },
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
        decoration: BoxDecoration(
          color: Ax.orangeBg,
          borderRadius: BorderRadius.circular(4.w),
          border: Border.all(color: Ax.orange.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: const BoxDecoration(
                color: Ax.orange,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.videocam_rounded,
                color: Ax.onOrange,
                size: 17.sp,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                // Inline: the Arabic table carries the English string.
                L.t('Check your form with AI', 'افحص أداءك بالذكاء الاصطناعي'),
                style: TextStyle(
                  color: Ax.ink,
                  fontSize: _kButton.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Icon(
              Icons.chevron_left_rounded,
              color: Ax.faint,
              size: 20.sp,
              // Points at the destination in both directions; the plain
              // chevron does not flip on its own.
              textDirection: Directionality.of(context) == TextDirection.rtl
                  ? TextDirection.ltr
                  : TextDirection.rtl,
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoGrid(
    BuildContext context, {
    required String mechanics,
    required String forceType,
    required String level,
    required String secondaryMuscles,
  }) {
    final hasSecondary =
        secondaryMuscles.isNotEmpty && secondaryMuscles != 'None';
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      // ZERO, explicitly. With no padding a GridView pads itself by the
      // MediaQuery insets — the status-bar height — which was the unexplained
      // empty band between "Check form" and this grid.
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 2.2,
      crossAxisSpacing: 3.w,
      mainAxisSpacing: 1.4.h,
      children: [
        _infoCard('mechanics'.tr(context), mechanics),
        _infoCard('force_type'.tr(context), forceType),
        _infoCard('level'.tr(context), level),
        _infoCard(
          'secondary_muscles'.tr(context),
          hasSecondary ? secondaryMuscles : '—',
          isFaded: !hasSecondary,
        ),
      ],
    );
  }

  Widget _infoCard(String label, String value, {bool isFaded = false}) {
    return Container(
      decoration: BoxDecoration(
        color: Ax.fill,
        borderRadius: BorderRadius.circular(4.w),
      ),
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: _kCardLabel.sp,
              fontWeight: FontWeight.w600,
              color: Ax.ink.withValues(alpha: 0.6),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          SizedBox(height: 0.4.h),
          Text(
            value,
            style: TextStyle(
              fontSize: _kCardValue.sp,
              fontWeight: FontWeight.w800,
              color: isFaded ? Ax.faint : Ax.ink,
              letterSpacing: -0.2,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(IconData icon, String label) {
    return Row(
      children: [
        Icon(icon, size: 17.sp, color: Ax.ink),
        SizedBox(width: 2.5.w),
        Text(
          label,
          style: TextStyle(
            fontSize: _kSection.sp,
            fontWeight: FontWeight.w800,
            color: Ax.ink,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }

  Widget _steps(List<String> steps) {
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: 1.2.h),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.8.h),
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(4.w),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Bigger step number: at 11sp the Latin digit (drawn from a
                  // fallback face) came out as a speck inside the disc.
                  Container(
                    width: 9.w,
                    height: 9.w,
                    decoration: BoxDecoration(
                      color: Ax.orange,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Ax.orange.withValues(alpha: 0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w900,
                        color: Ax.onOrange,
                        height: 1.0,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                      strutStyle: StrutStyle(
                        fontSize: 15.sp,
                        height: 1.0,
                        forceStrutHeight: true,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                  ),
                  SizedBox(width: 3.5.w),
                  Expanded(
                    child: Text(
                      steps[i],
                      style: TextStyle(
                        fontSize: _kBody.sp,
                        color: Ax.ink,
                        height: 1.65,
                        // Was FontWeight.bold on every step — a whole
                        // paragraph in bold has no emphasis left to give.
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _warningPanel(BuildContext context, String warnings) {
    return Container(
      decoration: BoxDecoration(
        color: _kWarnTint,
        borderRadius: BorderRadius.circular(5.w),
      ),
      padding: EdgeInsets.all(4.5.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: Ax.warn,
                size: 17.sp,
              ),
              SizedBox(width: 2.w),
              Text(
                'tips_warnings'.tr(context),
                style: TextStyle(
                  fontSize: _kSection.sp,
                  fontWeight: FontWeight.w800,
                  color: Ax.warn,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.2.h),
          Text(
            warnings,
            style: TextStyle(
              fontSize: _kBody.sp,
              color: const Color(0xFF7A5410),
              height: 1.7,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _addToPlanButton(
    BuildContext context,
    ExerciseModel exercise,
    bool isSaved,
  ) {
    return Pressable(
      onTap: () {
        ref.read(myPlanProvider.notifier).toggleFavorite(exercise);
        setState(() {});
      },
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(vertical: 2.h),
        decoration: BoxDecoration(
          // Green once it's done, brand while it's still an invitation. The
          // old screen kept the same red in both states, so the button looked
          // identical whether or not you'd already pressed it.
          color: isSaved ? Ax.goodText : Ax.orange,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isSaved ? Icons.check_rounded : Icons.add_rounded,
              size: 19.sp,
              color: isSaved ? Colors.white : Ax.onOrange,
            ),
            SizedBox(width: 2.5.w),
            Text(
              isSaved
                  ? 'added_to_plan'.tr(context)
                  : 'add_to_my_plan'.tr(context),
              style: TextStyle(
                fontSize: _kButton.sp,
                fontWeight: FontWeight.w800,
                color: isSaved ? Colors.white : Ax.onOrange,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
