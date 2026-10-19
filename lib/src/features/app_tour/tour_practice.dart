import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/localization/app_localizations.dart';
import '../auth/data/auth_repository.dart';
import '../player/presentation/screens/player_dashboard_screen.dart'
    show bottomNavIndexProvider;
import '../smart_workout/models/routine_model.dart';
import 'app_tour_state.dart';
import 'tour_spotlight.dart';

/// «جرّبها بنفسك» — the tour's hands-on step. Instead of a picture of the
/// Workout tab, the tour closes and the real one lights up on home; the
/// player taps it, and the real workout screen opens on a practice
/// exercise ([tourPracticeRoutine], ActiveSessionScreen.practice) where they
/// log one set. Nothing of it is saved. Then the tour goes on from
/// [TourSlide.progress].

/// Where the hands-on step is.
enum TourPractice { off, tapWorkout }

class TourPracticeNotifier extends Notifier<TourPractice> {
  @override
  TourPractice build() => TourPractice.off;

  void set(TourPractice s) => state = s;
}

final tourPracticeProvider =
    NotifierProvider<TourPracticeNotifier, TourPractice>(TourPracticeNotifier.new);

/// The Workout tab in the bottom bar — what the spotlight lights.
final tourWorkoutTabKey = GlobalKey(debugLabel: 'tourWorkoutTab');

/// The exercise practised on. Its id starts with neither gen_ nor custom_,
/// so the session's plan rules leave it alone.
RoutineModel tourPracticeRoutine() => RoutineModel(
  id: 'tour_practice',
  category: 'tour',
  routineName: L.t('Practice', 'تجربة'),
  description: '',
  exercises: [
    RoutineExercise(
      name: 'Flat Bench Press',
      displayName: L.t('Bench press', 'ضغط صدر'),
      muscleGroup: 'Chest',
      sets: 3,
      reps: '8-12',
      weight: 20,
      restTime: 90,
      targetRir: 2,
    ),
  ],
);

/// Finished or skipped from inside the hands-on step.
Future<void> markTourSeen(WidgetRef ref) async {
  final uid = ref.read(authStateProvider).asData?.value?.uid;
  if (uid == null) return;
  try {
    await ref.read(appTourRepositoryProvider).markSeen(uid);
  } catch (_) {}
}

/// On the dashboard, over everything: lights the real Workout tab while the
/// tour waits for the tap, then opens the practice workout. Draws nothing
/// otherwise.
class TourWorkoutCoach extends ConsumerWidget {
  const TourWorkoutCoach({super.key});

  Future<void> _practice(BuildContext context, WidgetRef ref) async {
    // false: they skipped the tour from the workout screen.
    final goOn = await context.push<bool>('/tour_practice');
    if (goOn == false || !context.mounted) return;
    unawaited(context.push('/tour', extra: TourSlide.progress));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(bottomNavIndexProvider, (_, tab) {
      if (tab == 1 && ref.read(tourPracticeProvider) == TourPractice.tapWorkout) {
        ref.read(tourPracticeProvider.notifier).set(TourPractice.off);
        unawaited(_practice(context, ref));
      }
    });
    if (ref.watch(tourPracticeProvider) != TourPractice.tapWorkout) {
      return const SizedBox.shrink();
    }
    return Positioned.fill(
      child: TourSpotlight(
        target: tourWorkoutTabKey,
        title: L.t('Tap «Workout»', 'اضغط على «التمرين»'),
        body: L.t(
          'Your plan and your workouts live here. Tap it — the real one.',
          'هون بتلاقي خطتك وتمارينك. اضغط عليه — الزر الحقيقي.'),
        onSkip: () {
          ref.read(tourPracticeProvider.notifier).set(TourPractice.off);
          unawaited(markTourSeen(ref));
        },
      ),
    );
  }
}
