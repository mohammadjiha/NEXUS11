import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/app_router.dart' show prepareLogin2FA;
import '../../../../core/utils/firebase_auth_error_mapper.dart';
import '../../../user/data/user_repository.dart';
import '../../data/auth_repository.dart';

class SignupState {
  final int currentStep;
  final String selectedRole;
  final String? gymId;
  final String? gymCode;
  final String? email;
  final String? firstName;
  final String? lastName;
  final String? phone;
  final bool emailVerificationSent;
  final bool emailVerified;
  final DateTime? resendAvailableAt;
  final bool isLoading;
  final String? error;

  const SignupState({
    this.currentStep = 1,
    this.selectedRole = 'player',
    this.gymId,
    this.gymCode,
    this.email,
    this.firstName,
    this.lastName,
    this.phone,
    this.emailVerificationSent = false,
    this.emailVerified = false,
    this.resendAvailableAt,
    this.isLoading = false,
    this.error,
  });

  static const _notProvided = Object();

  SignupState copyWith({
    int? currentStep,
    String? selectedRole,
    String? gymId,
    Object? gymCode = _notProvided,
    Object? email = _notProvided,
    Object? firstName = _notProvided,
    Object? lastName = _notProvided,
    Object? phone = _notProvided,
    bool? emailVerificationSent,
    bool? emailVerified,
    Object? resendAvailableAt = _notProvided,
    bool? isLoading,
    Object? error = _notProvided,
  }) {
    return SignupState(
      currentStep: currentStep ?? this.currentStep,
      selectedRole: selectedRole ?? this.selectedRole,
      gymId: gymId ?? this.gymId,
      gymCode: identical(gymCode, _notProvided)
          ? this.gymCode
          : gymCode as String?,
      email: identical(email, _notProvided) ? this.email : email as String?,
      firstName: identical(firstName, _notProvided)
          ? this.firstName
          : firstName as String?,
      lastName: identical(lastName, _notProvided)
          ? this.lastName
          : lastName as String?,
      phone: identical(phone, _notProvided) ? this.phone : phone as String?,
      emailVerificationSent:
          emailVerificationSent ?? this.emailVerificationSent,
      emailVerified: emailVerified ?? this.emailVerified,
      resendAvailableAt: identical(resendAvailableAt, _notProvided)
          ? this.resendAvailableAt
          : resendAvailableAt as DateTime?,
      isLoading: isLoading ?? this.isLoading,
      error: identical(error, _notProvided) ? this.error : error as String?,
    );
  }

  bool get canResendEmail =>
      resendAvailableAt == null || DateTime.now().isAfter(resendAvailableAt!);
}

class SignupController extends Notifier<SignupState> {
  @override
  SignupState build() {
    final pendingGymId = ref.read(pendingGymIdProvider);
    final pendingGymCode = ref.read(pendingGymCodeProvider);
    return SignupState(gymId: pendingGymId, gymCode: pendingGymCode);
  }

  void setStep(int step) {
    if (step >= 1 && step <= 5) {
      state = state.copyWith(currentStep: step);
    }
  }

  void setRole(String role) {
    state = state.copyWith(selectedRole: role);
  }

  void setGymId(String gymId) {
    state = state.copyWith(gymId: gymId);
  }

  void setGymCode(String gymCode) {
    state = state.copyWith(gymCode: gymCode);
  }

  void nextStep() {
    if (state.currentStep < 5) {
      state = state.copyWith(currentStep: state.currentStep + 1);
    }
  }

  void prevStep() {
    if (state.currentStep > 1) {
      // Step 2 (choose a role) is skipped — see createAccount.
      final back = state.currentStep - 1 == 2 ? 1 : state.currentStep - 1;
      state = state.copyWith(currentStep: back);
    }
  }

