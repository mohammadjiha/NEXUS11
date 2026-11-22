part of '../app_router.dart';

/// يستمع لتغييرات حالة المصادقة ويُخطر GoRouter بإعادة التقييم
class _AuthChangeNotifier extends ChangeNotifier {
  _AuthChangeNotifier() {
    try {
      _role = app_main.globalSharedPrefs.getString('user_role');
      // Restored alongside the role, and for the same reason.
      //
      // THE BUG THIS FIXES: the role came back from cache instantly, so the
      // redirect below saw `role != null` and believed the user document had
      // loaded — but _termsAccepted still defaulted to false, because only the
      // Firestore snapshot sets it. So every relaunch redirected an
      // already-consented user to /terms_consent, and bounced them home a
      // moment later when the snapshot landed. That bounce IS the flash.
      //
      // Consent is permanent and one-way, so caching it cannot go stale in the
      // dangerous direction: the worst case is a device that has accepted and
      // forgets, which shows the screen again. Firestore remains the source of
      // truth and overwrites this the moment it answers.
      _termsAccepted =
          app_main.globalSharedPrefs.getBool('terms_accepted') ?? false;
      // And the pending phone OTP, for the same reason again. The role comes
      // back from cache on the first frame, so rule 3 sent a relaunch from
      // /splash straight home — and only when the user document arrived did
      // the restart backstop below notice the OTP was never entered, and pull
      // the user off their own dashboard onto /phone_2fa. That frame of home
      // is exactly what an unverified sign-in must never show. The flag is
      // device-local already (see _setLocal2FAPending), so reading it here is
      // the same fact, just early enough. Signed out, the auth listener's
      // sign-out branch resets it.
      _needsPhone2FA = _readLocal2FAPending();
    } catch (e) {
      logIgnoredError(e, 'auth_change_notifier.restoreCached');
    }

    // A phone-code flow (forgot password, kitchen sign-in, trial request)
    // was still open when the app last died. Its SMS code signed the person
    // in as the account behind that number BEFORE the flow was finished, so
    // the Firebase session that survived the restart is not a real sign-in —
    // reopening the app would otherwise land straight inside that account
    // (a coach's, an admin's) without the new password ever being set.
    // Treat it as signed out from the very first frame, and sign it out.
    if (_readAuthFlowPending()) {
      _abandonAuthFlow();
    }

    // This phone's id for the one-device lock. Until it is known the lock
    // reads as open (fail open), then the router re-checks.
    DeviceIdService.identity().then((d) {
      if (d.id != _localDeviceId) {
        _localDeviceId = d.id;
        notifyListeners();
      }
    });

    _sub = SessionRepository.instance.authStateChanges().listen(
      // Silent death here means nobody is signed in as far as the router can
      // tell, forever, with nothing in the log to say why.
      onError: (Object error) {
        debugPrint('AuthNotifier: authStateChanges failed: $error');
      },
      (user) {
      if (user != null) {
        if (_freshLoginPending) {
          _freshLoginPending = false;
          _needsPhone2FA = true;
          _setLocal2FAPending(true);
        }
        // ── Stamp lastLogin once per app session (covers session restores) ──
        if (!_sessionLastLoginDone) {
          _sessionLastLoginDone = true;
          SessionRepository.instance
              .stampLastLogin(user.uid)
              .ignore(); // fire-and-forget — never blocks the router
        }

        // The one-device lock's switch (config/security). Live, so turning it
        // on or off in the panel takes effect without anyone relaunching.
        _configSub ??= SessionRepository.instance
            .watchConfig('security')
            .listen((config) {
          final on = config?['deviceLockEnabled'] == true;
          if (on != _deviceLockOn) {
            _deviceLockOn = on;
            notifyListeners();
          }
        }, onError: (Object error) {
          debugPrint('AuthNotifier: security config stream failed: $error');
        });

        // The super admin's maintenance switch (config/app). Live, so the
        // whole platform goes in and out of maintenance without a relaunch.
        _appConfigSub ??= SessionRepository.instance
            .watchConfig('app')
            .listen((d) {
          final on = d?['maintenance'] == true;
          MaintenanceGate.message = (d?['maintenanceMessage'] as String?) ?? '';
          if (on != MaintenanceGate.on) {
            MaintenanceGate.on = on;
            notifyListeners();
          }
        }, onError: (Object error) {
          debugPrint('AuthNotifier: app config stream failed: $error');
        });

        _roleSub = SessionRepository.instance
            .watchUser(user.uid)
            .listen(
              // A denied rule or a dropped connection used to end this stream
              // in silence. The role, the suspended flag, the 2FA state and
              // the gym link all froze at whatever they last saw, and the
              // router kept routing on stale facts. Logging does not revive
              // the stream — it makes its death visible, which is the
              // difference between a bug you can find and one you cannot.
              onError: (Object error) {
                debugPrint('AuthNotifier: user doc stream failed: $error');
              },
              (data) {
              // A queued snapshot from the previous account is not evidence
              // about this session and must not change its login gates.
              if (SessionRepository.instance.currentUser?.uid != user.uid) return;
              final userDocExists = data != null;
              final newRole       = data?['role'] as String?;
              final newTempFlag   = data?['temporaryPasswordSet'] as bool? ?? false;
              final newGymId      = (data?['gymId'] as String?)?.trim();
              final newSuspended  = data?['isActive'] == false;
              // Frozen only while the freeze is still running: it lifts by
              // itself once frozenAt + freezeDays has passed, even if nobody
              // pressed "unfreeze" (the rules read it the same way).
              final newFrozen     = _freezeOn(data);

              // «Sign out of every phone» from the super admin
              // (superAdminForceSignOut): any session that began before the
              // order ends now. Both times are the server's, so a phone's
              // clock can't keep it signed in; the next sign-in is after the
              // order and is left alone.
              final forceOut = data?['forceSignOutAt'];
              final signedInAt = user.metadata.lastSignInTime;
              if (forceOut is Timestamp &&
                  signedInAt != null &&
                  forceOut.toDate().isAfter(signedInAt)) {
                debugPrint('AuthNotifier: signed out by the super admin');
                unawaited(SessionRepository.instance.signOut());
                return;
              }
              // Subscription expiry — only relevant for player role. Read as
              // a Timestamp OR a date string (some old documents store it as
              // "2026-09-21", which used to count as never expiring), and an
              // end at exactly midnight counts as the whole of that day.
              final newSubExpired = _subscriptionOver(data);
              // Re-check by itself the moment the subscription or the freeze
              // runs out — otherwise an open app only noticed on the next
              // document change or the next launch.
              _lastUserData = data;
              _armLockTimer(data);
              // Legal consent — every user must accept terms/privacy once.
              final newTermsAccepted =
                  data?['termsAccepted'] as bool? ?? false;

              // ── Start watching gym doc when gymId is known/changed ─────────
              if (newGymId != null &&
                  newGymId.isNotEmpty &&
                  newGymId != _currentGymId) {
                _currentGymId = newGymId;
                _gymSub?.cancel();
                _gymSub = SessionRepository.instance
                    .watchGym(newGymId)
                    .listen((gym) {
                      // Named `gym`, not `data` — that name already belongs to
                      // the USER document in the enclosing closure.
                      // Gym-wide ad kill switch, set by the super admin. Read
                      // off THIS stream rather than its own, because the doc
                      // is already being watched here for isActive — and
                      // because a live listener means flipping the switch in
                      // the panel takes effect without the player relaunching.
                      AdManager().setGymAdsDisabled(
                        gym?['adsDisabled'] == true,
                      );

                      final isActive = gym?['isActive'];
                      final nowInactive = isActive == false;
                      if (nowInactive != _gymInactive) {
                        _gymInactive = nowInactive;
                        notifyListeners();
                      }
                    }, onError: (Object error) {
                      debugPrint('AuthNotifier: gym doc stream failed: $error');
                    });
              }

              bool changed = false;

              if (_role != newRole) {
                _role = newRole;
                if (newRole != null) {
                  try {
                    app_main.globalSharedPrefs.setString('user_role', newRole);
                  } catch (e) {
                    logIgnoredError(e, 'auth_change_notifier.cacheRole');
                  }
                }
                changed = true;
              }

              if (_temporaryPasswordSet != newTempFlag) {
                _temporaryPasswordSet = newTempFlag;
                changed = true;
              }

              // A sign-in may reuse an already signed-in Firebase user and
              // therefore produce a profile snapshot before a new auth event.
              // Phone availability never decides whether verification is needed.
              if (_freshLoginPending) {
                _freshLoginPending = false;
                _needsPhone2FA = true;
                _setLocal2FAPending(true);
                changed = true;
              }

              // ── Restart backstop ─────────────────────────────────────────
              //
              // If the process restarted mid-verification, `_freshLoginPending`
              // above never fires (no prepareFreshLogin() call happened this
              // process) — so a local flag is what remembers.
              //
              // THIS USED TO READ A FIRESTORE FIELD, AND THAT WAS THE BUG.
              // `phone2FAPending` was one boolean on the SHARED user document,
              // and both devices hold a live listener on it. Signing in on a
              // second phone set the flag, the first phone's listener saw it,
              // and the first phone redirected ITSELF to the OTP screen — where
              // it had no verificationId, so it signed itself out. One login on
              // a new device kicked the old device off the account.
              //
              // The flag could never have worked there: it said "someone is
              // verifying" without saying WHICH DEVICE, which is the only part
              // that mattered.
              //
              // Local storage is device-scoped by definition, and loses nothing
              // — see _setLocal2FAPending.
              if (!_needsPhone2FA && _readLocal2FAPending()) {
                _needsPhone2FA = true;
                changed = true;
              }

              // ── Trial account («طلب تجربة NEXUS») ─────────────────────────
              // Ended by the daily job (trial.status expired) or simply past
              // its end. Its subscriptionEnd is the trial's end too, so the
              // rules stop it server-side either way; this only picks the
              // screen that explains it.
              final trial = data?['accountType'] == 'trial'
                  ? TrialInfo.fromMap(data?['trial'])
                  : null;
              final newTrialEnded =
                  trial != null && trial.endedAt(DateTime.now());
              if (trial != _trialAccount || newTrialEnded != _trialEnded) {
                _trialAccount = trial;
                _trialEnded = newTrialEnded;
                changed = true;
              }
              // ── Suspend / Freeze / Expiry — only apply to player role ─────
              final isPlayerRole = newRole?.toLowerCase() == 'player';

              // ── One-device lock (players only) ─────────────────────────────
              // The bound phone, live: when the account moves to another
              // phone (an approved request, a self-service move) THIS phone
              // is locked the moment the document changes — not at its next
              // sign-in, which is how two phones used to share one account.
              final newBound =
                  (data?['boundDeviceId'] as String?)?.trim() ?? '';
              if (newBound != _boundDeviceId) {
                _boundDeviceId = newBound;
                changed = true;
              }
              // Once per session: tell the server this phone is here. It binds
              // the first phone to open the account and fills in the phone's
              // name; it never signs anyone out.
              if (isPlayerRole && data != null && !_deviceCheckInDone) {
                _deviceCheckInDone = true;
                unawaited(DeviceLockService.checkIn());
              }

              if (isPlayerRole) {
                if (newSuspended != _userSuspended) {
                  _userSuspended = newSuspended;
                  changed = true;
                }
                if (newFrozen != _userFrozen) {
                  _userFrozen = newFrozen;
                  changed = true;
                }
                if (newSubExpired != _subscriptionExpired) {
                  _subscriptionExpired = newSubExpired;
                  changed = true;
                }
              }

              // The user document has now actually answered. Until this point
              // every flag below is a default, NOT a fact — which is what the
              // consent redirect has to wait for.
              if (!_userDocLoaded) {
                _userDocLoaded = true;
                changed = true;
              }
              if (userDocExists != _userDocExists) {
                _userDocExists = userDocExists;
                changed = true;
              }

              // Applies to ALL roles (not just players).
              if (newTermsAccepted != _termsAccepted) {
                _termsAccepted = newTermsAccepted;
                try {
                  app_main.globalSharedPrefs
                      .setBool('terms_accepted', newTermsAccepted);
                } catch (e) {
                  logIgnoredError(e, 'auth_change_notifier.cacheTerms');
                }
                changed = true;
              }

              if (changed) notifyListeners();
            });
        notifyListeners();
      } else {
        _roleSub?.cancel();
        _gymSub?.cancel();
        _gymSub = null;
        _configSub?.cancel();
        _configSub = null;
        _appConfigSub?.cancel();
        _appConfigSub = null;
        MaintenanceGate.on = false;
        _deviceLockOn = false;
        _boundDeviceId = '';
        _deviceCheckInDone = false;
        _trialAccount = null;
        _trialEnded = false;
        _userDocExists = false;
        // Unconditionally, not only inside the reset below: the /login rule
        // waits on this, and a stale true would wave the next sign-in through
        // before ITS document has answered.
        _userDocLoaded = false;
        // Signed out, there is no session left for a pending OTP to guard.
        // Left set, a refused sign-in (wrong gym — the document can arm the
        // OTP before the gym check signs the account back out) would push the
        // NEXT sign-in on this device through the OTP screen, SMS and all.
        if (!_signInInProgress) _setLocal2FAPending(false);
        _currentGymId = null;
        _lockTimer?.cancel();
        _lockTimer = null;
        _lastUserData = null;
        // Reset with the listener, or the flag outlives the sign-out: sign out
        // of an ad-free gym and into a paying one on the same device, and the
        // second player would be ad-free until their own gym doc arrived.
        AdManager().setGymAdsDisabled(false);
        _sessionLastLoginDone = false; // reset so next sign-in stamps again
        if (_role != null ||
            _temporaryPasswordSet ||
            _needsPhone2FA ||
            _freshLoginPending ||
            _gymInactive ||
            _subscriptionExpired) {
          _role = null;
          _temporaryPasswordSet = false;
          _needsPhone2FA = _signInInProgress;
          _freshLoginPending = _signInInProgress;
          _gymInactive          = false;
          _userSuspended        = false;
          _userFrozen           = false;
          _subscriptionExpired  = false;
          _termsAccepted        = false;
          _userDocLoaded        = false;
          try {
            app_main.globalSharedPrefs.remove('user_role');
            // Cleared with the role: the next person to sign in on this device
            // is a different person, and must not inherit this one's consent.
            app_main.globalSharedPrefs.remove('terms_accepted');
          } catch (e) {
            logIgnoredError(e, 'auth_change_notifier.clearCached');
          }
          notifyListeners();
        }
      }
    });
  }

