import 'package:cloud_functions/cloud_functions.dart';

import '../../../../core/localization/app_localizations.dart';

/// The AI explains and summarizes training — it never decides it.
///
/// Calls the server's aiTrainingText with the facts the app already has; the
/// server tells the model to use only those facts and to stay away from
/// diagnosis, treatment, nutrition numbers and plan changes, and caches the
/// answer. Every caller also has a plain-words text built from the same
/// facts ([whyFallback], [monthlyFallback]) to show while it loads, or
/// instead when the AI isn't available.
class AiTrainingText {
  static Future<String> fetch({
    required String kind,
    required Map<String, dynamic> facts,
    required bool isAr,
    String? forUid,
    String? key,
  }) async {
    final callable =
        FirebaseFunctions.instance.httpsCallable('aiTrainingText');
    final res = await callable.call<dynamic>(<String, dynamic>{
      'kind': kind,
      'facts': facts,
      'lang': isAr ? 'ar' : 'en',
      'uid': ?forUid,
      'key': ?key,
    });
    final data = res.data;
    final text = data is Map ? data['text'] : null;
    if (text is! String || text.trim().isEmpty) {
      throw StateError('empty');
    }
    return text.trim();
  }
}

/// "Why is this exercise in my plan?" in plain words, from the same facts
/// the AI gets.
String whyFallback(Map<String, dynamic> f, String muscleName) {
  final main = f['mainLift'] == true;
  final rir = f['repsInReserve'];
  final goal = f['goal'] as String? ?? '';
  final parts = <String>[
    main
        ? L.t(
            'This is the main lift for your $muscleName today: you do it first, while you are fresh, and it is the one your progress is tracked on from block to block.',
            'هاد التمرين الأساسي لـ$muscleName بهاليوم: بتبلّش فيه وإنت بكامل طاقتك، وهو اللي بنتابع تقدّمك عليه من دورة لدورة.',
          )
        : L.t(
            'An assistance exercise for your $muscleName: it works the muscle from another angle after the main lift, and it changes every block so the muscle keeps adapting.',
            'تمرين مساعد لـ$muscleName: بيشتغل عالعضلة من زاوية ثانية بعد التمرين الأساسي، وبيتبدّل كل دورة عشان العضلة تضل تتطوّر.',
          ),
    switch (goal) {
      'strength' => L.t(
          'Your goal is strength, so the reps are low and the rests long — every set heavy and clean.',
          'هدفك قوة، فالعدّات قليلة والراحة أطول عشان كل جولة تكون ثقيلة ونظيفة.'),
      'power' => L.t(
          'Your goal is power: every rep as fast as you can with good form, and the set ends before you slow down.',
          'هدفك قدرة: كل عدّة بأسرع ما فيك وبأداء سليم، والجولة بتخلص قبل ما تبطّئ.'),
      'fat_loss' => L.t(
          'Your goal is losing fat: more reps and short rests keep the session moving while the muscle stays.',
          'هدفك تنشيف: عدّات أكثر وراحة قصيرة بتخلّي الحصة ماشية وإنت محافظ على عضلك.'),
      'muscle_gain' => L.t(
          'Your goal is building muscle: the reps sit in the range that grows it best.',
          'هدفك بناء عضل: العدّات بالنطاق اللي ببني العضلة أحسن إشي.'),
      _ => '',
    },
    if (rir is int)
      L.t('Leave about $rir clean reps in the tank on each set.',
          'خلّي تقريباً $rir عدّات بالخزان بكل جولة.'),
  ];
  return parts.where((p) => p.isNotEmpty).join(' ');
}

/// A month in plain words, from the progress report's numbers.
String monthlyFallback(Map<String, dynamic> f) {
  final sessions = (f['sessions'] as num?)?.toInt() ?? 0;
  final prev = (f['prevSessions'] as num?)?.toInt() ?? 0;
  final active = (f['activeWeeks'] as num?)?.toInt() ?? 0;
  final weeks = (f['weeks'] as num?)?.toInt() ?? 0;
  final prs = (f['prCount'] as num?)?.toInt() ?? 0;
  final out = <String>[
    L.t('$sessions sessions this month', '$sessions حصة هالشهر') +
        (prev > 0
            ? (sessions >= prev
                ? L.t(' — as many as last month or more.',
                    ' — قد الشهر الماضي أو أكثر.')
                : L.t(' — fewer than last month ($prev).',
                    ' — أقل من الشهر الماضي ($prev).'))
            : '.'),
    if (weeks > 0)
      L.t('You trained in $active of $weeks weeks.',
          'تمرّنت بـ $active من $weeks أسابيع.'),
    if (prs > 0)
      L.t('$prs new personal records.', '$prs أرقام شخصية جديدة.'),
    if (weeks > 0 && active < weeks)
      L.t('The most useful thing next month: no empty weeks.',
          'أهم إشي الشهر الجاي: ولا أسبوع فاضي.'),
  ];
  return out.join(' ');
}
