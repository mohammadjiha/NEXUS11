import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import '../../user/models/user_model.dart';
import '../models/default_machine_types.dart';
import '../models/machine_models.dart';

FirebaseFirestore get _db => FirebaseFirestore.instance;

CollectionReference<Map<String, dynamic>> _machines(String gymId) =>
    _db.collection('gyms').doc(gymId).collection('machines');

DocumentReference<Map<String, dynamic>> _managersDoc(String gymId) =>
    _db.collection('gyms').doc(gymId).collection('training').doc('machine_managers');

CollectionReference<Map<String, dynamic>> _reports(String gymId) =>
    _db.collection('gyms').doc(gymId).collection('machine_reports');

final _gymIdProvider = Provider<String?>((ref) {
  final id = ref.watch(currentUserModelProvider).asData?.value?.gymId;
  return id == null || id.isEmpty ? null : id;
});

/// The machine library: the shipped types with the super admin's edits on
/// top (same id → replaced; `hidden` → left out; a new id → added).
final machineTypesProvider = StreamProvider<List<MachineType>>((ref) {
  return _db.collection('machineTypes').snapshots().map((snap) {
    final byId = {for (final t in kDefaultMachineTypes) t.id: t};
    for (final d in snap.docs) {
      if (d.data()['hidden'] == true) {
        byId.remove(d.id);
      } else {
        byId[d.id] = MachineType.fromJson(d.id, d.data());
      }
    }
    return byId.values.toList();
  }).handleError((Object _) {});
});

/// The library type [id], falling back to the shipped one.
MachineType? machineTypeOf(List<MachineType>? types, String id) {
  for (final t in types ?? kDefaultMachineTypes) {
    if (t.id == id) return t;
  }
  for (final t in kDefaultMachineTypes) {
    if (t.id == id) return t;
  }
  return null;
}

/// The signed-in user's gym's machines, by name.
final gymMachinesProvider = StreamProvider<List<GymMachine>>((ref) {
  final gymId = ref.watch(_gymIdProvider);
  if (gymId == null) return Stream.value(const <GymMachine>[]);
  return _machines(gymId).snapshots().map((snap) {
    final list = [for (final d in snap.docs) GymMachine.fromDoc(d)]
      ..sort((a, b) => a.name.compareTo(b.name));
    return list;
  }).handleError((Object _) {});
});

/// Coaches the owner allowed to manage the gym's machines.
final machineManagersProvider = StreamProvider<Set<String>>((ref) {
  final gymId = ref.watch(_gymIdProvider);
  if (gymId == null) return Stream.value(const <String>{});
  return _managersDoc(gymId).snapshots().map((d) {
    final v = d.data()?['uids'];
    return v is List ? {for (final x in v) if (x is String) x} : const <String>{};
  }).handleError((Object _) {});
});

bool _isAdminRole(String? role) => const {
      'owner',
      'admin',
      'gym_admin',
      'SuperAdmin',
      'super_admin',
      'superadmin',
    }.contains(role);

/// Whether [me] may add, edit and print the gym's machines: the owner (and
/// admins), or a coach the owner allowed.
bool canManageMachines(UserModel? me, Set<String> managers) {
  if (me == null) return false;
  if (_isAdminRole(me.role)) return true;
  return me.role == 'coach' && managers.contains(me.uid);
}

/// Only the owner (and admins) decide which coaches manage machines.
bool canGrantMachines(UserModel? me) => _isAdminRole(me?.role);

final canManageMachinesProvider = Provider<bool>((ref) {
  final me = ref.watch(currentUserModelProvider).asData?.value;
  final managers = ref.watch(machineManagersProvider).asData?.value ?? const {};
  return canManageMachines(me, managers);
});

/// A "something is wrong with it" report.
class MachineReport {
  const MachineReport({
    required this.id,
    required this.machineId,
    required this.uid,
    required this.note,
    required this.at,
    required this.resolved,
  });
  final String id;
  final String machineId;
  final String uid;
  final String note;
  final DateTime? at;
  final bool resolved;
}

/// The gym's open reports, newest first — for staff.
final openMachineReportsProvider = StreamProvider<List<MachineReport>>((ref) {
  final gymId = ref.watch(_gymIdProvider);
  if (gymId == null || !ref.watch(canManageMachinesProvider)) {
    return Stream.value(const <MachineReport>[]);
  }
  return _reports(gymId)
      .where('resolved', isEqualTo: false)
      .snapshots()
      .map((snap) {
    final out = [
      for (final d in snap.docs)
        MachineReport(
          id: d.id,
          machineId: '${d.data()['machineId'] ?? ''}',
          uid: '${d.data()['uid'] ?? ''}',
          note: '${d.data()['note'] ?? ''}',
          at: (d.data()['createdAt'] as Timestamp?)?.toDate(),
          resolved: d.data()['resolved'] == true,
        ),
    ]..sort((a, b) => (b.at ?? DateTime(0)).compareTo(a.at ?? DateTime(0)));
    return out;
  }).handleError((Object _) {});
});