  late final StreamSubscription<User?> _sub;
  StreamSubscription<Map<String, dynamic>?>? _roleSub;
  StreamSubscription<Map<String, dynamic>?>? _configSub;
  StreamSubscription<Map<String, dynamic>?>? _appConfigSub;

  // ── Trial account ────────────────────────────────────────────────────────
  TrialInfo? _trialAccount;
  bool _trialEnded = false;
  bool get trialAwaitingStart => _trialAccount?.awaitingStart ?? false;

  /// An account made from a trial request, still on its trial.
  bool get isTrialAccount => _trialAccount != null;

  /// That trial is over — its own screen, not /subscription_expired.
  bool get trialEnded => _trialEnded;

  /// Signed in by an SMS code, with no account behind it: someone who asked
  /// for a trial and is waiting (or who has not sent the form yet). A linked
  /// email does not turn the requester into an approved player.
  bool get needsTrialStatus {
    final u = SessionRepository.instance.currentUser;
    return u != null &&
        _userDocLoaded &&
        !_userDocExists &&
        (u.phoneNumber ?? '').isNotEmpty;
  }

  // ── One-device lock ──────────────────────────────────────────────────────
  bool _deviceLockOn = false;
  String _boundDeviceId = '';
  String _localDeviceId = '';
  bool _deviceCheckInDone = false;

