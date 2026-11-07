import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/design/home_palette.dart';

import '../../../../main.dart' as app_main;
import '../../core/utils/role_utils.dart';
import '../../core/utils/subscription_dates.dart';
import '../../features/admin/presentation/screens/admin_dashboard_screen.dart';
import '../../features/ai_tracking/presentation/screens/ai_tracking_screen.dart';
import '../../features/app_tour/tour_practice.dart' show tourPracticeRoutine;
import '../../features/auth/presentation/screens/change_password_screen.dart';
import '../../features/auth/presentation/screens/forgot_phone_screen.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/onboarding_gym_screen.dart';
import '../../features/auth/presentation/screens/signup_screen.dart';
import '../../features/auth/presentation/screens/terms_consent_screen.dart';
import '../../features/auth/presentation/screens/verify_phone_2fa_screen.dart';
import '../../features/buddy/presentation/buddy_screen.dart';
import '../../features/coach/presentation/screens/coach_dashboard_screen.dart';
import '../../features/coach/presentation/screens/coach_monitoring_screen.dart';
import '../../features/coach/presentation/screens/coach_notifications_view.dart';
import '../../features/coach/presentation/screens/coach_player_detail_screen.dart';
import '../../features/coach/presentation/screens/coach_templates_screen.dart';
import '../../features/coach/presentation/screens/members_management_screen.dart';
import '../../features/coach/presentation/screens/player_detail_link_screen.dart';
import '../../features/coaching/presentation/screens/chat_link_screen.dart';
import '../../features/device_lock/device_lock_service.dart';
import '../../features/device_lock/device_locked_screen.dart';
import '../../features/feedback/presentation/contact_developer_screen.dart';
import '../../features/feedback/presentation/feedback_screen.dart';
import '../../features/gym/models/exercise_model.dart';
import '../../features/gym/presentation/screens/exercise_details_screen.dart';
import '../../features/library_submissions/presentation/my_submissions_screen.dart';
import '../../features/machines/presentation/gym_machines_screen.dart';
import '../../features/meal_vendors/presentation/screens/meal_market_screen.dart';
import '../../features/meal_vendors/presentation/screens/my_meal_orders_screen.dart';
import '../../features/meal_vendors/presentation/screens/vendor_dashboard_screen.dart';
import '../../features/meal_vendors/presentation/screens/vendor_phone_login_screen.dart';
import '../../features/onboarding/views/onboarding_view.dart';
import '../../features/onboarding/views/splash_screen.dart';
import '../../features/onboarding/views/user_goal_onboarding_screen.dart';
import '../../features/payment/presentation/screens/payment_screen.dart';
import '../../features/plan/presentation/screens/favorites_screen.dart';
import '../../features/player/presentation/screens/player_dashboard_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/profile/presentation/screens/profile_settings_screen.dart';
import '../../features/progress_mirror/mirror_home_screen.dart';
import '../../features/progress_report/progress_report_screen.dart';
import '../../features/smart_workout/models/routine_model.dart';
import '../../features/smart_workout/presentation/screens/active_session_screen.dart';
import '../../features/smart_workout/presentation/screens/exercise_selection_screen.dart';
import '../../features/smart_workout/presentation/screens/quick_log_screen.dart';
import '../../features/smart_workout/presentation/screens/routine_overview_screen.dart';
import '../../features/spotter/spot_chat_screen.dart';
import '../../features/spotter/spotter_widgets.dart';
import '../../features/super_admin/presentation/shell/super_admin_shell.dart';
import '../../features/support/support_chat.dart';
import '../../features/trial/data/trial_service.dart';
import '../../features/trial/domain/trial_info.dart';
import '../../features/trial/presentation/trial_expired_screen.dart';
import '../../features/trial/presentation/trial_request_screen.dart';
import '../../features/trial/presentation/trial_status_screen.dart';
import '../../features/user/models/user_model.dart';
import '../../features/user/presentation/screens/account_frozen_screen.dart';
import '../../features/user/presentation/screens/account_suspended_screen.dart';
import '../../features/user/presentation/screens/force_update_screen.dart';
import '../../features/user/presentation/screens/gym_inactive_screen.dart';
import '../../features/user/presentation/screens/maintenance_screen.dart';
import '../../features/user/presentation/screens/subscription_expired_screen.dart';
import '../services/ad_manager.dart';
import '../services/device_id_service.dart';
import '../services/force_update_service.dart';
import '../services/maintenance_gate.dart';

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
    } catch (_) {}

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

    _sub = FirebaseAuth.instance.authStateChanges().listen(
      // Silent death here means nobody is signed in as far as the router can
      // tell, forever, with nothing in the log to say why.
      onError: (Object error) {
        debugPrint('AuthNotifier: authStateChanges failed: $error');
      },
      (user) {
      if (user != null) {
        // ── Stamp lastLogin once per app session (covers session restores) ──
        if (!_sessionLastLoginDone) {
          _sessionLastLoginDone = true;
          FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .update({'lastLogin': FieldValue.serverTimestamp()})
              .ignore(); // fire-and-forget — never blocks the router
        }

        // The one-device lock's switch (config/security). Live, so turning it
        // on or off in the panel takes effect without anyone relaunching.
        _configSub ??= FirebaseFirestore.instance
            .collection('config')
            .doc('security')
            .snapshots()
            .listen((snap) {
          final on = snap.data()?['deviceLockEnabled'] == true;
          if (on != _deviceLockOn) {
            _deviceLockOn = on;
            notifyListeners();
          }
        }, onError: (Object error) {
          debugPrint('AuthNotifier: security config stream failed: $error');
        });

        // The super admin's maintenance switch (config/app). Live, so the
        // whole platform goes in and out of maintenance without a relaunch.
        _appConfigSub ??= FirebaseFirestore.instance
            .collection('config')
            .doc('app')
            .snapshots()
            .listen((snap) {
          final d = snap.data();
          final on = d?['maintenance'] == true;
          MaintenanceGate.message = (d?['maintenanceMessage'] as String?) ?? '';
          if (on != MaintenanceGate.on) {
            MaintenanceGate.on = on;
            notifyListeners();
          }
        }, onError: (Object error) {
          debugPrint('AuthNotifier: app config stream failed: $error');
        });

        _roleSub = FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .snapshots()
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
              (doc) {
              final data = doc.data();
              final newRole       = data?['role'] as String?;
              final newTempFlag   = data?['temporaryPasswordSet'] as bool? ?? false;
              final newGymId      = (data?['gymId'] as String?)?.trim();
              final newPhone      = (data?['phone'] as String?)?.trim();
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
                unawaited(FirebaseAuth.instance.signOut());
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
                _gymSub = FirebaseFirestore.instance
                    .collection('gyms')
                    .doc(newGymId)
                    .snapshots()
                    .listen((gymDoc) {
                      // Not `data` — that name already belongs to the USER
                      // document in the enclosing closure, and shadowing it
                      // here would make two different documents read alike.
                      final gym = gymDoc.data();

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
                  } catch (_) {}
                }
                changed = true;
              }

              if (_temporaryPasswordSet != newTempFlag) {
                _temporaryPasswordSet = newTempFlag;
                changed = true;
              }

              // ── Login 2FA — require phone OTP after password login, but only
              // for accounts that actually have a phone number on file. Users
              // without one are left alone (VerifyPhone2FAScreen would skip
              // them anyway, this just avoids the redirect flash).
              if (_freshLoginPending) {
                _freshLoginPending = false;
                if (newPhone != null && newPhone.isNotEmpty) {
                  _needsPhone2FA = true;
                  _setLocal2FAPending(true);
                }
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
              // Approved, clock not started: this sign-in starts it (once per
              // session; the server keeps the dates and ignores a repeat).
              if (trial != null && trial.awaitingStart && !_trialStartAsked) {
                _trialStartAsked = true;
                unawaited(TrialService.startMyTrial());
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
              if (doc.exists != _userDocExists) {
                _userDocExists = doc.exists;
                changed = true;
              }

              // Applies to ALL roles (not just players).
              if (newTermsAccepted != _termsAccepted) {
                _termsAccepted = newTermsAccepted;
                try {
                  app_main.globalSharedPrefs
                      .setBool('terms_accepted', newTermsAccepted);
                } catch (_) {}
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
        _trialStartAsked = false;
        _userDocExists = false;
        // Unconditionally, not only inside the reset below: the /login rule
        // waits on this, and a stale true would wave the next sign-in through
        // before ITS document has answered.
        _userDocLoaded = false;
        // Signed out, there is no session left for a pending OTP to guard.
        // Left set, a refused sign-in (wrong gym — the document can arm the
        // OTP before the gym check signs the account back out) would push the
        // NEXT sign-in on this device through the OTP screen, SMS and all.
        _setLocal2FAPending(false);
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
          _needsPhone2FA = false;
          _freshLoginPending = false;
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
          } catch (_) {}
          notifyListeners();
        }
      }
    });
  }

  late final StreamSubscription<User?> _sub;
  StreamSubscription<DocumentSnapshot>? _roleSub;
  StreamSubscription<DocumentSnapshot>? _configSub;
  StreamSubscription<DocumentSnapshot>? _appConfigSub;

  // ── Trial account ────────────────────────────────────────────────────────
  TrialInfo? _trialAccount;
  bool _trialEnded = false;
  bool _trialStartAsked = false;

  /// An account made from a trial request, still on its trial.
  bool get isTrialAccount => _trialAccount != null;

  /// That trial is over — its own screen, not /subscription_expired.
  bool get trialEnded => _trialEnded;

  /// Signed in by an SMS code, with no account behind it: someone who asked
  /// for a trial and is waiting (or who has not sent the form yet). Email
  /// sign-ups have an email; kitchens and members have a user document.
  bool get needsTrialStatus {
    final u = FirebaseAuth.instance.currentUser;
    return u != null &&
        _userDocLoaded &&
        !_userDocExists &&
        (u.phoneNumber ?? '').isNotEmpty &&
        (u.email ?? '').isEmpty;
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
  StreamSubscription<DocumentSnapshot>? _gymSub;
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
      FirebaseAuth.instance.currentUser != null && !_purgingAuthFlow;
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
    } catch (_) {}
  }

  void endAuthFlow() {
    _authFlowPending = false;
    try {
      app_main.globalSharedPrefs.remove(_kAuthFlowKey);
    } catch (_) {}
  }

  bool _readAuthFlowPending() {
    try {
      return app_main.globalSharedPrefs.getBool(_kAuthFlowKey) ?? false;
    } catch (_) {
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
    FirebaseAuth.instance.signOut().catchError((Object e) {
      debugPrint('AuthNotifier: abandoning phone flow sign-out failed: $e');
    }).whenComplete(() {
      _purgingAuthFlow = false;
      notifyListeners();
    });
  }

  /// Called by VerifyPhone2FAScreen after OTP is confirmed (or after an
  /// abandoned attempt signs itself out — see _abortAndGoLogin).
  void markPhone2FADone() {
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
    } catch (_) {
      // Prefs unavailable → the in-memory flag still protects THIS session.
      // Only restart-survival is weakened, and only on this device.
    }
  }

  bool _readLocal2FAPending() {
    try {
      return app_main.globalSharedPrefs.getBool(_k2FAPendingKey) ?? false;
    } catch (_) {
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

final _authNotifier = _AuthChangeNotifier();

// ── Package-level 2FA helpers (used by LoginScreen & VerifyPhone2FAScreen) ──

/// Arm the 2FA trigger — call this immediately before signIn().
void prepareLogin2FA() => _authNotifier.prepareFreshLogin();

/// True when a fresh login is waiting for phone OTP confirmation.
bool get isLogin2FAPending => _authNotifier.needsPhone2FA;

/// The login screen's sign-in call has finished (success or failure).
void finishSignInAttempt() => _authNotifier.finishSignInAttempt();

/// Call right before a phone-code screen (/forgot_phone, /vendor_login,
/// /trial_request) checks the SMS code — see _AuthChangeNotifier.beginAuthFlow.
void beginPhoneAuthFlow() => _authNotifier.beginAuthFlow();

/// The phone-code flow is over: its session was signed out, or it is now a
/// real sign-in (a confirmed kitchen, a sent trial request).
void endPhoneAuthFlow() => _authNotifier.endAuthFlow();

/// True while a phone-code screen's own sign-in is still unfinished.
bool get isPhoneAuthFlowPending => _authNotifier.authFlowPending;

/// Mark 2FA as complete — router will then allow navigation to dashboard.
void completeLogin2FA() => _authNotifier.markPhone2FADone();

/// Mark the required password change as complete before navigating to OTP.
void completeRequiredPasswordChange() => _authNotifier.markPasswordChangeDone();

/// Current role from the auth notifier (used by VerifyPhone2FAScreen).
String? getAuthRole() => _authNotifier.role;

/// Mark legal consent as accepted — call right after writing termsAccepted to
/// Firestore so the router immediately lets the user through.
void completeTermsConsent() => _authNotifier.markTermsAccepted();

/// The role-appropriate home route (used after consent is accepted).
String homeRouteForCurrentRole() {
  final role = _authNotifier.role?.toLowerCase();
  if (AppRole.isSuperAdmin(role)) return '/super_admin';
  // Before the fallthrough, not after. An unknown role lands on /dashboard,
  // and the player dashboard reads the gym the user belongs to — which a
  // kitchen does not have. It would not have been a permission error so much
  // as a screen quietly querying nothing, forever.
  if (AppRole.isVendor(role)) return '/vendor';
  if (role == AppRole.admin || role == AppRole.owner || role == AppRole.gymAdmin) {
    return '/admin';
  }
  return AppRole.isPrivileged(role) ? '/coach_dashboard' : '/dashboard';
}

/// المسارات المحمية — تتطلب تسجيل الدخول
const _protectedPaths = {
  '/dashboard',
  '/coach_dashboard',
  '/super_admin',
  '/admin',
  '/vendor',
  // Ordering food is done AS somebody: the screen reads the player's own
  // calorie target and copies their name, phone and address onto the order.
  '/meal_market',
  // Somebody's own order history, and the screen where they confirm or
  // dispute a delivery. The query is `where uid == me` — signed out there is
  // no "me", and the stream would come back empty rather than refused.
  '/my_meal_orders',
  '/subscription_expired',
  '/account_suspended',
  '/account_frozen',
  '/gym_inactive',
  '/change_password',
  '/device_locked',
  '/trial_status',
  '/trial_expired',
  '/maintenance',
};

/// Screens whose SMS code signs the user in before the flow is finished.
const _phoneAuthFlowPaths = {'/forgot_phone', '/vendor_login', '/trial_request'};

/// المسارات التي يجب تجاوزها إذا كان المستخدم مسجّلاً
const _authPaths = {'/splash', '/onboarding', '/onboarding_gym', '/login', '/signup'};

CustomTransitionPage<T> _buildPageWithFastFade<T>(
  GoRouterState state,
  Widget child,
) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    // Naming the page is what makes it visible to AdNavigationObserver.
    //
    // Every route in this app is page-based (CustomTransitionPage), so the
    // route Flutter creates is NOT a MaterialPageRoute, and `route.settings`
    // is this Page — whose `name` defaults to null. The observer's check
    // (`route is MaterialPageRoute || route.settings.name != null`) therefore
    // failed on BOTH arms, and not one of the app's ~77 context.push/go
    // navigations ever triggered an interstitial. Only the older
    // Navigator.push(MaterialPageRoute(...)) call sites did, which is why ads
    // appeared in some corners of the app and never in others.
    name: state.fullPath ?? state.uri.path,
    child: child,
    // A gentle fade + slight rise with an ease-out curve. Feels premium and
    // smooth, and the short motion hides the first build frame so transitions
    // never look like they "hang" or stutter.
    transitionDuration: const Duration(milliseconds: 260),
    reverseTransitionDuration: const Duration(milliseconds: 210),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.035),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// The last route the user was genuinely on.
///
/// Firebase Phone Auth verifies the app via Play Integrity; when that isn't
/// available it falls back to a **web reCAPTCHA challenge**, which opens a
/// browser and hands control back through a deep link the app doesn't
/// recognise. GoRouter can't match it, so errorBuilder runs — and it used to
/// dump the user at /splash.
///
/// That is what breaks "add a player": the OTP is sent successfully, but the
/// return trip from the browser throws the admin/coach out of the add-player
/// screen before they can type the code, so the flow can never complete.
///
/// Sending them back here instead keeps them on (or next to) the screen they
/// were using. It doesn't restore an open dialog's contents — only fixing the
/// SHA-256 / Play Integrity setup removes the browser hop entirely — but it
/// turns "kicked to the start of the app" into "still where I was".
String _lastGoodLocation = '/splash';

/// Locations that are the *result* of an auth round-trip rather than somewhere
/// the user chose to be. Never remembered as a return target.
bool _isAuthRoundTripUrl(String s) =>
    s.contains('firebaseauth') ||
    s.contains('authType=verifyApp') ||
    s.contains('recaptcha') ||
    s.startsWith('com.googleusercontent.apps.');

/// Whether [s] is something outside the app handing control back, rather than
/// a route inside it.
///
/// WHY NOT JUST [_isAuthRoundTripUrl]
/// ──────────────────────────────────
/// That function lists four things a Firebase callback has looked like. A
/// callback that matches none of them — a different scheme, a renamed path,
/// a provider that changes its URL format — used to fall through to the
/// recovery screen, which is the "جارٍ إعادة توجيهك…" spinner a player hits
/// after entering their phone number to reset a password. From the outside
/// it reads as the app breaking at the exact moment they asked for help
/// getting back in.
///
/// _rememberLocation has always had the right test one line away: a location
/// that does not start with '/' is a custom-scheme callback, not a route.
/// Every route in this file is '/'-rooted, and a URI with a scheme cannot be
/// one, so anything carrying a scheme came from outside and belongs back
/// wherever the user was — no list to keep up to date.
///
/// An unmatched location that IS '/'-rooted is a genuine bad route and still
/// gets the recovery screen, which is what that screen is for.
/// ADDENDUM — THE "FIFTH SHAPE" WAS OUR OWN BOUNCE (corrected in 1.4.0+15)
/// ────────────────────────────────────────────────────────────────────────
/// A screenshot from 1.3.1 on iPhone showed the player on
/// _RouterRecoveryScreen — the branch taken when this function returns FALSE
/// — and that was read as Firebase handing back a '/'-rooted URL of some new
/// shape. It was not. Traced against go_router 17.2.3's source:
///
///   the callback arrived WITH its scheme → this returned true → the
///   hand-off screen bounced to _lastGoodLocation → which the redirect had
///   just overwritten with the callback's bare PATH, "/link" (go_router
///   gives the redirect uri.path, not the full URI) → so the bounce went to
///   a scheme-less "/link" → which this function could not recognise → the
///   recovery screen.
///
/// The '/'-rooted location was the app navigating to itself. The in-flight
/// window below was added to catch it, and it did — by turning the recovery
/// screen into the hand-off screen, bouncing to "/link" for two minutes.
/// The real fixes are in onEnter (callbacks never navigate) and in the
/// redirect (unmatched locations are never remembered).
///
/// The window is kept, because it is still right on its own terms: while a
/// phone verification is in the air, an unmatched location is overwhelmingly
/// the browser coming back, and onEnter now answers that by staying put. It
/// also covers platforms that deliver the callback without its scheme.
bool _isExternalCallback(Uri uri) {
  if (uri.hasScheme) return true;
  final s = uri.toString();
  if (!s.startsWith('/') || _isAuthRoundTripUrl(s)) return true;
  return PendingPhoneVerification.inFlight;
}

void _rememberLocation(String loc) {
  if (!loc.startsWith('/')) return; // custom-scheme callback, not a route
  if (_isAuthRoundTripUrl(loc)) return;
  // Transient screens are poor return targets — bouncing back to a splash or
  // an error screen would just restart the loop.
  const transient = {'/splash', '/force_update'};
  if (transient.contains(loc)) return;
  _lastGoodLocation = loc;
}

final appRouter = GoRouter(
  initialLocation: '/splash',
  refreshListenable: _authNotifier,
  observers: [AdNavigationObserver()],
  // ── The phone-verification hand-back never becomes a navigation ───────────
  //
  // THIS IS THE FIX FOR THE PASSWORD-RESET DEAD END, AND WHY IT IS HERE.
  //
  // When iOS cannot verify the app by silent push, Firebase opens reCAPTCHA
  // in a browser sheet and the browser hands control back through a URL such
  // as  com.googleusercontent.apps.…://firebaseauth/link?deep_link_id=…
  // Firebase Auth consumes that URL natively — that is how the SMS gets sent.
  // But Flutter's deep linking (on by default since Flutter 3.27, and this
  // Info.plist does not turn it off) ALSO pushes it into this router as if
  // the user had navigated there.
  //
  // What that used to do, traced against go_router 17.2.3's own source:
  //
  //  1. The top-level redirect runs for unmatched locations too, and receives
  //     `matchedLocation` = matchList.uri.PATH — go_router strips the scheme
  //     and host before redirect ever sees it (buildTopLevelGoRouterState).
  //     So redirect saw "/link", and _rememberLocation stored it as the
  //     "last good location", overwriting /forgot_phone. Its guard
  //     `if (!loc.startsWith('/'))` was written for a scheme it never gets.
  //  2. errorBuilder showed the hand-off screen and bounced to that last
  //     good location — "/link" — which is itself unmatched.
  //  3. The bounce landed back in errorBuilder. The second bounce produced an
  //     identical configuration, so the delegate did not rebuild at all, and
  //     the screen froze. Meanwhile the forgot-password screen had been
  //     disposed, so when `codeSent` fired it hit `if (!mounted) return`.
  //
  // The player sat on "تعذر التحقق من هذا الجهاز" (1.3.x) or on a spinner
  // promising to take them back (1.4.0+14) indefinitely, with the SMS already
  // on their phone and nowhere to type it. Changing that screen's words, as
  // 1.4.0+14 did, changed nothing about where it went.
  //
  // Blocking here removes the whole chain rather than repairing a link of it.
  // Block.stop() makes the parser return routerDelegate.currentConfiguration
  // unchanged: nothing is disposed, nothing is rebuilt, the legacy redirect
  // below never runs, and the screen that asked for the code is still mounted
  // when `codeSent` arrives — the same path as a device that never needed the
  // browser. It covers every caller of verifyPhoneNumber at once.
  //
  // Which of them were actually broken, per a simulation of this router
  // against go_router 17.2.3's parser (not assumed): password reset and the
  // phone change in profile settings were; the login 2FA screen was not. A
  // signed-in user awaiting 2FA is caught by the blocking chain below, which
  // redirects any location — the callback included — to /phone_2fa, which is
  // where they already were, so nothing rebuilt. Password reset has no such
  // rule (the user is signed out) and profile settings is not blocked, so
  // both fell through to errorBuilder and froze.
  //
  // Only UNMATCHED external locations are stopped. A deep link that resolves
  // to a real route has no error and is allowed through untouched.
  onEnter: (_, _, next, _) =>
      (next.error != null && _isExternalCallback(next.uri))
          ? const Block.stop()
          : const Allow(),
  // Catches any location GoRouter can't match — most commonly a native
  // auth-verification redirect leaking into app navigation (e.g. Firebase
  // Phone Auth's reCAPTCHA/App-Check fallback handing control back to the
  // app via an intent whose data URL becomes the "initial route"). Without
  // this, GoRouter shows its raw default error page, which displays the
  // entire incoming URL as visible text — including a one-time reCAPTCHA
  // token. Instead, silently bounce back into the app; the redirect logic
  // above will route the user to wherever they actually belong.
  errorBuilder: (context, state) {
    // Specifically recognize the Firebase Phone Auth verification redirect
    // (reCAPTCHA/App-Check fallback) rather than treating every unmatched
    // location the same way. This is the case most likely to strand a user
    // mid-flow (e.g. on the forgot-password-via-phone screen) with zero
    // feedback — most commonly on iOS, where phone auth always falls back to
    // this web-based challenge unless Firebase's APNs silent-push
    // verification is configured (Push Notifications capability + an APNs
    // key uploaded in Firebase Console — the iOS equivalent of the Android
    // SHA-fingerprint/Play Integrity setup).
    final isAuthRedirectLeak = _isExternalCallback(state.uri);

    // Scheme and path only — the query string of a verification callback
    // carries a one-time token, which is why this screen never prints the
    // raw URL. Without this line an unrecognised callback leaves no trace at
    // all to debug from, which is how the phone-reset dead end went two
    // sessions without an explanation.
    assert(() {
      debugPrint(
        'Router: unmatched location scheme="${state.uri.scheme}" '
        'path="${state.uri.path}" external=$isAuthRedirectLeak',
      );
      return true;
    }());

    if (isAuthRedirectLeak) {
      // Return to the screen the user was on — NOT /splash. This is the
      // reCAPTCHA hop coming back from the browser mid-flow (e.g. an admin
      // adding a player); restarting the app from scratch here is what made
      // the OTP step impossible to finish.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future.delayed(const Duration(milliseconds: 600));
        if (context.mounted) context.go(_lastGoodLocation);
      });
      // NOT an error screen — and, since onEnter, almost never reached.
      //
      // onEnter stops external callbacks before they navigate, by returning
      // the current configuration unchanged. The one case it cannot cover is
      // a cold start: the app LAUNCHED by the callback URL, with no current
      // configuration to return to, so go_router surfaces the block as an
      // error. Here that means _lastGoodLocation is still '/splash', and this
      // screen hands over to a normal start-up.
      //
      // So the copy promises nothing about where it goes. 1.4.0+14 said
      // "تم التحقق. جارٍ إعادتك لإدخال الرمز…" and claimed in this comment that
      // the OTP step reappeared after ~600ms. It did not: the bounce target
      // had been overwritten with the callback's own path, and this screen
      // froze. The claim was written without tracing where the bounce went.
      return Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 34,
                  height: 34,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    valueColor: AlwaysStoppedAnimation(Color(0xFFF97316)),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  L.t('Taking you back…', 'جارٍ إعادتك…'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Hp.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Escape hatch. This screen used to be a bare spinner that silently bounced
    // to /splash — if the redirect logic ever disagreed with itself, the user
    // was stranded here with no way out but reinstalling. Now the bounce is
    // delayed a few seconds and a sign-out button is always offered, so the
    // user can always get back to the login screen and try another account.
    return const _RouterRecoveryScreen();
  },
  redirect: (context, state) {
    final loc = state.matchedLocation;
    // A phone-code session found anywhere but its own screen was abandoned
    // half-way (back button, killed app, a link): it is not a sign-in.
    // See _AuthChangeNotifier.beginAuthFlow.
    if (_authNotifier.authFlowPending && !_phoneAuthFlowPaths.contains(loc)) {
      _authNotifier._abandonAuthFlow();
    }
    final isAuthenticated = _authNotifier.isAuthenticated;
    final mustChangePassword = _authNotifier.mustChangePassword;

    // Remember where the user actually was, so a hijacked navigation can put
    // them back instead of dumping them at the splash screen. See
    // _lastGoodLocation's declaration for why this matters.
    //
    // ONLY WHEN THIS LOCATION IS A REAL ROUTE.
    //
    // go_router runs this redirect for unmatched locations as well, and hands
    // it `state.error` set and a path-only `matchedLocation`. Storing that
    // path is what turned every unmatched location into its own return
    // target: errorBuilder then bounced to a place that could not be shown,
    // and landed back in errorBuilder. onEnter above now stops external
    // callbacks before they get here; this line is the second lock, for any
    // unmatched location that is NOT a callback — a mistyped route in code, a
    // link nobody anticipated. A return target must be somewhere that exists.
    if (state.error == null) _rememberLocation(loc);

    // ── -1. Mandatory app update — overrides everything, even auth state ──────
    // Checked once at startup (main.dart) against 'min_supported_version' in
    // Remote Config. No route (including login/onboarding) is reachable while
    // this is true; the user's only path out is /force_update.
    if (ForceUpdateGate.required && loc != '/force_update') {
      return '/force_update';
    }

    // ── ForgotPhoneScreen manages its own internal steps (phone → OTP → new
    // password) entirely by itself, without ever calling GoRouter to
    // navigate. Its OTP step calls FirebaseAuth.signInWithCredential() to
    // verify the code, which makes `isAuthenticated` true for a moment
    // before the password is actually reset — briefly signed in as whatever
    // account owns that phone number. None of the account-state guards below
    // (temp password, suspended, frozen, subscription expired, gym inactive,
    // needsPhone2FA) were written with this screen in mind, so without this
    // exception any of them can yank the user away from /forgot_phone
    // mid-flow with zero warning if that account happens to have one of
    // those flags set. The screen's own _resetPassword() explicitly
    // context.go()'s to /login once the flow is genuinely done.
    if (loc == '/forgot_phone') {
      return null;
    }
    // Same reason for the kitchen's phone sign-in: signInWithCredential makes
    // the user authenticated before the screen has checked the number really
    // belongs to a kitchen. The screen go()'s to /vendor itself once it has.
    if (loc == '/vendor_login') {
      return null;
    }
    // And the sign-up wizard. Its first step creates the Firebase account —
    // signed in from then on — but users/{uid} only exists once the email is
    // verified (step 3), and the gym (with the role it confirms) comes after
    // that (step 4). Judged half-way, the account looked like one without
    // consent: the consent gate pulled every new member off the wizard right
    // after step 1, onto a screen whose «agree» cannot be saved with no
    // document to save it on; and once the role arrived in step 3, the rule
    // for signed-in users on an auth path sent them home before the gym step.
    // The wizard go()'s to /dashboard itself at the end, and every gate
    // applies from there.
    if (loc == '/signup') {
      return null;
    }
    // And the trial request, for the same reason as /vendor_login: the SMS
    // code signs the person in before their request exists, and with no
    // account behind them the gates below would send them to the waiting
    // screen mid-form. The screen go()'s to /trial_status itself once sent.
    if (loc == '/trial_request') {
      return null;
    }

    // The email sign-in has not finished its own checks yet (gym, gym open).
    // Hold the user on /login until it has — every gate below, and the
    // rule that sends a signed-in user home, would otherwise judge an
    // account that may be signed straight back out. See signInInProgress.
    //
    // NOT keyed on loc == '/login'. The login form is PUSHED over
    // /onboarding_gym, and go_router's push keeps the match list's uri — so
    // the redirect re-run by a refresh sees '/onboarding_gym', not '/login'.
    // Keyed on '/login', this hold never applied on the real path: the
    // document arrived, armed the OTP, and the user was sent to /phone_2fa
    // (and an SMS) before the gym check had a chance to refuse them.
    if (isAuthenticated && _authNotifier.signInInProgress) {
      return null;
    }

    // NOTE on 0/0a/0b/0b2 below: these are UX-only — they make the blocked
    // state feel instant and give the player a dedicated screen instead of a
    // wall of permission-denied errors. None of them are the real security
    // boundary; a modified client could skip straight past this redirect()
    // entirely. The actual enforcement is firestore.rules' accountUsable(),
    // which independently blocks read/write on every player-feature
    // subcollection server-side whenever isActive/isFrozen/subscriptionEnd
    // says the account isn't usable, regardless of what this router does.

    // ── 0. BLOCKING STATES — one chain, one winner ────────────────────────────
    //
    // WHY THIS IS AN IF/ELSE CHAIN AND NOT EIGHT SEPARATE RULES
    // ─────────────────────────────────────────────────────────
    // Each of these used to be its own rule shaped like:
    //
    //     if (condition && loc != myScreen) return myScreen;
    //
    // which is correct in isolation and broken together. The check excuses
    // the rule's OWN screen but does nothing about the rules BELOW it, so a
    // player parked on /gym_inactive still fell through to the suspended
    // check, got sent to /account_suspended, and was sent straight back by
    // the gym check. GoRouter gives up on a loop like that and hands control
    // to errorBuilder — the "جارٍ إعادة توجيهك…" spinner.
    //
    // Replaying every rule over every combination of the eight flags, eight
    // roles and thirty-six routes found thirty distinct loops of this shape,
    // covering 84,624 state/route pairs; 11,760 of them need no pending app
    // update to happen. Any account with two problems at once — expired and
    // frozen, gym closed and suspended, terms not accepted and subscription
    // lapsed — was one of them. So was every single user the moment
    // min_supported_version is raised, because /force_update excused only
    // itself too and the terms check below it would bounce them out of it.
    //
    // The 0-PRE comment that used to sit here described exactly this deadlock
    // and fixed it for /phone_2fa alone, by collapsing that one rule into a
    // single early return. This is that same fix applied to all of them: the
    // chain picks at most ONE destination, and if the player is already there
    // it returns null and stops. Two states cannot argue, because the second
    // one is never consulted.
    //
    // Order is priority, and it preserves what the separate rules worked out
    // to: a pending app update outranks everything; a temporary password
    // outranks the account's state (it was the !mustChangePassword guard
    // repeated on every rule); identity (2FA) is proven before the account is
    // judged; consent comes last.
    String? blocked;
    if (ForceUpdateGate.required) {
      blocked = '/force_update';
    } else if (isAuthenticated &&
        MaintenanceGate.on &&
        !AppRole.isSuperAdmin(_authNotifier.role)) {
      // Everyone but the super admin, who has to be able to switch it off.
      blocked = '/maintenance';
    } else if (isAuthenticated && _authNotifier.deviceLocked) {
      // Before everything about the account: this phone isn't the one it's
      // bound to, so nothing else — not even the 2FA code — happens here.
      blocked = '/device_locked';
    } else if (isAuthenticated && mustChangePassword) {
      blocked = '/change_password';
    } else if (isAuthenticated && _authNotifier.needsPhone2FA) {
      blocked = '/phone_2fa';
    } else if (isAuthenticated && _authNotifier.needsTrialStatus) {
      // A requester: they reach their own request and nothing else, until
      // a super admin's approval creates their account.
      blocked = '/trial_status';
    } else if (isAuthenticated && _authNotifier.gymInactive) {
      blocked = '/gym_inactive';
    } else if (isAuthenticated && _authNotifier.userSuspended) {
      blocked = '/account_suspended';
    } else if (isAuthenticated && _authNotifier.userFrozen) {
      blocked = '/account_frozen';
    } else if (isAuthenticated &&
        _authNotifier.isTrialAccount &&
        (_authNotifier.trialEnded || _authNotifier.subscriptionExpired)) {
      blocked = '/trial_expired';
    } else if (isAuthenticated && _authNotifier.subscriptionExpired) {
      blocked = '/subscription_expired';
    } else if (isAuthenticated &&
        // Gated on userDocLoaded, NOT on `role != null`. The role is restored
        // from SharedPreferences before the app has spoken to Firestore at
        // all, so it is set on the very first frame while termsAccepted is
        // still its default false — which sent every returning user to the
        // consent screen and then bounced them home. userDocLoaded is only
        // ever set by the snapshot itself, so a cache cannot satisfy it.
        _authNotifier.userDocLoaded &&
        // And only once there IS a document: consent is recorded on it, and
        // with none the screen's «agree» is refused (creating users/{uid}
        // needs the email and role the sign-up writes).
        _authNotifier.userDocExists &&
        // A kitchen is not a gym member and never sees this screen.
        //
        // /terms_consent presents the membership terms a player agrees to
        // when they join a club. A vendor account has no gymId at all — by
        // design, so isSameGym() can never return true for it — so that text
        // describes a contract it is not party to and cannot meaningfully
        // accept. Without this the consent gate traps every kitchen on a page
        // about somebody else's agreement, with no way past it to the
        // dashboard they signed in for.
        //
        // createMealVendor also writes termsAccepted: true on new vendor
        // documents. This clause is what covers the ones created before that
        // change, which would otherwise need a migration to unstick.
        !AppRole.isVendor(_authNotifier.role) &&
        !_authNotifier.termsAccepted) {
      blocked = '/terms_consent';
    }

    if (blocked != null) {
      return loc == blocked ? null : blocked;
    }

    // ── 0c. Nothing blocks any more — let the player off the block screen ─────
    // Unfrozen, renewed, terms accepted, password changed, update installed.
    // Without this they sit on a screen describing a problem they no longer
    // have. Unauthenticated visitors fall through to rule 2 instead, which
    // already sends them to /onboarding.
    const blockScreens = {
      '/force_update',
      '/maintenance',
      '/device_locked',
      '/change_password',
      '/phone_2fa',
      '/gym_inactive',
      '/account_suspended',
      '/account_frozen',
      '/subscription_expired',
      '/terms_consent',
      '/trial_status',
      '/trial_expired',
    };
    if (isAuthenticated && blockScreens.contains(loc)) {
      // Never guess while the answer is still loading: the flags above all
      // default to "fine" before the user document arrives, so leaving early
      // here would flash the player off a screen they do belong on.
      //
      // userDocLoaded is the only wait. Waiting on `role != null` as well
      // would strand an account whose document simply has no role field:
      // _role and _userDocLoaded are assigned from the same snapshot, role
      // first, so once the document has answered the role is as known as it
      // is ever going to be. homeRouteForCurrentRole already treats an
      // unknown role as a player and sends them to /dashboard.
      if (!_authNotifier.userDocLoaded) return null;
      return homeRouteForCurrentRole();
    }

    // ── 2. Unauthenticated trying to access a protected path ─────────────────
    if (!isAuthenticated && _protectedPaths.contains(loc)) {
      return '/onboarding';
    }

    // ── 3. Authenticated (password OK) on an auth/onboarding path ────────────
    if (isAuthenticated && !mustChangePassword && _authPaths.contains(loc)) {
      final role = _authNotifier.role?.toLowerCase();
      // Wait for the role — and, coming from /login, for the user document
      // itself. A fresh sign-in has no cached role, but the role is not the
      // only thing that document carries: it is what arms the phone OTP, the
      // temporary password and the consent screen above. Sending the user on
      // before it lands showed the home screen for a frame before those gates
      // caught up. (From /splash a cached role is still enough, so relaunches
      // stay instant; the cached flags in the constructor cover that path.)
      // Once the document HAS answered, a missing role is just a player —
      // homeRouteForCurrentRole sends an unknown role to /dashboard — instead
      // of waiting on /login forever.
      if (!_authNotifier.userDocLoaded) {
        // Same go_router push caveat: a fresh sign-in may be judged on
        // '/onboarding_gym'. Only /splash may trust a cached role.
        if (role == null || loc != '/splash') return null;
      } else if (!_authNotifier.userDocExists) {
        // Signed in, but there is no account behind it — a half-made sign-up
        // or a phone number nobody registered. Never a home screen.
        return null;
      }

      // homeRouteForCurrentRole, not a copy of it. This used to repeat the
      // role switch inline — without the vendor branch, which was added to
      // homeRouteForCurrentRole only — so a kitchen signing in was sent to
      // /dashboard and landed on the PLAYER home screen.
      return homeRouteForCurrentRole();
    }

    if (isAuthenticated && loc == '/dashboard') {
      final role = _authNotifier.role?.toLowerCase();
      if (AppRole.isSuperAdmin(role)) return '/super_admin';
      // The net under every other path to /dashboard. Three screens send a
      // freshly signed-in user there directly — change_password_screen after
      // the forced first-login change (which is exactly a new kitchen's first
      // path), and login_screen's own role switch twice — and none of them
      // knows about kitchens. Catching it here covers all three and any
      // future one, instead of patching each caller.
      if (AppRole.isVendor(role)) return '/vendor';
      if (role == AppRole.admin || role == AppRole.owner || role == AppRole.gymAdmin) {
        return '/admin';
      }
      if (AppRole.isPrivileged(role)) {
        return '/coach_dashboard';
      }
    }

    // ── 3.5. /admin is gym-admin-level only (admin/owner/gym_admin).
    // _protectedPaths above only checks "is signed in" for this route, with
    // no role check — AdminDashboardScreen enforces the real role gate
    // itself (and bounces anyone else straight back to /dashboard), and
    // Firestore rules protect the actual admin data either way. But that
    // means a coach — who sees an "open admin dashboard" shortcut on their
    // own dashboard just from AppRole.isPrivileged() including coach —
    // briefly mounts AdminDashboardScreen only to be kicked out of it a
    // moment later. Catch it here too so the wrong screen never builds.
    if (isAuthenticated && !mustChangePassword && loc == '/admin') {
      final role = _authNotifier.role?.toLowerCase();
      if (!AppRole.isAdminLevel(role)) {
        if (AppRole.isSuperAdmin(role)) return '/super_admin';
        if (AppRole.isPrivileged(role)) return '/coach_dashboard';
        return '/dashboard';
      }
    }

    return null; // no redirect needed
  },
  routes: [
    GoRoute(
      path: '/splash',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const SplashScreen()),
    ),
    GoRoute(
      path: '/onboarding',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const OnboardingView()),
    ),
    GoRoute(
      path: '/account_suspended',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const AccountSuspendedScreen()),
    ),
    GoRoute(
      path: '/account_frozen',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const AccountFrozenScreen()),
    ),
    GoRoute(
      path: '/gym_inactive',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const GymInactiveScreen()),
    ),
    GoRoute(
      path: '/force_update',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const ForceUpdateScreen()),
    ),
    GoRoute(
      path: '/maintenance',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const MaintenanceScreen()),
    ),
    GoRoute(
      path: '/subscription_expired',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const SubscriptionExpiredScreen()),
    ),
    GoRoute(
      path: '/change_password',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const ChangePasswordScreen()),
    ),
    GoRoute(
      path: '/onboarding_goal',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const UserGoalOnboardingScreen()),
    ),
    GoRoute(
      path: '/onboarding_gym',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const OnboardingGymScreen()),
    ),
    GoRoute(
      path: '/login',
      pageBuilder: (context, state) => _buildPageWithFastFade(
        state,
        LoginScreen(initialEmail: state.uri.queryParameters['email']),
      ),
    ),
    GoRoute(
      path: '/forgot_phone',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const ForgotPhoneScreen()),
    ),
    GoRoute(
      path: '/vendor_login',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const VendorPhoneLoginScreen()),
    ),
    GoRoute(
      path: '/device_locked',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const DeviceLockedScreen()),
    ),
    GoRoute(
      path: '/phone_2fa',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const VerifyPhone2FAScreen()),
    ),
    GoRoute(
      path: '/signup',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const SignupScreen()),
    ),
    GoRoute(
      path: '/trial_request',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const TrialRequestScreen()),
    ),
    GoRoute(
      path: '/trial_status',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const TrialStatusScreen()),
    ),
    GoRoute(
      path: '/trial_expired',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const TrialExpiredScreen()),
    ),
    GoRoute(
      path: '/dashboard',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(
            state,
            // ?tab=… and ?post=… come from a tapped notification
            // (notification_links.dart).
            PlayerDashboardScreen(
              linkTab: state.uri.queryParameters['tab'],
              linkPost: state.uri.queryParameters['post'],
            ),
          ),
    ),
    GoRoute(
      path: '/vendor',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const VendorDashboardScreen()),
    ),
    // The player side of the same feature. Pushed (not go'd) from four
    // screens via MealMarketEntry, so it keeps a back button to wherever the
    // player came from instead of replacing their tab.
    GoRoute(
      path: '/meal_market',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const MealMarketScreen()),
    ),
    GoRoute(
      // The route the delivery notification opens. onMealDelivered writes
      // this exact string into the notification document — if one is renamed
      // the other must be, or the push lands on the router's error page.
      path: '/my_meal_orders',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const MyMealOrdersScreen()),
    ),
    GoRoute(
      path: '/coach_dashboard',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const CoachDashboardScreen()),
    ),
    GoRoute(
      path: '/admin',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const AdminDashboardScreen()),
    ),
    GoRoute(
      path: '/super_admin',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(
            state,
            SuperAdminShell(
              linkOpen: state.uri.queryParameters['open'],
              linkId: state.uri.queryParameters['id'],
            ),
          ),
    ),
    GoRoute(
      path: '/coach_player_detail',
      pageBuilder: (context, state) {
        final extra = state.extra;
        if (extra is UserModel) {
          return _buildPageWithFastFade(
            state,
            CoachPlayerDetailScreen(player: extra),
          );
        }
        // From a notification: only the uid travels in a link.
        final uid = state.uri.queryParameters['uid'] ?? '';
        if (extra == null && uid.isNotEmpty) {
          return _buildPageWithFastFade(state, PlayerDetailLinkScreen(uid: uid));
        }
        final playerName = extra as String? ?? 'Player';
        return _buildPageWithFastFade(
          state,
          CoachPlayerDetailScreen(playerName: playerName),
        );
      },
    ),
    GoRoute(
      path: '/quick-log',
      pageBuilder: (context, state) {
        // extra may be a single muscle (String) or a day's muscle list (List).
        final extra = state.extra;
        final List<String>? restricted = extra is List
            ? extra.map((e) => e.toString()).toList()
            : (extra is String ? [extra] : null);
        return _buildPageWithFastFade(
          state,
          QuickLogScreen(restrictedMuscles: restricted),
        );
      },
    ),
    GoRoute(
      path: '/exercise_details',
      pageBuilder: (context, state) {
        final exercise = state.extra as ExerciseModel;
        return _buildPageWithFastFade(
          state,
          ExerciseDetailsScreen(exercise: exercise),
        );
      },
    ),
    GoRoute(
      path: '/active-session',
      pageBuilder: (context, state) {
        if (state.extra is Map<String, dynamic>) {
          final extra = state.extra as Map<String, dynamic>;
          final routine = extra['routine'] as RoutineModel;
          final isViewOnly = extra['isViewOnly'] as bool? ?? false;
          final scheduledDay = extra['scheduledDay'] as String?;
          final source = extra['source'] as String? ?? 'self';
          final machine = extra['machine'];
          return _buildPageWithFastFade(
            state,
            ActiveSessionScreen(
              routine: routine,
              isViewOnly: isViewOnly,
              scheduledDay: scheduledDay,
              source: source,
              startMachine: machine is Map
                  ? {
                      for (final e in machine.entries)
                        if (e.key is String && e.value is String)
                          e.key as String: e.value as String,
                    }
                  : null,
            ),
          );
        } else {
          final routine = state.extra as RoutineModel;
          return _buildPageWithFastFade(
            state,
            ActiveSessionScreen(routine: routine),
          );
        }
      },
    ),
    GoRoute(
      path: '/routine_overview',
      pageBuilder: (context, state) => _buildPageWithFastFade(
        state,
        RoutineOverviewScreen(routine: state.extra as RoutineModel),
      ),
    ),
    GoRoute(
      path: '/exercise_selection',
      pageBuilder: (context, state) {
        final data = state.extra as Map<String, dynamic>;
        return _buildPageWithFastFade(
          state,
          ExerciseSelectionScreen(
            routine: data['routine'] as RoutineModel,
            exerciseIndex: data['exerciseIndex'] as int,
          ),
        );
      },
    ),
    GoRoute(
      path: '/profile',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const ProfileScreen()),
    ),
    GoRoute(
      path: '/spot_chat',
      pageBuilder: (context, state) => _buildPageWithFastFade(
        state,
        SpotChatRoute(id: state.uri.queryParameters['id'] ?? ''),
      ),
    ),
    GoRoute(
      path: '/spot_chats',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const SpotChatsScreen()),
    ),
    GoRoute(
      // Spot requests: the notification to helpers and the "X is coming"
      // one to the requester both open this with ?id=<requestId>.
      path: '/spot_request',
      pageBuilder: (context, state) => _buildPageWithFastFade(
        state,
        SpotRequestScreen(
          requestId: state.uri.queryParameters['id'] ?? '',
        ),
      ),
    ),
    GoRoute(
      // The route the coach's-note notification opens (onProgressNoteWritten
      // writes this exact string) — keep them in step.
      path: '/progress_report',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const ProgressReportScreen()),
    ),
    GoRoute(
      path: '/favorites',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const FavoritesScreen()),
    ),
    GoRoute(
      path: '/profile_settings',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const ProfileSettingsScreen()),
    ),
    GoRoute(
      path: '/payment',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const PaymentScreen()),
    ),
    GoRoute(
      path: '/members_management',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const MembersManagementScreen()),
    ),
    GoRoute(
      path: '/coach_notifications',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const CoachNotificationsView()),
    ),
    // The tour's hands-on step: the real workout screen on a practice
    // exercise; nothing is saved. Pops true to go on, false to end the tour.
    GoRoute(
      path: '/tour_practice',
      pageBuilder: (context, state) => _buildPageWithFastFade(
          state, ActiveSessionScreen(routine: tourPracticeRoutine(), practice: true)),
    ),
    GoRoute(
      path: '/buddy',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const BuddyScreen()),
    ),
    GoRoute(
      path: '/gym_machines',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const GymMachinesScreen()),
    ),
    GoRoute(
      path: '/coach_monitoring',
      pageBuilder: (context, state) {
        final player = state.extra as UserModel?;
        return _buildPageWithFastFade(
          state,
          CoachMonitoringScreen(player: player),
        );
      },
    ),
    GoRoute(
      path: '/coach_templates',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const CoachTemplatesScreen()),
    ),
    GoRoute(
      path: '/ai_tracking',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const AiTrackingScreen()),
    ),
    GoRoute(
      path: '/progress_mirror',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const MirrorHomeScreen()),
    ),
    GoRoute(
      path: '/support_chat',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const SupportChatScreen()),
    ),
    // A coach ↔ player conversation, opened from its notification.
    GoRoute(
      path: '/chat',
      pageBuilder: (context, state) => _buildPageWithFastFade(
        state,
        ChatLinkScreen(
          chatId: state.uri.queryParameters['id'] ?? '',
          name: state.uri.queryParameters['name'],
        ),
      ),
    ),
    // The user's library suggestions — also where a review's push lands.
    GoRoute(
      path: '/my_submissions',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const MySubmissionsScreen()),
    ),
    GoRoute(
      path: '/feedback',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const FeedbackScreen()),
    ),
    GoRoute(
      path: '/contact_developer',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const ContactDeveloperScreen()),
    ),
    GoRoute(
      path: '/terms_consent',
      pageBuilder: (context, state) =>
          _buildPageWithFastFade(state, const TermsConsentScreen()),
    ),
  ],
);

