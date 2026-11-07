import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/report_error.dart';
import '../auth/data/auth_repository.dart';
import '../smart_workout/data/training_repository.dart';

/// «جولة NEXUS» — the in-app tour a player sees once, when their account is
/// new. Whether they saw it lives on the account (users/{uid}/appData/
/// app_tour), so a second phone doesn't show it again.
///
/// Pure parts (which slides, when to show it) are tested in
/// test/unit/utils/app_tour_test.dart.

/// The tour runs on the live app, not on slides: see tour_practice.dart.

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

final appTourProvider = StreamProvider<TourState>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(const TourState());
  return ref.watch(trainingRepositoryProvider).watchAppData(uid, 'app_tour').map((d) {
    final m = d ?? const <String, dynamic>{};
    DateTime? at(Object? v) => v is Timestamp ? v.toDate() : null;
    return TourState(
      loaded: true,
      seenAt: at(m['seenAt']),
      cardDismissedAt: at(m['cardDismissedAt']),
    );
  }).handleError((Object e) => logIgnoredError(e, 'appTour.watch'));
});

class AppTourRepository {
  AppTourRepository(this._training);

  final TrainingRepository _training;

  /// Finished or skipped: it doesn't open by itself again.
  Future<void> markSeen(String uid) => _training.mergeAppData(uid, 'app_tour', {
        'seenAt': FieldValue.serverTimestamp(),
      });

  /// The home card closed without taking the tour.
  Future<void> dismissCard(String uid) =>
      _training.mergeAppData(uid, 'app_tour', {
        'cardDismissedAt': FieldValue.serverTimestamp(),
      });
}

final appTourRepositoryProvider = Provider<AppTourRepository>(
    (ref) => AppTourRepository(ref.watch(trainingRepositoryProvider)));