  /// This phone is not the one the player's account is bound to. Players
  /// only, lock switched on, and both ids known — anything unknown reads as
  /// allowed, so a lookup failure never locks a paying member out.
  bool get deviceLocked =>
      _deviceLockOn &&
      _role?.toLowerCase() == 'player' &&
      _localDeviceId.isNotEmpty &&
      _boundDeviceId.isNotEmpty &&
      _boundDeviceId != _localDeviceId;

  // ── Subscription / freeze timing ─────────────────────────────────────────
  Map<String, dynamic>? _lastUserData;
  Timer? _lockTimer;

  static bool _freezeOn(Map<String, dynamic>? data) => isFreezeActive(
        isFrozen: data?['isFrozen'] == true,
        frozenAt: parseSubscriptionDate(data?['frozenAt']),
        freezeDays: (data?['freezeDays'] as num?)?.toInt() ?? 0,
      );

  static bool _subscriptionOver(Map<String, dynamic>? data) =>
      isSubscriptionOver(parseSubscriptionDate(data?['subscriptionEnd']));

  /// Arms one timer for the next moment a lock can change by itself: the
  /// subscription ending, or a running freeze running out.
  void _armLockTimer(Map<String, dynamic>? data) {
    _lockTimer?.cancel();
    _lockTimer = null;
    if (data == null) return;
    final now = DateTime.now();
    final moments = <DateTime>[];
    final end = parseSubscriptionDate(data['subscriptionEnd']);
    if (end != null) {
      final e = effectiveSubscriptionEnd(end);
      if (e.isAfter(now)) moments.add(e);
    }
    if (_freezeOn(data)) {
      final until = freezeEndsAt(
        parseSubscriptionDate(data['frozenAt']),
        (data['freezeDays'] as num?)?.toInt() ?? 0,
      );
      if (until != null && until.isAfter(now)) moments.add(until);
    }
    if (moments.isEmpty) return;
    moments.sort();
    // A second past the moment, so the comparison has clearly flipped.
    final wait = moments.first.difference(now) + const Duration(seconds: 1);
    _lockTimer = Timer(wait, _recheckLocks);
  }

