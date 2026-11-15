import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:nexus/src/core/utils/report_error.dart';

/// A reminder email to the signed-in account's own address, in the NEXUS
/// design (functions/account_notice.js).
enum AccountNotice {
  /// A sign-in finished, every verification step included.
  signedIn('signed_in'),

  /// The user changed their own password.
  passwordChanged('password_changed');

  const AccountNotice(this.kind);

  /// The name the server knows this notice by.
  final String kind;
}

/// Sends [notice] in the background. Best effort: a failure never blocks
/// sign-in or the password change, it is only reported.
void sendAccountNotice(AccountNotice notice) {
  try {
    if (FirebaseAuth.instance.currentUser == null) return;
  } catch (e) {
    // No Firebase app (tests): nothing to notify.
    logIgnoredError(e, 'auth.accountNotice');
    return;
  }
  unawaited(
    FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('sendAccountNotice')
        .call<dynamic>({'kind': notice.kind, 'device': _deviceLabel()})
        .then<void>((_) {})
        .catchError((Object e, StackTrace st) {
          reportSilentError(e, st, 'auth.accountNotice.${notice.kind}');
        }),
  );
}

String _deviceLabel() {
  if (kIsWeb) return 'Web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'Android',
    TargetPlatform.iOS => 'iPhone',
    TargetPlatform.macOS => 'Mac',
    TargetPlatform.windows => 'Windows',
    TargetPlatform.linux => 'Linux',
    TargetPlatform.fuchsia => 'Fuchsia',
  };
}
