// lib/src/core/services/notification_service.dart
//
// FCM push-notification handler for Nexus.
//
// Responsibilities
// ─────────────────
// 1. Register a background handler so FCM can wake the app.
// 2. Show a local notification banner when a push arrives while the app is
//    in the foreground (FCM itself does NOT show a banner in this case).
// 3. Route the user to the correct screen when they tap a notification —
//    whether the app was in foreground, background, or terminated.
//
// Deep-link convention
// ────────────────────
// Every FCM message sent by the Nexus backend (Cloud Functions) must include
// a `data` payload with a `route` key that holds a valid GoRouter path, e.g.:
//
//   data: { "route": "/dashboard", "type": "feedback" }
//
// Usage
// ─────
// Call once in main() AFTER Firebase.initializeApp():
//
//   await NotificationService.init();

import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
// AppLifecycleListener lives in widgets; ScaffoldMessenger in material.
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import '../../../core/localization/app_localizations.dart';
import '../constants/app_constants.dart';
import '../router/app_router.dart';

// ── Background handler (must be top-level / @pragma) ─────────────────────────
//
// Executed in an isolate when a data-only FCM message arrives while the app is
// in the background.  Firebase SDK is available here but Flutter plugins
// (navigation, Riverpod, etc.) are NOT — keep it minimal.

@pragma('vm:entry-point')
Future<void> _onBackgroundMessage(RemoteMessage message) async {
  // Nothing extra needed: the FCM SDK automatically shows the notification
  // banner from the RemoteMessage.notification payload on Android/iOS.
}

// ── Notification channel constants ───────────────────────────────────────────

const _kChannelId = 'nexus_push_channel';
const _kChannelName = 'Nexus Notifications';
const _kChannelDesc = 'Coach feedback, reminders, and workout updates';

// ── Service ───────────────────────────────────────────────────────────────────

class NotificationService {
  NotificationService._();

  static final _local = FlutterLocalNotificationsPlugin();

