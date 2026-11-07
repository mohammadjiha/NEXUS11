part of '../coach_repository.dart';

/// The player split setup a coach edits.
extension CoachRepositoryTrainingPlan on CoachRepository {
  // ── Training Plan ──────────────────────────────────────────────────────────

  /// Saves (or overwrites) a player's split setup from the coach side.
  /// Writes to users/{playerUid}/appData/split_setup — same path the player app reads.
  Future<void> savePlayerSplitSetup({
    required String playerUid,
    required int daysPerWeek,
    required String splitType,
    required List<String> trainingDays,
    required DateTime planStartDate,
  }) async {
    final setupData = {
      'daysPerWeek': daysPerWeek,
      'splitType': splitType,
      'trainingDays': trainingDays,
      'planStartDate': planStartDate.toIso8601String(),
      'swappedDates': <String, String>{},
    };

    await _firestore
        .collection('users')
        .doc(playerUid)
        .collection('appData')
        .doc('split_setup')
        .set({
      'setupData': setupData,
      'isComplete': true,
      'setByCoach': true,
      'updatedAt': FieldValue.serverTimestamp(),
      // mergeFields (NOT merge:true): setupData is a MAP — deep-merging it
      // kept stale keys from the previous schedule (old swappedDates entries,
      // customDayMuscles of removed days), so leftovers of the old plan bled
      // into the new one. Replace the field wholesale.
    }, SetOptions(mergeFields: [
      'setupData',
      'isComplete',
      'setByCoach',
      'updatedAt',
    ]));

    // ── Remap the coach plan onto the NEW training days ──────────────────────
    // A player on the coach's plan trains from coach_plan.days (keyed by
    // weekday), NOT from split_setup — so changing the schedule here used to
    // change nothing on the player's side: the workouts stayed glued to the
    // old weekdays. Move each assigned routine (in weekday order) onto the new
    // training days, and REPLACE 'days' wholesale so no stale weekday remains.
    final planRef = _firestore
        .collection('users')
        .doc(playerUid)
        .collection('appData')
        .doc('coach_plan');
    final planSnap = await planRef.get();
    final rawDays = planSnap.data()?['days'];
    debugPrint('[SplitSetup] coach_plan exists=${planSnap.exists}, '
        'days type=${rawDays.runtimeType}, '
        'old keys=${rawDays is Map ? rawDays.keys.toList() : 'n/a'}, '
        'new trainingDays=$trainingDays');
    if (rawDays is Map<String, dynamic> && rawDays.isNotEmpty) {
      const order = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
      int idx(String d) {
        final i = order.indexOf(d);
        return i < 0 ? 99 : i;
      }

      final oldDays = rawDays.keys.toList()
        ..sort((a, b) => idx(a).compareTo(idx(b)));
      final newDays = List<String>.from(trainingDays)
        ..sort((a, b) => idx(a).compareTo(idx(b)));

      final remapped = <String, dynamic>{};
      for (var i = 0; i < newDays.length && i < oldDays.length; i++) {
        final value = rawDays[oldDays[i]];
        if (value is! Map) continue;
        final routine = Map<String, dynamic>.from(value);
        routine['id'] = 'coach_${newDays[i].toLowerCase()}';
        remapped[newDays[i]] = routine;
      }

      debugPrint('[SplitSetup] remapped keys=${remapped.keys.toList()}');
      if (remapped.isNotEmpty) {
        await planRef.set({
          'days': remapped,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(mergeFields: ['days', 'updatedAt']));
        debugPrint('[SplitSetup] coach_plan days replaced successfully');
      }
    }
  }

  /// Reads a player's current split setup. Returns null if not set.
  Future<Map<String, dynamic>?> getPlayerSplitSetup(String playerUid) async {
    final doc = await _firestore
        .collection('users')
        .doc(playerUid)
        .collection('appData')
        .doc('split_setup')
        .get();
    final data = doc.data()?['setupData'];
    return data is Map<String, dynamic> ? data : null;
  }

}
