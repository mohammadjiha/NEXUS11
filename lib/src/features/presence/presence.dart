import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/data/auth_repository.dart';

/// Real "online now": the person has the app OPEN, in the foreground, right
/// now.
///
/// The chat header used to print «متصل الآن» with a green dot for everyone,
/// always — it was a literal `online: true`. The home coach card was closer
/// but still wrong: «signed in within the last two hours» is not «has the app
/// open».
///
/// How it works:
///   * `presence/{uid}` holds `{online, lastSeen, gymId}`, written only by its
///     owner (see firestore.rules).
///   * [presenceTrackerProvider] writes `online: true` when the app comes to
///     the foreground, refreshes `lastSeen` every [heartbeat] while it stays
///     there, and writes `online: false` the moment it goes to the background.
///   * Firestore has no onDisconnect, so a phone that dies, loses signal or is
///     force-killed before the «background» write lands would stay «online»
///     forever. The heartbeat covers that: a reader trusts `online: true` only
///     while `lastSeen` is younger than [staleAfter], and re-checks that on a
///     timer, so a dead session turns red on its own within a couple minutes.
class Presence {
  Presence._();

  static const heartbeat = Duration(seconds: 60);

  /// Two missed heartbeats and a little slack for clock skew between the
  /// reader's phone and the server timestamp.
  static const staleAfter = Duration(seconds: 150);

  static CollectionReference<Map<String, dynamic>> get _col =>
      FirebaseFirestore.instance.collection('presence');

  /// Whether a presence document means «online now».
  @visibleForTesting
  static bool isOnline(Map<String, dynamic>? data, DateTime now) {
    if (data == null || data['online'] != true) return false;
    final ts = data['lastSeen'];
    // A pending serverTimestamp reads as null on the writer's own device for
    // a moment; that only ever happens for a write that just happened.
    if (ts == null) return true;
    if (ts is! Timestamp) return false;
    return now.difference(ts.toDate()) <= staleAfter;
  }
}

/// Keeps the signed-in user's own `presence/{uid}` document up to date with
/// the app's lifecycle. Watched once from the app root.
final presenceTrackerProvider = Provider<void>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  final gymId = ref.watch(
    currentUserModelProvider.select((u) => u.asData?.value?.gymId?.trim()),
  );
  if (uid == null || gymId == null || gymId.isEmpty) return;

  final tracker = _PresenceTracker(uid, gymId);
  ref.onDispose(tracker.dispose);
  tracker.start();
});

class _PresenceTracker with WidgetsBindingObserver {
  _PresenceTracker(this.uid, this.gymId);

  final String uid;
  final String gymId;
  Timer? _beat;
  bool _disposed = false;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) {
      _goOnline();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _goOnline();
      // `inactive` is a call coming in, Control Centre pulled down, the app
      // switcher opening: the app is still on screen, so it stays online.
      case AppLifecycleState.inactive:
        break;
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _goOffline();
    }
  }

  void _goOnline() {
    _beat?.cancel();
    _write(true);
    _beat = Timer.periodic(Presence.heartbeat, (_) => _write(true));
  }

  void _goOffline() {
    _beat?.cancel();
    _beat = null;
    _write(false);
  }

  Future<void> _write(bool online) async {
    if (_disposed && online) return;
    try {
      await Presence._col.doc(uid).set({
        'online': online,
        'lastSeen': FieldValue.serverTimestamp(),
        'gymId': gymId,
      });
    } catch (e) {
      // Best effort: a reader falls back to «offline» once lastSeen goes
      // stale, so a failed write can never leave someone green for good.
      debugPrint('presence: write failed — $e');
    }
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Signing out (or switching gym): the last write still goes out while
    // the auth token is valid; if it doesn't, staleness covers it.
    _goOffline();
    _disposed = true;
  }
}

/// Whether [uid] has the app open right now. False when unknown, unreadable
/// or stale. Re-evaluated every 30 seconds even without a new snapshot, so a
/// session that died without saying goodbye still turns red.
final userOnlineProvider = StreamProvider.autoDispose.family<bool, String>((
  ref,
  uid,
) {
  if (uid.isEmpty) return Stream.value(false);

  final controller = StreamController<bool>();
  Map<String, dynamic>? last;
  bool? emitted;

  void emit() {
    final v = Presence.isOnline(last, DateTime.now());
    if (v == emitted) return;
    emitted = v;
    controller.add(v);
  }

  final sub = Presence._col
      .doc(uid)
      .snapshots()
      .listen(
        (snap) {
          last = snap.data();
          emit();
        },
        // Not readable (another gym, no document yet): offline.
        onError: (_) {
          last = null;
          emit();
        },
      );
  final tick = Timer.periodic(const Duration(seconds: 30), (_) => emit());

  ref.onDispose(() {
    tick.cancel();
    sub.cancel();
    controller.close();
  });
  return controller.stream;
});