  /// Initialise FCM listeners and the local-notification plugin.
  ///
  /// Must be called once in main() after [Firebase.initializeApp].
  static Future<void> init() async {
    // Background handler — registered before any stream listen.
    FirebaseMessaging.onBackgroundMessage(_onBackgroundMessage);

    // Local notification plugin — used to show banners in the foreground.
    await _initLocalPlugin();

    // Android notification channel (no-op on iOS).
    await _ensureAndroidChannel();

    // ── FCM foreground ────────────────────────────────────────────────────────
    // When the app is open and a push arrives the FCM SDK does NOT display a
    // banner — we show one ourselves via flutter_local_notifications.
    FirebaseMessaging.onMessage.listen(_onForegroundMessage,
      onError: (Object error) {
            debugPrint('NotificationService: onMessage stream failed: $error');
        },
    );

    // ── Background → app open via notification tap ────────────────────────────
    FirebaseMessaging.onMessageOpenedApp.listen(_routeFromMessage,
      onError: (Object error) {
            debugPrint('NotificationService: onMessageOpenedApp stream failed: $error');
        },
    );

    // ── Keep the device token alive ───────────────────────────────────────────
    _watchToken();

    // Retry the token on the way back from the background, but only while
    // there still isn't one. See [_onResume].
    _lifecycle ??= AppLifecycleListener(onResume: _onResume);

    // ── Terminated → app launched via notification tap ────────────────────────
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) {
      // Small delay so GoRouter has time to finish bootstrapping.
      Future.delayed(AppDurations.coldStartRouteDelay, () {
        _routeFromMessage(initial);
      });
    }
  }

  // ── Device token ────────────────────────────────────────────────────────────

  static StreamSubscription<String>? _tokenRefreshSub;
  static StreamSubscription<User?>? _authSub;

  /// Keeps `users/{uid}.fcmToken` pointing at a token that still works.
  ///
  /// WHY THIS EXISTS — this is what stopped pushes arriving
  /// ──────────────────────────────────────────────────────
  /// The token used to be written in exactly one place: auth_repository's
  /// sign-in path. That is the one moment it is LEAST needed and the only
  /// moment it was ever done.
  ///
  /// FCM tokens are not permanent. They rotate when the app is reinstalled,
  /// when app data is cleared, when the device is restored from a backup, and
  /// on Google's own schedule. A player signs in once and then stays signed in
  /// for months — so the token in Firestore went stale and nothing ever
  /// replaced it. The Cloud Function kept sending to a dead address, the send
  /// kept "succeeding" as far as anyone could see, and the phone stayed quiet.
  ///
  /// So: re-register on EVERY launch, and again the instant FCM rotates it.
  static void _watchToken() {
    _authSub?.cancel();
    _authSub = FirebaseAuth.instance.authStateChanges().listen(
      (user) async {
        await _tokenRefreshSub?.cancel();
        _tokenRefreshSub = null;

        // Reset both, on sign-out AND on a change of account. Without this,
        // a session that had stored a token would leave `_tokenStored` true
        // for whoever signed in next — and their resume retry, the thing that
        // rescues a failed registration, would be skipped. `_uid` has to go
        // too, or a resume after sign-out writes a token onto the previous
        // account's document.
        _tokenStored = false;
        _uid = null;

        if (user == null) return;

        // Set BEFORE the permission check, not after it. It used to be set
        // only once permission was granted, so a player who had said no left
        // `_uid` null — and when they later switched notifications on in the
        // phone's settings and came back, [_onResume] found no uid and did
        // nothing. Their phone stayed unreachable until a full relaunch, and
        // every push to them was skipped as "no token".
        _uid = user.uid;

        // On iOS this is what actually surfaces the OS permission sheet; on
        // Android 13+ it surfaces POST_NOTIFICATIONS. Without a grant the
        // token still exists but nothing is ever displayed, which is
        // indistinguishable from "the backend never sent it".
        final settings =
            await FirebaseMessaging.instance.requestPermission();
        if (settings.authorizationStatus == AuthorizationStatus.denied) {
          debugPrint('NotificationService: notifications denied by the user');
          // A token stored while they were still allowed would make the
          // server report "sent" for pushes the phone will never show. Clear
          // it, so the super admin sees the account as not reachable — which
          // is the truth — and the player sees the banner to turn them on.
          await _clearToken(user.uid);
          return;
        }

        await _registerToken(user.uid);

        // Rotation, mid-session. Without this the app would still be one
        // relaunch behind every time Google reissued a token.
        _tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen(
          (t) => _writeToken(user.uid, t),
          onError: (Object e) =>
              debugPrint('NotificationService: onTokenRefresh failed: $e'),
        );
      },
      onError: (Object e) =>
          debugPrint('NotificationService: auth stream failed: $e'),
    );
  }

  /// The signed-in uid, held so the resume retry below knows who to write for.
  static String? _uid;

  /// Fetches the FCM token and stores it — waiting for APNs first on iOS.
  ///
  /// WHY THE WAIT — this is what left 46 signed-in accounts unreachable
  /// ─────────────────────────────────────────────────────────────────
  /// This used to be one line: `getToken()` straight into `_writeToken`.
  ///
  /// On iOS, FCM cannot mint a token until Apple has handed the app its APNs
  /// device token, and that takes a network round trip after launch.
  /// `getToken()` called before it lands either returns null or throws
  /// `apns-token-not-set`. `authStateChanges()` fires almost immediately at
  /// launch with the restored user — so the call was being made, reliably, at
  /// the one moment it could not succeed.
  ///
  /// Nothing then reported it. `_writeToken` returns silently on null, and a
  /// throw inside a `listen` callback is not caught by the stream's `onError`.
  /// `onTokenRefresh` only fires on ROTATION, never on a lost first fetch, so
  /// the failure was permanent: every relaunch re-ran the same race.
  ///
  /// A count bore this out — 6 tokens across 269 accounts, 46 of them signed
  /// in. The six were the ones whose APNs token happened to be cached from an
  /// earlier run.
  ///
  /// Android never needed any of this: `getToken()` there does not involve
  /// APNs and returns straight away. Hence the platform guard — an Android
  /// build must not pay for an iOS wait.
  static Future<void> _registerToken(String uid) async {
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final apns = await _awaitApnsToken();
        if (apns == null) {
          // Not fatal, and not the end of it: the resume handler tries again.
          debugPrint('NotificationService: APNs token still absent — '
              'deferring FCM token until resume');
          return;
        }
      }
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) {
        debugPrint('NotificationService: getToken() returned nothing');
        return;
      }
      await _writeToken(uid, token);
    } catch (e) {
      // Was previously an unhandled throw inside a stream callback.
      debugPrint('NotificationService: token registration failed — $e');
    }
  }

  /// Polls for the APNs device token, up to ~5s.
  ///
  /// Ten tries at 500ms. The token normally lands well inside the first
  /// second; the budget is for a cold start on a slow network. Returning null
  /// is a deferral, not a failure — [_ResumeRetry] picks it up.
  static Future<String?> _awaitApnsToken() async {
    for (var i = 0; i < 10; i++) {
      final t = await FirebaseMessaging.instance.getAPNSToken();
      if (t != null && t.isNotEmpty) return t;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return null;
  }

  /// True once a token has actually reached Firestore this session.
  ///
  /// This is what keeps the resume retry from costing anything: the common
  /// case is that registration succeeded at launch, and then every resume for
  /// the rest of the session returns on this flag without a read or a write.
  static bool _tokenStored = false;

  /// WHY `update` AND NOT `set(merge: true)`
  /// ───────────────────────────────────────
  /// merge-set CREATES the document when it is missing, and that matters
  /// because this runs for whoever is signed in — including a uid that owns no
  /// user document at all.
  ///
  /// That happens on a real path, not a hypothetical one. Password recovery
  /// proves the phone number by calling `signInWithCredential` with the SMS
  /// credential (forgot_phone_screen.dart), which signs the app in as the Auth
  /// account that OWNS that number. For a phone-only account there is no
  /// `users/{uid}` doc, and merge-set then did two harmful things at once:
  ///
  ///   • Firestore applies a write to the local cache before the server
  ///     answers, so `watchUser` immediately received a phantom document
  ///     holding nothing but these two fields — no `uid` — and
  ///     `UserModel.fromMap` threw on the cast. That is the
  ///     "type 'Null' is not a subtype of type 'String'" in the logs, twice,
  ///     seconds after an OTP.
  ///   • Where the number IS linked to a real member's account, the write
  ///     succeeds (`fcmToken` is in selfEditableFields), so recovering a
  ///     password would repoint that member's push notifications at the phone
  ///     of whoever ran the recovery. On a shared family number that is a
  ///     different person.
  ///
  /// `update` cannot create. On a missing document it throws `not-found`,
  /// which the catch below logs and drops — exactly the right outcome: an
  /// account with no profile has nothing to notify.
  static Future<void> _writeToken(String uid, String? token) async {
    if (token == null || token.isEmpty) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).update({
        'fcmToken': token,
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
      });
      _tokenStored = true;
    } catch (e) {
      debugPrint('NotificationService: could not save FCM token: $e');
    }
  }

  // ── Resume retry ────────────────────────────────────────────────────────────

  static AppLifecycleListener? _lifecycle;

  /// Second chance at the token, when the app comes back to the foreground.
  ///
  /// The launch attempt can legitimately miss — a cold start with no network
  /// gets no APNs token inside the five-second budget. Without this, that one
  /// miss was permanent: nothing else ever tried, and the account stayed
  /// unreachable until the app was reinstalled.
  ///
  /// Guarded on [_tokenStored], so once a token is in, resuming costs nothing.
  static void _onResume() {
    if (_tokenStored) return;
    final uid = _uid;
    if (uid == null) return;
    unawaited(_registerIfAllowed(uid));
  }

  /// [_registerToken], but only once the player has allowed notifications —
  /// coming back from the phone's settings is the usual way that happens.
  static Future<void> _registerIfAllowed(String uid) async {
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      if (s.authorizationStatus == AuthorizationStatus.denied) return;
      await _registerToken(uid);
    } catch (e) {
      debugPrint('NotificationService: resume check failed — $e');
    }
  }

  static Future<void> _clearToken(String uid) async {
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).update({
        'fcmToken': FieldValue.delete(),
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('NotificationService: could not clear FCM token: $e');
    }
  }

  /// Whether notifications can reach this phone from outside the app.
  static Future<bool> pushAllowed() async {
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      return s.authorizationStatus == AuthorizationStatus.authorized ||
          s.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      // Unknown is not "off": no banner on a guess.
      return true;
    }
  }

  /// Asks for notifications. The OS only shows its own prompt the first
  /// time; after a "no" the only way back is the phone's settings, so those
  /// are opened instead. The token is registered when the app resumes.
  static Future<void> enablePush() async {
    final s = await FirebaseMessaging.instance.requestPermission();
    if (s.authorizationStatus == AuthorizationStatus.denied) {
      await openAppSettings();
      return;
    }
    final uid = _uid;
    if (uid != null) await _registerToken(uid);
  }

  /// Shows a local notification banner from app code (no FCM involved) —
  /// used by the AI Tracking daily analysis to surface alerts. [route] must be
  /// in [_kAllowedRoutes]; tapping the banner navigates there.
  static Future<void> showLocal({
    required String title,
    required String body,
    String? route,
  }) async {
    await _local.show(
      id: DateTime.now().millisecondsSinceEpoch.remainder(1 << 31),
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _kChannelId,
          _kChannelName,
          channelDescription: _kChannelDesc,
          importance: Importance.high,
          priority: Priority.high,
          icon: '@drawable/ic_stat_nexus',
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: (route != null && _isAllowed(route))
          ? route
          : null,
    );
  }

  // ── Private helpers ─────────────────────────────────────────────────────────

  static Future<void> _initLocalPlugin() async {
    const android = AndroidInitializationSettings('@drawable/ic_stat_nexus');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false, // requested separately at sign-in
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _local.initialize(
      settings: const InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: (response) {
        // User tapped the local banner shown while the app was in foreground.
        // Payload is {"route","notifId"} JSON; older/local banners carry the
        // bare route.
        final p = response.payload ?? '';
        if (p.isEmpty) return;
        String? route = p, notifId;
        if (p.startsWith('{')) {
          try {
            final m = jsonDecode(p) as Map<String, dynamic>;
            route = m['route'] as String?;
            notifId = m['notifId'] as String?;
          } catch (_) {}
        }
        unawaited(openTapped(route: route, notifId: notifId));
      },
    );
  }

  static Future<void> _ensureAndroidChannel() async {
    await _local
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            _kChannelId,
            _kChannelName,
            description: _kChannelDesc,
            importance: Importance.high,
          ),
        );
  }

  /// Called when an FCM message arrives while the app is in the foreground.
  static Future<void> _onForegroundMessage(RemoteMessage message) async {
    final notif = message.notification;
    if (notif == null) return; // data-only message — nothing to display

    final route = _extractRoute(message);

    await _local.show(
      // Unique ID: hash the message ID so collisions are unlikely.
      id: message.messageId.hashCode,
      title: notif.title,
      body: notif.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _kChannelId,
          _kChannelName,
          channelDescription: _kChannelDesc,
          importance: Importance.high,
          priority: Priority.high,
          icon: '@drawable/ic_stat_nexus',
          styleInformation: notif.body != null
              ? BigTextStyleInformation(notif.body!)
              : null,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      // Payload carries the route (and which notification it is) so a tap
      // can open it and clear it from the list.
      payload: jsonEncode({
        'route': route,
        if (message.data['notifId'] is String) 'notifId': message.data['notifId'],
      }),
    );
  }

  /// A push tapped in the shade (background or cold start).
  static void _routeFromMessage(RemoteMessage message) {
    final id = message.data['notifId'];
    unawaited(openTapped(
      route: message.data['route'] as String?,
      notifId: id is String ? id : null,
    ));
  }

  // ── Opening a tapped notification ──────────────────────────────────────────
  //
  // One behaviour for every way a notification is tapped — the in-app list,
  // a push in the shade, the banner shown while the app is open:
  //   1. It leaves the list: tapped means handled (the doc is deleted).
  //   2. If what it points at has ENDED — a spot request that expired, was
  //      taken by someone else or was cancelled; a finished spot you already
  //      rated — nothing opens, and a short note says so.
  //   3. Otherwise it opens there.

  /// Clears the notification and works out where it should lead.
  /// `target` is null when there is nowhere to go; `ended` tells apart
  /// "it had no destination" from "its destination is over".
  static Future<({String? target, bool ended})> resolveTapped({
    String? route,
    String? notifId,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && notifId != null && notifId.isNotEmpty) {
      unawaited(FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('notifications')
          .doc(notifId)
          .delete()
          .then((_) {}, onError: (_) {}));
    }
    final raw = route ?? '';
    if (raw.isEmpty || !_isAllowed(raw)) return (target: null, ended: false);
    try {
      final t = await _stillOpen(raw, uid);
      return (target: t, ended: t == null);
    } catch (_) {
      // Could not check (offline…) — open it; the screen shows its own state.
      return (target: raw, ended: false);
    }
  }

  /// From a push / banner: resolve, then go — or say it has ended.
  static Future<void> openTapped({String? route, String? notifId}) async {
    final r = await resolveTapped(route: route, notifId: notifId);
    if (r.target != null) {
      appRouter.go(r.target!);
    } else if (r.ended) {
      appRouter.go('/dashboard');
      Future.delayed(const Duration(milliseconds: 600), () => endedNote(null));
    } else {
      appRouter.go('/dashboard'); // no destination — the old fallback
    }
  }

  /// "This has ended" — shown where the user is.
  static void endedNote(BuildContext? context) {
    final ctx = context ?? appRouter.routerDelegate.navigatorKey.currentContext;
    if (ctx == null) return;
    final m = ScaffoldMessenger.maybeOf(ctx);
    m?.clearSnackBars();
    m?.showSnackBar(SnackBar(
      content: Text(L.t('This has ended — nothing to open.', 'هاد خلص وما عاد إله صفحة.')),
    ));
  }

  /// The destination if it is still live, the chat if a request became one,
  /// or null if it is over. Only spot links can end; every other screen
  /// shows its own current state, so those open as they are.
  static Future<String?> _stillOpen(String raw, String? uid) async {
    final u = Uri.parse(raw);
    final id = u.queryParameters['id'] ?? '';
    if (id.isEmpty || !(u.path == '/spot_request' || u.path == '/spot_chat')) {
      return raw;
    }
    final s = await FirebaseFirestore.instance.collection('spotRequests').doc(id).get();
    final d = s.data();
    if (d == null) return null;
    final status = (d['status'] ?? '').toString();
    final iAsked = uid != null && d['requesterUid'] == uid;
    final iHelp = uid != null && d['acceptedBy'] == uid;
    if (u.path == '/spot_request') {
      final exp = (d['expiresAt'] as Timestamp?)?.toDate();
      if (status == 'open' && (exp == null || exp.isAfter(DateTime.now()))) return raw;
      // It became a chat I am in, still running.
      if (status == 'accepted' && (iAsked || iHelp)) return '/spot_chat?id=$id';
      return null;
    }
    // /spot_chat
    if (!iAsked && !iHelp) return null;
    if (status == 'accepted') return raw;
    if (status == 'done') {
      // Finished: only worth opening while my rating is still to give.
      final mine = iAsked ? d['ratingForHelper'] : d['ratingForRequester'];
      return mine == null ? raw : null;
    }
    return null;
  }

  // ── Route allowlist ────────────────────────────────────────────────────────
  //
  // Only FCM messages whose `data.route` matches a value in this set may
  // trigger in-app navigation.  Any unknown value falls back to /dashboard.
  //
  // Security rationale (pentest finding N-03): if the FCM server key or a
  // Cloud Function is compromised, an attacker could craft a message with an
  // arbitrary route.  GoRouter's own redirect logic still blocks unauthorised
  // screens, but this allowlist adds defence-in-depth before GoRouter runs.
  static const _kAllowedRoutes = <String>{
    '/dashboard',
    '/coach_dashboard',
    '/profile',
    '/quick-log',
    '/active-session',
    '/exercise_selection',
    '/coach_notifications',
    '/coach_monitoring',
    '/community',
    '/ai_tracking',
    // The meal-delivery prompt (onMealDelivered) routes here. It was missing,
    // so tapping "did your order arrive?" opened /dashboard instead of the
    // two buttons it was asking the player to press — checked against the
    // router when it was built, never against this list.
    '/my_meal_orders',
    // A kitchen's new-order push (onMealOrderCreated). /dashboard would also
    // reach it, via the router's vendor redirect, but only by accident.
    '/vendor',
    // A super-admin reply in the live support chat (onSupportMessageCreated).
    '/support_chat',
    // A super admin's decision on a suggested exercise or food
    // (reviewLibrarySubmission).
    '/my_submissions',
    // Spotter: the request (accept) and its live chat. These carry ?id=…,
    // which _isAllowed checks separately — the path alone is allowlisted.
    '/spot_request',
    '/spot_chat',
    '/spot_chats',
  };

  /// Allowlisted path, plus — for the spotter routes only — a single `id`
  /// query parameter of plain id characters. Anything else is refused.
  static bool _isAllowed(String raw) {
    if (_kAllowedRoutes.contains(raw)) return true;
    final u = Uri.tryParse(raw);
    if (u == null || !_kAllowedRoutes.contains(u.path)) return false;
    if (!const {'/spot_request', '/spot_chat'}.contains(u.path)) return false;
    final q = u.queryParameters;
    return q.length == 1 &&
        RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(q['id'] ?? '');
  }

  /// Extracts the GoRouter path from `message.data['route']`, validates it
  /// against [_kAllowedRoutes], and falls back to `/dashboard` for any unknown
  /// or absent value.
  static String _extractRoute(RemoteMessage message) {
    final raw = message.data['route'];
    if (raw is String && _isAllowed(raw)) return raw;
    return '/dashboard'; // safe default for unknown / injected routes
  }
}
