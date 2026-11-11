import '../models/injury_catalog.dart';

/// Coming back to the movements an injury kept out, once the player says it
/// has healed. The app does not diagnose and does not decide that anyone is
/// ready: it starts the movements back only when someone has looked —
/// a specialist (doctor or physiotherapist), as the player reports it, or
/// the coach — and never against what that person said.
///
///  • Not assessed, or not sure → the movements stay out and no weight is
///    suggested for them; the coach is asked to look.
///  • Assessed, no instructions → back at an ESTIMATE of 70 % of the last
///    weight, shown as an estimate the player can lower, never a rule.
///  • The coach entered the specialist's instructions ([ReturnGuide]) →
///    their start, their ceiling, the movements they rule out; «not ready»
///    keeps everything out.
///  • Pain on a returning movement since it healed → the return pauses: the
///    movements go out again until someone looks.
/// A pain-free session is not proof of recovery: it never shortens the
/// return or lifts its hold.
enum ReturnStatus {
  /// No injury coming back.
  none,

  /// Healed, but nobody has assessed it (or the player isn't sure): no
  /// load suggested, the coach is asked.
  needsAssessment,

  /// Pain on a returning movement since it healed: back out until a look.
  paused,

  /// Assessed, no instructions given: the 70 % estimate.
  estimate,

  /// The coach entered instructions: those decide.
  guided,
}

/// The default start, a fraction of the last weight before the injury. An
/// estimate, not a rule: [ReturnGuide.startPct] replaces it.
const kReturnEstimate = 0.7;

/// The specialist's instructions for the return, as the coach entered them
/// (healthClearance.returnGuide on the player's document; only gym staff
/// can write it).
class ReturnGuide {
  const ReturnGuide({
    this.ready = true,
    this.startPct,
    this.maxPct,
    this.avoidMovements = const [],
    this.note = '',
    this.byName = '',
    this.at,
  });

  /// False: the specialist says not yet — the movements stay out.
  final bool ready;

  /// The start, in % of the last weight before the injury (null = the
  /// estimate). 100 = no reduction at all.
  final int? startPct;

  /// Never above this, in % of the last weight (null = no ceiling beyond
  /// the start's hold).
  final int? maxPct;

  /// kPainMovements ids the specialist ruled out for now.
  final List<String> avoidMovements;

  /// The instructions as written, shown to the player and the coach.
  final String note;

  final String byName;
  final DateTime? at;

  Map<String, dynamic> toJson() => {
    'ready': ready,
    'startPct': ?startPct,
    'maxPct': ?maxPct,
    'avoidMovements': avoidMovements,
    'note': note,
  };

  static ReturnGuide? fromJson(
    Object? json, {
    DateTime? at,
    String byName = '',
  }) {
    if (json is! Map) return null;
    int? pct(Object? v) {
      if (v is! num) return null;
      final p = v.round();
      return p >= 0 && p <= 100 ? p : null;
    }

    final moves = json['avoidMovements'];
    return ReturnGuide(
      ready: json['ready'] != false,
      startPct: pct(json['startPct']),
      maxPct: pct(json['maxPct']),
      avoidMovements: [
        if (moves is List)
          for (final m in moves)
            if (m is String && painMovementById(m) != null) m,
      ],
      note: json['note'] is String ? json['note'] as String : '',
      byName: byName,
      at: at,
    );
  }
}

/// What the return does to the plan and the session.
class InjuryReturn {
  const InjuryReturn({
    required this.status,
    this.startFactor = kReturnEstimate,
    this.note = '',
    this.avoid = InjuryPlan.none,
  });

  final ReturnStatus status;

  /// The start and ceiling: a fraction of the last weight. The hold keeps
  /// it there for the whole return — no step up.
  final double startFactor;

  /// The specialist's words (the coach's entry) or the player's own report
  /// of them, shown as written.
  final String note;

  /// Movements the specialist ruled out: kept out of the plan.
  final InjuryPlan avoid;

  static const nothing = InjuryReturn(status: ReturnStatus.none);

  /// The returning movements are kept out and no load is suggested for
  /// them.
  bool get blocksLoad =>
      status == ReturnStatus.needsAssessment || status == ReturnStatus.paused;