  /// The timer fired: recompute the time-based locks from the last snapshot.
  void _recheckLocks() {
    final data = _lastUserData;
    if (data == null) return;
    final isPlayerRole =
        (data['role'] as String?)?.toLowerCase() == 'player';
    var changed = false;
    if (isPlayerRole) {
      final frozen = _freezeOn(data);
      if (frozen != _userFrozen) {
        _userFrozen = frozen;
        changed = true;
      }
      final expired = _subscriptionOver(data);
      if (expired != _subscriptionExpired) {
        _subscriptionExpired = expired;
        changed = true;
      }
    }
    _armLockTimer(data);
    if (changed) notifyListeners();
  }
  StreamSubscription<Map<String, dynamic>?>? _gymSub;
  String? _role;
  String? _currentGymId;
  bool _temporaryPasswordSet = false;
  bool _gymInactive         = false;
  bool _userSuspended       = false;
  bool _userFrozen          = false;
  bool _subscriptionExpired = false;
  bool _termsAccepted       = false;

  /// Whether the user's Firestore document has been received at least once
  /// this session. Distinct from `role != null`, which is satisfied by the
  /// SharedPreferences cache before any network call completes.
  bool _userDocLoaded       = false;

  /// The user document exists (a new sign-up has none until its email is
  /// verified).
  bool _userDocExists       = false;

