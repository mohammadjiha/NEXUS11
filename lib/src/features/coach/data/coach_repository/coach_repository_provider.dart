part of '../coach_repository.dart';

final coachRepositoryProvider = Provider(
  (ref) => CoachRepository(
    firestore: ref.watch(firestoreProvider),
    auth: ref.watch(firebaseAuthProvider),
  ),
);

final coachMembersProvider = StreamProvider.autoDispose<List<UserModel>>((ref) {
  final user = ref.watch(currentUserModelProvider).asData?.value;
  if (user == null) return Stream.value([]);
  return ref.watch(coachRepositoryProvider).getMembers(user.uid, user.gymId);
});

final coachSentNotificationsProvider =
    StreamProvider.autoDispose<List<CoachSentNotification>>((ref) {
      final user = ref.watch(authStateProvider).asData?.value;
      if (user == null) return Stream.value([]);
      return ref.watch(coachRepositoryProvider).getSentNotifications(user.uid);
    });

final coachPaymentsProvider = StreamProvider.autoDispose
    .family<List<PaymentRecord>, String>((ref, uid) {
      return ref.watch(coachRepositoryProvider).getPaymentHistory(uid);
    });
