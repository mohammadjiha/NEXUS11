import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../smart_workout/providers/exercise_history_provider.dart';
import '../../smart_workout/providers/workout_history_provider.dart';

class AchievementBadge {
  final String emoji;
  final String title;
  final int bgColor;
  final bool locked;

  AchievementBadge({
    required this.emoji,
    required this.title,
    required this.bgColor,
    required this.locked,
  });
}

final achievementsProvider = Provider<List<AchievementBadge>>((ref) {
  final history = ref.watch(workoutHistoryProvider);
  final exerciseHist = ref.watch(exerciseHistoryProvider).value ?? {};

  // Lifetime, not history.length: the history stream is windowed to
  // kWorkoutHistoryWindow, so its length stops being the career total once a
  // player passes it. Falls back to the window while the count is in flight
  // or unavailable — right for everyone below the window, and an undercount
  // rather than a wrong number above it.
  final int workouts =
      ref.watch(lifetimeWorkoutsProvider).asData?.value ?? history.length;
  
  // Calculate streak (consecutive days)
  int streak = 0;
  if (history.isNotEmpty) {
    streak = 1;
    final now = DateTime.now();
    DateTime lastDate = history.first.timestamp ?? now;
    if (now.difference(lastDate).inDays <= 1) { // active streak
       for (int i = 1; i < history.length; i++) {
         final date = history[i].timestamp ?? now;
         if (lastDate.difference(date).inDays == 1) {
           streak++;
           lastDate = date;
         } else if (lastDate.difference(date).inDays == 0) {
           continue; // same day workout
         } else {
           break;
         }
       }
    } else {
      streak = 0; // Lost streak
    }
  }

  // Windowed, unlike `workouts` above, and deliberately so: this only feeds
  // the "100 Sets Done" badge, and anyone who has passed the 200-session
  // window has logged thousands of sets. A second count query to make a
  // long-unlocked badge unlock again would buy nothing.
  int totalSets = 0;
  for (final h in history) {
    totalSets += h.completedSets;
  }

  return [
    AchievementBadge(
      emoji: '🔥',
      title: '12-Day Streak',
      bgColor: 0xFFFFF0E8,
      locked: streak < 12,
    ),
    AchievementBadge(
      emoji: '💪',
      title: '100 Sets Done',
      bgColor: 0xFFE8F5FF,
      locked: totalSets < 100,
    ),
    AchievementBadge(
      emoji: '🏆',
      title: 'First PR',
      bgColor: 0xFFFFF8E8,
      locked: exerciseHist.isEmpty,
    ),
    AchievementBadge(
      emoji: '⚡',
      title: '30 Workouts',
      bgColor: 0xFFF0EEFF,
      locked: workouts < 30,
    ),
    AchievementBadge(
      emoji: '🎯',
      title: '50 Workouts',
      bgColor: 0xFFF5F5F7,
      locked: workouts < 50,
    ),
    AchievementBadge(
      emoji: '🌙',
      title: '30-Day Streak',
      bgColor: 0xFFF5F5F7,
      locked: streak < 30,
    ),
  ];
});