  Future<bool> createAccount({
    required String email,
    required String password,
    String? firstName,
    String? lastName,
    String? phone,
  }) async {
    final normalizedEmail = email.trim();
    state = state.copyWith(isLoading: true, error: null);
    try {
      await ref
          .read(authRepositoryProvider)
          .signUpWithEmail(
            normalizedEmail,
            password,
            profile: AuthProfileInput(
              firstName: firstName?.trim(),
              lastName: lastName?.trim(),
              phone: phone?.trim(),
            ),
          );
      state = state.copyWith(
        isLoading: false,
        email: normalizedEmail,
        firstName: firstName?.trim(),
        lastName: lastName?.trim(),
        phone: phone?.trim(),
        emailVerificationSent: true,
        emailVerified: false,
        resendAvailableAt: DateTime.now().add(AppDurations.emailResendCooldown),
      );
      // Straight to email verification: no role step. The club's allow-list
      // already says what this email joins as (see verifyEmail).
      state = state.copyWith(currentStep: 3);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: _friendlyError(e));
      return false;
    }
  }

  Future<bool> resendVerificationEmail() async {
    if (!state.canResendEmail) return false;

    state = state.copyWith(isLoading: true, error: null);
    try {
      await ref
          .read(authRepositoryProvider)
          .resendCurrentUserEmailVerification();
      state = state.copyWith(
        isLoading: false,
        emailVerificationSent: true,
        resendAvailableAt: DateTime.now().add(AppDurations.emailResendCooldown),
      );
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: _friendlyError(e));
      return false;
    }
  }

  Future<bool> verifyEmail() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      // Nobody registers without a gym. The code is typed on the screen
      // before this wizard (onboarding_gym, which no longer lets an empty
      // code through to sign-up), so by this step the gym is known — and the
      // account is created straight into it with the role picked in step 2,
      // which firestore.rules checks against that gym's invite. A sign-up
      // that somehow arrives without one stops here with a reason, rather
      // than creating the gym-less player it used to.
      var gymId = state.gymId?.trim() ?? '';
      final code = state.gymCode?.trim() ?? '';
      if (gymId.isEmpty && code.isNotEmpty) {
        gymId = (await ref.read(userRepositoryProvider).findGymByCode(code))?.id ?? '';
      }
      if (gymId.isEmpty) {
        state = state.copyWith(isLoading: false, error: 'auth_enter_gym_code');
        return false;
      }
      state = state.copyWith(gymId: gymId);
      final isVerified = await ref
          .read(authRepositoryProvider)
          .syncCurrentUserAfterEmailVerified(
            profile: AuthProfileInput(
              firstName: state.firstName,
              lastName: state.lastName,
              phone: state.phone,
              role: state.selectedRole,
              gymId: gymId,
              // Step 1 cannot be passed without ticking "I agree" (see
              // signup_screen), so the consent is saved with the account
              // and the consent screen is not shown a second time.
              termsAccepted: true,
            ),
          );
      if (!isVerified) {
        state = state.copyWith(
          isLoading: false,
          emailVerified: false,
          error: 'Please open the verification link sent to your email first.',
        );
        return false;
      }

      // The role the club allowed this email as — used by saveGym next.
      final invitedRole = await ref
          .read(authRepositoryProvider)
          .inviteRoleForCurrentUser(gymId);
      state = state.copyWith(
        isLoading: false,
        emailVerified: true,
        selectedRole: invitedRole ?? state.selectedRole,
      );
      nextStep();
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: _friendlyError(e));
      return false;
    }
  }

  Future<bool> signInWithGoogle() {
    return _signInWithSocial((profile) {
      return ref
          .read(authRepositoryProvider)
          .signInWithGoogle(profile: profile);
    });
  }

  Future<bool> signInWithApple() {
    return _signInWithSocial((profile) {
      return ref.read(authRepositoryProvider).signInWithApple(profile: profile);
    });
  }

  Future<bool> saveRole() async {
    nextStep();
    return true;
  }

  Future<bool> saveGym() async {
    var gymId = state.gymId?.trim() ?? '';
    final gymCode = state.gymCode?.trim() ?? '';
    if (gymId.isEmpty && gymCode.isEmpty) {
      state = state.copyWith(error: 'Please enter a Gym Code');
      return false;
    }

    state = state.copyWith(isLoading: true, error: null);
    try {
      if (gymId.isEmpty) {
        final gym = await ref
            .read(userRepositoryProvider)
            .findGymByCode(gymCode);
        gymId = gym?.id ?? '';
      }

      final exists =
          gymId.isNotEmpty &&
          await ref.read(userRepositoryProvider).gymExists(gymId);
      if (!exists) {
        state = state.copyWith(
          isLoading: false,
          error: 'This gym was not found in Firebase',
        );
        return false;
      }

      // The account was created with role 'player' back in verifyEmail()
      // (see comment there) if a non-player role was chosen — gymId wasn't
      // known yet at that point. Now that a valid gymId is confirmed, send
      // the originally selected role together with it in the SAME write:
      // firestore.rules' "join a new gym via invite" update branch checks
      // roleMatchesInvite(gymId, role) against the incoming role, so this is
      // what actually promotes a coach/owner account to its real role. If
      // the account isn't genuinely invited under that role, this correctly
      // fails with a permission error instead of silently succeeding.
      await ref.read(authRepositoryProvider).updateCurrentUserProfile(
        AuthProfileInput(gymId: gymId, role: state.selectedRole),
      );
      state = state.copyWith(isLoading: false, gymId: gymId);
      nextStep();
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: _friendlyError(e));
      return false;
    }
  }

  Future<bool> _signInWithSocial(
    Future<Object?> Function(AuthProfileInput profile) signIn,
  ) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      // Arm the 2FA trigger before the credential exchange. This button is
      // shown on the signup screen, but Firebase's Google/Apple sign-in just
      // as easily resolves to an EXISTING account (if that identity was
      // linked before) as it creates a new one — and an existing account may
      // have phone 2FA configured. Without this, signing in via Google/Apple
      // silently skipped the OTP step entirely, unlike the email/password
      // path in login_screen.dart which already arms this correctly.
      prepareLogin2FA();
      await signIn(
        AuthProfileInput(role: state.selectedRole, gymId: state.gymId),
      );
      state = state.copyWith(isLoading: false);
      nextStep();
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: _friendlyError(e));
      return false;
    }
  }

  /// Returns a localization **key** (not the translated string).
  /// The widget layer calls `.tr(context)` on it when displaying.
  String _friendlyError(Object error) => FirebaseAuthErrorMapper.toKey(error);
}

final signupControllerProvider =
    NotifierProvider<SignupController, SignupState>(() {
      return SignupController();
    });

class SignupPasswordVisibilityNotifier extends Notifier<bool> {
  @override
  bool build() => true;
  void toggle() => state = !state;
}

final signupPasswordVisibilityProvider =
    NotifierProvider<SignupPasswordVisibilityNotifier, bool>(
      () => SignupPasswordVisibilityNotifier(),
    );
