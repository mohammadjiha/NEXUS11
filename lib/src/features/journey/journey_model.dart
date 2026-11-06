import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/design/home_palette.dart';

import '../../../core/localization/app_localizations.dart';

/// Member journey — read side.
///
/// Everything here is computed once a day on the server
/// (functions/index.js · computeMemberJourney) and only read by the app:
///  • users/{uid}/journey/current      one player's stage
///  • gyms/{gymId}/journey/latest      every member of the gym, today
///  • gyms/{gymId}/journeyDaily/{day}  counts and moves, one doc per day
///
/// The server stores codes (stage, reason, next step); the words live here so
/// they follow the app's language.
enum JourneyStage { newMember, regular, attention, frozen, lapsed, unknown }

JourneyStage journeyStageFrom(String? s) => switch (s) {
  'new' => JourneyStage.newMember,
  'regular' => JourneyStage.regular,
  'attention' => JourneyStage.attention,
  'frozen' => JourneyStage.frozen,
  'lapsed' => JourneyStage.lapsed,
  _ => JourneyStage.unknown,
};

/// The order stages are shown in, from start of membership to the end.
const journeyStageOrder = [
  JourneyStage.newMember,
  JourneyStage.regular,
  JourneyStage.attention,
  JourneyStage.frozen,
  JourneyStage.lapsed,
];

extension JourneyStageX on JourneyStage {
  String get code => switch (this) {
    JourneyStage.newMember => 'new',
    JourneyStage.regular => 'regular',
    JourneyStage.attention => 'attention',
    JourneyStage.frozen => 'frozen',
    JourneyStage.lapsed => 'lapsed',
    JourneyStage.unknown => '',
  };

  String get label => switch (this) {
    JourneyStage.newMember => L.t('New', 'جديد'),
    JourneyStage.regular => L.t('Regular', 'منتظم'),
    JourneyStage.attention => L.t('Needs follow-up', 'يحتاج متابعة'),
    JourneyStage.frozen => L.t('Frozen', 'مجمّد'),
    JourneyStage.lapsed => L.t('Lapsed', 'منقطع'),
    JourneyStage.unknown => L.t('Not computed yet', 'لسا ما انحسب'),
  };

  /// Readable on white.
  Color get color => switch (this) {
    JourneyStage.newMember => const Color(0xFF1F5AE6),
    JourneyStage.regular => const Color(0xFF067647),
    JourneyStage.attention => const Color(0xFFB54708),
    JourneyStage.frozen => const Color(0xFF5B6B8C),
    JourneyStage.lapsed => const Color(0xFFB42318),
    JourneyStage.unknown => const Color(0xFF5B6B8C),
  };

  /// Readable on the admin area's near-black.
  Color get colorOnDark => switch (this) {
    JourneyStage.newMember => const Color(0xFF64A0FF),
    JourneyStage.regular => Hp.good,
    JourneyStage.attention => Hp.warn,
    JourneyStage.frozen => const Color(0xFFB9C4D8),
    JourneyStage.lapsed => const Color(0xFFFF453A),
    JourneyStage.unknown => Colors.white54,
  };

  IconData get icon => switch (this) {
    JourneyStage.newMember => Icons.waving_hand_rounded,
    JourneyStage.regular => Icons.local_fire_department_rounded,
    JourneyStage.attention => Icons.priority_high_rounded,
    JourneyStage.frozen => Icons.ac_unit_rounded,
    JourneyStage.lapsed => Icons.hourglass_bottom_rounded,
    JourneyStage.unknown => Icons.help_outline_rounded,
  };
}

class JourneyReason {
  const JourneyReason(this.code, this.n);
  final String code;
  final num? n;

  factory JourneyReason.fromMap(Map m) =>
      JourneyReason(m['code'] as String? ?? '', m['n'] as num?);

