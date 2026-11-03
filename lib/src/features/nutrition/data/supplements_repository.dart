import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../auth/data/auth_repository.dart';
import '../domain/models/supplement_model.dart';
import '../services/alarm_service.dart';

final supplementsRepositoryProvider = Provider<SupplementsRepository>((ref) {
  // Only the uid. Watching the whole user model rebuilt this repository on
  // EVERY change to users/{uid} — and toggleSupplement() itself writes
  // lastActivityLogAt there. So each tick rebuilt the repository, which
  // restarted both supplement streams, which put the screen back into its
  // loading skeleton for a moment: the "quick refresh" on every tap.
  final uid = ref.watch(
    currentUserModelProvider.select((u) => u.asData?.value?.uid),
  );
  return SupplementsRepository(FirebaseFirestore.instance, uid);
});

class SupplementsRepository {
  final FirebaseFirestore _firestore;
  final String? _uid;

  SupplementsRepository(this._firestore, this._uid);

  CollectionReference<Map<String, dynamic>>? get _routineRef {
    if (_uid == null) return null;
    return _firestore.collection('users').doc(_uid).collection('supplements_routine');
  }

  CollectionReference<Map<String, dynamic>>? get _historyRef {
    if (_uid == null) return null;
    return _firestore.collection('users').doc(_uid).collection('supplements_history');
  }

  Stream<List<SupplementItem>> watchRoutine() {
    if (_routineRef == null) return Stream.value([]);
    return _routineRef!.snapshots().map((snapshot) {
      return snapshot.docs.map((doc) => SupplementItem.fromMap(doc.data(), doc.id)).toList();
    });
  }

  Future<void> saveSupplement(SupplementItem item) async {
    if (_routineRef == null) return;
    await _routineRef!.doc(item.id).set(item.toMap());

    if (item.reminderTime != null && item.reminderTime!.isNotEmpty) {
      final parts = item.reminderTime!.split(':');
      if (parts.length == 2) {
        final hour = int.tryParse(parts[0]) ?? 0;
        final minute = int.tryParse(parts[1]) ?? 0;
        await AlarmService().scheduleMealAlarm(
          id: item.id.hashCode,
          title: item.name,
          body: item.details.isNotEmpty ? item.details : 'Time to take your supplement!',
          time: TimeOfDay(hour: hour, minute: minute),
        );
      }
    } else {
      await AlarmService().cancelAlarm(item.id.hashCode);
    }
  }

  Future<void> deleteSupplement(String id) async {
    if (_routineRef == null) return;
    await _routineRef!.doc(id).delete();
    await AlarmService().cancelAlarm(id.hashCode);
  }

  Stream<SupplementDailyLog> watchDailyLog(String date) {
    if (_historyRef == null) return Stream.value(SupplementDailyLog(date: date, takenIds: []));
    return _historyRef!.doc(date).snapshots().map((doc) {
      if (!doc.exists) return SupplementDailyLog(date: date, takenIds: []);
      return SupplementDailyLog.fromMap(doc.data()!, doc.id);
    });
  }

  Future<void> toggleSupplement(String date, String supplementId, bool isTaken) async {
    if (_historyRef == null || _uid == null) return;
    final docRef = _historyRef!.doc(date);
    // Batched with a lastActivityLogAt bump so firestore.rules'
    // activityLogCooldownPassed() can rate-limit supplements_history creates
    // (see firestore.rules supplements_history create rule).
    final batch = _firestore.batch();
    batch.set(
      docRef,
      {
        'takenIds': isTaken
            ? FieldValue.arrayUnion([supplementId])
            : FieldValue.arrayRemove([supplementId]),
      },
      SetOptions(merge: true),
    );
    batch.set(
      _firestore.collection('users').doc(_uid),
      {'lastActivityLogAt': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );
    await batch.commit();
  }

  Future<void> setupDefaultSupplementsIfNeeded() async {
    if (_routineRef == null) return;
    final snapshot = await _routineRef!.limit(1).get();
    if (snapshot.docs.isEmpty) {
      final batch = _firestore.batch();
      
      final defaults = [
        SupplementItem(id: const Uuid().v4(), name: 'Creatine Monohydrate', details: '5g - With breakfast', timing: SupplementTiming.morning, emoji: '💊', iconBgColor: 0xFFE8F5FF),
        SupplementItem(id: const Uuid().v4(), name: 'Vitamin D3 + K2', details: '2000 IU - With meal', timing: SupplementTiming.morning, emoji: '🌅', iconBgColor: 0xFFFFF8E8),
        SupplementItem(id: const Uuid().v4(), name: 'Omega-3', details: '2 caps - With breakfast', timing: SupplementTiming.morning, emoji: '🐟', iconBgColor: 0xFFE8FFF0),
        SupplementItem(id: const Uuid().v4(), name: 'Pre-Workout', details: '1 scoop - 30 min before', timing: SupplementTiming.preWorkout, emoji: '⚡', iconBgColor: 0xFFFFF0E8),
        SupplementItem(id: const Uuid().v4(), name: 'Whey Protein', details: '30g - Post-workout', timing: SupplementTiming.postWorkout, emoji: '🥛', iconBgColor: 0xFFE8FFF0),
      ];

      for (var item in defaults) {
        batch.set(_routineRef!.doc(item.id), item.toMap());
      }
      
      await batch.commit();
    }
  }
}

