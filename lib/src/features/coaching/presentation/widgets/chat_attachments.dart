import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../gym/data/exercises_repository.dart';
import '../../../gym/models/exercise_model.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../../player/providers/fitness_score_provider.dart';
import '../../../smart_workout/providers/exercise_media_provider.dart';
import '../../services/chat_actions.dart';

/// Finds an exercise the assistant named in its reply.
///
/// Scans the bundled library — the same 1,189 entries the workout screens use —
/// and returns the LONGEST name found in the text. Longest wins because
/// "Bench Press" is a substring of "Incline Bench Press": matching the short
/// one first would attach the wrong video to a reply about the long one.
///
/// Returns null when nothing matches, which is the common case. A reply about
/// nutrition should carry no video card.
String? exerciseNamedIn(WidgetRef ref, String reply) {
  final groups = ref.read(allExercisesProvider).asData?.value;
  if (groups == null || reply.trim().length < 4) return null;

  final haystack = reply.toLowerCase();
  String? best;

  for (final group in groups) {
    for (final exercise in group.exercises) {
      final name = exercise.name.toLowerCase().trim();
      // Very short library names ("Row", "Dip") appear inside ordinary
      // sentences and would fire on almost every reply.
      if (name.length < 8) continue;
      if (!haystack.contains(name)) continue;
      if (best == null || name.length > best.length) best = exercise.name;
    }
  }
  return best;
}

/// True when the reply is about the user's own progress.
///
/// Keyword matching, deliberately narrow. The alternative — asking the model to
/// return structured output — means changing the prompt and the Cloud Function,
/// and a model that sometimes forgets the format leaves the card missing with
/// no way to tell why.
bool mentionsProgress(String reply) {
  final t = reply.toLowerCase();
  const needles = [
    'fitness score', 'your score', 'progress', 'improv',
    'درجة اللياقة', 'تقدم', 'تقدّم', 'تحسن', 'تحسّن',
  ];
  return needles.any(t.contains);
}

/// A video card under a bot message, for an exercise it named. Tapping it
/// opens the exercise's page (video, steps, muscles) — the player asked for an
/// exercise, so they land on it.
///
/// The thumbnail comes from YouTube (hqdefault), the artwork from the muscle
/// group — both already wired for the session screen, so this adds no new
/// asset and no new network dependency.
class ChatVideoCard extends ConsumerWidget {
  const ChatVideoCard({super.key, required this.exerciseName});

  final String exerciseName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exercise = ref.watch(exerciseByNameProvider(exerciseName));
    final thumb = ref.watch(exerciseThumbnailProvider(exerciseName));
    if (exercise == null) return const SizedBox.shrink();

    final hasVideo = thumb != null;

