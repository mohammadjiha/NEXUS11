import 'package:flutter/material.dart';

/// The app-wide ScaffoldMessenger (MaterialApp.scaffoldMessengerKey).
///
/// For messages that must outlive the screen that caused them. The one that
/// needed it: a sign-in Firebase accepted but the app then refused (device
/// lock, wrong gym, gym inactive). By the time that refusal arrives the
/// router has usually already left the login screen for the home screen, so
/// the login screen's own SnackBar listener is gone — and the user was
/// bounced back to the start with no reason given.
final GlobalKey<ScaffoldMessengerState> rootMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

/// Shows a red SnackBar on whatever screen is up. [message] gets a context
/// under the app's localizations. Does nothing before the app is built.
void showRootError(String Function(BuildContext context) message) {
  final messenger = rootMessengerKey.currentState;
  final context = rootMessengerKey.currentContext;
  if (messenger == null || context == null) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text(message(context)),
      backgroundColor: const Color(0xFFE53935),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 6),
    ),
  );
}
