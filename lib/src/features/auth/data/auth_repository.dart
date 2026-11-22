import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../../core/services/push_device_registry.dart';
import '../../../core/utils/role_utils.dart';
import '../../attendance/presence_tracker.dart';
import '../../device_lock/device_lock_service.dart';
import '../../user/data/user_repository.dart';
import '../../user/models/user_model.dart';
import '../../wearables/steps/step_service.dart';
import '../domain/login_mfa_proof.dart';
import 'terms_version.dart';

part 'auth_repository/check_login_lock.dart';
part 'auth_repository/account_locked_exception.dart';

/// What «forgot password» by email can answer.
enum PasswordResetEmailResult {
  /// The link is on its way (or the address has no account).
  sent,

  /// The account's email was made up by the app for a player who had none,
  /// so recovery is by SMS code only.
  usePhone,

  /// Asked too often; wait a minute.
  tooMany,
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

  Future<UserCredential> Function(MultiFactorResolver)? mfaChallengeHandler;

  // Only a resolver completed during THIS authentication attempt can skip
  // the post-password OTP screen. A cached token claim is not fresh proof.
  final _mfaProof = LoginMfaProof();

  bool consumeFreshMfaProof(String uid) {
    return _mfaProof.consume(uid, currentUser?.uid);
  }

  Future<UserCredential> _authenticate(
    Future<UserCredential> Function() authenticate,
  ) async {
    final attempt = _mfaProof.begin();
    try {
      return await authenticate();
    } on FirebaseAuthMultiFactorException catch (e) {
      final handler = mfaChallengeHandler;
      if (handler == null) rethrow;
      final result = await handler(e.resolver);
      _mfaProof.record(attempt, result.user?.uid, currentUser?.uid);
      return result;
    }
  }

  static Future<void>? _googleInitFuture;

  Stream<User?> authStateChanges() => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  /// Verify a shared-number credential without replacing the main account's
  /// session or linking a relative's primary phone provider to this account.
  Future<void> verifySharedPhoneCredential(
    PhoneAuthCredential credential,
    String expectedPhone,
  ) async {
    final app = await Firebase.initializeApp(
      name: 'phone-proof-${DateTime.now().microsecondsSinceEpoch}',
      options: _auth.app.options,
    );
    final proofAuth = FirebaseAuth.instanceFor(app: app);
    try {
      final proof = await proofAuth.signInWithCredential(credential);
      if (proof.user?.phoneNumber != expectedPhone) {
        throw FirebaseAuthException(code: 'invalid-verification-code');
      }
    } finally {
      try {
        await proofAuth.signOut();
      } finally {
        await app.delete();
      }
    }
  }

  /// Signs this device out of Firebase only, without the device clean-up
  /// that [signOut] does (push token, Google session). For a session that
  /// never became a full sign-in: a phone code, a trial or kitchen requester,
  /// a sign-in refused half way. Does nothing when nobody is signed in.
  Future<void> endSession() async {
    _mfaProof.begin();
    if (_auth.currentUser != null) await _auth.signOut();
  }

  /// Sends an SMS code to [phoneNumber], or during a second-factor sign-in to
  /// the enrolled [multiFactorInfo]; the callbacks are Firebase's own.
  Future<void> verifyPhoneNumber({
    String? phoneNumber,
    int? forceResendingToken,
    MultiFactorSession? multiFactorSession,
    PhoneMultiFactorInfo? multiFactorInfo,
    Duration timeout = const Duration(seconds: 30),
    required PhoneVerificationCompleted verificationCompleted,
    required PhoneVerificationFailed verificationFailed,
    required PhoneCodeSent codeSent,
    required PhoneCodeAutoRetrievalTimeout codeAutoRetrievalTimeout,
  }) => _auth.verifyPhoneNumber(
    phoneNumber: phoneNumber,
    multiFactorSession: multiFactorSession,
    multiFactorInfo: multiFactorInfo,
    forceResendingToken: forceResendingToken,
    timeout: timeout,
    verificationCompleted: verificationCompleted,
    verificationFailed: verificationFailed,
    codeSent: codeSent,
    codeAutoRetrievalTimeout: codeAutoRetrievalTimeout,
  );

  /// Makes local Android debug builds verify phones through reCAPTCHA.
  ///
  /// APKs launched from Android Studio are not installed by Google Play, so
  /// Play Integrity cannot vouch for them. Runs before any provider exists,
  /// hence static.
  static Future<void> useRecaptchaVerification() =>
      FirebaseAuth.instance.setSettings(forceRecaptchaFlow: true);

  /// All password logins in this client enroll real Firebase MFA. A rollout
  /// flag or an unavailable config must never downgrade login to phone linking.
  Future<bool> nativeMfaRequired(String uid) async => true;

