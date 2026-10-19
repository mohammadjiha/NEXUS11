import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/data/auth_repository.dart';

/// «جولة NEXUS» — the in-app tour a player sees once, when their account is
/// new. Whether they saw it lives on the account (users/{uid}/appData/
/// app_tour), so a second phone doesn't show it again.
///
/// Pure parts (which slides, when to show it) are tested in
/// test/unit/utils/app_tour_test.dart.

/// The tour's screens. [workout] is hands-on: the player taps the real
/// Workout tab, logs a practice set, and is shown the other tabs on the
/// real bottom bar (tour_practice.dart) — what used to be the progress,
/// food and people screens.
enum TourSlide { welcome, workout, start }

/// The slides, in order. What a slide says adapts to the player (their
/// coach, their gym's machines) — see the tour screen.
const kTourSlides = TourSlide.values;

/// An account this new opens the tour by itself; older ones get a card.
const kTourNewAccountDays = 3;

/// What the tour knows about the player.
class TourState {
  const TourState({this.loaded = false, this.seenAt, this.cardDismissedAt});
  final bool loaded;
  final DateTime? seenAt;
  final DateTime? cardDismissedAt;

  bool get seen => seenAt != null;
}

/// Open the tour by itself? A player, a new account, never seen it.
bool tourAutoOpens({
  required TourState state,
  required String? role,
  required DateTime accountCreated,
  required DateTime now,
}) =>
    state.loaded &&
    !state.seen &&
    role == 'player' &&
    now.difference(accountCreated).inDays < kTourNewAccountDays;

/// Show the «جولة سريعة» card on home? A player who has neither seen the
/// tour nor closed the card, and whose account is past the auto-open days.
bool tourCardShows({
  required TourState state,
  required String? role,
  required DateTime accountCreated,
  required DateTime now,
}) =>
    state.loaded &&
    !state.seen &&
    state.cardDismissedAt == null &&
    role == 'player' &&
    now.difference(accountCreated).inDays >= kTourNewAccountDays;

DocumentReference<Map<String, dynamic>> _doc(String uid) =>
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('appData')
        .doc('app_tour');

final appTourProvider = StreamProvider<TourState>((ref) {
  final uid = ref.watch(authStateProvider).asData?.value?.uid;
  if (uid == null) return Stream.value(const TourState());
  return _doc(uid).snapshots().map((d) {
    final m = d.data() ?? const <String, dynamic>{};
    DateTime? at(Object? v) => v is Timestamp ? v.toDate() : null;
    return TourState(
      loaded: true,
      seenAt: at(m['seenAt']),
      cardDismissedAt: at(m['cardDismissedAt']),
    );
  }).handleError((Object _) {});
});

class AppTourRepository {
  const AppTourRepository();

  /// Finished or skipped: it doesn't open by itself again.
  Future<void> markSeen(String uid) => _doc(uid).set({
        'seenAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  /// The home card closed without taking the tour.
  Future<void> dismissCard(String uid) => _doc(uid).set({
        'cardDismissedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
}

final appTourRepositoryProvider =
    Provider<AppTourRepository>((_) => const AppTourRepository());
