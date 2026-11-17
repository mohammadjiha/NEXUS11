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
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import '../../../core/localization/app_localizations.dart';
import '../constants/app_constants.dart';
import '../router/app_router.dart';
import 'notification_links.dart';
import 'push_device_registry.dart';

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

    // Remote registration must not depend on foreground banner setup.
    // A local plugin failure previously prevented the auth/token listeners
    // from ever starting, leaving the server with no delivery address.
    _watchToken();
    _lifecycle ??= AppLifecycleListener(onResume: _onResume);

    try {
      await _initLocalPlugin().timeout(const Duration(seconds: 10));
      await _ensureAndroidChannel().timeout(const Duration(seconds: 10));
    } catch (error, stack) {
      reportSilentError(error, stack, 'push.localInitialization');
    }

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
      (user) {
        // Invalidate pending attempts before starting any asynchronous work.
        _registrationEpoch++;
        _registrationRetry?.cancel();
        _registrationRetry = null;
        _registrationAttempts = 0;
        _tokenStored = false;
        _uid = user?.uid;
        PushDeviceRegistry.startSession(_uid);
        unawaited(_tokenRefreshSub?.cancel());
        _tokenRefreshSub = null;
        if (user == null) {
          unawaited(PushDeviceRegistry.loggedOut().catchError((Object error, StackTrace stack) {
            reportSilentError(error, stack, 'push.logoutToken');
          }));
          return;
        }
        final epoch = _registrationEpoch;
        // Listen BEFORE fetching: the first token can arrive during the APNs wait.
        _tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen(
          (_) {
            if (epoch == _registrationEpoch) {
              _tokenStored = false;
              unawaited(_registerIfAllowed(user.uid));
            }
          },
          onError: (Object error, StackTrace stack) =>
              reportSilentError(error, stack, 'push.tokenRefresh'),
        );
        unawaited(_startRegistration(user.uid, epoch));
      },
      onError: (Object error, StackTrace stack) =>
          reportSilentError(error, stack, 'push.authStream'),
    );
  }

  static int _registrationEpoch = 0;
  static int _registrationAttempts = 0;
  static Timer? _registrationRetry;

  static Future<void> _startRegistration(String uid, int epoch) async {
    try {
      if (epoch != _registrationEpoch) return;
      // Claim this phone for the account first, so a new sign-in takes over
      // routing before the permission prompt is answered.
      var claimed = false;
      try {
        claimed = await PushDeviceRegistry.claim(uid);
      } catch (error, stack) {
        reportSilentError(error, stack, 'push.claim');
      }
      if (epoch != _registrationEpoch) return;
      // Ask for permission WHATEVER the claim said.
      //
      // This used to return before asking when the claim failed (server not
      // reachable, function not deployed, a retry pending). On Android that
      // cost nothing: notifications are allowed by default there. On iPhone
      // nothing is allowed until the person taps "Allow" on the system
      // prompt, so an iPhone that never got as far as the prompt could not
      // show a single notification outside the app, ever.
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (epoch != _registrationEpoch) return;
      if (!claimed) {
        _scheduleRegistrationRetry(uid);
        return;
      }
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        await _clearToken(uid);
        return;
      }
      await _registerToken(uid);
    } catch (error, stack) {
      reportSilentError(error, stack, 'push.permission');
      if (epoch == _registrationEpoch) _scheduleRegistrationRetry(uid);
    }
  }

  static void _scheduleRegistrationRetry(String uid) {
    if (_uid != uid || _tokenStored || _registrationRetry != null) return;
    const delays = [5, 15, 30, 60];
    if (_registrationAttempts >= delays.length) {
      if (_registrationAttempts == delays.length) {
        _registrationAttempts++;
        reportSilentError(
          StateError('Push registration exhausted retries without a saved token'),
          StackTrace.current,
          'push.registrationExhausted',
        );
      }
      return;
    }
    final epoch = _registrationEpoch;
    final delay = delays[_registrationAttempts++];
    _registrationRetry = Timer(Duration(seconds: delay), () {
      _registrationRetry = null;
      if (epoch == _registrationEpoch && !_tokenStored) {
        unawaited(_registerIfAllowed(uid));
      }
    });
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
  static Future<void> _tokenWork = Future<void>.value();

  static Future<void> _registerToken(String uid) {
    // Token-refresh and startup may race. Finish one registration before
    // fetching the next token so a late old response cannot replace it.
    final work = _tokenWork.then((_) => _fetchAndRegisterToken(uid));
    _tokenWork = work.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return work;
  }

  static Future<void> _fetchAndRegisterToken(String uid) async {
    if (_uid != uid) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final apns = await _awaitApnsToken();
        if (apns == null) {
          // Not fatal, and not the end of it: the resume handler tries again.
          debugPrint('NotificationService: APNs token still absent — '
              'retrying FCM token registration');
          // Said once per run, so Crashlytics shows it. An iPhone that never
          // gets an APNs token is almost always a build signed without the
          // Push Notifications capability (aps-environment), and nothing
          // else in the app would ever reveal that.
          if (!_apnsMissingReported) {
            _apnsMissingReported = true;
            reportSilentError(
              StateError('APNs device token never arrived'),
              StackTrace.current,
              'push.apnsMissing',
            );
          }
          return;
        }
      }
      await PushDeviceRegistry.prepare(uid);
      if (_uid != uid) return;
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) {
        debugPrint('NotificationService: getToken() returned nothing');
        return;
      }
      await _writeToken(uid, token);
    } catch (error, stack) {
      reportSilentError(error, stack, 'push.registerToken');
    } finally {
      _scheduleRegistrationRetry(uid);
    }
  }

  /// Polls for the APNs device token, up to ~5s.
  ///
  /// Ten tries at 500ms. The token normally lands well inside the first
  /// second; the budget is for a cold start on a slow network. Returning null
  /// schedules a bounded retry; resuming the app starts a fresh retry budget.
  static bool _apnsMissingReported = false;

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

  /// Register through the server-owned session route. A successful response
  /// belongs to this account/session only; late responses are ignored.
  static Future<void> _writeToken(String uid, String? token) async {
    if (token == null || token.isEmpty || _uid != uid) return;
    try {
      final saved = await PushDeviceRegistry.save(uid, token);
      if (!saved) return;
      if (_uid != uid) return;
      _tokenStored = true;
      _registrationRetry?.cancel();
      _registrationRetry = null;
      _registrationAttempts = 0;
    } catch (error, stack) {
      reportSilentError(error, stack, 'push.saveToken');
      _scheduleRegistrationRetry(uid);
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
    _registrationRetry?.cancel();
    _registrationRetry = null;
    _registrationAttempts = 0;
    unawaited(_registerIfAllowed(uid));
  }

  /// [_registerToken], but only once the player has allowed notifications —
  /// coming back from the phone's settings is the usual way that happens.
  static Future<void> _registerIfAllowed(String uid) async {
    try {
      if (!await PushDeviceRegistry.claim(uid)) {
        _scheduleRegistrationRetry(uid);
        return;
      }
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      if (s.authorizationStatus == AuthorizationStatus.denied) {
        await _clearToken(uid);
        return;
      }
      if (_uid != uid) return;
      await _registerToken(uid);
    } catch (error, stack) {
      reportSilentError(error, stack, 'push.resume');
      _scheduleRegistrationRetry(uid);
    }
  }

  static Future<void> _clearToken(String uid) async {
    try {
      await PushDeviceRegistry.removeCurrent(uid, endingSession: false);
    } catch (error, stack) {
      reportSilentError(error, stack, 'push.removeCurrent');
    }
  }

  /// Whether notifications can reach this phone from outside the app.
  static Future<bool> pushAllowed() async {
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      return s.authorizationStatus == AuthorizationStatus.authorized ||
          s.authorizationStatus == AuthorizationStatus.provisional;
    } catch (caught) {
      logIgnoredError(caught, 'core.notification_service');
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
    if (uid != null) {
      PushDeviceRegistry.startSession(uid);
      await _registerToken(uid);
    }
  }

  /// Shows a local notification banner from app code (no FCM involved) —
  /// used by the AI Tracking daily analysis to surface alerts. [route] must be
  /// pass [isAllowedLink]; tapping the banner navigates there.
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
        String? route = p, notifId, type, title, body;
        if (p.startsWith('{')) {
          try {
            final m = jsonDecode(p) as Map<String, dynamic>;
            if (m['recipientUid'] != null && m['recipientUid'] != FirebaseAuth.instance.currentUser?.uid) {
              return;
            }
            route = m['route'] as String?;
            notifId = m['notifId'] as String?;
            type = m['type'] as String?;
            title = m['title'] as String?;
            body = m['body'] as String?;
          } catch (e, s) {
            reportSilentError(e, s, 'notification_service.initLocalPlugin');
          }
        }
        unawaited(openTapped(
          route: route,
          notifId: notifId,
          type: type,
          title: title,
          body: body,
        ));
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
    if (message.data['recipientUid'] != null &&
        message.data['recipientUid'] != FirebaseAuth.instance.currentUser?.uid) {
      return;
    }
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
        if (message.data['recipientUid'] is String) 'recipientUid': message.data['recipientUid'],
        if (message.data['notifId'] is String) 'notifId': message.data['notifId'],
        if (message.data['type'] is String) 'type': message.data['type'],
        'title': ?notif.title,
        'body': ?notif.body,
      }),
    );
  }

  /// A push tapped in the shade (background or cold start).
  static void _routeFromMessage(RemoteMessage message) {
    if (message.data['recipientUid'] != null &&
        message.data['recipientUid'] != FirebaseAuth.instance.currentUser?.uid) {
      return;
    }
    final id = message.data['notifId'];
    final type = message.data['type'];
    unawaited(openTapped(
      route: message.data['route'] as String?,
      notifId: id is String ? id : null,
      type: type is String ? type : null,
      title: message.notification?.title,
      body: message.notification?.body,
      // The ids the server copies into the push (chatId, postId, playerId),
      // for when the notification document cannot be read.
      extra: Map<String, dynamic>.from(message.data),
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
  /// "it had no destination" from "its destination is over". `title` and
  /// `body` are the message, for showing it when there is nowhere to go.
  ///
  /// The notification document is READ before it is deleted: a push carries
  /// only its type and stored route, while the document has the ids that say
  /// exactly where it belongs — the chat, the post, the player
  /// (notificationLink in notification_links.dart).
  static Future<({String? target, bool ended, String? title, String? body})>
      resolveTapped({
    String? route,
    String? notifId,
    String? type,
    String? title,
    String? body,
    Map<String, dynamic>? extra,
  }) async {
    // Tapped with the app closed, this runs while the signed-in session is
    // still being restored; without the wait the document below cannot be
    // read and a chat would open as a bare message.
    var user = FirebaseAuth.instance.currentUser;
    user ??= await FirebaseAuth.instance
        .authStateChanges()
        .firstWhere((u) => u != null)
        .timeout(const Duration(seconds: 5), onTimeout: () => null);
    final uid = user?.uid;
    if (extra?['recipientUid'] != null && extra!['recipientUid'] != uid) {
      return (target: null, ended: true, title: null, body: null);
    }
    var n = <String, dynamic>{
      'route': route ?? '',
      'type': type ?? '',
      ...?extra,
    };
    final id = notifId ?? '';
    if (uid != null && RegExp(r'^[A-Za-z0-9_-]{1,200}$').hasMatch(id)) {
      final ref = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('notifications')
          .doc(id);
      try {
        final snap = await ref.get().timeout(const Duration(seconds: 4));
        final d = snap.data();
        if (d != null) n = {...n, ...d};
      } catch (caught) {
        logIgnoredError(caught, 'core.notification_service');
        // Offline or already gone: the push's own type and route still work.
      }
      unawaited(ref.delete().then((_) {}, onError: (_) {}));
    }
    final t = n['title'] is String ? n['title'] as String : title;
    final b = n['body'] is String ? n['body'] as String : body;
    final link = notificationLink(n, myUid: uid, notifId: notifId);
    if (link == null) return (target: null, ended: false, title: t, body: b);
    try {
      final open = await _stillOpen(link, uid);
      return (target: open, ended: open == null, title: t, body: b);
    } catch (caught) {
      logIgnoredError(caught, 'core.notification_service');
      return (target: link, ended: false, title: t, body: b);
    }
  }

  static Future<void> openTapped({
    String? route,
    String? notifId,
    String? type,
    String? title,
    String? body,
    Map<String, dynamic>? extra,
  }) async {
    final r = await resolveTapped(
      route: route,
      notifId: notifId,
      type: type,
      title: title,
      body: body,
      extra: extra,
    );
    if (r.target != null) {
      openLink(r.target!);
    } else if (r.ended) {
      appRouter.go('/dashboard');
      Future.delayed(const Duration(milliseconds: 600), () => endedNote(null));
    } else {
      // A message with no destination — a broadcast, a note from the club.
      // Opening the app on the home screen and leaving it there read as
      // "nothing happened"; show the message that was tapped.
      appRouter.go('/dashboard');
      Future.delayed(
        const Duration(milliseconds: 600),
        () => showMessage(null, r.title, r.body),
      );
    }
  }

  /// Follows [link] the way a notification should: a home screen replaces
  /// the stack; anything else — a chat, a player, a post's comments — opens
  /// ON TOP of where the person is, so Back returns there.
  static void openLink(String link) {
    if (isHomeLink(link)) {
      appRouter.go(link);
      return;
    }
    final here = appRouter.routerDelegate.currentConfiguration.uri.path;
    // Launched from the shade, the app may still be on the splash or a
    // sign-in screen; put home underneath first so Back has somewhere to go.
    // /dashboard is redirected to the right home for staff by the router.
    if (here.isEmpty ||
        const {'/', '/splash', '/onboarding', '/login'}.contains(here)) {
      appRouter.go('/dashboard');
    }
    appRouter.push(link);
  }

  /// A tapped notification that has nowhere to go: its whole text.
  static void showMessage(BuildContext? context, String? title, String? body) {
    final text = (body ?? '').trim();
    if (text.isEmpty) return;
    final ctx = context ?? appRouter.routerDelegate.navigatorKey.currentContext;
    if (ctx == null) return;
    showDialog<void>(
      context: ctx,
      builder: (c) => AlertDialog(
        title: (title ?? '').trim().isEmpty ? null : Text(title!.trim()),
        content: SingleChildScrollView(child: Text(text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(L.t('OK', 'تمام')),
          ),
        ],
      ),
    );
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

  // ── Link allowlist ─────────────────────────────────────────────────────────
  //
  // Which links a notification may follow lives in notification_links.dart
  // (isAllowedLink), next to the code that decides them — one list, used by
  // the push, the foreground banner and the in-app list alike.
  //
  // Security rationale (pentest finding N-03): if the FCM server key or a
  // Cloud Function is compromised, an attacker could craft a message with an
  // arbitrary route.  GoRouter's own redirect logic still blocks unauthorised
  // screens, but this allowlist adds defence-in-depth before GoRouter runs.
  static bool _isAllowed(String raw) => isAllowedLink(raw);

  /// Extracts the GoRouter path from `message.data['route']`, validates it
  /// with [isAllowedLink], and falls back to `/dashboard` for any unknown or
  /// absent value. Where a tap really goes is decided later, from the whole
  /// notification — see [resolveTapped].
  static String _extractRoute(RemoteMessage message) {
    final raw = message.data['route'];
    if (raw is String && _isAllowed(raw)) return raw;
    return '/dashboard'; // safe default for unknown / injected routes
  }
}