  /// The reason in words, for staff.
  String get text {
    final v = n?.toInt() ?? 0;
    return switch (code) {
      'frozen' => L.t('Membership frozen', 'الاشتراك مجمّد'),
      'sub_expired' => L.t('Subscription ended $v d ago', 'انتهى اشتراكه قبل $v يوم'),
      'sub_ending' => v == 0
          ? L.t('Subscription ends today', 'اشتراكه بينتهي اليوم')
          : L.t('Subscription ends in $v d', 'اشتراكه بينتهي بعد $v أيام'),
      'new_not_started' => L.t('Joined $v d ago · no session yet',
          'اشترك قبل $v أيام · ما تمرّن لسا'),
      'new_started' => L.t('$v sessions since joining', '$v تمارين من يوم ما اشترك'),
      'never_trained' => L.t('Never logged a session', 'ما سجّل ولا تمرين'),
      'idle' => L.t('No training for $v days', 'ما تمرّن من $v يوم'),
      'low_frequency' => L.t('$v sessions in 4 weeks', '$v تمارين بآخر 4 أسابيع'),
      'pain' => L.t('Reported pain this week', 'اشتكى من ألم هالأسبوع'),
      'owes' => L.t('Owes ${_amount(n)} JD', 'عليه ${_amount(n)} د.أ'),
      'suggestions' => L.t('$v plan suggestions waiting', '$v اقتراحات للخطة بتستنى'),
      'steady' => L.t('$v sessions in 4 weeks', '$v تمارين بآخر 4 أسابيع'),
      'streak' => L.t('$v-day streak', 'سلسلة $v أيام'),
      _ => code,
    };
  }

  static String _amount(num? n) {
    final x = (n ?? 0).toDouble();
    return x % 1 == 0 ? x.toInt().toString() : x.toStringAsFixed(2);
  }
}

/// The suggested next step, in words, for the coach or admin.
String journeyNextStepText(String next) => switch (next) {
  'welcome' => L.t('Welcome them and walk them through the first session',
      'رحّب فيه وساعده بأول تمرين'),
  'first_weeks_checkin' => L.t('Check in: how are the first weeks going?',
      'اطمّن عليه: كيف أول أسابيع؟'),
  'check_in' => L.t('Get in touch — ask what stopped them',
      'تواصل معه واسأله شو اللي وقّفه'),
  'review_plan' => L.t('Review the plan — it may be too much for their week',
      'راجع خطته — ممكن تكون كثيرة على أسبوعه'),
  'review_plan_pain' => L.t('Review the exercise that hurt before the next session',
      'راجع التمرين اللي وجعه قبل الجلسة الجاية'),
  'renewal' => L.t('Remind them about renewal', 'ذكّره بالتجديد'),
  'win_back' => L.t('Send a come-back message with an easy first step',
      'ابعتله رسالة رجوع مع خطوة أولى سهلة'),
  'review_suggestions' => L.t('Review the plan suggestions from their sessions',
      'راجع اقتراحات الخطة من جلساته'),
  _ => L.t('Nothing needed — keep it up', 'ما في شي مطلوب — خلّيه مكمّل'),
};

/// A ready WhatsApp message for the next step, or null to use the default
/// (renewal / dues) text of openWhatsAppToPlayer.
String? journeyWhatsAppText(String next, String? firstName) {
  final n = (firstName ?? '').trim();
  final who = n.isEmpty ? '' : ' $n';
  return switch (next) {
    'welcome' => L.t(
        'Hi$who 👋 welcome to the gym! Your plan is ready in the NEXUS app. '
            'Want me to walk you through your first session?',
        'مرحباً$who 👋 أهلاً فيك بالنادي! خطتك جاهزة بتطبيق NEXUS. '
            'بتحب أشرحلك أول تمرين؟'),
    'first_weeks_checkin' => L.t(
        'Hi$who 👋 how are your first weeks going? Anything in the plan '
            'you want changed?',
        'مرحباً$who 👋 كيف أول أسابيعك معنا؟ في إشي بالخطة بدك نغيّره؟'),
    'check_in' || 'review_plan' => L.t(
        'Hi$who 👋 I noticed training has slowed down — is everything OK? '
            'If the plan needs adjusting, tell me and I\'ll change it.',
        'مرحباً$who 👋 لاحظت إن التمرين خفّ شوي، كل شي تمام؟ '
            'إذا الخطة بدها تعديل خبّرني وبعدّلها.'),
    'review_plan_pain' => L.t(
        'Hi$who 👋 you mentioned pain after a workout — where exactly? '
            'Let\'s adjust the exercise before your next session.',
        'مرحباً$who 👋 ذكرت إنك حسّيت بألم بعد التمرين، وين بالضبط؟ '
            'خلينا نعدّل التمرين قبل الجلسة الجاية.'),
    'win_back' => L.t(
        'Hi$who 👋 we miss you at the gym! Your plan is waiting — '
            'start with one light session this week?',
        'مرحباً$who 👋 اشتقنالك بالنادي! خطتك جاهزة — '
            'شو رأيك تبدأ بتمرين خفيف هالأسبوع؟'),
    _ => null,
  };
}

class MemberJourney {
  const MemberJourney({
    required this.stage,
    required this.reasons,
    required this.next,
    this.since,
    this.previousStage,
    this.sessions28 = 0,
    this.day,
  });