    return Padding(
      padding: EdgeInsets.only(top: 1.2.h),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The same page the exercise library opens.
        onTap: () => context.push('/exercise_details', extra: exercise),
        child: Container(
          decoration: BoxDecoration(
            color: NexusPalette.ink,
            borderRadius: BorderRadius.circular(4.w),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    height: 18.h,
                    width: double.infinity,
                    child: thumb == null
                        ? _fallbackImage(context, exercise)
                        : Image(
                            // Caps decoded pixels; hqdefault is 480x360 but the
                            // slot is a fraction of that. Cached to disk, so a
                            // scrolled-back chat does not re-fetch YouTube.
                            image: netImage(thumb, cacheHeight: 480),
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                _fallbackImage(context, exercise),
                          ),
                  ),
                  // Scrim, so the title below stays legible on a bright frame.
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.15),
                            Colors.black.withValues(alpha: 0.65),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (hasVideo)
                    Container(
                      width: 14.w,
                      height: 14.w,
                      decoration: const BoxDecoration(
                        color: kBrandOrange,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: AppGlyph(
                        PhosphorIconsDuotone.play,
                        color: Colors.white,
                        size: 22.sp,
                      ),
                    ),
                  if (exercise.targetMuscleGroup.trim().isNotEmpty)
                    PositionedDirectional(
                      top: 2.5.w,
                      start: 2.5.w,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 2.6.w,
                          vertical: 0.4.h,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          exercise.targetMuscleGroup,
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(3.5.w, 1.4.h, 3.5.w, 1.6.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      exercise.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        height: 1.25,
                      ),
                    ),
                    SizedBox(height: 0.4.h),
                    Text(
                      hasVideo
                          ? L.t('Tap to open the exercise and its video',
                              'اضغط لتفتح التمرين والفيديو')
                          : L.t('Tap to open the exercise',
                              'اضغط لتفتح التمرين'),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The player's fitness score, under a bot message about their progress.
///
/// Reads [fitnessScoreProvider] — the same figure the dashboard's radar shows,
/// so the assistant and the chart can never disagree.
class ChatScoreCard extends ConsumerWidget {
  const ChatScoreCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final score = ref.watch(fitnessScoreProvider);
    final measured = score.measured.toList();

    // overall is null below three measured axes — see FitnessScore. Rather
    // than print a number averaged over one reading, say what's missing.
    if (score.overall == null) {
      return _shell(
        child: Row(
          children: [
            AppGlyph(
              PhosphorIconsDuotone.chartLineUp,
              size: 18.sp,
              color: NexusPalette.muted,
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                L.t(
                  'Not enough data for a score yet — log meals, water or a scan.',
                  'البيانات لا تكفي لحساب درجة بعد — سجّل وجبات أو ماءً أو قياساً.',
                ),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w600,
                  color: NexusPalette.muted,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return _shell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${score.overall}',
                style: TextStyle(
                  fontSize: 24.sp,
                  fontWeight: FontWeight.w900,
                  color: kBrandOrange,
                  letterSpacing: -1,
                ),
                // Tajawal ships no Latin digits, and the strut MUST carry its
                // own fontSize — without it the line box is pinned to the
                // ambient default and the glyphs paint outside it.
                strutStyle: StrutStyle(
                  fontSize: 24.sp,
                  forceStrutHeight: true,
                  height: 1.0,
                  leading: 0,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
              SizedBox(width: 1.5.w),
              Padding(
                padding: EdgeInsets.only(bottom: 0.4.h),
                child: Text(
                  L.t('/ 100 fitness score', '/ ١٠٠ درجة لياقة'),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: NexusPalette.muted,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.4.h),
          // One bar per measured axis. Axes with no data are left out
          // entirely rather than drawn at zero — an empty bar reads as "you
          // scored nothing", which is a different statement.
          ...measured.map(
            (a) => Padding(
              padding: EdgeInsets.only(bottom: 0.9.h),
              child: Row(
                children: [
                  SizedBox(
                    width: 22.w,
                    child: Text(
                      _axisLabel(a.axis),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                        color: NexusPalette.muted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: a.ratio!.clamp(0.0, 1.0),
                        minHeight: 0.8.h,
                        backgroundColor: Colors.white,
                        color: kBrandOrange,
                      ),
                    ),
                  ),
                  SizedBox(width: 2.5.w),
                  SizedBox(
                    width: 14.w,
                    child: Text(
                      a.display,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: NexusPalette.ink,
                      ),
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

  Widget _shell({required Widget child}) => Padding(
    padding: EdgeInsets.only(top: 1.2.h),
    child: Container(
      width: double.infinity,
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: child,
    ),
  );

  String _axisLabel(ScoreAxis a) => switch (a) {
    ScoreAxis.calorie => L.t('Calories', 'السعرات'),
    ScoreAxis.bmi => L.t('BMI', 'الكتلة'),
    ScoreAxis.bpm => L.t('Heart', 'النبض'),
    ScoreAxis.hydration => L.t('Water', 'الماء'),
    ScoreAxis.sleep => L.t('Sleep', 'النوم'),
    ScoreAxis.steps => L.t('Steps', 'الخطوات'),
  };
}

/// "Swap X for Y in your plan?" under a bot message, from its swap action.
///
/// Nothing in the plan changes until the player taps the button: the model
/// may have misread what they wanted, and their week is theirs. [state] is
/// null while undecided, then 'done', 'no' or 'stale' (the plan changed
/// before they confirmed, so nothing was saved).
class ChatSwapCard extends StatelessWidget {
  const ChatSwapCard({
    super.key,
    required this.swap,
    required this.state,
    required this.onConfirm,
    required this.onCancel,
  });

  final PlanSwap swap;
  final String? state;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return _ActionShell(
      icon: PhosphorIconsDuotone.arrowsLeftRight,
      title: L.t('Swap in your plan', 'تبديل بخطتك'),
      subtitle: swap.before.routineName,
      children: [
        Text(
          cleanExerciseName(swap.from),
          style: Ax.body.copyWith(
            color: Ax.muted,
            decoration: TextDecoration.lineThrough,
          ),
        ),
        SizedBox(height: 0.4.h),
        Row(
          children: [
            AppGlyph(PhosphorIconsDuotone.arrowElbowDownLeft, matchTextDirection: true,
                size: 16.sp, color: Ax.orangeText),
            SizedBox(width: 1.5.w),
            Expanded(
              child: Text(cleanExerciseName(swap.to), style: Ax.heading),
            ),
          ],
        ),
        SizedBox(height: 0.6.h),
        Text(
          L.t('Same sets and reps, same muscle.',
              'نفس الجولات والعدّات، ونفس العضلة.'),
          style: Ax.caption,
        ),
        SizedBox(height: 1.4.h),
        switch (state) {
          null => Row(
              children: [
                Expanded(
                  child: _ActionButton(
                    label: L.t('Swap it', 'بدّل'),
                    primary: true,
                    onTap: onConfirm,
                  ),
                ),
                SizedBox(width: 2.w),
                Expanded(
                  child: _ActionButton(
                    label: L.t('Keep it', 'لا، خليه'),
                    onTap: onCancel,
                  ),
                ),
              ],
            ),
          'done' => _Outcome(
              icon: PhosphorIconsDuotone.checkCircle,
              color: Ax.goodText,
              text: L.t('Swapped in your plan', 'تم التبديل بخطتك'),
            ),
          'stale' => _Outcome(
              icon: PhosphorIconsDuotone.info,
              color: Ax.warn,
              text: L.t('Your plan changed since. Ask again.',
                  'خطتك تغيّرت من وقتها، اطلب التبديل مرة ثانية.'),
            ),
          _ => _Outcome(
              icon: PhosphorIconsDuotone.minusCircle,
              color: Ax.muted,
              text: L.t('Nothing changed', 'ما تغيّر إشي'),
            ),
        },
      ],
    );
  }
}

/// "Build a new plan" under a bot message, from its new_plan action: opens
/// the plan setup, the same as the workout tab's edit button.
class ChatNewPlanCard extends StatelessWidget {
  const ChatNewPlanCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _ActionShell(
      icon: PhosphorIconsDuotone.calendar,
      title: L.t('A new plan', 'خطة جديدة'),
      children: [
        Text(
          L.t('Pick your days and goal, and get a new week built for you.',
              'بتختار أيامك وهدفك، وبنبنيلك أسبوع جديد.'),
          style: Ax.caption,
        ),
        SizedBox(height: 1.4.h),
        _ActionButton(
          label: L.t('Set up a new plan', 'جهّز خطة جديدة'),
          primary: true,
          onTap: onTap,
        ),
      ],
    );
  }
}

/// One line under a bot message when its action could not be carried out —
/// said, rather than a card that silently never appears.
class ChatActionNote extends StatelessWidget {
  const ChatActionNote({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: 1.2.h),
      child: _Outcome(icon: PhosphorIconsDuotone.info, color: Ax.muted, text: text),
    );
  }
}

class _ActionShell extends StatelessWidget {
  const _ActionShell({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.children,
  });

  final DuoIcon icon;
  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: 1.2.h),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4.w),
          border: Border.all(color: Ax.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 9.w,
                  height: 9.w,
                  decoration: const BoxDecoration(
                    color: Ax.orangeBg,
                    shape: BoxShape.circle,
                  ),
                  child: AppGlyph(icon, size: 16.sp, color: Ax.orangeText),
                ),
                SizedBox(width: 2.5.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: Ax.heading),
                      if (subtitle != null && subtitle!.isNotEmpty)
                        Text(subtitle!, style: Ax.caption),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.4.h),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
          decoration: BoxDecoration(
            color: primary ? Ax.orange : Ax.fill,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: Ax.heading.copyWith(color: primary ? Ax.onOrange : Ax.inkSoft),
          ),
        ),
      ),
    );
  }
}

class _Outcome extends StatelessWidget {
  const _Outcome({required this.icon, required this.color, required this.text});

  final DuoIcon icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        AppGlyph(icon, size: 16.sp, color: color),
        SizedBox(width: 2.w),
        Expanded(
          child: Text(text, style: Ax.caption.copyWith(color: color)),
        ),
      ],
    );
  }
}

/// The muscle-group photo used when there is no video thumbnail.
///
/// Was written out twice — once as the no-thumbnail case and once as the
/// network image's errorBuilder — with the same three-line comment copied
/// alongside it and the indentation already drifting apart. One copy is
/// enough, and it means the decode cap below can't be added to one and
/// forgotten on the other.
Widget _fallbackImage(BuildContext context, ExerciseModel exercise) {
  // exerciseImageFor returns the bare NAME ("chest"); the folder and extension
  // are added here, exactly as exerciseHeroProvider does.
  return Image.asset(
    'assets/images/muscles/${exerciseImageFor(exercise)}.webp',
    fit: BoxFit.cover,
    // Full bubble width; the slot is 18.h tall but cover is driven by width.
    cacheWidth: decodePx(context, 78.w),
    errorBuilder: (_, _, _) => const ColoredBox(color: NexusPalette.ink),
  );
}
