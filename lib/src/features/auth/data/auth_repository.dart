import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../../core/utils/role_utils.dart';
import '../../device_lock/device_lock_service.dart';
import '../../user/data/user_repository.dart';
import '../../user/models/user_model.dart';
import '../../wearables/steps/step_service.dart';
import 'terms_version.dart';

// ── Login brute-force lockout ────────────────────────────────────────────────
//
// Thrown by [AuthRepository.signInWithEmail] instead of the raw
// FirebaseAuthException once the account is temporarily locked out after too
// many wrong-password attempts (enforced server-side by the checkLoginLock /
// recordLoginResult Cloud Functions — see functions/index.js).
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

class AuthRepository {
  final FirebaseAuth _auth;
  final UserRepository _userRepo;

  AuthRepository(this._auth, this._userRepo);

  /// One-device lock gate used by the phone-2FA screen before it sends an
  /// OTP: false only when the server says this phone is not the one the
  /// account is bound to. Also binds the first phone (deviceCheckIn). Fails
  /// open — any error reads as allowed.
  ///
  /// The lock itself no longer lives here. It used to run at email sign-in
  /// only (Google and Apple never ran it) and only at sign-in (a phone that
  /// was already in stayed in). The server decides now (functions:
  /// "One-device lock") and the router follows the bound device live, for
  /// every way in — see _AuthChangeNotifier.deviceLocked and /device_locked.
  Future<bool> isCurrentDeviceAllowed(String uid) async {
    final status = await DeviceLockService.checkIn();
    return !status.locked;
  }

  static Future<void>? _googleInitFuture;

  Stream<User?> authStateChanges() => _auth.authStateChanges();
  User? get currentUser => _auth.currentUser;

  /// Signs this device out of Firebase only, without the device clean-up
  /// that [signOut] does (push token, Google session). For a session that
  /// never became a full sign-in: a phone code, a trial or kitchen requester,
  /// a sign-in refused half way. Does nothing when nobody is signed in.
  Future<void> endSession() async {
    if (_auth.currentUser != null) await _auth.signOut();
  }

  /// Sends an SMS code to [phoneNumber]; the callbacks are Firebase's own.
  Future<void> verifyPhoneNumber({
    required String phoneNumber,
    int? forceResendingToken,
    Duration timeout = const Duration(seconds: 30),
    required PhoneVerificationCompleted verificationCompleted,
    required PhoneVerificationFailed verificationFailed,
    required PhoneCodeSent codeSent,
    required PhoneCodeAutoRetrievalTimeout codeAutoRetrievalTimeout,
  }) =>
      _auth.verifyPhoneNumber(
        phoneNumber: phoneNumber,
        forceResendingToken: forceResendingToken,
        timeout: timeout,
        verificationCompleted: verificationCompleted,
        verificationFailed: verificationFailed,
        codeSent: codeSent,
        codeAutoRetrievalTimeout: codeAutoRetrievalTimeout,
      );

  /// Signs in with a credential, such as a phone code's.
  Future<UserCredential> signInWithCredential(AuthCredential credential) =>
      _auth.signInWithCredential(credential);

  /// Moves the signed-in account to the phone number [credential] proves.
  Future<void> updatePhoneNumber(PhoneAuthCredential credential) async {
    await _auth.currentUser?.updatePhoneNumber(credential);
  }

  /// Sets a new password on the account the phone code signed in to, through
  /// the resetPasswordViaPhone function, and returns its answer as is.
  Future<Object?> resetPasswordViaPhone(Map<String, dynamic> payload) async =>
      (await FirebaseFunctions.instanceFor(region: 'us-central1')
              .httpsCallable('resetPasswordViaPhone')
              .call(payload))
          .data;

  /// Emails [email] a link to set a new password.
  Future<void> sendPasswordResetEmail(String email) =>
      _auth.sendPasswordResetEmail(email: email);

