import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/email_login_attempt.dart';

/// Hand-back inbox for confirmation links opened from the email.
///
/// The router stops the link from becoming a navigation (see onEnter in
/// app_router.dart) and drops it here instead, so the verification screen
/// stays mounted and consumes it. Nothing underneath it flashes.
final emailLoginLink = ValueNotifier<Uri?>(null);

/// Sends and checks the email-link confirmation of a password sign-in.
///
/// Every sign-in needs its own fresh link. An account whose email was
/// verified long ago gets no shortcut: the gate opens only after Firebase
/// successfully consumes a new code that this device requested for this
/// session. Applying the code verifies the email and nothing else; the
/// password is never touched here.
class EmailLoginService {
  EmailLoginService(this.auth, this.prefs, {String? projectId})
    : _projectId = projectId;

  final FirebaseAuth auth;
  final SharedPreferences prefs;
  final String? _projectId;

  static const _key = 'email_login_attempt_v1';

  /// Minimum gap between two links, matching the screen's resend timer.
  static const resendCooldown = Duration(seconds: 60);

  /// The bundle / package the link opens. Same id on Android and iOS.
  static const appId = 'com.veltrionnexus.core';

  String get projectId => _projectId ?? auth.app.options.projectId;

  /// The attempt still waiting for its link, if it belongs to the signed-in
  /// account and session and has not expired. Anything else is discarded.
  Future<EmailLoginAttempt?> pending() async {
    final user = auth.currentUser;
    final encoded = prefs.getString(_key);
    if (user == null || encoded == null) {
      if (encoded != null) await clear();
      return null;
    }
    try {
      final attempt = EmailLoginAttempt.fromJson(
        jsonDecode(encoded) as Map<String, dynamic>,
      );
      final token = await user.getIdTokenResult();
      if (attempt != null &&
          attempt.matches(
            uid: user.uid,
            email: user.email ?? '',
            authTime: token.authTime?.millisecondsSinceEpoch ?? 0,
            now: DateTime.now().millisecondsSinceEpoch,
          )) {
        return attempt;
      }
    } catch (_) {
      // A malformed or stale attempt is not proof; keep the gate closed.
    }
    await clear();
    return null;
  }

  Future<void> clear() async {
    emailLoginLink.value = null;
    await prefs.remove(_key);
  }

  /// Emails a new confirmation link for the current sign-in.
  Future<void> send() async {
    final user = auth.currentUser;
    final email = user?.email;
    if (user == null || email == null || email.isEmpty) {
      throw FirebaseAuthException(code: 'missing-user-email');
    }
    final prior = await pending();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (prior != null &&
        now - prior.createdAt < resendCooldown.inMilliseconds) {
      throw FirebaseAuthException(code: 'too-many-requests');
    }
    final token = await user.getIdTokenResult();
    final random = Random.secure();
    final nonce = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final attempt = EmailLoginAttempt(
      uid: user.uid,
      email: email,
      authTime: token.authTime?.millisecondsSinceEpoch ?? 0,
      nonce: nonce,
      createdAt: now,
    );
    // Saved before sending, so a fast hand-back or a restart of the app
    // still finds the attempt the link belongs to. A new attempt replaces
    // the old one, so only the latest link can complete the sign-in.
    await prefs.setString(_key, jsonEncode(attempt.toJson()));
    emailLoginLink.value = null;
    try {
      await user.sendEmailVerification(
        ActionCodeSettings(
          url:
              'https://$projectId.firebaseapp.com$emailLoginContinuePath'
              '?attempt=$nonce',
          handleCodeInApp: true,
          iOSBundleId: appId,
          androidPackageName: appId,
        ),
      );
    } catch (_) {
      await clear();
      rethrow;
    }
  }

  /// Consumes the confirmation link [incoming]. Throws a
  /// [FirebaseAuthException] unless it is the latest link sent for this
  /// sign-in and Firebase accepts its code.
  Future<void> verify(Uri incoming) async {
    final attempt = await pending();
    final action = emailLoginAction(incoming, projectId);
    if (attempt == null ||
        action == null ||
        !emailActionMatchesAttempt(action, attempt, projectId)) {
      throw FirebaseAuthException(code: 'invalid-action-code');
    }
    final code = action.queryParameters['oobCode']!;
    final info = await auth.checkActionCode(code);
    if (info.operation != ActionCodeInfoOperation.verifyEmail ||
        info.data['email'] != attempt.email ||
        auth.currentUser?.uid != attempt.uid) {
      throw FirebaseAuthException(code: 'user-mismatch');
    }
    // A previously true emailVerified flag NEVER satisfies this gate:
    // Firebase must successfully consume this fresh code.
    await auth.applyActionCode(code);
    final user = auth.currentUser;
    if (user == null) throw FirebaseAuthException(code: 'user-token-expired');
    await user.reload();
    final reloaded = auth.currentUser;
    if (reloaded?.uid != attempt.uid ||
        reloaded?.email != attempt.email ||
        reloaded?.emailVerified != true) {
      throw FirebaseAuthException(code: 'user-mismatch');
    }
    await reloaded!.getIdToken(true);
    await clear();
  }
}
