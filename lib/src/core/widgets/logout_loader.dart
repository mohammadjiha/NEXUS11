import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import 'spinning_dumbbell.dart';

/// Full-screen spinning-dumbbell overlay shown while signing out, so the user
/// sees that something is happening and doesn't tap the button repeatedly.
///
/// Use [runSignOutWithLoader] rather than building this directly — it puts up
/// the overlay, runs the sign-out work, and tears the overlay down safely even
/// if the work throws.
class LogoutLoaderOverlay extends StatelessWidget {
  final String message;
  const LogoutLoaderOverlay({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SpinningDumbbell(size: 48, boxSize: 64),
          const SizedBox(height: 16),
          Text(
            message,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows the spinning-dumbbell overlay, awaits [signOut], then (optionally)
/// navigates. The overlay is non-dismissible so the user can't stack taps.
///
/// [signOut] must perform the actual auth sign-out. [onDone] runs after it
/// completes (e.g. `context.go('/login')`); it's skipped if the context is no
/// longer mounted. Any error is swallowed after the overlay is removed — the
/// auth-state listener still routes the user out regardless.
Future<void> runSignOutWithLoader({
  required BuildContext context,
  required Future<void> Function() signOut,
  required String message,
  VoidCallback? onDone,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);

  unawaited(showDialog(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.7),
    builder: (_) => PopScope(
      canPop: false,
      child: LogoutLoaderOverlay(message: message),
    ),
  ));

  try {
    await signOut();
  } catch (caught) {
    logIgnoredError(caught, 'core.logout_loader');
    // Ignored — the auth-state redirect sends the user to /login anyway.
  } finally {
    // Remove the overlay dialog.
    if (navigator.canPop()) navigator.pop();
  }

  if (context.mounted) onDone?.call();
}
