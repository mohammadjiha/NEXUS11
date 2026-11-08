part of '../auth_repository.dart';

// ── Login brute-force lockout ────────────────────────────────────────────────
//
// Thrown by [AuthRepository.signInWithEmail] instead of the raw
// FirebaseAuthException once the account is temporarily locked out after too
// many wrong-password attempts (enforced server-side by the checkLoginLock /
// recordLoginResult Cloud Functions — see functions/login_security.js).
class AccountLockedException implements Exception {
  final Duration remaining;
  AccountLockedException(this.remaining);
}

/// Thrown alongside a wrong-password/user-not-found failure so the UI can
/// show "N attempts left" before the account gets locked.
class WrongCredentialsException implements Exception {
  final int attemptsRemaining;
  WrongCredentialsException(this.attemptsRemaining);
}

/// Thrown when the account is bound to a DIFFERENT physical device. The login
/// UI shows a "your account is locked to another device — a request was sent to
/// the admin" message. A device-change request is written to the user doc for
/// the super admin to approve (see AuthRepository._enforceDeviceBinding).
class DeviceLockedException implements Exception {
  const DeviceLockedException();
}

class _LoginLockStatus {
  final bool locked;
  final int attemptsRemaining;
  final int? lockedUntilMs;
  const _LoginLockStatus({
    required this.locked,
    required this.attemptsRemaining,
    this.lockedUntilMs,
  });
}

// Google Web Client ID — move to --dart-define or Remote Config before public release.
// Run: flutter run --dart-define=GOOGLE_WEB_CLIENT_ID=<your_id>
// Read with: const String.fromEnvironment('GOOGLE_WEB_CLIENT_ID')
const _kGoogleWebClientId =
    '266704213953-26b9088f9s27ues94pobpf2mes4otogv.apps.googleusercontent.com';

final firebaseAuthProvider = Provider<FirebaseAuth>((ref) {
  return FirebaseAuth.instance;
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    ref.watch(firebaseAuthProvider),
    ref.watch(userRepositoryProvider),
  );
});

final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges();
});

final currentUserModelProvider = StreamProvider<UserModel?>((ref) {
  // Keyed on the uid alone: a new User object for the same person (token
  // refresh, profile reload) must not tear down and reopen the Firestore
  // listener that every screen hangs off.
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return const Stream.empty();
  return ref.watch(userRepositoryProvider).watchUser(uid);
});

/// Returns the signed-in user's first name (from displayName), or falls back
/// to the email prefix, or null if not signed in.
final currentUserFirstNameProvider = Provider<String?>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return null;
  final userModel = ref.watch(currentUserModelProvider).asData?.value;
  final firestoreName = userModel?.firstName?.trim();
  if (firestoreName != null && firestoreName.isNotEmpty) {
    return firestoreName;
  }
  final display = user.displayName;
  if (display != null && display.trim().isNotEmpty) {
    return display.trim().split(' ').first;
  }
  final email = user.email ?? '';
  if (email.isNotEmpty) return email.split('@').first;
  return null;
});

/// Returns the signed-in user's gym ID, or null if not assigned.
///
/// Derived from [currentUserModelProvider] — zero extra Firestore reads.
/// Lives here (not in admin_provider) so every feature can import it
/// without pulling in admin-specific code.
final currentGymIdProvider = Provider<String?>((ref) {
  final gymId =
      ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId))?.trim();
  return (gymId == null || gymId.isEmpty) ? null : gymId;
});

/// Returns the signed-in user's role string, or null if not signed in.
///
/// Derived from [currentUserModelProvider] — zero extra Firestore reads.
final currentUserRoleProvider = Provider<String?>((ref) {
  return ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.role));
});

/// Real-time stream of the current player's assigned coach user document.
///
/// Returns null when:
/// - The player has no [assignedCoachUid]
/// - The coach document doesn't exist in Firestore
///
/// Used on the player dashboard and profile to display coach info,
/// and to open the in-app chat with the coach.
final assignedCoachProvider = StreamProvider.autoDispose<UserModel?>((ref) {
  final coachUid = ref
      .watch(currentUserModelProvider)
      .asData
      ?.value
      ?.assignedCoachUid
      ?.trim();

  if (coachUid == null || coachUid.isEmpty) return Stream.value(null);

  return FirebaseFirestore.instance
      .collection('users')
      .doc(coachUid)
      .snapshots()
      .map((doc) {
    if (!doc.exists || doc.data() == null) return null;
    final data = Map<String, dynamic>.from(doc.data()!);
    data['uid'] = doc.id;
    return UserModel.fromMap(data);
  });
});

/// Returns the signed-in user's initials (up to 2 chars) for avatar display.
final currentUserInitialsProvider = Provider<String>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return '?';
  final userModel = ref.watch(currentUserModelProvider).asData?.value;
  final nameParts = [
    userModel?.firstName?.trim(),
    userModel?.lastName?.trim(),
  ].where((part) => part != null && part.isNotEmpty).cast<String>().toList();
  if (nameParts.length >= 2) {
    return '${nameParts.first[0]}${nameParts.last[0]}'.toUpperCase();
  }
  if (nameParts.length == 1) {
    final name = nameParts.first;
    return name.substring(0, name.length.clamp(1, 2)).toUpperCase();
  }
  final display = user.displayName?.trim() ?? '';
  if (display.isNotEmpty) {
    final parts = display.split(' ').where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return display.substring(0, display.length.clamp(1, 2)).toUpperCase();
  }
  final email = user.email ?? '';
  if (email.isNotEmpty) return email[0].toUpperCase();
  return '?';
});

class AuthProfileInput {
  final String? firstName;
  final String? lastName;
  final String? phone;
  final String? gymId;
  final String? role;

  /// The sign-up's own "I agree" box was ticked. Recorded with the account's
  /// document when it is created, so the consent screen is not shown again.
  final bool termsAccepted;

  const AuthProfileInput({
    this.firstName,
    this.lastName,
    this.phone,
    this.gymId,
    this.role,
    this.termsAccepted = false,
  });
}
