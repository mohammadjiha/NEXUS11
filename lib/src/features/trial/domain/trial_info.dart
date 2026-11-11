import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:nexus/core/localization/app_localizations.dart';

/// «طلب تجربة NEXUS» — the words and rules the app shares with the server.
///
/// The server (functions/trial_requests.js) is the only one that moves a
/// request or a trial from one status to the next; this file only reads what
/// it wrote and says it in Arabic. Keep the ids here in step with that file.
abstract final class TrialStatus {
  static const pending = 'pending';
  static const needsInfo = 'needs_info';
  static const approved = 'approved';
  static const active = 'active';
  static const rejected = 'rejected';
  static const expired = 'expired';
  static const member = 'member';

  static const all = [pending, needsInfo, approved, active, rejected, expired, member];

  static String label(String? s) => switch (s) {
        pending => L.t('Awaiting approval', 'بانتظار الموافقة'),
        needsInfo => L.t('Needs info', 'بحاجة لمعلومات'),
        approved => L.t('Approved', 'موافَق عليه'),
        active => L.t('Trial active', 'تجربة فعّالة'),
        rejected => L.t('Rejected', 'مرفوض'),
        expired => L.t('Ended', 'منتهية'),
        member => L.t('Became a member', 'أصبح عضوًا'),
        _ => s ?? '—',
      };
}

/// What the person wants from the app. No health questions at this stage.
Map<String, String> get kTrialGoals => {
  'fitness': L.t('Fitness', 'لياقة'),
  'strength': L.t('Strength', 'قوة'),
  'muscle_gain': L.t('Build muscle', 'بناء العضلات'),
  'fat_loss': L.t('Lose weight', 'خسارة وزن'),
  'other': L.t('Something else', 'غير ذلك'),
};

/// What a trial can open, as the super admin picks it.
abstract final class TrialFeature {
  static const trainingPlan = 'trainingPlan';
  static const exerciseLibrary = 'exerciseLibrary';
  static const nutrition = 'nutrition';
  static const proFoodScan = 'proFoodScan';
  static const proFormCheck = 'proFormCheck';
  static const proAiCoachPlan = 'proAiCoachPlan';

  static Map<String, String> get labels => {
    trainingPlan: L.t('Training plan and profile', 'الخطة والملف التدريبي'),
    exerciseLibrary: L.t('Exercise library', 'مكتبة التمارين'),
    nutrition: L.t('Nutrition', 'التغذية'),
    proFoodScan: L.t('Food photos and calorie counting', 'تصوير الأكل وحساب السعرات'),
    proFormCheck: L.t('Camera form analysis', 'تحليل الأداء بالكاميرا'),
    proAiCoachPlan: L.t('Smart coach plan', 'خطة المدرب الذكي'),
  };

  static const defaults = [trainingPlan, exerciseLibrary, nutrition];
}

/// The `trial` map on users/{uid}, for an account made from a trial request.
class TrialInfo {
  const TrialInfo({
    required this.status,
    this.requestId,
    this.days = 0,
    this.features = const [],
    this.startMode = 'first_login',
    this.startedAt,
    this.endsAt,
    this.activateBy,
  });

  final String status;
  final String? requestId;
  final int days;
  final List<String> features;
  final String startMode;
  final DateTime? startedAt;
  final DateTime? endsAt;
  final DateTime? activateBy;

  bool get isActive => status == TrialStatus.active;
  bool get awaitingStart => status == TrialStatus.approved;
  bool get isMember => status == TrialStatus.member;

  /// Ended by the daily job, or past its end already (the job runs once a
  /// day; the app should not keep it open in between).
  bool endedAt(DateTime now) =>
      status == TrialStatus.expired ||
      (awaitingStart && activateBy != null && !now.isBefore(activateBy!)) ||
      (status == TrialStatus.active && endsAt != null && !now.isBefore(endsAt!));

  /// Whether [feature] is open. Only while the trial runs (or waits to start
  /// — the first sign-in starts it a moment later); a member account is
  /// judged by its club, not by this.
  bool allows(String feature) =>
      (isActive || awaitingStart) && features.contains(feature);

  /// Days left, rounded up, from [now]; null before the trial has started.
  int? daysLeft(DateTime now) {
    final e = endsAt;
    if (e == null) return null;
    final ms = e.difference(now).inMilliseconds;
    if (ms <= 0) return 0;
    return (ms / Duration.millisecondsPerDay).ceil();
  }

  /// By value, so a user-document snapshot that changed something else does
  /// not read as a change of trial (the router compares these).
  @override
  bool operator ==(Object other) =>
      other is TrialInfo &&
      other.status == status &&
      other.requestId == requestId &&
      other.days == days &&
      other.startMode == startMode &&
      other.startedAt == startedAt &&
      other.endsAt == endsAt &&
      other.activateBy == activateBy &&
      other.features.join(',') == features.join(',');

  @override
  int get hashCode => Object.hash(status, requestId, days, startMode, startedAt,
      endsAt, activateBy, features.join(','));

  static DateTime? _date(Object? v) {
    if (v is Timestamp) return v.toDate();
    if (v is DateTime) return v;
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    if (v is String) return DateTime.tryParse(v);
    return null;
  }

  /// Null unless [map] is a trial map with a status.
  static TrialInfo? fromMap(Object? map) {
    if (map is! Map) return null;
    final status = map['status'];
    if (status is! String || status.isEmpty) return null;
    return TrialInfo(
      status: status,
      requestId: map['requestId'] as String?,
      days: (map['days'] as num?)?.toInt() ?? 0,
      features: (map['features'] as List?)?.map((e) => '$e').toList() ?? const [],
      startMode: map['startMode'] as String? ?? 'first_login',
      startedAt: _date(map['startedAt']),
      endsAt: _date(map['endsAt']),
      activateBy: _date(map['activateBy']),
    );
  }
}
