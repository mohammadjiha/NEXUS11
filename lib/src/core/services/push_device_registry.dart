import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    final id = List.generate(16, (_) => random.nextInt(256)
        .toRadixString(16).padLeft(2, '0')).join();
    await prefs.setString('push_installation_id', id);
    return id;
  }();

  static Future<bool> save(String uid, String token, {FirebaseFirestore? firestore}) async {
    final db = firestore ?? FirebaseFirestore.instance;
    final session = _session;
    if (_activeUid != uid) return false;
    final id = await installationId();
    final user = db.collection('users').doc(uid);
    final saved = await db.runTransaction<bool>((tx) async {
      final profile = await tx.get(user);
      if (!profile.exists || session != _session || _activeUid != uid) return false;
      tx.set(user.collection('pushDevices').doc(id), {
        'token': token,
        'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios'
            : defaultTargetPlatform == TargetPlatform.android ? 'android' : 'other',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      // Compatibility with old senders/admin reachability indicators.
      tx.update(user, {
        'fcmToken': token,
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
      });
      return true;
    });
    return saved && session == _session && _activeUid == uid;
  }

  static Future<void> removeCurrent(String uid, {bool endingSession = true, FirebaseFirestore? firestore}) async {
    final db = firestore ?? FirebaseFirestore.instance;
    startSession(endingSession ? null : uid);
    final id = await installationId();
    final user = db.collection('users').doc(uid);
    final device = user.collection('pushDevices').doc(id);
    final others = await user.collection('pushDevices')
        .where(FieldPath.documentId, isNotEqualTo: id).limit(1).get();
    final fallbackRef = others.docs.isEmpty ? null : others.docs.first.reference;
    await db.runTransaction((tx) async {
      final profile = await tx.get(user);
      final registration = await tx.get(device);
      final fallback = fallbackRef == null ? null : await tx.get(fallbackRef);
      final fallbackToken = fallback?.data()?['token'];
      final token = registration.data()?['token'];
      tx.delete(device);
      // Never remove a legacy token that belongs to another installation.
      if (profile.exists && token != null && profile.data()?['fcmToken'] == token) {
        tx.update(user, {
          'fcmToken': fallbackToken is String && fallbackToken.isNotEmpty
              ? fallbackToken : FieldValue.delete(),
          'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }
}