  Future<UserCredential> signInWithEmail(
    String email,
    String password, {
    String? requiredGymId,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();

    // ── 1. Pre-flight lockout check — never even try Firebase Auth if this
    // email is currently locked out from too many recent wrong attempts.
    final lockStatus = await _checkLoginLock(normalizedEmail);
    if (lockStatus.locked) {
      final remainingMs =
          (lockStatus.lockedUntilMs ?? 0) - DateTime.now().millisecondsSinceEpoch;
      throw AccountLockedException(
        Duration(milliseconds: remainingMs > 0 ? remainingMs : 0),
      );
    }

    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      // Success — reset the counter. Fire-and-forget: never block a
      // successful login on this bookkeeping call.
      unawaited(_recordLoginResult(normalizedEmail, success: true));

      await _ensureCurrentUserBelongsToGym(
        credential.user,
        requiredGymId: requiredGymId,
        gymCodeRequired: true,
      );
      await _ensureGymIsActive(credential.user);
      await _syncFirebaseUser(
        credential.user,
        authProvider: 'password',
        registerGymId: requiredGymId,
      );
      // The one-device lock is not checked here any more: the router sends a
      // phone that isn't the account's to /device_locked, for every sign-in
      // method, where the player can move the account or ask for approval.
      return credential;
    } on FirebaseAuthException catch (e) {
      // Only count genuine wrong-credential failures — not network errors,
      // gym-status errors, etc. (those aren't password-guessing attempts).
      const wrongCredCodes = {
        'wrong-password',
        'user-not-found',
        'invalid-credential',
        'INVALID_LOGIN_CREDENTIALS',
      };
      if (wrongCredCodes.contains(e.code)) {
        final result = await _recordLoginResult(normalizedEmail, success: false);
        if (result.locked) {
          final remainingMs = (result.lockedUntilMs ?? 0) -
              DateTime.now().millisecondsSinceEpoch;
          throw AccountLockedException(
            Duration(milliseconds: remainingMs > 0 ? remainingMs : 0),
          );
        }
        throw WrongCredentialsException(result.attemptsRemaining);
      }
      rethrow;
    }
  }