class MachinesRepository {
  const MachinesRepository();

  // ── Library (super admin) ──
  Future<void> saveType(MachineType t) =>
      _db.collection('machineTypes').doc(t.id).set({
        ...t.toJson(),
        'hidden': false,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  Future<void> hideType(String id) => _db
      .collection('machineTypes')
      .doc(id)
      .set({'hidden': true, 'updatedAt': FieldValue.serverTimestamp()});

  // ── The gym's machines (owner / allowed coach) ──
  Future<String> addMachine(String gymId, String uid, GymMachine m) async {
    final doc = _machines(gymId).doc();
    await doc.set({
      ...m.toJson(),
      'flagged': false,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': uid,
    });
    return doc.id;
  }

  Future<void> updateMachine(String gymId, String uid, GymMachine m) =>
      _machines(gymId).doc(m.id).update({
        ...m.toJson(),
        // The coach cleared them all.
        if (m.detailsJson.isEmpty) 'exerciseDetails': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': uid,
      });

  /// A new status. Back to available also clears the "reported" flag and
  /// closes the open reports for it.
  Future<void> setStatus(
      String gymId, String uid, String machineId, MachineStatus s) async {
    await _machines(gymId).doc(machineId).update({
      'status': s.wire,
      if (s == MachineStatus.available) 'flagged': false,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': uid,
    });
    if (s == MachineStatus.available) await resolveReports(gymId, uid, machineId);
  }

  /// "Checked — nothing wrong": the flag and the open reports are cleared.
  Future<void> resolveReports(String gymId, String uid, String machineId) async {
    final open = await _reports(gymId)
        .where('machineId', isEqualTo: machineId)
        .where('resolved', isEqualTo: false)
        .get();
    final batch = _db.batch();
    for (final d in open.docs) {
      batch.update(d.reference, {
        'resolved': true,
        'resolvedBy': uid,
        'resolvedAt': FieldValue.serverTimestamp(),
      });
    }
    batch.update(_machines(gymId).doc(machineId), {
      'flagged': false,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': uid,
    });
    await batch.commit();
  }

  /// A damaged or copied sticker: a new secret — the old QR stops working.
  Future<String> newToken(String gymId, String uid, String machineId) async {
    final t = newMachineToken();
    await _machines(gymId).doc(machineId).update({
      'qrToken': t,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': uid,
    });
    return t;
  }

  /// The coach's own video of an exercise on a machine, uploaded under the
  /// gym's folder. Returns its download link.
  Future<String> uploadExerciseVideo(String gymId, File file,
      {void Function(double progress)? onProgress}) async {
    final ext = file.path.split('.').last.toLowerCase();
    final type = switch (ext) {
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      '3gp' => 'video/3gpp',
      _ => 'video/mp4',
    };
    final ref = FirebaseStorage.instance.ref(
        'gyms/$gymId/machine_videos/${DateTime.now().millisecondsSinceEpoch}_${newMachineToken().substring(0, 8)}.${ext.length <= 4 ? ext : 'mp4'}');
    final task = ref.putFile(file, SettableMetadata(contentType: type));
    if (onProgress != null) {
      task.snapshotEvents.listen((s) {
        if (s.totalBytes > 0) onProgress(s.bytesTransferred / s.totalBytes);
      }, onError: (_) {});
    }
    await task;
    return ref.getDownloadURL();
  }

  Future<void> deleteMachine(String gymId, String machineId) =>
      _machines(gymId).doc(machineId).delete();

  Future<void> setManagers(String gymId, String uid, Set<String> uids) =>
      _managersDoc(gymId).set({
        'uids': uids.toList()..sort(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': uid,
      });

  // ── Members ──
  /// The machine of [gymId] whose QR carries [token], or null — a code of
  /// another gym, or one that was replaced.
  Future<GymMachine?> findByToken(String gymId, String token) async {
    final q = await _machines(gymId)
        .where('qrToken', isEqualTo: token)
        .limit(1)
        .get();
    return q.docs.isEmpty ? null : GymMachine.fromDoc(q.docs.first);
  }

  /// «فيه عطل» — reaches the gym's management (onMachineReport).
  Future<void> reportBroken(
          String gymId, String uid, String machineId, String note) =>
      _reports(gymId).add({
        'machineId': machineId,
        'uid': uid,
        'kind': 'broken',
        'note': note.trim().length > 300 ? note.trim().substring(0, 300) : note.trim(),
        'resolved': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
}

final machinesRepositoryProvider =
    Provider<MachinesRepository>((_) => const MachinesRepository());
