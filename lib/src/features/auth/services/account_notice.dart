import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:nexus/src/core/services/device_id_service.dart';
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

/// How a sign-in was confirmed, shown in the sign-in reminder.
enum SignInMethod {
  /// Email and password, with no further step.
  password('password'),

  /// Email and password, then the link in the confirmation email.
  emailLink('password_email_link'),

  /// Email and password, then the SMS code.
  sms('password_sms'),

  /// Google account.
  google('google'),

  /// Apple ID.
  apple('apple');

  const SignInMethod(this.key);

  /// The name the server knows this method by.
  final String key;
}

/// Sends [notice] in the background. Best effort: a failure never blocks
/// sign-in or the password change, it is only reported.
void sendAccountNotice(AccountNotice notice, {SignInMethod? method}) {
  try {
    if (FirebaseAuth.instance.currentUser == null) return;
  } catch (e) {
    // No Firebase app (tests): nothing to notify.
    logIgnoredError(e, 'auth.accountNotice');
    return;
  }
  unawaited(_send(notice, method));
}

Future<void> _send(AccountNotice notice, SignInMethod? method) async {
  try {
    await FirebaseFunctions.instanceFor(
      region: 'us-central1',
    ).httpsCallable('sendAccountNotice').call<dynamic>({
      'kind': notice.kind,
      'device': await _deviceLabel(),
      if (method != null) 'method': method.key,
    });
  } catch (e, st) {
    reportSilentError(e, st, 'auth.accountNotice.${notice.kind}');
  }
}

/// «Samsung SM-G991B · Android», or just the platform when the model is not
/// known.
Future<String> _deviceLabel() async {
  final platform = _platformLabel();
  try {
    final name = (await DeviceIdService.identity()).name.trim();
    return name.isEmpty ? platform : '$name · $platform';
  } catch (e) {
    logIgnoredError(e, 'auth.accountNotice.device');
    return platform;
  }
}

String _platformLabel() {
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
