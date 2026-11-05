import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// Records a failure the app deliberately carries on past.
///
/// Use it in place of an empty `catch (_) {}` around a Firestore read or
/// write, a network call or a sign-in step: the screen still behaves the same,
/// but the failure reaches the debug console and Crashlytics (as non-fatal),
/// so a bug a user hits leaves a trace instead of vanishing.
///
/// Not for expected fallbacks that happen on every build, such as parsing a
/// date that may be missing: those would flood Crashlytics with noise.
///
/// [where] names the call site, e.g. `'community.deletePost.comments'`.
void reportSilentError(Object error, StackTrace stack, String where) {
  debugPrint('[$where] $error');
  // Unit and widget tests run without Firebase.
  if (Firebase.apps.isEmpty) return;
  try {
    unawaited(
      FirebaseCrashlytics.instance.recordError(
        error,
        stack,
        reason: where,
      ),
    );
  } catch (_) {
    // Reporting must never be the thing that breaks the caller.
  }
}
