part of '../exercise_details_screen.dart';

extension _ExerciseDetailsScreenStateHasVideo on _ExerciseDetailsScreenState {
  bool get _hasVideo =>
      widget.exercise.videoLink.isNotEmpty &&
      widget.exercise.videoLink != 'None';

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
                    color: Hp.ink,
                    child: _videoHero(context),
                  ),
                )
              // The muscle photos are portrait, so they keep a tall box.
              : SizedBox(
                  width: double.infinity,
                  height: 28.h,
                  child: ColoredBox(
                    color: Hp.ink,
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
            icon: PhosphorIconsDuotone.arrowLeft,
            onTap: () => context.pop(),
          ),
          const Spacer(),
          _barButton(
            icon: isSaved
                ? PhosphorIconsDuotone.heart
                : PhosphorIconsDuotone.heart,
            // Red only once it means something. An always-red outline is
            // decoration; red on a filled heart is a state.
            iconColor: isSaved ? Hp.danger : Hp.ink,
            onTap: () {
              ref.read(myPlanProvider.notifier).toggleFavorite(widget.exercise);
              _rebuild(() {});
            },
          ),
        ],
      ),
    );
  }

  Widget _barButton({
    required DuoIcon icon,
    required VoidCallback onTap,
    Color iconColor = Hp.ink,
  }) {
    return Pressable(
      onTap: onTap,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: const BoxDecoration(
          color: Hp.fill,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: AppGlyph(icon, color: iconColor, size: 18.sp),
      ),
    );
  }

  Widget _photoHero(BuildContext context) {
    return Image.asset(
      'assets/images/muscles/${exerciseImageFor(widget.exercise)}.webp',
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
        progressIndicatorColor: Hp.orange,
        progressColors: const ProgressBarColors(
          playedColor: Hp.orange,
          handleColor: Hp.orange,
        ),
      );
    }

    return Pressable(
      onTap: () => _rebuild(() => _isVideoVisible = true),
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
              color: Hp.ink,
              child: Center(
                child: AppGlyph(
                  PhosphorIconsDuotone.monitorPlay,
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
                color: Hp.orange,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: AppGlyph(
                PhosphorIconsDuotone.play,
                // Navy on orange (6:1); white was 2.8:1.
                color: Hp.onOrange,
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
          AppGlyph(
            PhosphorIconsDuotone.monitorPlay,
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
                  AppGlyph(PhosphorIconsDuotone.arrowSquareOut, size: 15.sp,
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
            ? Hp.orange.withValues(alpha: 0.12)
            : Hp.fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: _ExerciseDetailsScreenState._kChip.sp,
          fontWeight: FontWeight.w700,
          color: accent ? Hp.orangeText : Hp.ink,
        ),
      ),
    );
  }

  Widget _formCheckButton(BuildContext context, ExerciseModel exercise) {
    return Pressable(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => AICoachLiveScreen(exerciseName: exercise.name),
          ),
        );
      },
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
        decoration: BoxDecoration(
          color: Hp.orangeBg,
          borderRadius: BorderRadius.circular(4.w),
          border: Border.all(color: Hp.orange.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: const BoxDecoration(
                color: Hp.orange,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: AppGlyph(
                PhosphorIconsDuotone.videoCamera,
                color: Hp.onOrange,
                size: 17.sp,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                // Inline: the Arabic table carries the English string.
                L.t('Check your form with AI', 'افحص أداءك بالذكاء الاصطناعي'),
                style: TextStyle(
                  color: Hp.ink,
                  fontSize: _ExerciseDetailsScreenState._kButton.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            AppGlyph(
              // Points at the destination (the trailing edge) in both
              // directions.
              PhosphorIconsDuotone.caretRight, matchTextDirection: true,
              color: Hp.faint,
              size: 20.sp,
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
        color: Hp.fill,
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
              fontSize: _ExerciseDetailsScreenState._kCardLabel.sp,
              fontWeight: FontWeight.w600,
              color: Hp.ink.withValues(alpha: 0.6),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          SizedBox(height: 0.4.h),
          Text(
            value,
            style: TextStyle(
              fontSize: _ExerciseDetailsScreenState._kCardValue.sp,
              fontWeight: FontWeight.w800,
              color: isFaded ? Hp.faint : Hp.ink,
              letterSpacing: -0.2,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(DuoIcon icon, String label) {
    return Row(
      children: [
        AppGlyph(icon, size: 17.sp, color: Hp.ink),
        SizedBox(width: 2.5.w),
        Text(
          label,
          style: TextStyle(
            fontSize: _ExerciseDetailsScreenState._kSection.sp,
            fontWeight: FontWeight.w800,
            color: Hp.ink,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }
}
