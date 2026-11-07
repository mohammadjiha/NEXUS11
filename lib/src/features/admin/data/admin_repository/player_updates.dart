part of '../admin_repository.dart';

mixin _PlayerUpdates on _AdminRepositoryBase {
  /// Read-only lookup — checks if a player exists without writing anything.
  /// Returns (exists, uid, existingName).
  Future<({bool exists, String uid, String existingName})> checkPlayerExists({
    required String gymId,
    String? email,
    String? phone,
    String? firstName,
    String? lastName,
  }) async {
    QuerySnapshot? snap;

    if (email != null && email.trim().isNotEmpty) {
      snap = await _firestore
          .collection('users')
          .where('gymId', isEqualTo: gymId)
          .where('email', isEqualTo: email.trim().toLowerCase())
          .limit(1)
          .get();
    }

    if ((snap == null || snap.docs.isEmpty) &&
        phone != null &&
        phone.trim().isNotEmpty) {
      final raw = phone.trim();
      final digits = raw.replaceAll(RegExp(r'\D'), '');
      final withZ = digits.startsWith('0') ? digits : '0$digits';
      final withoutZ = digits.startsWith('0') ? digits.substring(1) : digits;
      for (final c in {raw, digits, withZ, withoutZ}) {
        snap = await _firestore
            .collection('users')
            .where('gymId', isEqualTo: gymId)
            .where('phone', isEqualTo: c)
            .limit(1)
            .get();
        if (snap.docs.isNotEmpty) break;
      }
    }

    // Name fallback: gymId + firstName (two equality filters, no composite index).
    // lastName is filtered client-side.
    if ((snap == null || snap.docs.isEmpty) &&
        firstName != null &&
        firstName.trim().isNotEmpty) {
      final first = firstName.trim();
      final last = (lastName ?? '').trim().toLowerCase();
      final nSnap = await _firestore
          .collection('users')
          .where('gymId', isEqualTo: gymId)
          .where('firstName', isEqualTo: first)
          .get();
      final match = nSnap.docs.where((doc) {
        final d = doc.data();
        return (d['lastName'] as String? ?? '').trim().toLowerCase() == last;
      }).toList();
      if (match.isNotEmpty) {
        final doc = match.first;
        final d = doc.data();
        return (
          exists: true,
          uid: doc.id,
          existingName: '${d['firstName'] ?? ''} ${d['lastName'] ?? ''}'.trim(),
        );
      }
    }

    if (snap != null && snap.docs.isNotEmpty) {
      final doc = snap.docs.first;
      final d = doc.data() as Map<String, dynamic>;
      return (
        exists: true,
        uid: doc.id,
        existingName: '${d['firstName'] ?? ''} ${d['lastName'] ?? ''}'.trim(),
      );
    }
    return (exists: false, uid: '', existingName: '');
  }

  /// Manually update arbitrary fields on a player document.
  /// Generic field patcher used by bulk/CSV-import flows. If [fields]
  /// contains a 'phone' key, this also keeps /accountRecovery in sync
  /// (delete stale old-phone entry, write/refresh the new one) — the same
  /// sync that updateCoachInfo() and coach_repository's updatePlayer()
  /// already do for their own call sites. Without this, a phone number
  /// changed via CSV import would silently break phone-based password
  /// recovery for that player, exactly like the updateCoachInfo bug.
  Future<void> updatePlayerFields(
    String uid,
    Map<String, dynamic> fields,
  ) async {
    // The money goes through the ledger (and gets its amountRemaining
    // recomputed) — never written raw onto the account.
    const moneyKeys = ['totalAmount', 'amountPaid', 'discountAmount'];
    if (moneyKeys.any(fields.containsKey)) {
      fields = {...fields};
      final money = <String, dynamic>{
        for (final k in moneyKeys)
          if (fields.containsKey(k)) k: fields.remove(k),
      };
      final before =
          (await _firestore.collection('users').doc(uid).get()).data() ??
              const <String, dynamic>{};
      double read(String k) =>
          ((money[k] ?? before[k]) as num?)?.toDouble() ?? 0.0;
      money['amountRemaining'] = amountDue(
        total: read('totalAmount'),
        discount: read('discountAmount'),
        paid: read('amountPaid'),
      );
      money['updatedAt'] = FieldValue.serverTimestamp();
      await _applyImportUpdate(uid, before, money,
          before['gymId'] as String? ?? '',
          FirebaseAuth.instance.currentUser?.uid ?? '');
    }
    await _updatePlayerFieldsOnUser(uid, fields);
    // The body half — weight, height, goal, level… — onto the player's own
    // metrics document as well. This used to stop at users/{uid}: a
    // spreadsheet import set the height the staff saw while the player's app
    // (and the plan computed from it) kept the old one.
    final body = bodyMetricsPatch(fields);
    if (body.isNotEmpty) {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('metrics')
          .doc('body_composition')
          .set({...body, 'userId': uid}, SetOptions(merge: true));
    }
  }

  Future<void> _updatePlayerFieldsOnUser(
    String uid,
    Map<String, dynamic> fields,
  ) async {
    final userRef = _firestore.collection('users').doc(uid);

    // Does this edit touch any field the members mirror renders (name/phone)?
    // If so we must (a) read the current doc for gymId + to merge the OTHER
    // half of the name, and (b) write the members mirror too — otherwise the
    // gym_members_sheet panel / member-count / userBelongsToGym() see a stale
    // name or phone. This matches the coach path (coach_repository.updatePlayer
    // + updateCoachInfo), which already keeps the mirror in sync (M1).
    final touchesPhone = fields.containsKey('phone');
    final touchesMirror =
        touchesPhone ||
        fields.containsKey('firstName') ||
        fields.containsKey('lastName') ||
        fields.containsKey('displayName');

    Map<String, dynamic>? currentData;
    if (touchesMirror) {
      currentData = (await userRef.get()).data();
    }
    final gymId = currentData?['gymId'] as String? ?? '';
    final email =
        (currentData?['email'] as String?)?.trim().toLowerCase() ?? '';
    final role = currentData?['role'] as String? ?? 'player';

    // Normalize the phone once (store the normalized form, not the raw CSV/UI
    // shape) and build the user-doc payload.
    String? normalizedNewPhone;
    if (touchesPhone) {
      final newPhone = (fields['phone'] as String?)?.trim() ?? '';
      normalizedNewPhone = newPhone.isEmpty ? '' : normalizePhone(newPhone);
    }
    final userPayload = <String, dynamic>{
      ...fields,
      'phone': ?normalizedNewPhone,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    // Members mirror patch — only the fields GymMember actually shows.
    // set(merge:true) so a missing/legacy mirror self-heals and the edit is
    // never failed because of it.
    DocumentReference<Map<String, dynamic>>? memberRef;
    Map<String, dynamic>? memberPatch;
    if (touchesMirror && gymId.isNotEmpty) {
      final newFirst =
          (fields['firstName'] as String?)?.trim() ??
          (currentData?['firstName'] as String?)?.trim() ??
          '';
      final newLast =
          (fields['lastName'] as String?)?.trim() ??
          (currentData?['lastName'] as String?)?.trim() ??
          '';
      final displayName = [
        newFirst,
        newLast,
      ].where((p) => p.isNotEmpty).join(' ');
      memberPatch = {
        if (fields.containsKey('firstName')) 'firstName': newFirst,
        if (fields.containsKey('lastName')) 'lastName': newLast,
        if (displayName.isNotEmpty) 'displayName': displayName,
        'phone': ?normalizedNewPhone,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      memberRef = _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('members')
          .doc(uid);
    }

    // ── Phone re-keying for accountRecovery (only when the phone changed) ──
    if (touchesPhone) {
      final oldPhone = (currentData?['phone'] as String?)?.trim();
      final newRecoveryKey =
          (normalizedNewPhone == null || normalizedNewPhone.isEmpty)
          ? null
          : phoneKey(normalizedNewPhone);
      final oldRecoveryKey = (oldPhone == null || oldPhone.isEmpty)
          ? null
          : phoneKey(normalizePhone(oldPhone));

      if (newRecoveryKey != oldRecoveryKey) {
        // Check for a conflicting mapping BEFORE writing anything, so the whole
        // update fails atomically instead of silently changing the phone while
        // /accountRecovery/{newPhoneKey} keeps pointing at a DIFFERENT account
        // (which would make forgot-password-via-phone reset the wrong account).
        if (newRecoveryKey != null) {
          final existing = await _firestore
              .collection('accountRecovery')
              .doc(newRecoveryKey)
              .get();
          if (existing.exists && existing.data()?['uid'] != uid) {
            throw Exception(
              'This phone number is already registered to another account.',
            );
          }
        }

        final batch = _firestore.batch();
        batch.update(userRef, userPayload);
        if (memberRef != null) {
          batch.set(memberRef, memberPatch!, SetOptions(merge: true));
        }
        if (oldRecoveryKey != null) {
          batch.delete(
            _firestore.collection('accountRecovery').doc(oldRecoveryKey),
          );
        }
        if (newRecoveryKey != null) {
          batch.set(
            _firestore.collection('accountRecovery').doc(newRecoveryKey),
            {
              'uid': uid,
              'email': email,
              'phone': normalizedNewPhone,
              'gymId': gymId,
              'role': role,
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }
        await batch.commit();
        return;
      }
    }

    // No accountRecovery re-keying needed — write the user doc, plus the
    // members mirror in the same batch when a mirror field changed.
    if (memberRef != null) {
      final batch = _firestore.batch();
      batch.update(userRef, userPayload);
      batch.set(memberRef, memberPatch!, SetOptions(merge: true));
      await batch.commit();
    } else {
      await userRef.update(userPayload);
    }
  }

  /// Returns duplicate groups (same full name, ≥2 records) without deleting.
  /// Each entry: { 'name': String, 'docs': List<Map> } where each doc map has
  /// id, firstName, lastName, phone, email, subscriptionPlan, updatedAt.
  Future<List<Map<String, dynamic>>> getDuplicateGroups(String gymId) async {
    final snap = await _firestore
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('role', isEqualTo: 'player')
        .get();

    final byName = <String, List<QueryDocumentSnapshot>>{};
    for (final doc in snap.docs) {
      final d = doc.data();
      final first = (d['firstName'] ?? '').toString().trim();
      final last = (d['lastName'] ?? '').toString().trim();
      final key = '$first $last'.trim().toLowerCase();
      if (key.isEmpty) continue;
      byName.putIfAbsent(key, () => []).add(doc);
    }

    final groups = <Map<String, dynamic>>[];
    for (final entry in byName.entries) {
      if (entry.value.length < 2) continue;
      // Sort newest first
      int ts(QueryDocumentSnapshot d) {
        final m = d.data() as Map<String, dynamic>;
        return ((m['updatedAt'] ?? m['createdAt']) as Timestamp?)
                ?.millisecondsSinceEpoch ??
            0;
      }

      entry.value.sort((a, b) => ts(b).compareTo(ts(a)));

      final docs = entry.value.map((doc) {
        final d = doc.data() as Map<String, dynamic>;
        return {
          'id': doc.id,
          'firstName': d['firstName'] ?? '',
          'lastName': d['lastName'] ?? '',
          'phone': d['phone'] ?? '',
          'email': d['email'] ?? '',
          'subscriptionPlan': d['subscriptionPlan'] ?? '',
          'updatedAt': d['updatedAt'] ?? d['createdAt'],
        };
      }).toList();

      groups.add({
        'name':
            '${entry.value.first.get('firstName')} ${entry.value.first.get('lastName')}'
                .trim(),
        'count': entry.value.length,
        'docs': docs,
      });
    }
    return groups;
  }

  /// Deduplicates players by name: keeps the newest record (most recently
  /// created/updated) and merges any non-null fields from the older duplicates
  /// into it, then deletes the older duplicates.
  /// Returns the number of documents deleted.
  Future<int> deduplicatePlayers(String gymId) async {
    final snap = await _firestore
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('role', isEqualTo: 'player')
        .get();

    // Group docs by normalised full name
    final byName = <String, List<QueryDocumentSnapshot>>{};
    for (final doc in snap.docs) {
      final d = doc.data();
      final first = (d['firstName'] ?? '').toString().trim();
      final last = (d['lastName'] ?? '').toString().trim();
      final key = '$first $last'.trim().toLowerCase();
      if (key.isEmpty) continue;
      byName.putIfAbsent(key, () => []).add(doc);
    }

    int deleted = 0;

    for (final group in byName.values) {
      if (group.length < 2) continue;

      // Sort newest first (by updatedAt, then createdAt)
      int ts(QueryDocumentSnapshot d) {
        final m = d.data() as Map<String, dynamic>;
        return ((m['updatedAt'] ?? m['createdAt']) as Timestamp?)
                ?.millisecondsSinceEpoch ??
            0;
      }

      group.sort((a, b) => ts(b).compareTo(ts(a)));

      final keeper = group.first;
      final keeperData = Map<String, dynamic>.from(
        keeper.data() as Map<String, dynamic>,
      );

      // Merge non-null fields from older records that the keeper is missing
      for (final old in group.skip(1)) {
        final oldData = old.data() as Map<String, dynamic>;
        for (final e in oldData.entries) {
          final v = e.value;
          if (v == null) continue;
          if (v is String && v.isEmpty) continue;
          // Only fill in fields the keeper doesn't have
          if (keeperData[e.key] == null ||
              (keeperData[e.key] is String &&
                  (keeperData[e.key] as String).isEmpty)) {
            keeperData[e.key] = v;
          }
        }
      }

      // Persist merged data
      keeperData['uid'] = keeper.id;
      await _firestore.collection('users').doc(keeper.id).set(keeperData);

      // Delete older duplicates
      for (final old in group.skip(1)) {
        await _firestore.collection('users').doc(old.id).delete();
        deleted++;
      }
    }

    return deleted;
  }

  /// Update an existing player's subscription/payment data from a CSV row.
  /// Looks up the player by email (falls back to phone).
  /// Returns the player's name if found, throws if not found.
  Future<String> updatePlayerFromCsv({
    required String gymId,
    required String email,
    String? phone,
    String? subscriptionPlan,
    DateTime? subscriptionStart,
    DateTime? subscriptionEnd,
    double? totalAmount,
    double? amountPaid,
    double? discount,
    String? paymentMethod,
  }) async {
    // Find player by email in this gym
    QuerySnapshot snap = await _firestore
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('email', isEqualTo: email.trim().toLowerCase())
        .limit(1)
        .get();

    // Fallback: search by phone
    if (snap.docs.isEmpty && phone != null && phone.trim().isNotEmpty) {
      snap = await _firestore
          .collection('users')
          .where('gymId', isEqualTo: gymId)
          .where('phone', isEqualTo: phone.trim())
          .limit(1)
          .get();
    }

    if (snap.docs.isEmpty) {
      throw Exception(L.t('No player found with this email or phone number', 'لم يُعثر على لاعب بهذا الإيميل أو الرقم'));
    }

    final doc = snap.docs.first;
    final uid = doc.id;
    final data = doc.data() as Map<String, dynamic>;
    final name = '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'.trim();

    final updates = <String, dynamic>{
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (subscriptionPlan != null && subscriptionPlan.trim().isNotEmpty) {
      updates['subscriptionPlan'] = subscriptionPlan.trim();
    }
    if (subscriptionStart != null) {
      updates['subscriptionStart'] = Timestamp.fromDate(subscriptionStart);
    }
    if (subscriptionEnd != null) {
      updates['subscriptionEnd'] = subscriptionEndTimestamp(subscriptionEnd);
    }
    if (totalAmount != null) {
      updates['totalAmount'] = totalAmount;
    }
    if (amountPaid != null) {
      updates['amountPaid'] = amountPaid;
      final total =
          totalAmount ?? (data['totalAmount'] as num?)?.toDouble() ?? 0.0;
      final disc =
          discount ?? (data['discountAmount'] as num?)?.toDouble() ?? 0.0;
      final remaining = total - disc - amountPaid;
      updates['amountRemaining'] = remaining < 0 ? 0.0 : remaining;
    }
    if (discount != null) {
      updates['discountAmount'] = discount;
    }
    if (paymentMethod != null && paymentMethod.trim().isNotEmpty) {
      updates['paymentMethod'] = paymentMethod.trim();
    }

    await _applyImportUpdate(uid, data, updates, gymId,
        FirebaseAuth.instance.currentUser?.uid ?? '');
    return name;
  }
}