  /// Calls the checkLoginLock Cloud Function. Fails OPEN (never blocks a
  /// legitimate login attempt) if the function call itself errors out —
  /// e.g. a cold start or transient network hiccup should never lock anyone
  /// out of their own account.
  Future<_LoginLockStatus> _checkLoginLock(String email) async {
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('checkLoginLock');
      final result = await callable.call({'email': email});
      final data = Map<String, dynamic>.from(result.data as Map);
      return _LoginLockStatus(
        locked: data['locked'] == true,
        attemptsRemaining: (data['attemptsRemaining'] as num?)?.toInt() ?? 5,
        lockedUntilMs: (data['lockedUntilMs'] as num?)?.toInt(),
      );
    } catch (e) {
      debugPrint('checkLoginLock failed (failing open): $e');
      return const _LoginLockStatus(locked: false, attemptsRemaining: 5);
    }
  }

  /// Calls the recordLoginResult Cloud Function after every sign-in attempt.
  Future<_LoginLockStatus> _recordLoginResult(
    String email, {
    required bool success,
  }) async {
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('recordLoginResult');
      final result = await callable.call({'email': email, 'success': success});
      final data = Map<String, dynamic>.from(result.data as Map);
      return _LoginLockStatus(
        locked: data['locked'] == true,
        attemptsRemaining: (data['attemptsRemaining'] as num?)?.toInt() ?? 5,
        lockedUntilMs: (data['lockedUntilMs'] as num?)?.toInt(),
      );
    } catch (e) {
      debugPrint('recordLoginResult failed (failing open): $e');
      return const _LoginLockStatus(locked: false, attemptsRemaining: 5);
    }
  }

  Future<UserCredential> signUpWithEmail(
    String email,
    String password, {
    AuthProfileInput profile = const AuthProfileInput(),
  }) async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );

    final displayName = [
      profile.firstName?.trim(),
      profile.lastName?.trim(),
    ].where((part) => part != null && part.isNotEmpty).join(' ');
    if (displayName.isNotEmpty) {
      await credential.user?.updateDisplayName(displayName);
    }
    await credential.user?.sendEmailVerification();

    return credential;
  }

  Future<void> resendCurrentUserEmailVerification() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'not-signed-in',
        message: 'No signed-in user was found.',
      );
    }

    await user.reload();
    final refreshedUser = _auth.currentUser;
    if (refreshedUser == null) {
      throw FirebaseAuthException(
        code: 'not-signed-in',
        message: 'No signed-in user was found.',
      );
    }
    if (!refreshedUser.emailVerified) {
      await refreshedUser.sendEmailVerification();
    }
  }

  Future<bool> syncCurrentUserAfterEmailVerified({
    AuthProfileInput profile = const AuthProfileInput(),
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'not-signed-in',
        message: 'No signed-in user was found.',
      );
    }

    await user.reload();
    final refreshedUser = _auth.currentUser;
    if (refreshedUser?.emailVerified != true) {
      return false;
    }

    await _ensureEmailCanJoinGym(
      refreshedUser!,
      gymId: profile.gymId,
      role: profile.role,
    );

    await _syncFirebaseUser(
      refreshedUser,
      authProvider: 'password',
      profile: profile,
    );
    return true;
  }

  Future<UserCredential> signInWithGoogle({
    AuthProfileInput profile = const AuthProfileInput(),
    String? requiredGymId,
  }) async {
    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..addScope('profile');
      final credential = await _auth.signInWithPopup(provider);
      await _ensureCurrentUserBelongsToGym(
        credential.user,
        requiredGymId: requiredGymId,
      );
      await _ensureEmailCanJoinGym(
        credential.user,
        gymId: profile.gymId,
        role: profile.role,
      );
      await _ensureGymIsActive(credential.user);
      await _syncFirebaseUser(
        credential.user,
        authProvider: 'google',
        profile: profile,
        registerGymId: requiredGymId,
      );
      return credential;
    }

    await _ensureGoogleInitialized();
    await GoogleSignIn.instance.signOut();

    final googleUser = await GoogleSignIn.instance.authenticate();
    final googleAuth = googleUser.authentication;

    if (googleAuth.idToken == null) {
      throw FirebaseAuthException(
        code: 'missing-google-id-token',
        message: 'Google did not return an ID token.',
      );
    }

    final credential = await _auth.signInWithCredential(
      GoogleAuthProvider.credential(idToken: googleAuth.idToken),
    );

    await _ensureCurrentUserBelongsToGym(
      credential.user,
      requiredGymId: requiredGymId,
    );
    await _ensureEmailCanJoinGym(
      credential.user,
      gymId: profile.gymId,
      role: profile.role,
    );
    await _ensureGymIsActive(credential.user);

    await _syncFirebaseUser(
      credential.user,
      authProvider: 'google',
      profile: profile,
      registerGymId: requiredGymId,
    );

    return credential;
  }

  Future<UserCredential> signInWithApple({
    AuthProfileInput profile = const AuthProfileInput(),
    String? requiredGymId,
  }) async {
    if (kIsWeb) {
      final credential = await _auth.signInWithPopup(AppleAuthProvider());
      await _ensureCurrentUserBelongsToGym(
        credential.user,
        requiredGymId: requiredGymId,
      );
      await _ensureEmailCanJoinGym(
        credential.user,
        gymId: profile.gymId,
        role: profile.role,
      );
      await _syncFirebaseUser(
        credential.user,
        authProvider: 'apple',
        profile: profile,
        registerGymId: requiredGymId,
      );
      return credential;
    }

    final rawNonce = _generateNonce();
    final nonce = _sha256ofString(rawNonce);
    final appleCredential = await SignInWithApple.getAppleIDCredential(
      scopes: [
        AppleIDAuthorizationScopes.email,
        AppleIDAuthorizationScopes.fullName,
      ],
      nonce: nonce,
    );

    final oauthCredential = OAuthProvider(
      'apple.com',
    ).credential(idToken: appleCredential.identityToken, rawNonce: rawNonce);

    final credential = await _auth.signInWithCredential(oauthCredential);

    await _ensureCurrentUserBelongsToGym(
      credential.user,
      requiredGymId: requiredGymId,
    );

    final appleProfile = AuthProfileInput(
      firstName: profile.firstName ?? appleCredential.givenName,
      lastName: profile.lastName ?? appleCredential.familyName,
      phone: profile.phone,
      gymId: profile.gymId,
      role: profile.role,
    );
    await _ensureEmailCanJoinGym(
      credential.user,
      gymId: appleProfile.gymId,
      role: appleProfile.role,
    );
    await _ensureGymIsActive(credential.user);

    await _syncFirebaseUser(
      credential.user,
      authProvider: 'apple',
      profile: appleProfile,
      registerGymId: requiredGymId,
    );

    return credential;
  }

  Future<void> updateCurrentUserProfile(AuthProfileInput profile) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'not-signed-in',
        message: 'No signed-in user was found.',
      );
    }

    await user.reload();
    final refreshedUser = _auth.currentUser;
    if (profile.gymId != null && profile.gymId!.trim().isNotEmpty) {
      await _ensureEmailCanJoinGym(
        refreshedUser,
        gymId: profile.gymId,
        role: profile.role,
      );
    }

    await _userRepo.updateProfileData(
      uid: refreshedUser?.uid ?? user.uid,
      firstName: profile.firstName,
      lastName: profile.lastName,
      phone: profile.phone,
      gymId: profile.gymId,
      role: profile.role,
    );

    // The phone write above always succeeds (users can write their own
    // /users/{uid} doc), but /accountRecovery is locked to admins/coaches by
    // firestore.rules — a plain player could never legally write their own
    // new mapping there directly. Sync it server-side (Admin SDK bypasses
    // the rule) so phone-based password recovery keeps working for whatever
    // number the user just switched to. Non-fatal: the profile save itself
    // already succeeded, so a sync hiccup here must never block the user.
    if (profile.phone != null && profile.phone!.trim().isNotEmpty) {
      try {
        await FirebaseFunctions.instanceFor(region: 'us-central1')
            .httpsCallable('syncMyAccountRecovery')
            .call();
      } catch (e) {
        debugPrint('syncMyAccountRecovery failed (non-fatal): $e');
      }
    }

    final displayName = [
      profile.firstName?.trim(),
      profile.lastName?.trim(),
    ].where((part) => part != null && part.isNotEmpty).join(' ');
    if (displayName.isNotEmpty) {
      await refreshedUser?.updateDisplayName(displayName);
    }
    if (profile.gymId != null && profile.gymId!.trim().isNotEmpty) {
      await _userRepo.linkUserToGymMembership(
        uid: refreshedUser?.uid ?? user.uid,
        gymId: profile.gymId!,
        email: refreshedUser?.email ?? user.email ?? '',
        role: profile.role,
        firstName: profile.firstName,
        lastName: profile.lastName,
        phone: profile.phone,
      );
    }
  }

  Future<void> updateCurrentUserPhotoUrl(String photoUrl) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'not-signed-in',
        message: 'No signed-in user was found.',
      );
    }

    await user.updatePhotoURL(photoUrl);
    await _userRepo.updateProfileData(uid: user.uid, photoUrl: photoUrl);
  }

  Future<void> signOut() async {
    try {
      final user = _auth.currentUser;
      if (user != null) {
        await _userRepo.updateFcmToken(user.uid, null);
      }
      await GoogleSignIn.instance.signOut();
    } catch (e, st) {
      reportSilentError(e, st, 'auth.signOut.clearFcmToken');
    }
    // The background step counter belongs to the player who was signed in;
    // the next account on this phone may be a coach. It starts again from
    // the player's home screen.
    await StepBackground.stop();
    await _auth.signOut();
  }

  /// Permanently deletes the CURRENT user's own account (self-service).
  ///
  /// Required by Google Play (Data deletion policy) and Apple (Guideline
  /// 5.1.1(v)) for any app that supports account creation. Runs server-side
  /// via the deleteMyAccount Cloud Function (Admin SDK), which removes all of
  /// the user's Firestore data + their Firebase Auth account in one operation —
  /// so it works even without a recent re-login. Afterwards the local session
  /// is cleared. Throws on failure so the UI can surface it.
  Future<void> deleteMyAccount() async {
    await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('deleteMyAccount')
        .call();
    // The Auth account is already gone server-side; clear any local session.
    try {
      await GoogleSignIn.instance.signOut();
    } catch (e) {
      // Not signed in with Google is the usual case here.
      logIgnoredError(e, 'auth_repository.deleteMyAccount.google');
    }
    try {
      await _auth.signOut();
    } catch (e, s) {
      reportSilentError(e, s, 'auth_repository.deleteMyAccount');
    }
  }

  Future<void> _syncFirebaseUser(
    User? user, {
    required String authProvider,
    AuthProfileInput profile = const AuthProfileInput(),
    String? registerGymId,
  }) async {
    if (user == null) {
      throw FirebaseAuthException(
        code: 'missing-user',
        message: 'Firebase Auth did not return a user.',
      );
    }
    final existingUser = await _userRepo.getUser(user.uid);
    final isPrelinkedVerifiedUser =
        (existingUser?.emailVerified ?? false) &&
        (existingUser?.gymId?.trim().isNotEmpty ?? false);
    if (authProvider == 'password' &&
        !user.emailVerified &&
        !isPrelinkedVerifiedUser) {
      throw FirebaseAuthException(
        code: 'email-not-verified',
        message: 'Please verify your email before saving your profile.',
      );
    }
    final effectiveEmailVerified =
        user.emailVerified || isPrelinkedVerifiedUser;

    // ── A NEW account: only into a gym, and only one that invited this email.
    //
    // Nobody joins NEXUS without a gym code. A first sign-in with no users
    // document — Google/Apple from the login screen, or an email sign-up that
    // was verified but never finished — used to be created as a gym-less
    // player. Now it is registered into the gym whose code was typed on the
    // way in (requiredGymId) and only when that gym invited the email, or it
    // is refused and signed out with a reason. firestore.rules refuses a
    // self-created document without a gym too; this is what gives the person
    // words instead of "permission denied".
    if (existingUser == null) {
      final gymId = (profile.gymId?.trim().isNotEmpty ?? false)
          ? profile.gymId!.trim()
          : (registerGymId?.trim() ?? '');
      if (gymId.isEmpty) {
        await _signOutQuietly();
        throw FirebaseAuthException(
          code: 'gym-code-required',
          message: 'A new account needs its gym code.',
        );
      }
      final role = (profile.role?.trim().isNotEmpty ?? false)
          ? profile.role!.trim()
          : 'player';
      try {
        await _ensureEmailCanJoinGym(user, gymId: gymId, role: role);
      } on FirebaseAuthException {
        await _signOutQuietly();
        rethrow;
      }
      profile = AuthProfileInput(
        firstName: profile.firstName,
        lastName: profile.lastName,
        phone: profile.phone,
        gymId: gymId,
        role: role,
        termsAccepted: profile.termsAccepted,
      );
    }

    await _userRepo.createOrUpdateUser(
      UserModel(
        uid: user.uid,
        email: user.email ?? '',
        firstName: profile.firstName,
        lastName: profile.lastName,
        phone: profile.phone,
        gymId: profile.gymId,
        role: profile.role,
        photoUrl: user.photoURL,
        authProvider: authProvider,
        emailVerified: effectiveEmailVerified,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
      // The wizard's "I agree" — recorded once, at creation (see
      // AuthProfileInput.termsAccepted).
      onCreate: profile.termsAccepted
          ? {
              'termsAccepted': true,
              'termsAcceptedAt': FieldValue.serverTimestamp(),
              'termsVersion': kTermsVersion,
            }
          : const {},
    );
    await _userRepo.ensureDefaultBodyMetrics(user.uid);

    final gymId = profile.gymId?.trim();
    if (gymId != null && gymId.isNotEmpty) {
      await _userRepo.linkUserToGymMembership(
        uid: user.uid,
        gymId: gymId,
        email: user.email ?? '',
        role: profile.role,
        firstName: profile.firstName,
        lastName: profile.lastName,
      );
    }
    await _userRepo.updateLastLogin(user.uid);
    // The FCM token is NOT registered here any more.
    //
    // NotificationService._watchToken does it on every sign-in (it listens to
    // authStateChanges), and it waits for Apple's APNs token first. This call
    // did not wait: on an iPhone, getToken() right after sign-in returns null,
    // and updateFcmToken(uid, null) DELETES the field — so it could wipe the
    // token the service had just written, a race that left most accounts
    // with no fcmToken and no push ever reaching them.
  }

  /// Out of Firebase Auth (and Google's own session), ignoring errors — used
  /// when a first sign-in is refused, so nobody is left signed in with no
  /// profile.
  Future<void> _signOutQuietly() async {
    try {
      await GoogleSignIn.instance.signOut();
    } catch (e) {
      // Not signed in with Google is the usual case here.
      logIgnoredError(e, 'auth_repository.signOutQuietly.google');
    }
    try {
      await _auth.signOut();
    } catch (e, s) {
      reportSilentError(e, s, 'auth_repository.signOutQuietly');
    }
  }

  Future<void> _ensureEmailCanJoinGym(
    User? user, {
    String? gymId,
    String? role,
  }) async {
    final normalizedGymId = gymId?.trim();
    if (normalizedGymId == null || normalizedGymId.isEmpty) return;
    if (user == null || user.email == null || user.email!.trim().isEmpty) {
      throw FirebaseAuthException(
        code: 'missing-user-email',
        message: 'This account does not have an email address.',
      );
    }
    if (!user.emailVerified) {
      throw FirebaseAuthException(
        code: 'email-not-verified',
        message: 'Please verify your email before joining a gym.',
      );
    }

    final isAllowed = await _userRepo.gymAllowsEmail(
      gymId: normalizedGymId,
      email: user.email!,
      role: role,
    );
    if (isAllowed) return;

    throw FirebaseAuthException(
      code: 'email-not-in-gym',
      message:
          'This email is not registered for this role in $normalizedGymId.',
    );
  }

  Future<void> _ensureCurrentUserBelongsToGym(
    User? user, {
    String? requiredGymId,
    bool gymCodeRequired = false,
  }) async {
    final normalizedGymId = requiredGymId?.trim();
    final noGymCode = normalizedGymId == null || normalizedGymId.isEmpty;
    if (user == null) {
      if (noGymCode) return;
      throw FirebaseAuthException(
        code: 'missing-user',
        message: 'Firebase Auth did not return a user.',
      );
    }
    // No profile yet: not "the wrong gym" but a first sign-in. Whether it may
    // join THIS gym is _syncFirebaseUser's call (invite check), next.
    final profile = await _userRepo.getUser(user.uid);
    if (profile == null) return;

    // No gym code at all. The login form is also reachable WITHOUT one — the
    // super-admin code and the kitchen screen's «sign in with email» link
    // both open it with no gym pending — and this used to return early for
    // it, so any club's player or coach could skip the gym code entirely
    // through either door. Only accounts that belong to no club come in that
    // way: the super admin, kitchens, and any account with no gym on file
    // (an independent player). An account that HAS a club needs that club's
    // code, and the check below makes it the RIGHT club.
    if (noGymCode) {
      // Social sign-in from the sign-up wizard carries its gym in the
      // profile instead and is judged by _ensureEmailCanJoinGym.
      if (!gymCodeRequired) return;
      final role = profile.role?.toLowerCase();
      final belongsToNoGym = AppRole.isSuperAdmin(role) ||
          role == AppRole.vendor ||
          role == 'meal_vendor' ||
          (profile.gymId?.trim() ?? '').isEmpty;
      if (belongsToNoGym) return;
      await _auth.signOut();
      throw FirebaseAuthException(
        code: 'gym-code-needed',
        message: 'Enter your gym code before signing in.',
      );
    }

    final belongsToGym = await _userRepo.userBelongsToGym(
      uid: user.uid,
      gymId: normalizedGymId,
    );
    if (belongsToGym) return;

    await _auth.signOut();
    throw FirebaseAuthException(
      code: 'wrong-gym',
      message: 'This account does not belong to $normalizedGymId.',
    );
  }

  /// Checks that the signed-in user's gym (if any) is still active.
  /// If [isActive == false], signs the user out and throws a
  /// [FirebaseAuthException] with code [gym-inactive].
  Future<void> _ensureGymIsActive(User? user) async {
    if (user == null) return;
    final userDoc = await _userRepo.getUser(user.uid);
    final gymId = userDoc?.gymId?.trim();
    if (gymId == null || gymId.isEmpty) return; // super admin / no gym → allow
    final active = await _userRepo.isGymActive(gymId);
    if (!active) {
      await _auth.signOut();
      throw FirebaseAuthException(
        code: 'gym-inactive',
        message:
            'Your gym is currently inactive. Please contact your gym to reactivate your subscription.',
      );
    }
  }

  Future<void> _ensureGoogleInitialized() {
    _googleInitFuture ??= GoogleSignIn.instance.initialize(
      clientId: kIsWeb ? _kGoogleWebClientId : null,
      serverClientId: _kGoogleWebClientId,
    );
    return _googleInitFuture!;
  }

  String _generateNonce([int length = 32]) {
    const charset =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => charset[random.nextInt(charset.length)],
    ).join();
  }

  String _sha256ofString(String input) {
    final bytes = utf8.encode(input);
    return sha256.convert(bytes).toString();
  }
}
