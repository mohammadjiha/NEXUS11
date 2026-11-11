import 'package:firebase_auth/firebase_auth.dart';

/// Never unlink a working credential before a replacement has succeeded.
Future<void> linkTrialCredentials(
  User user,
  String email,
  String password,
) async {
  final hasPassword = user.providerData.any((p) => p.providerId == 'password');
  if (hasPassword) {
    if ((user.email ?? '').trim().toLowerCase() != email.trim().toLowerCase()) {
      throw FirebaseAuthException(code: 'trial-email-mismatch');
    }
    await user.updatePassword(password);
  } else {
    await user.linkWithCredential(
      EmailAuthProvider.credential(email: email.trim(), password: password),
    );
  }
  await user.getIdToken(true);
}
