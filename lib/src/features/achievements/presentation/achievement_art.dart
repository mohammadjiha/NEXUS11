import 'package:flutter/material.dart';

import '../../../core/widgets/app_icon.dart';
import '../models/achievement.dart';

/// How an achievement looks: its photoreal 3D render (from assets/icons) and
/// the accent its tag, glow and tile tint are drawn in.
typedef AchievementArt = ({String asset, Color accent, Color soft});

AchievementArt achievementArt(Achievement a) => switch (a.kind) {
  AchievementKind.pr => (
    asset: AppIcons.splitAdvanced, // gold trophy
    accent: const Color(0xFFE0A100),
    soft: const Color(0xFFFFF6DC),
  ),
  AchievementKind.level => (
    asset: AppIcons.workoutDone, // gold medal
    accent: switch (a.level) {
      'bronze' => const Color(0xFFB4693C),
      'silver' => const Color(0xFF8A94A6),
      'diamond' => const Color(0xFF0EA5E9),
      _ => const Color(0xFFE0A100),
    },
    soft: switch (a.level) {
      'bronze' => const Color(0xFFFBEDE4),
      'silver' => const Color(0xFFEFF1F5),
      'diamond' => const Color(0xFFE3F5FD),
      _ => const Color(0xFFFFF6DC),
    },
  ),
  AchievementKind.streak => (
    asset: AppIcons.calories, // flame
    accent: const Color(0xFFF97316),
    soft: const Color(0xFFFFEFE3),
  ),
  AchievementKind.workouts => (
    asset: AppIcons.workoutToday, // dumbbell
    accent: const Color(0xFF4F46E5),
    soft: const Color(0xFFEEF0FF),
  ),
  AchievementKind.buddyGoal => (
    asset: AppIcons.activeEnergy, // lightning
    accent: const Color(0xFF7C3AED),
    soft: const Color(0xFFF3EDFF),
  ),
};

/// The 3D render for [a], at [size]. Never tinted.
class AchievementArtImage extends StatelessWidget {
  const AchievementArtImage(this.achievement, {super.key, required this.size});

  final Achievement achievement;
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    achievementArt(achievement).asset,
    width: size,
    height: size,
    fit: BoxFit.contain,
    gaplessPlayback: true,
  );
}
