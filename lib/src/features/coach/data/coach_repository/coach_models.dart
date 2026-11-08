part of '../coach_repository.dart';

class AddPlayerInput {
  final String firstName;
  final String lastName;
  final String email;
  final String password;
  final String phone;
  final DateTime dateOfBirth;
  final String assignedCoachName;
  final String? assignedCoachUid; // null → caller's own UID (coach flow)
  final double weight;
  final double height;
  final double bodyFat;
  final double muscleMass;
  final String goal;
  final String gender;
  final String fitnessLevel;
  final String trainingMode;
  final String subscriptionPlan;
  final DateTime subscriptionStart;
  final int durationMonths;
  final DateTime? subscriptionEnd; // if set, overrides the months-based calculation
  final double totalAmount;
  final double discountAmount;
  final double amountPaid;
  final String paymentMethod;
  final String? gymCode;

  const AddPlayerInput({
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.password,
    required this.phone,
    required this.dateOfBirth,
    required this.assignedCoachName,
    this.assignedCoachUid,
    required this.weight,
    required this.height,
    required this.bodyFat,
    required this.muscleMass,
    required this.goal,
    required this.gender,
    required this.fitnessLevel,
    required this.trainingMode,
    required this.subscriptionPlan,
    required this.subscriptionStart,
    required this.durationMonths,
    this.subscriptionEnd,
    required this.totalAmount,
    required this.discountAmount,
    required this.amountPaid,
    required this.paymentMethod,
    this.gymCode,
  });
}

class CoachSentNotification {
  final String id;
  final String title;
  final String body;
  final String type;
  final List<String> targetNames;
  final int targetCount;
  final DateTime createdAt;

  const CoachSentNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    required this.targetNames,
    required this.targetCount,
    required this.createdAt,
  });

  factory CoachSentNotification.fromMap(String id, Map<String, dynamic> map) {
    return CoachSentNotification(
      id: id,
      title: map['title'] as String? ?? '',
      body: map['body'] as String? ?? '',
      type: map['type'] as String? ?? 'feedback',
      targetNames: List<String>.from(map['targetNames'] as Iterable<Object?>? ?? const []),
      targetCount: (map['targetCount'] as num?)?.toInt() ?? 0,
      createdAt: _parseSafeDate(map['createdAt']) ?? DateTime.now(),
    );
  }

  static DateTime? _parseSafeDate(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is double) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    }
    return null;
  }
}