  /// Tracks whether we have already stamped lastLogin for this app session.
  /// Prevents repeated writes when the Firestore snapshot stream re-fires.
  bool _sessionLastLoginDone = false;

  // ── 2FA state ────────────────────────────────────────────────────────────
  /// Set to true just before signIn() is called so the auth-state listener
  /// knows this is a fresh login requiring phone verification.
  bool _freshLoginPending = false;

  /// True after a successful login when the user still needs to pass the 2FA
  /// OTP step. Cleared by [markPhone2FADone].
  bool _needsPhone2FA = false;

  bool get isAuthenticated =>
      SessionRepository.instance.currentUser != null && !_purgingAuthFlow;
  String? get role => _role;
  bool get needsPhone2FA => _needsPhone2FA;
  bool get gymInactive          => _gymInactive;
  bool get userSuspended        => _userSuspended;
  bool get userFrozen           => _userFrozen;
  bool get subscriptionExpired  => _subscriptionExpired;
  bool get termsAccepted        => _termsAccepted;
  bool get userDocLoaded        => _userDocLoaded;
  bool get userDocExists        => _userDocExists;

  /// Called by the consent screen right after writing termsAccepted=true, so
  /// the router doesn't bounce back to /terms_consent while the Firestore
  /// snapshot is still catching up.
  void markTermsAccepted() {
    if (!_termsAccepted) {
      _termsAccepted = true;
      notifyListeners();
    }
  }

