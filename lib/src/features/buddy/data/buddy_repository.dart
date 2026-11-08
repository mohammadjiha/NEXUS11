import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import '../models/buddy_pair.dart';

/// The signed-in player's pairs, newest first.
final myBuddyPairsProvider = StreamProvider<List<BuddyPair>>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(const <BuddyPair>[]);
  return FirebaseFirestore.instance
      .collection('buddies')
      .where('members', arrayContains: uid)
      .snapshots()
      .map((s) {
        final list = [for (final d in s.docs) BuddyPair.fromMap(d.id, d.data())]
          ..sort(
            (a, b) => (b.updatedAt ?? DateTime(0)).compareTo(
              a.updatedAt ?? DateTime(0),
            ),
          );
        return list;
      })
      .handleError((Object _) {});
});

/// The pairs the buddy screen is about (openPairs): a standing buddy and a
/// one-off can run side by side.
final myOpenBuddiesProvider = Provider<List<BuddyPair>>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return const [];
  final pairs = ref.watch(myBuddyPairsProvider).asData?.value ?? const [];
  return openPairs(pairs, uid, DateTime.now());
});

/// The first of them (currentPair), or null.
final myBuddyProvider = Provider<BuddyPair?>((ref) {
  final l = ref.watch(myOpenBuddiesProvider);
  return l.isEmpty ? null : l.first;
});

/// My own free slots for [pairId] (buddies/{pairId}/avail/{me}) — only I
/// can read them; the buddy sees the overlap.
final myBuddySlotsProvider = StreamProvider.autoDispose
    .family<List<String>, String>((ref, pairId) {
      final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
      if (uid == null) return Stream.value(const <String>[]);
      return FirebaseFirestore.instance
          .collection('buddies')
          .doc(pairId)
          .collection('avail')
          .doc(uid)
          .snapshots()
          .map(
            (d) => [
              for (final s
                  in (d.data()?['slots'] is List
                      ? d.data()!['slots'] as List
                      : const []))
                '$s',
            ],
          )
          .handleError((Object _) {});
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
      })
      .handleError((Object _) {});
});

/// The buddy's picture, from the gym's public profiles.
final buddyPictureProvider = StreamProvider.autoDispose
    .family<({String photoUrl, String avatarId}), String>((ref, uid) {
      if (uid.isEmpty) return Stream.value((photoUrl: '', avatarId: ''));
      return FirebaseFirestore.instance
          .collection('publicProfiles')
          .doc(uid)
          .snapshots()
          .map(
            (d) => (
              photoUrl: '${d.data()?['photoUrl'] ?? ''}',
              avatarId: '${d.data()?['avatarId'] ?? ''}',
            ),
          )
          .handleError((Object _) {});
    });

/// Every change goes through the buddy functions (the pair is server-only).
class BuddyRepository {
  const BuddyRepository();

  Future<Object?> _call(String name, Map<String, dynamic> data) async =>
      (await FirebaseFunctions.instance.httpsCallable(name).call<dynamic>(data)).data;

  /// [kind] 'ongoing' | 'once'; [target] sessions together a week.
  Future<void> invite(
    String toUid, {
    required String kind,
    required int target,
  }) => _call('buddyInvite', {'toUid': toUid, 'kind': kind, 'target': target});

  Future<void> respond(String pairId, {required bool accept}) =>
      _call('buddyRespond', {'pairId': pairId, 'accept': accept});

  Future<void> availability(String pairId, List<String> slots) =>
      _call('buddyAvailability', {'pairId': pairId, 'slots': slots});

  Future<void> proposePlan(String pairId, BuddyPlan plan) =>
      _call('buddyPlan', {
        'pairId': pairId,
        'action': 'propose',
        'days': plan.days,
        'date': plan.date,
        'time': plan.time,
      });

  Future<void> acceptPlan(String pairId) =>
      _call('buddyPlan', {'pairId': pairId, 'action': 'accept'});

  Future<void> clearPlan(String pairId) =>
      _call('buddyPlan', {'pairId': pairId, 'action': 'clear'});

  /// Before a session: 'coming' | 'postpone' | 'excuse'.
  Future<void> rsvp(String pairId, String day, String answer) =>
      _call('buddyRsvp', {'pairId': pairId, 'day': day, 'answer': answer});

  /// After it: 'together' | 'postponed' | 'excused'.
  Future<void> confirm(String pairId, String day, String outcome) =>
      _call('buddyConfirm', {'pairId': pairId, 'day': day, 'outcome': outcome});

  Future<void> cheer(String pairId, String key) =>
      _call('buddyCheer', {'pairId': pairId, 'key': key});

  Future<void> settings(
    String pairId, {
    bool? muted,
    bool? muteReminders,
    bool? hideProgress,
    bool? shareHistory,
    bool? shareWorkout,
    int? target,
    int? pauseDays,
  }) => _call('buddySettings', {
    'pairId': pairId,
    'muted': ?muted,
    'muteReminders': ?muteReminders,
    'hideProgress': ?hideProgress,
    'shareHistory': ?shareHistory,
    'shareWorkout': ?shareWorkout,
    'target': ?target,
    'pauseDays': ?pauseDays,
  });

  /// «حاب تكملوا؟» — 'yes' | 'no'.
  Future<void> checkIn(String pairId, {required bool yes}) =>
      _call('buddyCheckIn', {'pairId': pairId, 'vote': yes ? 'yes' : 'no'});

  Future<void> badge(String pairId, {required bool show}) =>
      _call('buddyBadge', {'pairId': pairId, 'show': show});

  Future<void> end(String pairId, {bool block = false}) =>
      _call('buddyEnd', {'pairId': pairId, 'block': block});

  /// A server error's code ("CHEER_LIMIT"…), for the wording.
  static String codeOf(Object e) =>
      e is FirebaseFunctionsException ? (e.message ?? e.code) : '';
}

final buddyRepositoryProvider = Provider<BuddyRepository>(
  (_) => const BuddyRepository(),
);
