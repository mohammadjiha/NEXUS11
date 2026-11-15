import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Confirms an email + password sign-in through the email inbox.
///
/// Firebase sends its standard "verify your email" message. Its link opens
/// Firebase's own page on the project's firebaseapp.com domain, which needs
/// no Hosting site, no app links and no setup, and works on any phone or
/// computer. This app does not receive the link: it watches the account's
/// emailVerified flag and continues as soon as it turns true.
///
/// An email verified earlier never counts for a new sign-in. The
/// beginEmailLoginCheck function (functions/email_login.js) clears the flag
/// for this session first, and gives it back if the check is cancelled or
/// abandoned. Only completeEmailLoginCheck, which compares the session, can
/// say the check is done. The password is never touched.
class EmailLoginService {
  EmailLoginService(this.auth, this.prefs, {FirebaseFunctions? functions})
    : _functions = functions;

  final FirebaseAuth auth;
  final SharedPreferences prefs;
  final FirebaseFunctions? _functions;

  static const _key = 'email_login_sent_v2';

  /// Minimum gap between two emails, matching the screen's resend timer.
  static const resendCooldown = Duration(seconds: 60);

  /// How long one email may be used, matching the server's record.
  static const lifetime = Duration(minutes: 10);

  FirebaseFunctions get _fns =>
      _functions ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  Future<int> _authTime(User user) async =>
      (await user.getIdTokenResult()).authTime?.millisecondsSinceEpoch ?? 0;

  /// When the email for THIS sign-in was sent, or null if none was or it has
  /// expired. Lets the screen come back to "check your inbox" after a
  /// restart without sending another one.
  Future<DateTime?> sentAt() async {
    final user = auth.currentUser;
    final encoded = prefs.getString(_key);
    if (user == null || encoded == null) return null;
    try {
      final value = jsonDecode(encoded) as Map<String, dynamic>;
      final sent = value['sentAt'];
      final now = DateTime.now().millisecondsSinceEpoch;
      if (value['uid'] == user.uid &&
          value['authTime'] == await _authTime(user) &&
          sent is int &&
          now >= sent &&
          now - sent < lifetime.inMilliseconds) {
        return DateTime.fromMillisecondsSinceEpoch(sent);
      }
    } catch (_) {
      // A damaged record is not proof of anything; drop it.
    }
    await prefs.remove(_key);
    return null;
  }

  /// Starts the check on the server and emails a fresh link.
  Future<void> send() async {
    final user = auth.currentUser;
    final email = user?.email;
    if (user == null || email == null || email.isEmpty) {
      throw FirebaseAuthException(code: 'missing-user-email');
    }
    final prior = await sentAt();
    final now = DateTime.now();
    if (prior != null && now.difference(prior) < resendCooldown) {
      throw FirebaseAuthException(code: 'too-many-requests');
    }
    final begun = await _fns
        .httpsCallable('beginEmailLoginCheck')
        .call<dynamic>();
    final data = begun.data;
    // The server sends the designed NEXUS email itself when an SMTP account
    // is set up; otherwise Firebase's plain one goes out from here.
    final serverSent = data is Map && data['sent'] == true;
    // The flag changed on the server; let the local copy catch up before
    // Firebase is asked to send the message.
    try {
      await user.reload();
      if (!serverSent) await (auth.currentUser ?? user).sendEmailVerification();
    } catch (_) {
      await _release();
      rethrow;
    }
    await prefs.setString(
      _key,
      jsonEncode({
        'uid': user.uid,
        'authTime': await _authTime(user),
        'sentAt': now.millisecondsSinceEpoch,
      }),
    );
  }

  /// True once the link in the latest email was opened, on any device.
  Future<bool> check() async {
    final user = auth.currentUser;
    if (user == null) throw FirebaseAuthException(code: 'user-token-expired');
    await user.reload();
    if (auth.currentUser?.emailVerified != true) return false;
    try {
      final result = await _fns
          .httpsCallable('completeEmailLoginCheck')
          .call<dynamic>();
      final data = result.data;
      final verified = data is Map && data['verified'] == true;
      if (verified) await prefs.remove(_key);
      return verified;
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'deadline-exceeded') {
        await prefs.remove(_key);
        throw FirebaseAuthException(code: 'expired-action-code');
      }
      if (e.code == 'not-found') {
        await prefs.remove(_key);
        throw FirebaseAuthException(code: 'invalid-action-code');
      }
      rethrow;
    }
  }

  /// Ends the check without completing it (phone chosen, signed out), and
  /// gives back an earlier verification. Best effort: the server also
  /// releases abandoned checks by itself.
  Future<void> cancel() async {
    await prefs.remove(_key);
    await _release();
  }

  Future<void> _release() async {
    if (auth.currentUser == null) return;
    try {
      await _fns.httpsCallable('cancelEmailLoginCheck').call<dynamic>();
    } catch (_) {
      // releaseStaleEmailLoginChecks gives the flag back on its own.
    }
  }
}