  final JourneyStage stage;
  final List<JourneyReason> reasons;
  final String next;

  /// 'yyyy-MM-dd' the member entered this stage.
  final String? since;
  final JourneyStage? previousStage;
  final int sessions28;
  final String? day;

  /// Days in the current stage, when known.
  int? get daysInStage {
    final s = since == null ? null : DateTime.tryParse(since!);
    if (s == null) return null;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day)
        .difference(DateTime(s.year, s.month, s.day))
        .inDays;
  }

  static List<JourneyReason> _reasons(Object? raw) => raw is List
      ? raw.whereType<Map>().map(JourneyReason.fromMap).toList()
      : const [];

  /// users/{uid}/journey/current
  factory MemberJourney.fromDoc(Map<String, dynamic> m) => MemberJourney(
    stage: journeyStageFrom(m['stage'] as String?),
    reasons: _reasons(m['reasons']),
    next: m['next'] as String? ?? 'none',
    since: m['since'] as String?,
    previousStage: m['previousStage'] == null
        ? null
        : journeyStageFrom(m['previousStage'] as String?),
    sessions28: (m['sessions28'] as num?)?.toInt() ?? 0,
    day: m['day'] as String?,
  );

  /// One entry of gyms/{gymId}/journey/latest.members (short keys).
  factory MemberJourney.fromSnapshotEntry(Map m) => MemberJourney(
    stage: journeyStageFrom(m['s'] as String?),
    reasons: _reasons(m['r']),
    next: m['n'] as String? ?? 'none',
    since: m['since'] as String?,
  );
}

class GymJourneySnapshot {
  const GymJourneySnapshot({
    required this.day,
    required this.counts,
    required this.members,
  });
  final String day;
  final Map<JourneyStage, int> counts;
  final Map<String, MemberJourney> members;

  static Map<JourneyStage, int> countsFrom(Object? raw) {
    final out = <JourneyStage, int>{};
    if (raw is Map) {
      raw.forEach((k, v) {
        final s = journeyStageFrom(k as String?);
        if (s != JourneyStage.unknown) out[s] = (v as num?)?.toInt() ?? 0;
      });
    }
    return out;
  }

  factory GymJourneySnapshot.fromMap(Map<String, dynamic> m) {
    final members = <String, MemberJourney>{};
    final raw = m['members'];
    if (raw is Map) {
      raw.forEach((uid, v) {
        if (v is Map) members[uid as String] = MemberJourney.fromSnapshotEntry(v);
      });
    }
    return GymJourneySnapshot(
      day: m['day'] as String? ?? '',
      counts: countsFrom(m['counts']),
      members: members,
    );
  }
}

class JourneyDay {
  const JourneyDay({
    required this.day,
    required this.counts,
    required this.transitions,
  });
  final String day;
  final Map<JourneyStage, int> counts;

  /// 'from>to' → how many moved that day.
  final Map<String, int> transitions;

  factory JourneyDay.fromMap(Map<String, dynamic> m) {
    final t = <String, int>{};
    final raw = m['transitions'];
    if (raw is Map) {
      raw.forEach((k, v) => t[k as String] = (v as num?)?.toInt() ?? 0);
    }
    return JourneyDay(
      day: m['day'] as String? ?? '',
      counts: GymJourneySnapshot.countsFrom(m['counts']),
      transitions: t,
    );
  }
}

/// One player's journey.
final playerJourneyProvider = StreamProvider.autoDispose
    .family<MemberJourney?, String>((ref, uid) {
      return FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('journey')
          .doc('current')
          .snapshots()
          .map((d) => d.exists && d.data() != null
              ? MemberJourney.fromDoc(d.data()!)
              : null);
    });

/// Every member of a gym, as of the last daily run.
final gymJourneyProvider = StreamProvider.autoDispose
    .family<GymJourneySnapshot?, String>((ref, gymId) {
      return FirebaseFirestore.instance
          .collection('gyms')
          .doc(gymId)
          .collection('journey')
          .doc('latest')
          .snapshots()
          .map((d) => d.exists && d.data() != null
              ? GymJourneySnapshot.fromMap(d.data()!)
              : null);
    });

/// The last 31 daily runs, newest first.
final gymJourneyHistoryProvider = StreamProvider.autoDispose
    .family<List<JourneyDay>, String>((ref, gymId) {
      return FirebaseFirestore.instance
          .collection('gyms')
          .doc(gymId)
          .collection('journeyDaily')
          .orderBy('day', descending: true)
          .limit(31)
          .snapshots()
          .map((s) => s.docs.map((d) => JourneyDay.fromMap(d.data())).toList());
    });
