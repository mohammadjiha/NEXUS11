part of '../admin_repository.dart';

mixin _Maintenance on _AdminRepositoryBase {
  // ── Backfill payment records for existing players ─────────────────────────
  /// For every player who has amountPaid > 0 but no payment record yet,
  /// creates a single payment record so the finance view shows correct revenue.
  Future<Map<String, int>> backfillPaymentRecords(String gymId) async {
    // 1. Get all players
    final playersSnap = await _firestore
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('role', isEqualTo: 'player')
        .get();

    int created = 0, skipped = 0;

    for (final playerDoc in playersSnap.docs) {
      final data = playerDoc.data();
      final amountPaid = (data['amountPaid'] as num?)?.toDouble() ?? 0;
      if (amountPaid <= 0) {
        skipped++;
        continue;
      }

      // 2. Check if payment record already exists
      final existing = await _firestore
          .collection('users')
          .doc(playerDoc.id)
          .collection('payments')
          .limit(1)
          .get();

      if (existing.docs.isNotEmpty) {
        skipped++;
        continue;
      }

      // 3. Create backfill record
      final createdAt = (data['createdAt'] as Timestamp?) ?? Timestamp.now();
      final name = '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'
          .trim();
      try {
        await _firestore
            .collection('users')
            .doc(playerDoc.id)
            .collection('payments')
            .doc()
            .set({
              'type': 'subscription',
              'planName': data['subscriptionPlan'] ?? 'standard',
              'amount': amountPaid,
              'paymentMethod': data['paymentMethod'] ?? 'cash',
              'paymentDate': createdAt,
              'createdAt': createdAt,
              'gymId': gymId,
              'playerUid': playerDoc.id,
              'playerName': name,
              // The person running the backfill (firestore.rules checks it).
              'registeredBy': FirebaseAuth.instance.currentUser?.uid ?? '',
              'isBackfill': true,
            });
        created++;
      } catch (caught) {
        logIgnoredError(caught, 'admin.maintenance');
        skipped++;
      }
    }

    return {'created': created, 'skipped': skipped};
  }

  // ── Fix bad player emails (Arabic / @gym- / uXXXX@ …) ────────────────────────
  /// Calls the server (Admin SDK) to repair the real Firebase Auth login email
  /// AND the Firestore email for every player in the gym, so login == displayed.
  /// Returns a summary: { migrated, skipped, failed }.
  Future<Map<String, int>> migratePlayerEmails(String gymId) async {
    final callable = FirebaseFunctions.instance.httpsCallable(
      'fixGymPlayerEmails',
    );
    final res = await callable.call<dynamic>(<String, dynamic>{'gymId': gymId});
    final data = res.data;
    int asInt(dynamic v) => v is int ? v : (v is num ? v.toInt() : 0);
    return {
      'migrated': asInt(data is Map ? data['fixed'] : 0),
      'skipped': asInt(data is Map ? data['skipped'] : 0),
      'failed': asInt(data is Map ? data['failed'] : 0),
    };
  }

  /// Audits Firebase Auth accounts. Pass deleteOrphans=false to preview, true to
  /// delete confirmed-junk orphans (no player data + junk email + no reference).
  /// Returns the server report: { linked, mislinked, orphans, deleted, … }.
  Future<Map<String, dynamic>> auditPlayerAccounts({
    required bool deleteOrphans,
  }) async {
    final callable = FirebaseFunctions.instance.httpsCallable(
      'auditPlayerAccounts',
    );
    final res = await callable.call<dynamic>(<String, dynamic>{
      'deleteOrphans': deleteOrphans,
    });
    final d = res.data;
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  // ── Import History ───────────────────────────────────────────────────────────

  /// Saves a summary record after each CSV/Excel import.
  Future<void> saveImportHistory({
    required String gymId,
    required String addedByUid,
    required String fileName,
    required int newCount,
    required int updatedCount,
    required int existingCount,
    required int failedCount,
  }) async {
    await _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('importHistory')
        .add({
          'gymId': gymId,
          'addedByUid': addedByUid,
          'fileName': fileName,
          'uploadedAt': FieldValue.serverTimestamp(),
          'newCount': newCount,
          'updatedCount': updatedCount,
          'existingCount': existingCount,
          'failedCount': failedCount,
          'totalCount': newCount + updatedCount + existingCount + failedCount,
        });
  }

  /// Streams the 20 most recent import history records for this gym.
  Stream<List<ImportHistoryEntry>> getImportHistoryStream(String gymId) {
    return _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('importHistory')
        .orderBy('uploadedAt', descending: true)
        .limit(20)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((d) => ImportHistoryEntry.fromFirestore(d))
              .toList(),
        );
  }
}
