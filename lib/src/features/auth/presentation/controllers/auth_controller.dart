import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/router/app_router.dart'
    show completeRequiredPasswordChange, finishSignInAttempt, prepareLogin2FA, appRouter;
import '../../../../core/widgets/root_messenger.dart';
import '../../data/auth_repository.dart';
import '../mfa_challenge_dialog.dart';

final authControllerProvider =
    NotifierProvider<AuthController, AsyncValue<void>>(() {
      return AuthController();
    });

class LoginPasswordVisibilityNotifier extends Notifier<bool> {
  @override
  bool build() => true;
  void toggle() => state = !state;
}

final loginPasswordVisibilityProvider =
    NotifierProvider<LoginPasswordVisibilityNotifier, bool>(
      () => LoginPasswordVisibilityNotifier(),
    );

class AuthController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() {
    return const AsyncValue.data(null);
  }

  void _prepareMfa(Future<bool> signInFinished) {
    ref.read(authRepositoryProvider).mfaChallengeHandler = (resolver) {
      final context = appRouter.routerDelegate.navigatorKey.currentContext;
      if (context == null) {
        throw FirebaseAuthException(code: 'multi-factor-auth-required');
      }
      return resolveMfaChallenge(
        context,
        resolver,
        signInFinished: signInFinished,
      );
    };
  }

  /// Refusals that arrive AFTER Firebase accepted the password: this device
  /// is locked to another one, the account is not in the gym whose code was
  /// typed, or that gym is inactive. Each signs the user straight back out —
  /// but the router has usually moved off the login screen by then (it
  /// follows the auth state, which flipped to signed-in first), so the login
  /// screen's own SnackBar listener is gone and the user just landed back at
  /// the start with no reason given. These are shown app-wide instead; the
  /// login screen leaves them to this.
  ///
  /// Not the wrong-gym refusal any more: the router now keeps the login
  /// screen up until the sign-in finishes, so LoginScreen shows that one
  /// itself, as a dialog (see _showGymMismatchDialog).
  static bool isPostAuthRejection(Object? error) =>
      error is DeviceLockedException ||
      (error is FirebaseAuthException && error.code == 'gym-inactive');

  static String postAuthRejectionMessage(BuildContext context, Object error) {
    if (error is DeviceLockedException) {
      return 'device_locked_message'.tr(context);
    }
    if (error is FirebaseAuthException && error.code == 'gym-inactive') {
      return L.t(
        'Your gym is currently inactive. Please contact your gym.',
        'النادي تبعك متوقف حالياً. تواصل مع إدارة النادي.',
      );
    }
    return L.t(
      'This account does not belong to the gym code you entered. Go back and enter the right code.',
      'هالحساب مش تابع لكود النادي يلي كتبته. ارجع واكتب الكود الصح.',
    );
  }

  void _surfaceRejection() {
    final error = state.error;
    if (!isPostAuthRejection(error)) return;
    showRootError((ctx) => postAuthRejectionMessage(ctx, error!));
  }

  Future<void> signIn(
    String email,
    String password, {
    String? requiredGymId,
  }) async {
    prepareLogin2FA();
    final completion = Completer<bool>();
    _prepareMfa(completion.future);
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(
      () => ref
          .read(authRepositoryProvider)
          .signInWithEmail(email, password, requiredGymId: requiredGymId),
    );
    // A sign-in that failed AFTER Firebase accepted the password (profile
    // sync, invite check) must not leave the account signed in: the router
    // would take it for a finished sign-in and send it home.
    if (state.hasError) {
      try {
        if (ref.read(authRepositoryProvider).currentUser != null) {
          await ref.read(authRepositoryProvider).endSession();
        }
      } catch (e, s) {
        reportSilentError(e, s, 'auth_controller.signIn');
      }
    }
    // Before the router lets the account through: a password reset by the
    // emailed link leaves the temporary-password flag and the staff-set copy
    // behind, and the flag would send the user to /change_password to
    // replace the password they had just chosen.
    if (!state.hasError &&
        await ref.read(authRepositoryProvider).syncPasswordState()) {
      try {
        completeRequiredPasswordChange();
      } catch (caught) {
        logIgnoredError(caught, 'auth.auth_controller.syncPassword');
      }
    }
    // Here, not only in LoginScreen's listener: the screen can be gone by now
    // and the router must not hold /login forever.
    try {
      finishSignInAttempt();
    } catch (caught) {
      logIgnoredError(caught, 'auth.auth_controller');
      // No router in this isolate (unit tests) — nothing to release.
    }
    completion.complete(!state.hasError);
    _surfaceRejection();
  }

  Future<void> signInWithGoogle({String? requiredGymId}) async {
    prepareLogin2FA();
    final completion = Completer<bool>();
    _prepareMfa(completion.future);
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(
      () => ref
          .read(authRepositoryProvider)
          .signInWithGoogle(requiredGymId: requiredGymId),
    );
    await _finishFederatedSignIn();
    completion.complete(!state.hasError);
    _surfaceRejection();
  }

  Future<void> signInWithApple({String? requiredGymId}) async {
    prepareLogin2FA();
    final completion = Completer<bool>();
    _prepareMfa(completion.future);
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(
      () => ref
          .read(authRepositoryProvider)
          .signInWithApple(requiredGymId: requiredGymId),
    );
    await _finishFederatedSignIn();
    completion.complete(!state.hasError);
    _surfaceRejection();
  }

  Future<void> signUp(String email, String password) async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(
      () => ref.read(authRepositoryProvider).signUpWithEmail(email, password),
    );
  }

  Future<void> _finishFederatedSignIn() async {
    if (state.hasError) {
      try {
        await ref.read(authRepositoryProvider).endSession();
      } catch (e, s) {
        reportSilentError(e, s, 'auth.federatedSignOut');
      }
    }
    finishSignInAttempt();
  }

  Future<void> signOut() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(
      () => ref.read(authRepositoryProvider).signOut(),
    );
  }
}
