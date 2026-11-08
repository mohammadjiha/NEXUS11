import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../core/data/actor_stamp.dart';
import '../../../core/data/gym_limits.dart';
import '../../../core/data/payment_ledger.dart';
import '../../../core/services/subscription_freeze_service.dart';
import '../../../core/utils/phone_utils.dart';
import '../../../core/utils/subscription_dates.dart';
import '../../profile/data/body_data.dart';
import '../../user/data/user_repository.dart' show firestoreProvider;
import '../../user/models/user_model.dart';

part 'admin_repository/club_operations.dart';
part 'admin_repository/coaches_and_import.dart';
part 'admin_repository/csv_upsert.dart';
part 'admin_repository/gym_and_members.dart';
part 'admin_repository/maintenance.dart';
part 'admin_repository/notifications.dart';
part 'admin_repository/payments.dart';
part 'admin_repository/player_updates.dart';
part 'admin_repository/players_and_coaches.dart';

// ─── Payment Record ───────────────────────────────────────────────────────────

class PaymentRecord {
  final String id;
  final String type;
  final String planName;
  final double amount;
  final String paymentMethod;
  final DateTime date;
  final String playerName;
  final String playerId;

  PaymentRecord({
    required this.id,
    required this.type,
    required this.planName,
    required this.amount,
    required this.paymentMethod,
    required this.date,
    required this.playerName,
    required this.playerId,
  });

  /// Used when fetching per-user subcollection (legacy path).
  factory PaymentRecord.fromFirestore(
    DocumentSnapshot doc,
    String playerName,
    String playerId,
  ) {
    final data = doc.data() as Map<String, dynamic>;
    final ts = (data['paymentDate'] ?? data['createdAt']) as Timestamp?;
    return PaymentRecord(
      id: doc.id,
      type: data['type'] as String? ?? 'subscription',
      planName: data['planName'] as String? ?? 'Custom',
      amount: (data['amount'] as num?)?.toDouble() ?? 0.0,
      paymentMethod: data['paymentMethod'] as String? ?? 'cash',
      date: ts?.toDate() ?? DateTime.now(),
      playerName: playerName,
      playerId: playerId,
    );
  }

  /// Used when fetching via collectionGroup — playerUid and playerName
  /// are embedded directly in the payment document.
  factory PaymentRecord.fromFirestoreGroup(QueryDocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final ts = (data['paymentDate'] ?? data['createdAt']) as Timestamp?;
    // Derive playerUid from the document path: users/{uid}/payments/{paymentId}
    final playerUid = doc.reference.parent.parent?.id ?? '';
    return PaymentRecord(
      id: doc.id,
      type: data['type'] as String? ?? 'subscription',
      planName: data['planName'] as String? ?? 'Custom',
      amount: (data['amount'] as num?)?.toDouble() ?? 0.0,
      paymentMethod: data['paymentMethod'] as String? ?? 'cash',
      date: ts?.toDate() ?? DateTime.now(),
      playerName: data['playerName'] as String? ?? '',
      playerId: data['playerUid'] as String? ?? playerUid,
    );
  }
}

// ─── Admin Repository ─────────────────────────────────────────────────────────

/// The Firestore handle and the helpers that more than one of the
/// [AdminRepository] mixins call. Kept apart so each mixin can reach them.
abstract class _AdminRepositoryBase {
  _AdminRepositoryBase(this._firestore);

  final FirebaseFirestore _firestore;

