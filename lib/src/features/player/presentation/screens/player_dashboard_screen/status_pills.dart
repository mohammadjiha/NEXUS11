part of '../player_dashboard_screen.dart';

/// The two pills under the date, after Bevel's «Active / Until changed» and
/// weather pills: what today is in the plan (opens Workout), and the last
/// weight (opens the profile). The same providers as the cards below.
class _StatusPills extends ConsumerWidget {
  const _StatusPills();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(todayWorkoutStateProvider);
    final routine = ref.watch(todaysRoutineProvider);
    final weight = ref.watch(bodyMetricsProvider).value?.weight ?? 0;
    final locale = Localizations.localeOf(context).languageCode;
    final weather = ref.watch(todayWeatherProvider).value;

    final (DuoIcon icon, Color tint, String title, String sub) =
        switch (state) {
      TodayWorkoutState.scheduled => (
          PhosphorIconsDuotone.lightning,
          _kAccent,
          routine == null
              ? 'todays_workout'.tr(context)
              : localizeWorkoutLabel(routine.routineName, locale),
          L.t('Training day', 'يوم تمرين'),
        ),
      TodayWorkoutState.restDay => (
          PhosphorIconsDuotone.moonStars,
          _kOnline,
          L.t('Rest day', 'يوم راحة'),
          L.t('Recovery is part of the plan', 'الراحة جزء من الخطة'),
        ),
      TodayWorkoutState.coachEmpty => (
          PhosphorIconsDuotone.user,
          _kMuted,
          L.t('Nothing today', 'ما في تمرين اليوم'),
          L.t('From your coach', 'من مدرّبك'),
        ),
      TodayWorkoutState.noPlan => (
          PhosphorIconsDuotone.sparkle,
          _kAccent,
          L.t('No plan yet', 'لسّا ما في خطة'),
          L.t('Build one in a minute', 'ابنِها بدقيقة'),
        ),
      TodayWorkoutState.loading => (
          PhosphorIconsDuotone.lightning,
          _kLine,
          '…',
          '',
        ),
    };

    // The photoreal icon for today's state; null while loading keeps the
    // tinted glyph disc as a quiet placeholder.
    final String? image = switch (state) {
      TodayWorkoutState.scheduled => AppIcons.workoutToday,
      TodayWorkoutState.restDay => AppIcons.restDay,
      TodayWorkoutState.coachEmpty => AppIcons.humanCoach3d,
      TodayWorkoutState.noPlan => AppIcons.workoutAiPlan,
      TodayWorkoutState.loading => null,
    };

    return Row(
      children: [
        Expanded(
          flex: 3,
          child: _pill(
            onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(1),
            disc: image != null ? _imageDisc(image) : _disc(tint, icon),
            title: title,
            sub: sub,
            trailing: AppGlyph(
              PhosphorIconsDuotone.caretDown,
              size: NxIconSize.md,
              color: _kMuted,
            ),
          ),
        ),
        SizedBox(width: NxSpace.xs),
        Expanded(
          flex: 2,
          // Today's weather, as Bevel's second pill. The weight already has
          // its own card below; it stays here only when there is no weather
          // (no location allowed and no gym location).
          child: weather != null
              ? _pill(
                  onTap: () => ref.invalidate(todayWeatherProvider),
                  disc: switch (_weatherImage(weather.code)) {
                    final String image => _imageDisc(image),
                    null => _disc(
                      _weatherLook(weather.code).$2,
                      _weatherLook(weather.code).$1,
                    ),
                  },
                  // Embedded left-to-right, so Arabic keeps the ° after
                  // the number.
                  title: '\u202A${weather.celsius}°\u202C',
                  sub: _weatherLook(weather.code).$3,
                )
              : _pill(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
                  ),
                  disc: _disc(_kBlue, PhosphorIconsDuotone.gauge),
                  title: weight > 0
                      ? '${weight.toStringAsFixed(1)} ${'kg_upper'.tr(context).toLowerCase()}'
                      : '—',
                  sub: weight > 0
                      ? L.t('Last weigh-in', 'آخر وزن')
                      : L.t('Add your weight', 'سجّل وزنك'),
                ),
        ),
      ],
    );
  }

  /// A pill's round badge holding a photoreal icon, on white so the
  /// artwork keeps its own colours.
  Widget _imageDisc(String image) => Container(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.white,
      boxShadow: _kCardShadow,
    ),
    alignment: Alignment.center,
    child: AppIcon(image, size: 7.5.w, tintable: false),
  );

  /// A pill's round badge: a white glyph on a soft gradient of [tint].
  Widget _disc(Color tint, DuoIcon icon) => Container(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [tint.withValues(alpha: 0.75), tint],
      ),
      boxShadow: [
        BoxShadow(
          color: tint.withValues(alpha: 0.30),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: AppGlyph(icon, size: NxIconSize.sm, color: Colors.white),
  );

  /// The photoreal render for a WMO weather code, where one exists. Cloudy,
  /// fog and rain have none yet and keep the tinted glyph disc.
  static String? _weatherImage(int code) => switch (code) {
    0 => AppIcons.weatherClear,
    1 || 2 => AppIcons.weatherPartlyCloudy,
    3 || 45 || 48 => null,
    >= 51 && <= 67 || >= 80 && <= 82 => null,
    >= 71 && <= 77 || 85 || 86 => AppIcons.weatherSnow,
    >= 95 => AppIcons.weatherStorm,
    _ => AppIcons.weatherPartlyCloudy,
  };

  /// Glyph, tint and name for a WMO weather code.
  static (DuoIcon, Color, String) _weatherLook(int code) => switch (code) {
    0 => (PhosphorIconsDuotone.sun, _kAccent, L.t('Clear', 'صافي')),
    1 || 2 => (
      PhosphorIconsDuotone.cloudSun,
      _kAccent,
      L.t('Partly cloudy', 'غيم خفيف'),
    ),
    3 => (PhosphorIconsDuotone.cloud, _kMuted, L.t('Cloudy', 'غايم')),
    45 || 48 => (PhosphorIconsDuotone.cloudFog, _kMuted, L.t('Fog', 'ضباب')),
    >= 51 && <= 67 || >= 80 && <= 82 => (
      PhosphorIconsDuotone.cloudRain,
      _kBlue,
      L.t('Rain', 'مطر'),
    ),
    >= 71 && <= 77 || 85 || 86 => (
      PhosphorIconsDuotone.cloudSnow,
      _kBlue,
      L.t('Snow', 'ثلج'),
    ),
    >= 95 => (
      PhosphorIconsDuotone.cloudLightning,
      _kBlue,
      L.t('Storm', 'عاصفة'),
    ),
    _ => (PhosphorIconsDuotone.cloudSun, _kAccent, L.t('Today', 'اليوم')),
  };

  Widget _pill({
    required VoidCallback onTap,
    required Widget disc,
    required String title,
    required String sub,
    Widget? trailing,
  }) {
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Container(
        padding: EdgeInsetsDirectional.only(
          start: NxSpace.xxs * 1.5,
          end: NxSpace.sm,
          top: NxSpace.xxs * 1.5,
          bottom: NxSpace.xxs * 1.5,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: _kInk.withValues(alpha: 0.04)),
          boxShadow: _kCardShadow,
        ),
        child: Row(
          children: [
            SizedBox(width: 10.w, height: 10.w, child: disc),
            SizedBox(width: NxSpace.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NxType.body.copyWith(
                      color: _kInk,
                      fontWeight: NxType.strong,
                      height: 1.2,
                    ),
                  ),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _label.copyWith(height: 1.2),
                    ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