/// Shown by [GoRouter.errorBuilder] when a location can't be matched.
///
/// Deliberately not a bare spinner: this screen is the last line of defence
/// when routing goes wrong (an unmatched deep link, or — as happened with an
/// account that had both 2FA pending and an expired subscription — a redirect
/// loop). It auto-recovers by bouncing back into the app, but always offers a
/// sign-out button so a user can never be permanently stranded here.
class _RouterRecoveryScreen extends StatefulWidget {
  const _RouterRecoveryScreen();

  @override
  State<_RouterRecoveryScreen> createState() => _RouterRecoveryScreenState();
}

class _RouterRecoveryScreenState extends State<_RouterRecoveryScreen> {
  Timer? _bounceTimer;
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    // Delayed (not immediate) so the sign-out button below is actually
    // tappable before the app tries to route itself back out of here.
    _bounceTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) context.go(_lastGoodLocation);
    });
  }

  @override
  void dispose() {
    _bounceTimer?.cancel();
    super.dispose();
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    _bounceTimer?.cancel();
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {
      // Ignore — the goal is to get the user out, not to report failures.
    }
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: Hp.ink),
              const SizedBox(height: 28),
              Text(
                L.t('Redirecting you…', 'جارٍ إعادة توجيهك…'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Hp.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                L.t('If the screen stays like this, sign out and try again.', 'إذا بقيت الشاشة كما هي، سجّل الخروج وجرّب مرة أخرى.'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: Hp.muted,
                ),
              ),
              const SizedBox(height: 24),
              TextButton(
                onPressed: _signingOut ? null : _signOut,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFFA4D5E),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                ),
                child: Text(
                  _signingOut ? L.t('Signing out…', 'جارٍ تسجيل الخروج…') : L.t('Sign out', 'تسجيل الخروج'),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