  // ── Import Player ─────────────────────────────────────────────────────────
  /// Creates a Firebase Auth account + all Firestore docs for one imported player.
  /// Returns a map with {uid, email, password}.
  Future<Map<String, String>> importPlayer({
    required String gymId,
    required String addedByUid,
    required String firstName,
    required String lastName,
    String? email,
    String? phone,
    String? subscriptionPlan,
    DateTime? subscriptionStart,
    DateTime? subscriptionEnd,
    double? totalAmount,
    double? amountPaid,
    double? discount,
    String? paymentMethod,
    double? weight,
    double? height,
    double? muscleMass,
    double? fatPercentage,
  }) async {
    final first = firstName.trim();
    final last = lastName.trim();
    final now = DateTime.now();
    final normalizedPhone = (phone == null || phone.trim().isEmpty)
        ? ''
        : normalizePhone(phone.trim());

    // Generate email if missing OR if the provided one is bad (Arabic, @gym-…).
    // Format: firstname.lastname.XXXXXX@gmail.com (all ASCII, readable)
    final providedEmail = (email ?? '').trim().toLowerCase();
    final normalizedEmail =
        (providedEmail.isNotEmpty && !_looksBadEmail(providedEmail))
        ? providedEmail
        : _generatePlayerEmail(first, last);

    // Random 10-char password via a CSPRNG (Random.secure()) — the previous
    // generator here derived every character from
    // DateTime.now().microsecondsSinceEpoch, which is both low-entropy and
    // predictable (an attacker who knows roughly when a bulk import ran
    // could brute-force the timestamp space), unlike the Random.secure()
    // generator already used for single-add in admin_players_view.dart.
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
    final secureRng = Random.secure();
    final password = List.generate(
      10,
      (_) => chars[secureRng.nextInt(chars.length)],
    ).join();

    // Create Auth account via secondary app (admin stays signed in)
    final secondaryApp = await Firebase.initializeApp(
      name: 'ImportPlayer_${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    late String uid;
    try {
      final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
      final cred = await secondaryAuth.createUserWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
      uid = cred.user!.uid;
    } finally {
      await secondaryApp.delete();
    }

    final remaining = amountDue(
      total: totalAmount ?? 0,
      discount: discount ?? 0,
      paid: amountPaid ?? 0,
    );
    // An imported payment was made when that subscription began, not on the
    // day of the import — dating it today piled every imported player's money
    // onto one day of revenue.
    final paidOn = subscriptionStart ?? now;

    // ── 1. Critical: write the user document (must succeed) ───────────────
    await _firestore.collection('users').doc(uid).set({
      'uid': uid,
      'email': normalizedEmail,
      'firstName': first,
      'lastName': last,
      'phone': normalizedPhone,
      'role': 'player',
      'gymId': gymId,
      'gymCode': gymId,
      'isActive': true,
      'emailVerified': true,
      // Plaintext password itself goes to users/{uid}/credentials/current
      // (below) — never on the main doc, so it's never included in bulk
      // player-list reads. Only the boolean flag lives here.
      'temporaryPasswordSet': true,
      'authProvider': 'password',
      'subscriptionPlan': subscriptionPlan?.trim() ?? 'standard',
      'subscriptionStart': subscriptionStart != null
          ? Timestamp.fromDate(subscriptionStart)
          : null,
      'subscriptionEnd': subscriptionEnd != null
          ? subscriptionEndTimestamp(subscriptionEnd)
          : null,
      'totalAmount': totalAmount ?? 0.0,
      'amountPaid': amountPaid ?? 0.0,
      'amountRemaining': remaining,
      'discountAmount': ?discount,
      if (paymentMethod != null && paymentMethod.trim().isNotEmpty)
        'paymentMethod': paymentMethod.trim(),
      'weight': ?weight,
      'height': ?height,
      'muscleMass': ?muscleMass,
      'fatPercentage': ?fatPercentage,
      'createdAt': Timestamp.fromDate(now),
      'updatedAt': Timestamp.fromDate(now),
    });

    // ── 1a. Plaintext temp password, isolated in a locked subcollection ──
    // (see firestore.rules: users/{uid}/credentials/{doc} is readable only
    // by staff who manage this gym, never by the player themselves and
    // never via the bulk player-list query).
    try {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('credentials')
          .doc('current')
          .set({
            'password': password,
            'setAt': FieldValue.serverTimestamp(),
            'setBy': addedByUid,
          });
    } catch (caught) {
      logIgnoredError(caught, 'admin.admin_repository');
      // Best-effort: the account and main profile already exist even if
      // this write fails; the admin can still reset the password later.
    }

    // ── 1b. Payment record (best-effort) — shows up in finance stream ────
    if ((amountPaid ?? 0) > 0) {
      try {
        await _firestore
            .collection('users')
            .doc(uid)
            .collection('payments')
            .doc()
            .set({
              'type': 'subscription',
              'planName': subscriptionPlan?.trim().isNotEmpty ?? false
                  ? subscriptionPlan!.trim()
                  : 'standard',
              'amount': amountPaid,
              'paymentMethod': paymentMethod?.trim().isNotEmpty ?? false
                  ? paymentMethod!.trim()
                  : 'cash',
              'paymentDate': Timestamp.fromDate(paidOn),
              'createdAt': Timestamp.fromDate(now),
              if (subscriptionStart != null)
                'startDate': Timestamp.fromDate(subscriptionStart),
              'gymId': gymId,
              'playerUid': uid,
              'playerName': '$first $last'.trim(),
              'registeredBy': addedByUid,
              'isImport': true,
            });
      } catch (caught) {
        logIgnoredError(caught, 'admin.admin_repository');
        /* non-critical */
      }
    }

    // ── 2. Secondary: gym member record (best-effort) ─────────────────────
    try {
      await _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('members')
          .doc(uid)
          .set({
            'uid': uid,
            'email': normalizedEmail,
            'role': 'player',
            'gymId': gymId,
            'firstName': first,
            'lastName': last,
            'phone': normalizedPhone,
            'status': 'active',
            'joinedAt': Timestamp.fromDate(now),
          });
    } catch (caught) {
      logIgnoredError(caught, 'admin.admin_repository');
      /* non-critical — user doc already saved */
    }

    // ── 3. Secondary: invite allowlist entry (best-effort) ────────────────
    try {
      await _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('memberEmails')
          .doc(normalizedEmail)
          .set({
            'role': 'player',
            'status': 'active',
            'firstName': first,
            'lastName': last,
            'phone': normalizedPhone,
            'addedBy': addedByUid,
            'addedAt': Timestamp.fromDate(now),
          }, SetOptions(merge: true));
    } catch (caught) {
      logIgnoredError(caught, 'admin.admin_repository');
      /* non-critical */
    }

    // ── 4. accountRecovery/{phoneKey} — enables phone-based password
    // recovery. Previously missing entirely for CSV-imported players, so
    // forgot-password-via-phone silently never worked for anyone imported
    // this way, from day one of their account (best-effort: doesn't block
    // player creation if it fails).
    if (normalizedPhone.isNotEmpty) {
      try {
        final recoveryRef = _firestore
            .collection('accountRecovery')
            .doc(phoneKey(normalizedPhone));
        final existing = await recoveryRef.get();
        // Skip silently rather than stealing another account's mapping —
        // consistent with updatePlayerFields()'s conflict handling.
        if (!existing.exists || existing.data()?['uid'] == uid) {
          await recoveryRef.set({
            'uid': uid,
            'email': normalizedEmail,
            'phone': normalizedPhone,
            'gymId': gymId,
            'role': 'player',
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      } catch (caught) {
        logIgnoredError(caught, 'admin.admin_repository');
        /* non-critical */
      }
    }

    return {'uid': uid, 'email': normalizedEmail, 'password': password};
  }

  /// Writes an import's changes to an existing player. When the paid figure
  /// moved, the difference goes in the ledger too (an 'adjustment' when it
  /// went down) — an import used to change amountPaid with no payment at all,
  /// so the money never reached the Finance screen.
  Future<void> _applyImportUpdate(
    String uid,
    Map<String, dynamic> before,
    Map<String, dynamic> updates,
    String gymId,
    String addedByUid,
  ) async {
    final userRef = _firestore.collection('users').doc(uid);
    final batch = _firestore.batch();
    final newPaid = (updates['amountPaid'] as num?)?.toDouble();
    final delta = newPaid == null
        ? 0.0
        : newPaid - ((before['amountPaid'] as num?)?.toDouble() ?? 0.0);
    if (delta != 0) {
      final paymentRef = userRef.collection('payments').doc();
      final start = updates['subscriptionStart'] ?? before['subscriptionStart'];
      final name =
          '${before['firstName'] ?? ''} ${before['lastName'] ?? ''}'.trim();
      batch.set(paymentRef, {
        'type': delta > 0 ? 'subscription' : 'adjustment',
        'planName':
            updates['subscriptionPlan'] ?? before['subscriptionPlan'] ?? 'standard',
        'amount': delta,
        'amountRemaining': updates['amountRemaining'],
        'paymentMethod':
            updates['paymentMethod'] ?? before['paymentMethod'] ?? 'cash',
        // Dated when the subscription began, like a new import.
        'paymentDate': start is Timestamp ? start : FieldValue.serverTimestamp(),
        if (start is Timestamp) 'startDate': start,
        'createdAt': FieldValue.serverTimestamp(),
        'gymId': gymId,
        'playerUid': uid,
        'playerName': name,
        'registeredBy': addedByUid,
        'isImport': true,
      });
      updates['lastPaymentId'] = paymentRef.id;
    }
    batch.update(userRef, {...updates, ...actorStamp()});
    await batch.commit();
    await mirrorFinanceToMember(_firestore, gymId: gymId, uid: uid);
  }

  /// Returns true if the CSV [csv] value meaningfully differs from [stored].
  /// Returns false when [csv] is null (field not in CSV → don't touch it).
  bool _fieldChanged(dynamic csv, dynamic stored) {
    if (csv == null) return false;
    if (stored == null) return true;
    if (csv is double && stored is num) {
      return (csv - stored.toDouble()).abs() > 0.01;
    }
    if (csv is DateTime && stored is Timestamp) {
      final d = stored.toDate();
      return csv.year != d.year || csv.month != d.month || csv.day != d.day;
    }
    if (csv is String && stored is String) return csv.trim() != stored.trim();
    return csv != stored;
  }

  // ── Email generation ─────────────────────────────────────────────────────
  static const _arabicMap = {
    'ا': 'a',
    'أ': 'a',
    'إ': 'a',
    'آ': 'a',
    'ب': 'b',
    'ت': 't',
    'ث': 'th',
    'ج': 'j',
    'ح': 'h',
    'خ': 'kh',
    'د': 'd',
    'ذ': 'dh',
    'ر': 'r',
    'ز': 'z',
    'س': 's',
    'ش': 'sh',
    'ص': 's',
    'ض': 'd',
    'ط': 't',
    'ظ': 'z',
    'ع': 'a',
    'غ': 'gh',
    'ف': 'f',
    'ق': 'q',
    'ك': 'k',
    'ل': 'l',
    'م': 'm',
    'ن': 'n',
    'ه': 'h',
    'و': 'w',
    'ي': 'y',
    'ى': 'a',
    'ة': 'h',
    'ئ': 'y',
    'ء': '',
    'ؤ': 'w',
    'لا': 'la',
    'ال': 'al',
  };

  /// Converts Arabic (or mixed) name part to lowercase ASCII letters only.
  String _transliterate(String input) {
    // Strip Arabic diacritics (tashkeel) and tatweel before processing
    final stripped = input.replaceAll(RegExp(r'[ؐ-ًؚ-ٰٟـ]'), '');

    final buf = StringBuffer();
    for (var i = 0; i < stripped.length; i++) {
      final ch = stripped[i];
      // Check two-char sequence first (لا, ال)
      if (i + 1 < stripped.length) {
        final two = stripped.substring(i, i + 2);
        if (_arabicMap.containsKey(two)) {
          buf.write(_arabicMap[two]);
          i++;
          continue;
        }
      }
      if (_arabicMap.containsKey(ch)) {
        buf.write(_arabicMap[ch]);
      } else if (RegExp(r'[a-zA-Z]').hasMatch(ch)) {
        buf.write(ch.toLowerCase());
      }
      // skip spaces, digits, symbols, unknown chars
    }
    final result = buf.toString().replaceAll(RegExp(r'[^a-z]'), '');
    return result.isEmpty ? 'player' : result;
  }

  /// True if an email is the old/bad auto-generated kind (Arabic, .nexus,
  /// @gym-…, or missing '@') and should be replaced with a clean English one.
  bool _looksBadEmail(String e) {
    final v = e.trim().toLowerCase();
    if (v.isEmpty || !v.contains('@')) return true;
    if (RegExp(r'[؀-ۿ]').hasMatch(v)) return true; // Arabic characters
    if (v.contains('.nexus')) return true;
    if (RegExp(r'@gym-').hasMatch(v)) return true;
    if (RegExp(r'^u\d{10,}@').hasMatch(v)) return true;
    if (RegExp(r'^p09\d+@').hasMatch(v)) return true;
    return false;
  }

  /// Generates a unique-ish email: firstname.lastname.XXXXXX@gmail.com
  String _generatePlayerEmail(String firstName, String lastName) {
    final f = _transliterate(firstName);
    final l = _transliterate(lastName);
    const chars = 'abcdefghjkmnpqrstuvwxyz23456789';
    final seed = DateTime.now().microsecondsSinceEpoch;
    final rand = List.generate(
      6,
      (i) => chars[(seed + i * 7919) % chars.length],
    ).join();
    final local = [f, l, rand].where((s) => s.isNotEmpty).join('.');
    return '$local@gmail.com';
  }
}

class AdminRepository extends _AdminRepositoryBase
    with
        _GymAndMembers,
        _PlayersAndCoaches,
        _Payments,
        _Notifications,
        _ClubOperations,
        _CoachesAndImport,
        _CsvUpsert,
        _PlayerUpdates,
        _Maintenance {
  AdminRepository({FirebaseFirestore? firestore, FirebaseFunctions? functions})
    : _functionsOverride = functions,
      super(firestore ?? FirebaseFirestore.instance);

  final FirebaseFunctions? _functionsOverride;

  // Looked up on first use, so tests that never call a function don't need
  // Firebase initialised.
  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  /// Sets a new password on [playerUid]'s account through the
  /// updatePlayerPassword function. [temporary] makes the player choose
  /// their own at the next sign-in. Returns the email the player signs in
  /// with, when the function sends it back.
  Future<String?> setPlayerPassword({
    required String playerUid,
    required String newPassword,
    required bool temporary,
  }) async {
    final result = await _functions.httpsCallable('updatePlayerPassword').call<dynamic>({
      'targetUid': playerUid,
      'newPassword': newPassword,
      'temporary': temporary,
    });
    return (result.data as Map?)?['authEmail'] as String?;
  }

  /// How the club's inactivity nudges did over the last [days] days.
  Future<Map<String, dynamic>> inactivityNudgeStats(String gymId,
      {int days = 30}) async {
    final res = await _functions
        .httpsCallable('inactivityNudgeStats')
        .call<dynamic>(<String, dynamic>{'gymId': gymId, 'days': days});
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// The club's 360° numbers for [period], as the club360Stats function
  /// returns them.
  Future<Object?> club360Stats(String gymId, String period) async =>
      (await _functions
              .httpsCallable(
                'club360Stats',
                options:
                    HttpsCallableOptions(timeout: const Duration(seconds: 120)),
              )
              .call<dynamic>(<String, dynamic>{'gymId': gymId, 'period': period}))
          .data;

  /// One player's user document, live: null once it is gone.
  Stream<UserModel?> watchPlayer(String uid) =>
      _firestore.collection('users').doc(uid).snapshots().map((snap) {
        if (!snap.exists) return null;
        final data = snap.data()!;
        data['uid'] = snap.id;
        return UserModel.fromMap(data);
      });

  /// gyms/{gymId}/members (by joinedAt) or memberEmails (by addedAt),
  /// newest first, live, as (id, fields).
  Stream<List<({String id, Map<String, dynamic> data})>> watchGymRoster(
    String gymId,
    String collection,
    String orderBy,
  ) =>
      _firestore
          .collection('gyms')
          .doc(gymId)
          .collection(collection)
          .orderBy(orderBy, descending: true)
          .snapshots()
          .map((s) => [for (final d in s.docs) (id: d.id, data: d.data())]);

  /// Every player document of [gymId], live, each with its id under 'uid'
  /// (archived and deleted ones included).
  Stream<List<Map<String, dynamic>>> watchAllPlayerDocs(String gymId) =>
      _firestore
          .collection('users')
          .where('gymId', isEqualTo: gymId)
          .where('role', isEqualTo: 'player')
          .snapshots()
          .map((snap) => [
                for (final doc in snap.docs) {...doc.data(), 'uid': doc.id},
              ]);
}

// ─── Import History Model ─────────────────────────────────────────────────────

class ImportHistoryEntry {
  final String id;
  final String fileName;
  final DateTime uploadedAt;
  final String addedByUid;
  final int newCount;
  final int updatedCount;
  final int existingCount;
  final int failedCount;
  final int totalCount;

  const ImportHistoryEntry({
    required this.id,
    required this.fileName,
    required this.uploadedAt,
    required this.addedByUid,
    required this.newCount,
    required this.updatedCount,
    required this.existingCount,
    required this.failedCount,
    required this.totalCount,
  });

  factory ImportHistoryEntry.fromFirestore(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    final ts = d['uploadedAt'] as Timestamp?;
    return ImportHistoryEntry(
      id: doc.id,
      fileName: d['fileName'] as String? ?? '—',
      uploadedAt: ts?.toDate() ?? DateTime.now(),
      addedByUid: d['addedByUid'] as String? ?? '',
      newCount: (d['newCount'] as num?)?.toInt() ?? 0,
      updatedCount: (d['updatedCount'] as num?)?.toInt() ?? 0,
      existingCount: (d['existingCount'] as num?)?.toInt() ?? 0,
      failedCount: (d['failedCount'] as num?)?.toInt() ?? 0,
      totalCount: (d['totalCount'] as num?)?.toInt() ?? 0,
    );
  }
}

// ─── Providers ────────────────────────────────────────────────────────────────

final adminRepositoryProvider = Provider(
  (ref) => AdminRepository(firestore: ref.watch(firestoreProvider)),
);

final adminPlayersProvider = StreamProvider.family<List<UserModel>, String>((
  ref,
  gymId,
) {
  return ref.watch(adminRepositoryProvider).getPlayersStream(gymId);
});

final adminCoachesProvider = StreamProvider.family<List<UserModel>, String>((
  ref,
  gymId,
) {
  return ref.watch(adminRepositoryProvider).getCoachesStream(gymId);
});

final adminPaymentsProvider =
    StreamProvider.family<List<PaymentRecord>, String>((ref, gymId) {
      return ref.watch(adminRepositoryProvider).getPaymentsStream(gymId);
    });

/// Streams the gym document — provides gymName, city, etc.
final gymInfoProvider = StreamProvider.family<Map<String, dynamic>, String>((
  ref,
  gymId,
) {
  return FirebaseFirestore.instance
      .collection('gyms')
      .doc(gymId)
      .snapshots()
      .map((doc) => doc.data() ?? {});
});

/// A player's temporary password, read once per player while a list shows
/// it (not again on every rebuild). Null when none is stored.
final adminTempPasswordProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, uid) {
  return ref.watch(adminRepositoryProvider).getTempPassword(uid);
});

final adminExpensesProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, gymId) {
      return ref.watch(adminRepositoryProvider).getExpensesStream(gymId);
    });

final subscriptionPlansProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, gymId) {
      return ref
          .watch(adminRepositoryProvider)
          .getSubscriptionPlansStream(gymId);
    });