  /// Tells the server the account's second factor is enrolled, so it can
  /// remove the phone sign-in that would skip it. Returns whether the
  /// account must sign in again.
  Future<bool> finalizeNativeMfaEnrollment() async {
    final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('finalizeNativeMfaEnrollment')
        .call<dynamic>();
    final data = result.data;
    return data is Map && data['needsReauthentication'] == true;
  }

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
              .call<dynamic>(payload))
          .data;

  /// A sign-in confirmation by email that was left unfinished clears the
  /// account's verified flag until it is released (functions/email_login.js).
  /// Release it before the email-verified check, so an abandoned attempt
  /// never locks the account out. Best effort; the server also sweeps.
  Future<User> _releaseEmailLoginCheck(User user) async {
    try {
      final released = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('cancelEmailLoginCheck')
          .call<dynamic>();
      final data = released.data;
      if (data is Map && data['released'] == true) {
        await user.reload();
        return _auth.currentUser ?? user;
      }
    } catch (e) {
      logIgnoredError(e, 'auth.releaseEmailLoginCheck');
    }
    return user;
  }

  /// Emails [email] a link to set a new password.
  Future<void> sendPasswordResetEmail(String email) =>
      _auth.sendPasswordResetEmail(email: email);

  /// «Forgot password» by email: asks the requestPasswordResetEmail function
  /// (functions/password_reset.js) to send the reset link, and falls back to
  /// Firebase's own reset email when the server has no mail account set up.
  /// The link opens Firebase's page, where the new password becomes the
  /// account's one password for every sign-in.
  ///
  /// Returns what the screen should say: [PasswordResetEmailResult.sent] also
  /// covers an address with no account, so the answer never tells whether
  /// one exists.
  Future<PasswordResetEmailResult> requestPasswordResetEmail(
    String email,
  ) async {
    final address = email.trim();
    final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('requestPasswordResetEmail')
        .call<dynamic>({'email': address});
    final data = result.data;
    final status = data is Map ? data['status'] : null;
    switch (status) {
      case 'use_phone':
        return PasswordResetEmailResult.usePhone;
      case 'too_many':
        return PasswordResetEmailResult.tooMany;
      case 'fallback':
        try {
          await _auth.sendPasswordResetEmail(email: address);
        } on FirebaseAuthException catch (e) {
          // Same answer as the server's for an unknown address.
          if (e.code != 'user-not-found') rethrow;
        }
        return PasswordResetEmailResult.sent;
      default:
        return PasswordResetEmailResult.sent;
    }
  }

  /// Brings the copies the app keeps next to the password in line with it,
  /// right after an email + password sign-in: a password reset through the
  /// emailed link happens on Firebase's page, where no code of ours runs.
  /// The syncMyPasswordState function (functions/account_notice.js) drops a
  /// staff-set password that stopped working and the temporary-password flag
  /// that would send the user to choose yet another password.
  ///
  /// True when something was cleared. Best effort: a failure never blocks
  /// the sign-in, and the next sign-in tries again.
  Future<bool> syncPasswordState() async {
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable(
            'syncMyPasswordState',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 8)),
          )
          .call<dynamic>();
      final data = result.data;
      return data is Map && data['cleared'] == true;
    } catch (e) {
      logIgnoredError(e, 'auth.syncPasswordState');
      return false;
    }
  }

  Future<UserCredential> signInWithEmail(
    String email,
    String password, {
    String? requiredGymId,
  }) async {
    try {
      final credential = await _authenticate(
        () => _auth.signInWithEmailAndPassword(
          email: email.trim(),
          password: password,
        ),
      );

      var user = credential.user;
      if (user != null && !user.emailVerified) {
        user = await _releaseEmailLoginCheck(user);
      }

      await _ensureCurrentUserBelongsToGym(
        user,
        requiredGymId: requiredGymId,
        gymCodeRequired: true,
      );
      await _ensureGymIsActive(user);
      await _syncFirebaseUser(
        user,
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
        // Firebase Auth throttles the actual credential endpoint. A client
        // counter cannot safely enforce an account-wide lockout.
        throw WrongCredentialsException(0);
      }
      rethrow;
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

  /// The role [gymId]'s allow-list gives the signed-in (verified) user, or
  /// null when it has none for them. Used by sign-up to skip the role step.
  Future<String?> inviteRoleForCurrentUser(String gymId) async {
    final email = _auth.currentUser?.email;
    if (email == null || email.trim().isEmpty) return null;
    return _userRepo.gymInviteRole(gymId: gymId, email: email);
  }

  /// [profile] with its role replaced by the one the gym's allow-list gives
  /// [user]'s email, when there is one.
  Future<AuthProfileInput> _withInviteRole(
    User user,
    AuthProfileInput profile,
  ) async {
    final gymId = profile.gymId?.trim() ?? '';
    final email = user.email?.trim() ?? '';
    if (gymId.isEmpty || email.isEmpty) return profile;
    final role = await _userRepo.gymInviteRole(gymId: gymId, email: email);
    if (role == null) return profile;
    return AuthProfileInput(
      firstName: profile.firstName,
      lastName: profile.lastName,
      phone: profile.phone,
      gymId: profile.gymId,
      role: role,
      termsAccepted: profile.termsAccepted,
    );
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

    // The role is the one the club allowed this email as — the person no
    // longer picks it, so a wrong pick can't lock them out of their club.
    profile = await _withInviteRole(refreshedUser!, profile);

    await _ensureEmailCanJoinGym(
      refreshedUser,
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
      final credential = await _authenticate(
        () => _auth.signInWithPopup(provider),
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

    final credential = await _authenticate(
      () => _auth.signInWithCredential(
        GoogleAuthProvider.credential(idToken: googleAuth.idToken),
      ),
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
      final credential = await _authenticate(
        () => _auth.signInWithPopup(AppleAuthProvider()),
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

    final credential = await _authenticate(
      () => _auth.signInWithCredential(oauthCredential),
    );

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
            .call<dynamic>();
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
    _mfaProof.begin();
    await PresenceTracker.stop();
    try {
      final user = _auth.currentUser;
      if (user != null) {
        await PushDeviceRegistry.removeCurrent(user.uid);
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
        .call<dynamic>();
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
}