  /// Call this immediately before signIn() to arm the 2FA trigger.
  void prepareFreshLogin() {
    _freshLoginPending = true;
    _signInInProgress = true;
    _needsPhone2FA = true;
    _setLocal2FAPending(true);
  }

  // ── Email sign-in still running ────────────────────────────────────────────
  //
  // Firebase reports "signed in" the moment the password checks out, but the
  // sign-in is not over: the repository still checks the account belongs to
  // the gym being joined and that the gym is open, and signs straight back
  // out if not. Judged during that gap, the router saw a signed-in user on
  // /login and could send them home — the home screen of an account that was
  // about to be refused. While this is set the router keeps them on /login.
  bool _signInInProgress = false;
  bool get signInInProgress => _signInInProgress;

  /// Called by LoginScreen when its sign-in call has finished, either way.
  void finishSignInAttempt() {
    if (_signInInProgress) {
      _signInInProgress = false;
      _freshLoginPending = false;
      if (SessionRepository.instance.currentUser == null) {
        _needsPhone2FA = false;
        _setLocal2FAPending(false);
      }
      notifyListeners();
    }
  }

  // ── Phone-code flows that sign in before they are finished ────────────────
  //
  // /forgot_phone, /vendor_login and /trial_request verify the SMS code with
  // signInWithCredential(), which signs the person in AS the account behind
  // that number — a coach, an admin — before the flow has done its job (new
  // password set, kitchen confirmed, request sent). Those screens are exempt
  // from the gates below so they can finish. This flag is what stops that
  // half-finished session from ever being used as a real one: set just
  // before the code is checked, cleared when the flow ends; if it is still
  // set when the user is anywhere else — backed out, killed the app,
  // followed a link — the session is treated as signed out and signed out.
  static const _kAuthFlowKey = 'phone_auth_flow_pending';
  bool _authFlowPending = false;
  bool _purgingAuthFlow = false;
  bool get authFlowPending => _authFlowPending;

  void beginAuthFlow() {
    _authFlowPending = true;
    try {
      app_main.globalSharedPrefs.setBool(_kAuthFlowKey, true);
    } catch (e) {
      logIgnoredError(e, 'auth_change_notifier.beginAuthFlow');
    }
  }

  void endAuthFlow() {
    _authFlowPending = false;
    try {
      app_main.globalSharedPrefs.remove(_kAuthFlowKey);
    } catch (e) {
      logIgnoredError(e, 'auth_change_notifier.endAuthFlow');
    }
  }