final importHistoryProvider =
    StreamProvider.family<List<ImportHistoryEntry>, String>((ref, gymId) {
      return ref.watch(adminRepositoryProvider).getImportHistoryStream(gymId);
    });

final todayCheckInsProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, gymId) {
      return ref.watch(adminRepositoryProvider).getTodayCheckInsStream(gymId);
    });

/// Full check-in history for one player. Key = (gymId, playerUid).
/// autoDispose so re-opening the screen re-fetches fresh data after new
/// check-ins instead of showing a stale cached result.
final playerCheckInHistoryProvider = FutureProvider.autoDispose.family<
    List<Map<String, dynamic>>, ({String gymId, String playerUid})>((
  ref,
  key,
) {
  return ref.watch(adminRepositoryProvider).getPlayerCheckInHistory(
        gymId: key.gymId,
        playerUid: key.playerUid,
      );
});

/// Gym-wide check-ins within a date range. Key = (gymId, fromKey, toKey).
/// autoDispose for the same freshness reason as above.
final gymCheckInHistoryProvider = FutureProvider.autoDispose.family<
    List<Map<String, dynamic>>,
    ({String gymId, String fromKey, String toKey})>((ref, key) {
  return ref.watch(adminRepositoryProvider).getGymCheckInHistory(
        gymId: key.gymId,
        fromKey: key.fromKey,
        toKey: key.toKey,
      );
});

final superAdminMessagesProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, gymId) {
      return ref
          .watch(adminRepositoryProvider)
          .getSuperAdminMessagesStream(gymId);
    });
