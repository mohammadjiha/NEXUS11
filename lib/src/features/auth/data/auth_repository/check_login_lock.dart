part of '../auth_repository.dart';

extension _AuthRepositoryCheckLoginLock on AuthRepository {
  /// Calls the checkLoginLock Cloud Function. Fails OPEN (never blocks a
  /// legitimate login attempt) if the function call itself errors out —
  /// e.g. a cold start or transient network hiccup should never lock anyone
  /// out of their own account.
  Future<_LoginLockStatus> _checkLoginLock(String email) async {
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('checkLoginLock');
      final result = await callable.call<dynamic>({'email': email});
      final data = Map<String, dynamic>.from(result.data as Map);
      return _LoginLockStatus(
        locked: data['locked'] == true,
        attemptsRemaining: (data['attemptsRemaining'] as num?)?.toInt() ?? 5,
        lockedUntilMs: (data['lockedUntilMs'] as num?)?.toInt(),
      );
    } catch (e) {
      debugPrint('checkLoginLock failed (failing open): $e');
      return const _LoginLockStatus(locked: false, attemptsRemaining: 5);
    }
  }

  /// Calls the recordLoginResult Cloud Function after every sign-in attempt.
  Future<_LoginLockStatus> _recordLoginResult(
    String email, {
    required bool success,
  }) async {
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('recordLoginResult');
      final result = await callable.call<dynamic>({'email': email, 'success': success});
      final data = Map<String, dynamic>.from(result.data as Map);
      return _LoginLockStatus(
        locked: data['locked'] == true,
        attemptsRemaining: (data['attemptsRemaining'] as num?)?.toInt() ?? 5,
        lockedUntilMs: (data['lockedUntilMs'] as num?)?.toInt(),
      );
    } catch (e) {
      debugPrint('recordLoginResult failed (failing open): $e');
      return const _LoginLockStatus(locked: false, attemptsRemaining: 5);
    }
  }

  Future<void> _syncFirebaseUser(
    User? user, {
    required String authProvider,
    AuthProfileInput profile = const AuthProfileInput(),
    String? registerGymId,
  }) async {
    if (user == null) {
      throw FirebaseAuthException(
        code: 'missing-user',
        message: 'Firebase Auth did not return a user.',
      );
    }
    final existingUser = await _userRepo.getUser(user.uid);
    final isPrelinkedVerifiedUser =
        (existingUser?.emailVerified ?? false) &&
        (existingUser?.gymId?.trim().isNotEmpty ?? false);
    if (authProvider == 'password' &&
        !user.emailVerified &&
        !isPrelinkedVerifiedUser) {
      throw FirebaseAuthException(
        code: 'email-not-verified',
        message: 'Please verify your email before saving your profile.',
      );
    }
    final effectiveEmailVerified =
        user.emailVerified || isPrelinkedVerifiedUser;

    // ── A NEW account: only into a gym, and only one that invited this email.
    //
    // Nobody joins NEXUS without a gym code. A first sign-in with no users
    // document — Google/Apple from the login screen, or an email sign-up that
    // was verified but never finished — used to be created as a gym-less
    // player. Now it is registered into the gym whose code was typed on the
    // way in (requiredGymId) and only when that gym invited the email, or it
    // is refused and signed out with a reason. firestore.rules refuses a
    // self-created document without a gym too; this is what gives the person
    // words instead of "permission denied".
    if (existingUser == null) {
      final gymId = (profile.gymId?.trim().isNotEmpty ?? false)
          ? profile.gymId!.trim()
          : (registerGymId?.trim() ?? '');
      if (gymId.isEmpty) {
        await _signOutQuietly();
        throw FirebaseAuthException(
          code: 'gym-code-required',
          message: 'A new account needs its gym code.',
        );
      }
      final role = (profile.role?.trim().isNotEmpty ?? false)
          ? profile.role!.trim()
          : 'player';
      try {
        await _ensureEmailCanJoinGym(user, gymId: gymId, role: role);
      } on FirebaseAuthException {
        await _signOutQuietly();
        rethrow;
      }
      profile = AuthProfileInput(
        firstName: profile.firstName,
        lastName: profile.lastName,
        phone: profile.phone,
        gymId: gymId,
        role: role,
        termsAccepted: profile.termsAccepted,
      );
    }

    await _userRepo.createOrUpdateUser(
      UserModel(
        uid: user.uid,
        email: user.email ?? '',
        firstName: profile.firstName,
        lastName: profile.lastName,
        phone: profile.phone,
        gymId: profile.gymId,
        role: profile.role,
        photoUrl: user.photoURL,
        authProvider: authProvider,
        emailVerified: effectiveEmailVerified,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
      // The wizard's "I agree" — recorded once, at creation (see
      // AuthProfileInput.termsAccepted).
      onCreate: profile.termsAccepted
          ? {
              'termsAccepted': true,
              'termsAcceptedAt': FieldValue.serverTimestamp(),
              'termsVersion': kTermsVersion,
            }
          : const {},
    );
    await _userRepo.ensureDefaultBodyMetrics(user.uid);

    final gymId = profile.gymId?.trim();
    if (gymId != null && gymId.isNotEmpty) {
      await _userRepo.linkUserToGymMembership(
        uid: user.uid,
        gymId: gymId,
        email: user.email ?? '',
        role: profile.role,
        firstName: profile.firstName,
        lastName: profile.lastName,
      );
    }
    await _userRepo.updateLastLogin(user.uid);
    // The FCM token is NOT registered here any more.
    //
    // NotificationService._watchToken does it on every sign-in (it listens to
    // authStateChanges), and it waits for Apple's APNs token first. This call
    // did not wait: on an iPhone, getToken() right after sign-in returns null,
    // and updateFcmToken(uid, null) DELETES the field — so it could wipe the
    // token the service had just written, a race that left most accounts
    // with no fcmToken and no push ever reaching them.
  }

  /// Out of Firebase Auth (and Google's own session), ignoring errors — used
  /// when a first sign-in is refused, so nobody is left signed in with no
  /// profile.
  Future<void> _signOutQuietly() async {
    try {
      await GoogleSignIn.instance.signOut();
    } catch (e) {
      // Not signed in with Google is the usual case here.
      logIgnoredError(e, 'auth_repository.signOutQuietly.google');
    }
    try {
      await _auth.signOut();
    } catch (e, s) {
      reportSilentError(e, s, 'auth_repository.signOutQuietly');
    }
  }

  Future<void> _ensureEmailCanJoinGym(
    User? user, {
    String? gymId,
    String? role,
  }) async {
    final normalizedGymId = gymId?.trim();
    if (normalizedGymId == null || normalizedGymId.isEmpty) return;
    if (user == null || user.email == null || user.email!.trim().isEmpty) {
      throw FirebaseAuthException(
        code: 'missing-user-email',
        message: 'This account does not have an email address.',
      );
    }
    if (!user.emailVerified) {
      throw FirebaseAuthException(
        code: 'email-not-verified',
        message: 'Please verify your email before joining a gym.',
      );
    }

    final isAllowed = await _userRepo.gymAllowsEmail(
      gymId: normalizedGymId,
      email: user.email!,
      role: role,
    );
    if (isAllowed) return;

    throw FirebaseAuthException(
      code: 'email-not-in-gym',
      message:
          'This email is not registered for this role in $normalizedGymId.',
    );
  }

  Future<void> _ensureCurrentUserBelongsToGym(
    User? user, {
    String? requiredGymId,
    bool gymCodeRequired = false,
  }) async {
    final normalizedGymId = requiredGymId?.trim();
    final noGymCode = normalizedGymId == null || normalizedGymId.isEmpty;
    if (user == null) {
      if (noGymCode) return;
      throw FirebaseAuthException(
        code: 'missing-user',
        message: 'Firebase Auth did not return a user.',
      );
    }
    // No profile yet: not "the wrong gym" but a first sign-in. Whether it may
    // join THIS gym is _syncFirebaseUser's call (invite check), next.
    final profile = await _userRepo.getUser(user.uid);
    if (profile == null) return;

    // No gym code at all. The login form is also reachable WITHOUT one — the
    // super-admin code and the kitchen screen's «sign in with email» link
    // both open it with no gym pending — and this used to return early for
    // it, so any club's player or coach could skip the gym code entirely
    // through either door. Only accounts that belong to no club come in that
    // way: the super admin, kitchens, and any account with no gym on file
    // (an independent player). An account that HAS a club needs that club's
    // code, and the check below makes it the RIGHT club.
    if (noGymCode) {
      // Social sign-in from the sign-up wizard carries its gym in the
      // profile instead and is judged by _ensureEmailCanJoinGym.
      if (!gymCodeRequired) return;
      final role = profile.role?.toLowerCase();
      final belongsToNoGym = AppRole.isSuperAdmin(role) ||
          role == AppRole.vendor ||
          role == 'meal_vendor' ||
          (profile.gymId?.trim() ?? '').isEmpty;
      if (belongsToNoGym) return;
      await _auth.signOut();
      throw FirebaseAuthException(
        code: 'gym-code-needed',
        message: 'Enter your gym code before signing in.',
      );
    }

    final belongsToGym = await _userRepo.userBelongsToGym(
      uid: user.uid,
      gymId: normalizedGymId,
    );
    if (belongsToGym) return;

    await _auth.signOut();
    throw FirebaseAuthException(
      code: 'wrong-gym',
      message: 'This account does not belong to $normalizedGymId.',
    );
  }

  /// Checks that the signed-in user's gym (if any) is still active.
  /// If [isActive == false], signs the user out and throws a
  /// [FirebaseAuthException] with code [gym-inactive].
  Future<void> _ensureGymIsActive(User? user) async {
    if (user == null) return;
    final userDoc = await _userRepo.getUser(user.uid);
    final gymId = userDoc?.gymId?.trim();
    if (gymId == null || gymId.isEmpty) return; // super admin / no gym → allow
    final active = await _userRepo.isGymActive(gymId);
    if (!active) {
      await _auth.signOut();
      throw FirebaseAuthException(
        code: 'gym-inactive',
        message:
            'Your gym is currently inactive. Please contact your gym to reactivate your subscription.',
      );
    }
  }

  Future<void> _ensureGoogleInitialized() {
    AuthRepository._googleInitFuture ??= GoogleSignIn.instance.initialize(
      clientId: kIsWeb ? _kGoogleWebClientId : null,
      serverClientId: _kGoogleWebClientId,
    );
    return AuthRepository._googleInitFuture!;
  }

  String _generateNonce([int length = 32]) {
    const charset =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => charset[random.nextInt(charset.length)],
    ).join();
  }

  String _sha256ofString(String input) {
    final bytes = utf8.encode(input);
    return sha256.convert(bytes).toString();
  }
}