  /// The start is the plain estimate, shown as one.
  bool get isEstimate => status == ReturnStatus.estimate;

  int get startPercent => (startFactor * 100).round();
}

/// The return for a player whose [returning] injuries (healed in the last
/// two weeks) were [assessed] ('yes' | 'no' | 'unsure' | null when the
/// answer predates the question), with the coach's [guide] if any and
/// whether a returning movement hurt since ([painSince]).
InjuryReturn injuryReturnOf({
  required List<String> returning,
  String? assessed,
  String playerNote = '',
  ReturnGuide? guide,
  bool painSince = false,
}) {
  if (returning.isEmpty) return InjuryReturn.nothing;
  if (painSince) {
    return InjuryReturn(status: ReturnStatus.paused, note: guide?.note ?? '');
  }
  if (guide != null) {
    if (!guide.ready) {
      return InjuryReturn(
        status: ReturnStatus.needsAssessment,
        note: guide.note,
      );
    }
    final start = (guide.startPct ?? (kReturnEstimate * 100).round()) / 100;
    final max = guide.maxPct == null ? 1.0 : guide.maxPct! / 100;
    return InjuryReturn(
      status: ReturnStatus.guided,
      startFactor: start < max ? start : max,
      note: guide.note,
      avoid: painMovementsPlan(guide.avoidMovements),
    );
  }
  if (assessed == 'yes') {
    return InjuryReturn(status: ReturnStatus.estimate, note: playerNote);
  }
  return const InjuryReturn(status: ReturnStatus.needsAssessment);
}

/// One line on where the return stands, for the player ([forCoach] false)
/// or their coach. [areas] names the injuries, [until] when the return ends.
String returnLine(
  InjuryReturn r, {
  required String areas,
  required DateTime until,
  required bool ar,
  bool forCoach = false,
}) {
  final d = '${until.day}/${until.month}';
  final note = r.note.trim().isEmpty
      ? ''
      : (ar ? ' تعليمات المختص: «${r.note.trim()}».' : ' Specialist: “${r.note.trim()}”.');
  switch (r.status) {
    case ReturnStatus.none:
      return '';
    case ReturnStatus.needsAssessment:
      return forCoach
          ? (ar
              ? 'طاب من $areas بس ما انقيّم (أو المختص قال لسا): تمارينه برّا الخطة وما في وزن مقترح. دخّل تعليمات المختص لما تتوفر.$note'
              : '$areas healed but not assessed (or the specialist said not yet): its movements are out and no weight is suggested. Enter the specialist\'s instructions when you have them.$note')
          : (ar
              ? 'تمارين $areas بتستنى فحص من مختص قبل ما ترجع — ما في وزن مقترح إلها هلق، وكوتشك بيتبلّغ.$note'
              : 'The $areas movements wait for a specialist\'s check before they come back — no weight is suggested for them yet; your coach is told.$note');
    case ReturnStatus.paused:
      return forCoach
          ? (ar
              ? 'وجع على تمرين راجع من $areas بعد ما طاب: الرجوع موقّف وتمارينه برّا لحد ما حدا يشوفه.$note'
              : 'Pain on a returning $areas movement since it healed: the return is paused, its movements are out until someone looks.$note')
          : (ar
              ? 'حسّيت بوجع على تمرين راجع من $areas: وقّفنا الرجوع وتمارينه برّا لحد ما يشوفك مختص أو كوتشك.$note'
              : 'You felt pain on a returning $areas movement: the return is paused and those movements are out until a specialist or your coach looks.$note');
    case ReturnStatus.estimate:
      return ar
          ? 'تمارين $areas رجعت بداية تقديرية ${r.startPercent}% من آخر وزن، بلا زيادة لحد $d. تقدير مش قاعدة: نزّلها إذا حسّيت بشي.$note'
          : 'The $areas movements are back at an estimated ${r.startPercent} % of the last weight, no increase until $d. An estimate, not a rule: go lower if anything feels off.$note';
    case ReturnStatus.guided:
      return ar
          ? 'تمارين $areas رجعت حسب تعليمات المختص: ${r.startPercent}% من آخر وزن كحد أعلى، بلا زيادة لحد $d.$note'
          : 'The $areas movements are back as the specialist said: ${r.startPercent} % of the last weight at most, no increase until $d.$note';
  }
}