  bool _readAuthFlowPending() {
    try {
      return app_main.globalSharedPrefs.getBool(_kAuthFlowKey) ?? false;
    } catch (caught) {
      logIgnoredError(caught, 'core.auth_change_notifier');
      return false;
    }
  }

  /// Ends a half-finished phone-code session. Reads as signed out at once
  /// (isAuthenticated honours _purgingAuthFlow) so no screen of the account
  /// is built while the real sign-out is on its way.
  void _abandonAuthFlow() {
    if (_purgingAuthFlow) return;
    _purgingAuthFlow = true;
    endAuthFlow();
    SessionRepository.instance.signOut().catchError((Object e) {
      debugPrint('AuthNotifier: abandoning phone flow sign-out failed: $e');
    }).whenComplete(() {
      _purgingAuthFlow = false;
      notifyListeners();
    });
  }

  /// Called by VerifyPhone2FAScreen after OTP is confirmed (or after an
  /// abandoned attempt signs itself out — see _abortAndGoLogin).
  void markPhone2FADone({SignInMethod? method}) {
    // Still signed in means verified; an abandoned attempt signs out first,
    // and sendAccountNotice skips a signed-out device.
    if (_needsPhone2FA) {
      sendAccountNotice(AccountNotice.signedIn, method: method);
    }
    _needsPhone2FA = false;
    _setLocal2FAPending(false);
    notifyListeners();
  }

  // ── The 2FA "still pending" flag, kept on THIS device ──────────────────────
  //
  /// Why local rather than Firestore:
  ///
  /// The threat this guards against is someone with the password force-closing
  /// the app on the OTP screen and reopening it — Firebase Auth's own session
  /// survives a restart, so without a durable flag they would land straight
  /// inside. SharedPreferences survives exactly the same restart, so it covers
  /// that case completely.
  ///
  /// The one thing Firestore survived and this does not is the user clearing
  /// app data. That difference is imaginary: clearing app data also destroys
  /// the Firebase Auth session, so they are signed out and must log in again,
  /// which arms 2FA from scratch.
  ///
  /// And the Firestore field was never a real guarantee anyway — it sits in
  /// firestore.rules' selfEditableFields(), so the account holder could always
  /// write it themselves. It was a speed bump, not a lock. Moving it here
  /// costs no security and fixes a bug that logged people out of their own
  /// phones.
  static const _k2FAPendingKey = 'phone_2fa_pending';

  void _setLocal2FAPending(bool pending) {
    try {
      if (pending) {
        app_main.globalSharedPrefs.setBool(_k2FAPendingKey, true);
      } else {
        app_main.globalSharedPrefs.remove(_k2FAPendingKey);
      }
    } catch (caught) {
      logIgnoredError(caught, 'core.auth_change_notifier');
      // Prefs unavailable → the in-memory flag still protects THIS session.
      // Only restart-survival is weakened, and only on this device.
    }
  }

  bool _readLocal2FAPending() {
    try {
      return app_main.globalSharedPrefs.getBool(_k2FAPendingKey) ?? false;
    } catch (caught) {
      logIgnoredError(caught, 'core.auth_change_notifier');
      return false;
    }
  }

  /// Called immediately after ChangePasswordScreen clears the temporary
  /// password flag so GoRouter does not bounce back to /change_password while
  /// the Firestore snapshot is still catching up.
  void markPasswordChangeDone() {
    if (_temporaryPasswordSet) {
      _temporaryPasswordSet = false;
      notifyListeners();
    }
  }

  /// True while the signed-in player still has the coach-assigned temp password.
  bool get mustChangePassword => _temporaryPasswordSet;

  @override
  void dispose() {
    _sub.cancel();
    _roleSub?.cancel();
    _gymSub?.cancel();
    _configSub?.cancel();
    _appConfigSub?.cancel();
    _lockTimer?.cancel();
    super.dispose();
  }
}
