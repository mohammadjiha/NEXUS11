part of '../coach_repository.dart';

extension _CoachRepositoryFunctions on CoachRepository {
  // Looked up on first use, so tests that never call a function don't need
  // Firebase initialised.
  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  Future<String?> _resolveGymIdForAddPlayer(
    Map<String, dynamic>? currentUserData,
    String? inputGymCode,
  ) async {
    final fallbackGymId = (currentUserData?['gymId'] as String?)?.trim();
    final code = inputGymCode?.trim();
    if (code == null || code.isEmpty) return fallbackGymId;
    if (fallbackGymId == null || fallbackGymId.isEmpty) {
      throw Exception('Coach is not linked to a gym.');
    }

    if (code.toUpperCase().startsWith('GYM-')) {
      final gymDoc = await _firestore.collection('gyms').doc(code).get();
      if (!gymDoc.exists) throw Exception('Gym $code was not found.');
      if (gymDoc.id != fallbackGymId) {
        throw Exception('Gym code does not match your gym.');
      }
      final status = gymDoc.data()?['status'];
      if (status != null && status != 'active') {
        throw Exception('Gym $code is not active.');
      }
      return gymDoc.id;
    }

    final codeValue = int.tryParse(code) ?? code;
    final query = await _firestore
        .collection('gyms')
        .where('gymCode', isEqualTo: codeValue)
        .limit(1)
        .get();
    if (query.docs.isEmpty) {
      throw Exception('Gym code $code was not found.');
    }

    final gymDoc = query.docs.first;
    if (gymDoc.id != fallbackGymId) {
      throw Exception('Gym code does not match your gym.');
    }
    final status = gymDoc.data()['status'];
    if (status != null && status != 'active') {
      throw Exception('Gym code $code is not active.');
    }

    return gymDoc.id;
  }

  int _ageFromDate(DateTime birthDate) {
    final now = DateTime.now();
    var age = now.year - birthDate.year;
    if (now.month < birthDate.month ||
        (now.month == birthDate.month && now.day < birthDate.day)) {
      age--;
    }
    return age;
  }

  String _dateText(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  Map<String, dynamic> _paymentHistoryData({
    required AddPlayerInput input,
    required DateTime endDate,
    required double amountRemaining,
    required String type,
    required String actorUid,
    required String gymId,
    required String playerUid,
    double? amountOverride,
  }) {
    return {
      'type': type,
      // gymId is what the owner's finance screen queries on — a payment
      // without it never shows up in the gym's revenue.
      'gymId': gymId,
      'playerUid': playerUid,
      'playerName':
          '${input.firstName.trim()} ${input.lastName.trim()}'.trim(),
      'registeredBy': actorUid,
      'createdAt': FieldValue.serverTimestamp(),
      'planName': input.subscriptionPlan,
      'amount': amountOverride ?? input.amountPaid,
      'totalAmount': input.totalAmount,
      'discountAmount': input.discountAmount,
      'amountRemaining': amountRemaining,
      'paymentMethod': input.paymentMethod,
      'paymentDate': FieldValue.serverTimestamp(),
      'startDate': Timestamp.fromDate(input.subscriptionStart),
      'endDate': subscriptionEndTimestamp(endDate),
      'durationDays': endDate.difference(input.subscriptionStart).inDays,
      'createdBy': actorUid,
    };
  }

  // --- Finance & Subscription Methods ---
}
