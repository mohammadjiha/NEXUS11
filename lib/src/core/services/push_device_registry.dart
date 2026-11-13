import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'device_id_service.dart';

/// Registration belongs to this installation, not to every phone on an account.
class PushDeviceRegistry {
  static Future<String>? _id;
  static String? _activeUid;
  static int _session = 0;

  static void startSession(String? uid) {
    _session++;
    _activeUid = uid;
  }

  static Future<String> installationId() => _id ??= () async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('push_installation_id');
    if (saved != null) return saved;
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await prefs.setString('push_installation_id', id);
    return id;
  }();

  static Future<void> _transition = Future<void>.value();

  /// Rotate the transport token before reusing this installation for another account.
  static Future<void> prepare(String uid) {
    final run = _transition.then((_) async {
      if (_activeUid != uid) return;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString('push_last_uid') != uid) {
        await FirebaseMessaging.instance.deleteToken();
        if (_activeUid == uid) await prefs.setString('push_last_uid', uid);
      }
    });
    _transition = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  static Future<void> loggedOut() {
    final run = _transition.then((_) async {
      if (_activeUid == null) await FirebaseMessaging.instance.deleteToken();
    });
    _transition = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  static Future<bool> claim(String uid) async {
    final session = _session;
    final id = await installationId();
    final device = await DeviceIdService.get();
    if (_activeUid != uid || session != _session) return false;
    final result = await _call({
      'operation': 'claim',
      'subjectUid': uid,
      'installationId': id,
      'deviceId': device,
    });
    return result is Map &&
        result['saved'] == true &&
        _activeUid == uid &&
        session == _session;
  }

  static Future<Object?> _call(Map<String, dynamic> payload) async =>
      (await FirebaseFunctions.instanceFor(
        region: 'us-central1',
      ).httpsCallable('registerPushDevice').call<dynamic>(payload)).data;

  static Future<bool> save(
    String uid,
    String token, {
    Future<Object?> Function(Map<String, dynamic>)? call,
    Future<String> Function()? deviceIdentity,
  }) async {
    final session = _session;
    if (_activeUid != uid) return false;
    final id = await installationId();
    final device = await (deviceIdentity ?? DeviceIdService.get)();
    if (_activeUid != uid || session != _session) return false;
    final result = await (call ?? _call)({
      'operation': 'register',
      'subjectUid': uid,
      'installationId': id,
      'deviceId': device,
      'token': token,
    });
    return result is Map &&
        result['saved'] == true &&
        session == _session &&
        _activeUid == uid;
  }

  static Future<void> removeCurrent(
    String uid, {
    bool endingSession = true,
    Future<Object?> Function(Map<String, dynamic>)? call,
    Future<void> Function()? deleteToken,
  }) async {
    startSession(endingSession ? null : uid);
    final session = _session;
    try {
      await (call ?? _call)({
        'operation': 'remove',
        'subjectUid': uid,
        'installationId': await installationId(),
        'endingSession': endingSession,
      }).timeout(const Duration(seconds: 8));
    } finally {
      // Invalidate transport even if the server cannot be reached during logout.
      final run = _transition.then((_) async {
        if (session == _session) {
          await (deleteToken ?? FirebaseMessaging.instance.deleteToken)();
        }
      });
      _transition = run.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {},
      );
      await run;
    }
  }
}
