import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import '../models/buddy_pair.dart';

/// The signed-in player's pairs, newest first.
final myBuddyPairsProvider = StreamProvider<List<BuddyPair>>((ref) {
  final uid = ref.watch(authStateProvider).asData?.value?.uid;
  if (uid == null) return Stream.value(const <BuddyPair>[]);
  return FirebaseFirestore.instance
      .collection('buddies')
      .where('members', arrayContains: uid)
      .snapshots()
      .map((s) {
    final list = [for (final d in s.docs) BuddyPair.fromMap(d.id, d.data())]
      ..sort((a, b) => (b.updatedAt ?? DateTime(0))
          .compareTo(a.updatedAt ?? DateTime(0)));
    return list;
  }).handleError((Object _) {});
});

/// The pair the buddy screen is about (currentPair), or null.
final myBuddyProvider = Provider<BuddyPair?>((ref) {
  final uid = ref.watch(authStateProvider).asData?.value?.uid;
  if (uid == null) return null;
  final pairs = ref.watch(myBuddyPairsProvider).asData?.value ?? const [];
  return currentPair(pairs, uid, DateTime.now());
});

/// One gym member as the gym already shows them (publicProfiles): a name and
/// a picture — what an invite needs, and no more.
typedef GymMate = ({String uid, String name, String photoUrl, String avatarId});

/// The signed-in player's gym mates (players), by name.
final gymMatesProvider = StreamProvider.autoDispose<List<GymMate>>((ref) {
  final me = ref.watch(currentUserModelProvider).asData?.value;
  final gymId = me?.gymId ?? '';
  if (me == null || gymId.isEmpty) return Stream.value(const <GymMate>[]);
  return FirebaseFirestore.instance
      .collection('publicProfiles')
      .where('gymId', isEqualTo: gymId)
      .snapshots()
      .map((s) {
    final out = <GymMate>[
      for (final d in s.docs)
        if (d.id != me.uid && '${d.data()['name'] ?? ''}'.trim().isNotEmpty)
          (
            uid: d.id,
            name: '${d.data()['name']}'.trim(),
            photoUrl: '${d.data()['photoUrl'] ?? ''}',
            avatarId: '${d.data()['avatarId'] ?? ''}',
          ),
    ]..sort((a, b) => a.name.compareTo(b.name));
    return out;
  }).handleError((Object _) {});
});

/// The buddy's picture, from the gym's public profiles.
final buddyPictureProvider = StreamProvider.autoDispose
    .family<({String photoUrl, String avatarId}), String>((ref, uid) {
  if (uid.isEmpty) return Stream.value((photoUrl: '', avatarId: ''));
  return FirebaseFirestore.instance
      .collection('publicProfiles')
      .doc(uid)
      .snapshots()
      .map((d) => (
            photoUrl: '${d.data()?['photoUrl'] ?? ''}',
            avatarId: '${d.data()?['avatarId'] ?? ''}',
          ))
      .handleError((Object _) {});
});

/// Every change goes through the buddy functions (the pair is server-only).
class BuddyRepository {
  const BuddyRepository();

  Future<Object?> _call(String name, Map<String, dynamic> data) async =>
      (await FirebaseFunctions.instance.httpsCallable(name).call(data)).data;

  Future<void> invite(String toUid, int target) =>
      _call('buddyInvite', {'toUid': toUid, 'target': target});

  Future<void> respond(String pairId, {required bool accept}) =>
      _call('buddyRespond', {'pairId': pairId, 'accept': accept});

  /// «أنجزت تمريني» — counted once a day. Returns whether it counted.
  Future<bool> done(String pairId) async {
    final r = await _call('buddyDone', {'pairId': pairId});
    return r is Map && r['counted'] == true;
  }

  Future<void> cheer(String pairId, String key) =>
      _call('buddyCheer', {'pairId': pairId, 'key': key});

  Future<void> settings(
    String pairId, {
    bool? muted,
    bool? hideProgress,
    int? target,
  }) =>
      _call('buddySettings', {
        'pairId': pairId,
        'muted': ?muted,
        'hideProgress': ?hideProgress,
        'target': ?target,
      });

  Future<void> end(String pairId, {bool block = false}) =>
      _call('buddyEnd', {'pairId': pairId, 'block': block});

  /// A server error's code ("CHEER_LIMIT"…), for the wording.
  static String codeOf(Object e) =>
      e is FirebaseFunctionsException ? (e.message ?? e.code) : '';
}

final buddyRepositoryProvider =
    Provider<BuddyRepository>((_) => const BuddyRepository());
