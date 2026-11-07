part of '../admin_repository.dart';

mixin _CsvUpsert on _AdminRepositoryBase {
  /// Smart upsert from a CSV row:
  /// – If a player with this email/phone exists in the gym → update only the
  ///   non-null fields (never clears existing data).
  /// – If no match is found → create a brand-new player account.
  /// Returns a record: (name, wasCreated).
  Future<({String name, bool wasCreated, bool wasUpdated, String uid})>
  upsertPlayerFromCsv({
    required String gymId,
    required String addedByUid,
    // Identifiers
    String? email,
    String? phone,
    // New-player fields (needed only when creating)
    String? firstName,
    String? lastName,
    // Subscription / payment
    String? subscriptionPlan,
    DateTime? subscriptionStart,
    DateTime? subscriptionEnd,
    double? totalAmount,
    double? amountPaid,
    double? discount,
    String? paymentMethod,
    // Physical / extra
    double? weight,
    double? height,
    double? muscleMass,
    double? fatPercentage,
  }) async {
    // ── 1. Try to find existing player ──────────────────────────────────────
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
      // Normalize: digits only, and try with/without leading zero
      final rawPhone = phone.trim();
      final digitsOnly = rawPhone.replaceAll(RegExp(r'\D'), '');
      final withZero = digitsOnly.startsWith('0') ? digitsOnly : '0$digitsOnly';
      final withoutZero = digitsOnly.startsWith('0')
          ? digitsOnly.substring(1)
          : digitsOnly;

      for (final candidate in {rawPhone, digitsOnly, withZero, withoutZero}) {
        snap = await _firestore
            .collection('users')
            .where('gymId', isEqualTo: gymId)
            .where('phone', isEqualTo: candidate)
            .limit(1)
            .get();
        if (snap.docs.isNotEmpty) break;
      }
    }

    // ── Fallback: lookup by full name (covers players with no phone/email) ──
    // Two equality filters (gymId + firstName) — no composite index required.
    // lastName is filtered client-side to avoid a third equality field.
    if ((snap == null || snap.docs.isEmpty) &&
        firstName != null &&
        firstName.trim().isNotEmpty) {
      final first = firstName.trim();
      final last = (lastName ?? '').trim().toLowerCase();
      final nameSnap = await _firestore
          .collection('users')
          .where('gymId', isEqualTo: gymId)
          .where('firstName', isEqualTo: first)
          .get();
      final match = nameSnap.docs.where((doc) {
        final d = doc.data();
        final lg = (d['lastName'] as String? ?? '').trim().toLowerCase();
        return lg == last;
      }).toList();
      if (match.isNotEmpty) {
        snap = nameSnap; // reuse the QuerySnapshot type
        // Replace docs with single match by re-querying by uid
        final uid = match.first.id;
        final docSnap = await _firestore.collection('users').doc(uid).get();
        if (docSnap.exists) {
          // Wrap in a minimal-work approach: just use match.first directly
          final doc = match.first;
          final data = doc.data();
          final name = '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'
              .trim();
          final updates = <String, dynamic>{
            'updatedAt': FieldValue.serverTimestamp(),
          };
          void maybeSet(String key, dynamic value) {
            if (value != null) updates[key] = value;
          }

          maybeSet(
            'subscriptionPlan',
            subscriptionPlan?.trim().isNotEmpty ?? false
                ? subscriptionPlan!.trim()
                : null,
          );
          if (subscriptionStart != null) {
            updates['subscriptionStart'] = Timestamp.fromDate(
              subscriptionStart,
            );
          }
          if (subscriptionEnd != null) {
            updates['subscriptionEnd'] = subscriptionEndTimestamp(subscriptionEnd);
          }
          maybeSet('totalAmount', totalAmount);
          maybeSet('discountAmount', discount);
          maybeSet(
            'paymentMethod',
            paymentMethod?.trim().isNotEmpty ?? false
                ? paymentMethod!.trim()
                : null,
          );
          maybeSet('weight', weight);
          maybeSet('height', height);
          maybeSet('muscleMass', muscleMass);
          maybeSet('fatPercentage', fatPercentage);
          if (amountPaid != null) {
            updates['amountPaid'] = amountPaid;
            final total =
                totalAmount ?? (data['totalAmount'] as num?)?.toDouble() ?? 0.0;
            final disc =
                discount ?? (data['discountAmount'] as num?)?.toDouble() ?? 0.0;
            final remaining = total - disc - amountPaid;
            updates['amountRemaining'] = remaining < 0 ? 0.0 : remaining;
          }
          final wasUpdated =
              _fieldChanged(
                subscriptionPlan?.trim().isNotEmpty ?? false
                    ? subscriptionPlan!.trim()
                    : null,
                data['subscriptionPlan'],
              ) ||
              _fieldChanged(subscriptionStart, data['subscriptionStart']) ||
              _fieldChanged(subscriptionEnd, data['subscriptionEnd']) ||
              _fieldChanged(totalAmount, data['totalAmount']) ||
              _fieldChanged(amountPaid, data['amountPaid']) ||
              _fieldChanged(discount, data['discountAmount']) ||
              _fieldChanged(
                paymentMethod?.trim().isNotEmpty ?? false
                    ? paymentMethod!.trim()
                    : null,
                data['paymentMethod'],
              ) ||
              _fieldChanged(weight, data['weight']) ||
              _fieldChanged(height, data['height']) ||
              _fieldChanged(muscleMass, data['muscleMass']) ||
              _fieldChanged(fatPercentage, data['fatPercentage']);
          if (wasUpdated && updates.length > 1) {
            await _applyImportUpdate(
                doc.id, data, updates, gymId, addedByUid);
          }
          return (
            name: name.isEmpty ? first : name,
            wasCreated: false,
            wasUpdated: wasUpdated,
            uid: doc.id,
          );
        }
      }
    }

    // ── 2. Player exists → merge non-null fields ──────────────────────────
    if (snap != null && snap.docs.isNotEmpty) {
      final doc = snap.docs.first;
      final uid = doc.id;
      final data = doc.data() as Map<String, dynamic>;
      final name = '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'
          .trim();

      final updates = <String, dynamic>{
        'updatedAt': FieldValue.serverTimestamp(),
      };

      void maybeSet(String key, dynamic value) {
        if (value != null) updates[key] = value;
      }

      maybeSet(
        'subscriptionPlan',
        subscriptionPlan?.trim().isNotEmpty ?? false
            ? subscriptionPlan!.trim()
            : null,
      );
      if (subscriptionStart != null) {
        updates['subscriptionStart'] = Timestamp.fromDate(subscriptionStart);
      }
      if (subscriptionEnd != null) {
        updates['subscriptionEnd'] = subscriptionEndTimestamp(subscriptionEnd);
      }
      maybeSet('totalAmount', totalAmount);
      maybeSet('discountAmount', discount);
      maybeSet(
        'paymentMethod',
        paymentMethod?.trim().isNotEmpty ?? false
            ? paymentMethod!.trim()
            : null,
      );
      maybeSet('weight', weight);
      maybeSet('height', height);
      maybeSet('muscleMass', muscleMass);
      maybeSet('fatPercentage', fatPercentage);

      if (amountPaid != null) {
        updates['amountPaid'] = amountPaid;
        final total =
            totalAmount ?? (data['totalAmount'] as num?)?.toDouble() ?? 0.0;
        final disc =
            discount ?? (data['discountAmount'] as num?)?.toDouble() ?? 0.0;
        final remaining = total - disc - amountPaid;
        updates['amountRemaining'] = remaining < 0 ? 0.0 : remaining;
      }

      final wasUpdated =
          _fieldChanged(
            subscriptionPlan?.trim().isNotEmpty ?? false
                ? subscriptionPlan!.trim()
                : null,
            data['subscriptionPlan'],
          ) ||
          _fieldChanged(subscriptionStart, data['subscriptionStart']) ||
          _fieldChanged(subscriptionEnd, data['subscriptionEnd']) ||
          _fieldChanged(totalAmount, data['totalAmount']) ||
          _fieldChanged(amountPaid, data['amountPaid']) ||
          _fieldChanged(discount, data['discountAmount']) ||
          _fieldChanged(
            paymentMethod?.trim().isNotEmpty ?? false
                ? paymentMethod!.trim()
                : null,
            data['paymentMethod'],
          ) ||
          _fieldChanged(weight, data['weight']) ||
          _fieldChanged(height, data['height']) ||
          _fieldChanged(muscleMass, data['muscleMass']) ||
          _fieldChanged(fatPercentage, data['fatPercentage']);
      if (wasUpdated && updates.length > 1) {
        await _applyImportUpdate(uid, data, updates, gymId, addedByUid);
      }
      return (
        name: name.isEmpty ? (email ?? phone ?? '?') : name,
        wasCreated: false,
        wasUpdated: wasUpdated,
        uid: uid,
      );
    }

    // ── 3. Player not found → create new ─────────────────────────────────
    final first = (firstName ?? '').trim();
    final last = (lastName ?? '').trim();
    if (first.isEmpty) {
      throw Exception(L.t('Player not found and there is no name to add them (email: $email)', 'لاعب غير موجود ولا يوجد اسم لإضافته (email: $email)'));
    }

    final res = await importPlayer(
      gymId: gymId,
      addedByUid: addedByUid,
      firstName: first,
      lastName: last,
      email: email,
      phone: phone,
      subscriptionPlan: subscriptionPlan,
      subscriptionStart: subscriptionStart,
      subscriptionEnd: subscriptionEnd,
      totalAmount: totalAmount ?? 0,
      amountPaid: amountPaid ?? 0,
      discount: discount,
      paymentMethod: paymentMethod,
      weight: weight,
      height: height,
      muscleMass: muscleMass,
      fatPercentage: fatPercentage,
    );
    return (
      name: '$first $last'.trim(),
      wasCreated: true,
      wasUpdated: true,
      uid: res['uid'] ?? '',
    );
  }
}
