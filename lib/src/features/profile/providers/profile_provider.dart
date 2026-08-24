import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../core/providers/locale_provider.dart';

import '../../auth/data/auth_repository.dart';
import '../../onboarding/controllers/goal_selection_provider.dart';
import '../../smart_workout/providers/exercise_history_provider.dart';
import '../../smart_workout/providers/workout_history_provider.dart';
import '../../user/data/user_repository.dart';
import 'body_metrics_provider.dart';

enum ProfileTab { overview, stats, records }

class ProfileTabNotifier extends Notifier<ProfileTab> {
  @override
  ProfileTab build() => ProfileTab.overview;

  void setTab(ProfileTab tab) {
    state = tab;
  }
}

final profileTabProvider = NotifierProvider<ProfileTabNotifier, ProfileTab>(() {
  return ProfileTabNotifier();
});

// Profile User Data Provider (aggregating Auth, UserRepo, and GoalSelection)
final profileUserProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  // Rebuild the goal/level labels + bio (which use L.t / L.isAr) whenever the
  // app language changes, so they never get stuck showing the old language.
  ref.watch(localeProvider);
  final user = ref.watch(authStateProvider).asData?.value;
  final firstName = ref.watch(currentUserFirstNameProvider) ?? 'User';
  final initials = ref.watch(currentUserInitialsProvider);

  // Source the user document from the LIVE stream (currentUserModelProvider)
  // rather than a one-time getUser() fetch. The old one-time read never
  // re-subscribed, so edits made by an admin / coach / super-admin (name,
  // phone, coach assignment, gym, etc.) never appeared on the player's own
  // profile. Watching the stream makes this provider re-run — and the profile
  // re-render — the moment the player's Firestore document changes.
  final userModel = ref.watch(currentUserModelProvider).asData?.value;

  String handle = '@user';
  String gym = 'No Gym Assigned';

  if (user != null) {
    handle = '@${user.email?.split('@').first ?? 'user'}';
    if (userModel != null) {
      final fullName = [
        userModel.firstName?.trim(),
        userModel.lastName?.trim(),
      ].where((part) => part != null && part.isNotEmpty).join(' ');
      if (fullName.isNotEmpty && (user.email == null || user.email!.isEmpty)) {
        handle = '@${fullName.replaceAll(' ', '_').toLowerCase()}';
      }
      if (userModel.gymId != null && userModel.gymId!.isNotEmpty) {
        final firestore = ref.read(firestoreProvider);
        try {
          final doc = await firestore
              .collection('gyms')
              .doc(userModel.gymId!)
              .get();
          if (doc.exists) {
            gym = doc.data()?['name'] as String? ?? userModel.gymId!;
          } else {
            gym = userModel.gymId!;
          }
        } catch (e) {
          gym = userModel.gymId!;
        }
      }
    }
  }

  // Tags based on Goal
  final metrics = ref.watch(bodyMetricsProvider).value ?? BodyMetrics();
  final goalState = ref.watch(goalSelectionProvider);
  final goalName = metrics.goal.isNotEmpty
      ? metrics.goal
      : goalState.primaryGoal?.name ?? 'General Fitness';
  final levelName = goalState.fitnessLevel?.name ?? 'Beginner';

  final tags = [
    {'name': _goalLabel(goalName), 'color': 0xFF7A4D0A, 'bg': 0xFFFFF8E8},
    {'name': _levelLabel(levelName), 'color': 0xFF5B3FBF, 'bg': 0xFFF0EEFF},
  ];

  // Stats from History
  final history = ref.watch(workoutHistoryProvider);
  final workoutsCount = history.length;

  // Calculate streak (consecutive days)
  int streak = 0;
  if (history.isNotEmpty) {
    streak = 1;
    final now = DateTime.now();
    DateTime lastDate = DateTime.parse(
      history.first.timestampIso ?? now.toIso8601String(),
    );
    if (now.difference(lastDate).inDays <= 1) {
      // active streak
      for (int i = 1; i < history.length; i++) {
        final date = DateTime.parse(
          history[i].timestampIso ?? now.toIso8601String(),
        );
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

  // Workouts this week
  final now = DateTime.now();
  final offsetFromSaturday = (now.weekday + 1) % 7;
  final weekStart = now.subtract(Duration(days: offsetFromSaturday));
  int thisWeekCount = 0;
  for (final h in history) {
    final d = DateTime.parse(h.timestampIso ?? now.toIso8601String());
    if (d.isAfter(weekStart)) thisWeekCount++;
  }

  final weightDiff = metrics.weight - metrics.initialWeight;
  final progressStr = weightDiff > 0
      ? '+${weightDiff.toStringAsFixed(1)}kg'
      : '${weightDiff.toStringAsFixed(1)}kg';

  return {
    'name': _profileDisplayName(ref, firstName),
    'initials': initials,
    'handle': handle,
    'gym': gym,
    'bio': L.isAr
        ? '${_goalLabel(goalName)} 🔥 ${_levelLabel(levelName)}'
        : '${_goalLabel(goalName)} journey 🔥 ${_levelLabel(levelName)} lifter',
    'tags': tags,
    'workouts': workoutsCount.toString(),
    'streak': '$streak🔥',
    'progress': progressStr,
    'photoUrl': userModel?.photoUrl ?? user?.photoURL,
    // The chosen bundled avatar, if any. Ranks BELOW photoUrl wherever it's
    // drawn — see UserAvatar.
    'avatarId': userModel?.avatarId,
    'thisWeek': '$thisWeekCount🏆',
    'role': userModel?.role ?? 'player',
    'uid': userModel?.uid ?? user?.uid,
    'gymId': userModel?.gymId,
    'assignedCoachUid': userModel?.assignedCoachUid,
    'assignedCoachName': userModel?.assignedCoachName,
  };
});

String _capitalize(String s) =>
    s.isNotEmpty ? '${s[0].toUpperCase()}${s.substring(1)}' : s;

/// Localized fitness-goal label (Arabic when the app is in Arabic, otherwise a
/// title-cased version of the raw value).
String _goalLabel(String v) {
  final key = v.trim().toLowerCase().replaceAll(' ', '_');
  if (L.isAr) {
    const m = {
      'get_fit': 'اللياقة',
      'general_fitness': 'اللياقة العامة',
      'build_muscle': 'بناء العضل',
      'muscle_gain': 'بناء العضل',
      'gain_muscle': 'بناء العضل',
      'lose_weight': 'خسارة الوزن',
      'weight_loss': 'خسارة الوزن',
      'lose_fat': 'خسارة الدهون',
      'gain_strength': 'زيادة القوة',
      'strength': 'القوة',
      'endurance': 'التحمّل',
      'tone': 'شدّ الجسم',
    };
    return m[key] ?? _prettify(v);
  }
  const en = {
    'get_fit': 'Get Fit',
    'general_fitness': 'General Fitness',
    'build_muscle': 'Build Muscle',
    'muscle_gain': 'Build Muscle',
    'gain_muscle': 'Gain Muscle',
    'lose_weight': 'Lose Weight',
    'weight_loss': 'Lose Weight',
    'lose_fat': 'Lose Fat',
    'gain_strength': 'Gain Strength',
    'strength': 'Strength',
    'endurance': 'Endurance',
    'tone': 'Tone Up',
  };
  return en[key] ?? _prettify(v);
}

/// Turns a raw stored value like "gain_muscle" / "Gain_muscle" into a clean
/// "Gain Muscle" (no underscores) for display when no explicit label exists.
String _prettify(String v) => v
    .trim()
    .replaceAll('_', ' ')
    .split(' ')
    .where((w) => w.isNotEmpty)
    .map(_capitalize)
    .join(' ');

/// Localized fitness-level label.
String _levelLabel(String v) {
  final key = v.trim().toLowerCase().replaceAll(' ', '_');
  if (!L.isAr) return _prettify(v);
  const m = {
    'beginner': 'مبتدئ',
    'intermediate': 'متوسط',
    'advanced': 'متقدم',
    'pro': 'محترف',
    'expert': 'خبير',
  };
  return m[key] ?? _prettify(v);
}

String _profileDisplayName(Ref ref, String fallbackFirstName) {
  final userModel = ref.watch(currentUserModelProvider).asData?.value;
  final fullName = [
    userModel?.firstName?.trim(),
    userModel?.lastName?.trim(),
  ].where((part) => part != null && part.isNotEmpty).join(' ');
  return fullName.isNotEmpty ? fullName : fallbackFirstName;
}

// Body Metrics
final profileMetricsUiProvider = Provider<List<Map<String, dynamic>>>((ref) {
  // Rebuild the labels/units (which use L.t) whenever the app language changes,
  // otherwise this cached provider would keep the language it was first built
  // with — leaving Arabic labels under an English title (and vice-versa).
  ref.watch(localeProvider);
  final metrics = ref.watch(bodyMetricsProvider).value ?? BodyMetrics();

  Map<String, dynamic> calcTrend(double current, double prev) {
    if (prev == 0.0 || current == prev) {
      return {'trend': '—', 'isUp': false, 'isNeutral': true};
    }
    final diff = current - prev;
    final isUp = diff > 0;
    return {
      'trend': '${isUp ? '▲' : '▼'} ${diff.abs().toStringAsFixed(1)}',
      'isUp': isUp,
      'isNeutral': false,
    };
  }

  return [
    {
      'label': L.t('Weight', 'الوزن'),
      'val': metrics.weight.toStringAsFixed(1),
      'unit': L.t(' kg', ' كغ'),
      ...calcTrend(metrics.weight, metrics.previousWeight),
    },
    {
      'label': L.t('Height', 'الطول'),
      'val': metrics.height.toStringAsFixed(0),
      'unit': L.t(' cm', ' سم'),
      ...calcTrend(metrics.height, metrics.previousHeight),
    },
    {
      'label': L.t('BMI', 'مؤشر الكتلة'),
      'val': metrics.bmi.toStringAsFixed(1),
      'unit': '',
      ...calcTrend(metrics.bmi, metrics.previousBmi),
    },
    {
      'label': L.t('Body Fat', 'دهون الجسم'),
      'val': metrics.bodyFat.toStringAsFixed(1),
      'unit': '%',
      ...calcTrend(metrics.bodyFat, metrics.previousBodyFat),
    },
    {
      'label': L.t('Muscle Mass', 'كتلة العضلات'),
      'val': metrics.muscleMass.toStringAsFixed(1),
      'unit': L.t(' kg', ' كغ'),
      ...calcTrend(metrics.muscleMass, metrics.previousMuscleMass),
    },
    {
      'label': L.t('Fat Free Mass', 'الكتلة بلا دهون'),
      'val': metrics.fatFreeMass.toStringAsFixed(1),
      'unit': L.t(' kg', ' كغ'),
      'trend': '—',
      'isUp': false,
      'isNeutral': true,
    },
    {
      'label': L.t('Body Water', 'ماء الجسم'),
      'val': metrics.water.toStringAsFixed(1),
      'unit': L.t(' kg', ' كغ'),
      'trend': '—',
      'isUp': false,
      'isNeutral': true,
    },
    {
      'label': L.t('BMR', 'الأيض الأساسي'),
      'val': metrics.bmr.toStringAsFixed(0),
      'unit': L.t(' kcal', ' سعرة'),
      'trend': '—',
      'isUp': false,
      'isNeutral': true,
    },
    {
      'label': L.t('Metabolic Age', 'العمر الأيضي'),
      'val': metrics.metabolicAge.toStringAsFixed(0),
      'unit': L.t(' y', ' سنة'),
      'trend': '—',
      'isUp': false,
      'isNeutral': true,
    },
  ];
});

// Weekly Activity Data (returns 7 days counts for current week [Mon..Sun])
final weeklyActivityProvider = Provider<List<int>>((ref) {
  final history = ref.watch(workoutHistoryProvider);
  final now = DateTime.now();
  final counts = List.filled(7, 0); // Mon=0, Sun=6

  // start of week (monday)
  final offsetFromSaturday = (now.weekday + 1) % 7;
  final weekStart = now.subtract(Duration(days: offsetFromSaturday));
  final weekStartStartOfDay = DateTime(
    weekStart.year,
    weekStart.month,
    weekStart.day,
  );

  for (final h in history) {
    if (h.timestampIso == null) continue;
    final d = DateTime.parse(h.timestampIso!);
    if (d.isAfter(weekStartStartOfDay) ||
        d.isAtSameMomentAs(weekStartStartOfDay)) {
      counts[d.weekday - 1] += h.completedSets;
    }
  }
  return counts;
});

// Monthly Volume
final monthlyVolumeProvider = Provider<Map<String, dynamic>>((ref) {
  final history = ref.watch(workoutHistoryProvider);
  final now = DateTime.now();
  final thirtyDaysAgo = now.subtract(const Duration(days: 30));

  int sessions = 0;
  int totalSets = 0;
  int durationMins = 0;

  for (final h in history) {
    if (h.timestampIso == null) continue;
    final d = DateTime.parse(h.timestampIso!);
    if (d.isAfter(thirtyDaysAgo)) {
      sessions++;
      totalSets += h.completedSets;
      durationMins += h.durationMinutes;
    }
  }

  return {
    'sessions': sessions.toString(),
    'totalSets': totalSets.toString(),
    'gymTime': '${(durationMins / 60).toStringAsFixed(1)}h',
  };
});

// Muscle Frequency (Sets per category over 7 days)
final muscleFreqProvider = Provider<List<Map<String, dynamic>>>((ref) {
  final history = ref.watch(workoutHistoryProvider);
  final now = DateTime.now();
  final sevenDaysAgo = now.subtract(const Duration(days: 7));

  Map<String, int> counts = {};
  for (final h in history) {
    if (h.timestampIso == null) continue;
    final d = DateTime.parse(h.timestampIso!);
    if (d.isAfter(sevenDaysAgo)) {
      counts[h.category] = (counts[h.category] ?? 0) + h.completedSets;
    }
  }

  // Predefined colors
  final catColors = {
    'Chest': {'color': 0xFF0A64B0, 'bg': 0xFFE8F5FF},
    'Shoulders': {'color': 0xFF1A7A30, 'bg': 0xFFE8FFF0},
    'Back': {'color': 0xFF0A64B0, 'bg': 0xFFEBF5FF},
    'Legs': {'color': 0xFF7A4D0A, 'bg': 0xFFFFF8E8},
    'Core': {'color': 0xFF5B3FBF, 'bg': 0xFFF0EEFF},
    'Arms': {'color': 0xFFC05A0A, 'bg': 0xFFFFF0E8},
  };

  final List<Map<String, dynamic>> res = [];
  counts.forEach((cat, sets) {
    if (sets > 0) {
      final style = catColors[cat] ?? {'color': 0xFF1C1C1E, 'bg': 0xFFE5E5EA};
      res.add({
        'name': cat,
        'sets': sets,
        'color': style['color'],
        'bg': style['bg'],
      });
    }
  });

  res.sort((a, b) => (b['sets'] as int).compareTo(a['sets'] as int));
  return res;
});

// Personal Records
final profileRecordsProvider = Provider<List<Map<String, dynamic>>>((ref) {
  final exerciseHist = ref.watch(exerciseHistoryProvider).value ?? {};

  if (exerciseHist.isEmpty) {
    return [];
  }

  final List<Map<String, dynamic>> res = [];
  int rank = 1;

  // Sort by weight descending
  final sortedEntries = exerciseHist.entries.toList()
    ..sort((a, b) => b.value.weight.compareTo(a.value.weight));

  for (final entry in sortedEntries) {
    final isTop = rank <= 2;
    String dateStr = 'Recently';
    try {
      final dt = DateTime.parse(entry.value.dateIso);
      dateStr = DateFormat('MMM d').format(dt);
    } catch (_) {}

    res.add({
      'name': entry.key,
      'date': dateStr,
      'val': '${entry.value.weight} kg',
      'badge': 'PR',
      'rank': isTop ? '🏆' : rank.toString(),
      'rankBg': isTop ? 0xFFFFF8E8 : 0xFFF5F5F7,
      'rankColor': isTop ? 0xFFB07D10 : 0xFF8E8E93,
    });
    rank++;
  }

  return res;
});
