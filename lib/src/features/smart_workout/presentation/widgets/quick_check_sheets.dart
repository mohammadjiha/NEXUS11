import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../user/data/user_repository.dart';
import '../../../user/models/user_model.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../services/readiness.dart';

/// The two short question sheets of the workout tab: «جاهز اليوم؟» before a
/// session and «رجعت بعد انقطاع؟» after a break. One tap per question; the
/// sheet moves on by itself.

Future<T?> _sheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (_) => child,
    );

/// One question: a title, a line under it, and its answers.
class _Step extends StatelessWidget {
  const _Step({
    required this.title,
    required this.children,
    this.subtitle,
    this.step,
    this.footer,
  });

  final String title;
  final String? subtitle;

  /// "1/3" — how far along, so three questions don't feel like ten.
  final String? step;
  final List<Widget> children;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.ink,
                    ),
                  ),
                ),
                if (step != null)
                  Text(
                    step!,
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.muted,
                    ),
                  ),
              ],
            ),
            if (subtitle != null) ...[
              SizedBox(height: 0.5.h),
              Text(
                subtitle!,
                style:
                    TextStyle(fontSize: 13.5.sp, color: Hp.muted, height: 1.45),
              ),
            ],
            SizedBox(height: 2.h),
            ...children,
            if (footer != null) ...[SizedBox(height: 0.6.h), footer!],
          ],
        ),
      );
}

Widget _option(
  DuoIcon icon,
  String label, {
  required VoidCallback onTap,
  String? hint,
  bool primary = false,
}) =>
    Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: InkWell(
        borderRadius: BorderRadius.circular(3.5.w),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
          decoration: BoxDecoration(
            color: primary ? Hp.orangeBg : Hp.fill,
            borderRadius: BorderRadius.circular(3.5.w),
          ),
          child: Row(
            children: [
              AppGlyph(icon, size: 19.sp, color: Hp.orangeText),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    if (hint != null)
                      Text(
                        hint,
                        style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

Widget _regions(void Function(String id) picked) => Wrap(
      spacing: 2.w,
      runSpacing: 1.h,
      children: [
        for (final r in kPainRegions)
          ActionChip(
            label: Text(L.isAr ? r.ar : r.en, style: TextStyle(fontSize: 14.sp)),
            onPressed: () => picked(r.id),
          ),
        ActionChip(
          label: Text(L.t('Somewhere else', 'مكان ثاني'),
              style: TextStyle(fontSize: 14.sp)),
          onPressed: () => picked(''),
        ),
      ],
    );

String painRegionLabel(String id) {
  for (final r in kPainRegions) {
    if (r.id == id) return L.isAr ? r.ar : r.en;
  }
  return '';
}

/// The area's Arabic name, for the coach's notice (always Arabic).
String painRegionLabelAr(String id) =>
    kPainRegions.where((r) => r.id == id).firstOrNull?.ar ?? '';

/// A notice to [me]'s coach (none assigned: nothing), opening the coach's
/// monitoring. [body] gets the player's name in front. Best-effort: never
/// throws. Takes the user and repository rather than a ref, so it can run
/// after the screen that asked has closed.
Future<void> tellCoach(
  UserRepository users,
  UserModel? me, {
  required String title,
  required String body,
}) async {
  final coachUid = me?.assignedCoachUid;
  if (me == null || coachUid == null || coachUid.isEmpty) return;
  final name = '${me.firstName ?? ''} ${me.lastName ?? ''}'.trim();
  try {
    await users.sendInAppNotification(coachUid, {
      'title': title,
      'body': '${name.isEmpty ? 'أحد لاعبيك' : name} $body',
      'type': 'workout_skip',
      'route': '/coach_monitoring',
      'playerId': me.uid,
      'read': false,
      'senderId': me.uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
  } catch (e, st) {
    reportSilentError(e, st, 'workout.quickCheck.notifyCoach');
  }
}

// ── «جاهز اليوم؟» ──────────────────────────────────────────────────────────

/// What the player chose after the readiness questions.
enum ReadinessChoice { asPlanned, lighter, rest }

class ReadinessOutcome {
  const ReadinessOutcome(this.readiness, this.choice);
  final Readiness readiness;
  final ReadinessChoice choice;
}

/// Asks the three readiness questions. Null = skipped (the session goes as
/// planned). [coachPlan] only changes the wording.
Future<ReadinessOutcome?> askReadiness(
  BuildContext context, {
  bool coachPlan = false,
}) =>
    _sheet(context, _ReadinessSheet(coachPlan: coachPlan));

class _ReadinessSheet extends StatefulWidget {
  const _ReadinessSheet({required this.coachPlan});
  final bool coachPlan;

  @override
  State<_ReadinessSheet> createState() => _ReadinessSheetState();
}

class _ReadinessSheetState extends State<_ReadinessSheet> {
  int _step = 0;
  int _sleep = 0;
  int _energy = 0;
  int _soreness = 0;
  bool _pain = false;
  String _region = '';
  int _illness = 0;

  Readiness get _r => Readiness(
        sleep: _sleep,
        energy: _energy,
        soreness: _soreness,
        pain: _pain,
        painRegion: _region,
        illness: _illness,
      );

  void _done(ReadinessChoice c) =>
      Navigator.pop(context, ReadinessOutcome(_r, c));

  /// After the last question: straight in when all is well, otherwise the
  /// suggestion.
  void _finish() {
    if (!_pain && _illness == 0 && _r.verdict == ReadinessVerdict.go) {
      _done(ReadinessChoice.asPlanned);
    } else {
      setState(() => _step = 4);
    }
  }

  Widget _skip() => TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(
          L.t('Skip — start as planned', 'تخطّي — بلّش متل ما هو'),
          style: TextStyle(fontSize: 13.5.sp, color: Hp.muted),
        ),
      );

  @override
  Widget build(BuildContext context) {
    switch (_step) {
      case 0:
        return _Step(
          title: L.t('How did you sleep?', 'كيف نمت مبارح؟'),
          subtitle: L.t('Three quick taps so today fits how you feel.',
              'تلت كبسات سريعة لتكون الحصة على قد حالك اليوم.'),
          step: '1/3',
          footer: _skip(),
          children: [
            for (final (i, icon, en, ar) in [
              (0, PhosphorIconsDuotone.moon, 'Well', 'منيح'),
              (1, PhosphorIconsDuotone.moon, 'A bit short', 'قليل شوي'),
              (2, PhosphorIconsDuotone.moon, 'Badly', 'سيء'),
            ])
              _option(icon, L.t(en, ar), onTap: () {
                _sleep = i;
                setState(() => _step = 1);
              }),
          ],
        );
      case 1:
        return _Step(
          title: L.t('Your energy now?', 'طاقتك هلّق؟'),
          step: '2/3',
          footer: _skip(),
          children: [
            for (final (i, icon, en, ar) in [
              (0, PhosphorIconsDuotone.lightning, 'High', 'عالية'),
              (1, PhosphorIconsDuotone.batteryHigh, 'Normal', 'عادية'),
              (2, PhosphorIconsDuotone.batteryLow, 'Drained', 'تعبان'),
            ])
              _option(icon, L.t(en, ar), onTap: () {
                _energy = i;
                setState(() => _step = 2);
              }),
            // Ill is not tired: its own question, its own rules.
            _option(PhosphorIconsDuotone.thermometer,
                L.t('I feel ill', 'حاسس حالي مريض'), onTap: () {
              _energy = 2;
              setState(() => _step = 5);
            }),
          ],
        );
      case 5:
        return _Step(
          title: L.t('What do you have?', 'شو حاسس؟'),
          subtitle: L.t('Pick the closest. This is not a diagnosis.',
              'اختار الأقرب. هذا مش تشخيص.'),
          children: [
            _option(PhosphorIconsDuotone.virus,
                L.t('A head cold', 'رشح خفيف'),
                hint: L.t('Runny nose or a mild sore throat, nothing else',
                    'سيلان أنف أو حلق خفيف بس'), onTap: () {
              _illness = 1;
              setState(() => _step = 2);
            }),
            _option(PhosphorIconsDuotone.thermometerHot,
                L.t('Fever or body aches', 'حرارة أو وجع بالجسم'),
                hint: L.t('Or chest congestion, vomiting or diarrhoea',
                    'أو احتقان بالصدر، استفراغ أو إسهال'), onTap: () {
              _illness = 2;
              setState(() => _step = 4);
            }),
            _option(PhosphorIconsDuotone.heartbeat,
                L.t('Chest pain, breathless or dizzy',
                    'ألم صدر، ضيق نفس أو دوخة'),
                hint: L.t('Or a racing / irregular heartbeat',
                    'أو خفقان أو نبض مش منتظم'), onTap: () {
              _illness = 3;
              setState(() => _step = 4);
            }),
          ],
        );
      case 2:
        return _Step(
          title: L.t('How do your muscles feel?', 'كيف عضلاتك؟'),
          step: '3/3',
          footer: _skip(),
          children: [
            _option(PhosphorIconsDuotone.smiley,
                L.t('Fresh', 'مرتاحة'), onTap: () {
              _soreness = 0;
              _finish();
            }),
            _option(PhosphorIconsDuotone.smileyMeh,
                L.t('A little stiff', 'شد خفيف'), onTap: () {
              _soreness = 1;
              _finish();
            }),
            _option(PhosphorIconsDuotone.smileySad,
                L.t('Very sore', 'شد قوي'), onTap: () {
              _soreness = 2;
              _finish();
            }),
            _option(PhosphorIconsDuotone.bandaids, L.t('Something hurts', 'في شي بيوجعني'),
                hint: L.t('Pain, not soreness', 'وجع، مش شد عضل'), onTap: () {
              _soreness = 1;
              _pain = true;
              setState(() => _step = 3);
            }),
          ],
        );
      case 3:
        return _Step(
          title: L.t('Where does it hurt?', 'وين بيوجعك؟'),
          children: [
            _regions((id) {
              _region = id;
              _finish();
            }),
          ],
        );
      default:
        final r = _r;
        if (r.verdict == ReadinessVerdict.medical ||
            r.verdict == ReadinessVerdict.sick) {
          final medical = r.verdict == ReadinessVerdict.medical;
          return _Step(
            title: medical
                ? L.t('No training today — get checked',
                    'لا تمرين اليوم — لازم تنفحص')
                : L.t('Today is for getting better', 'اليوم للتعافي'),
            subtitle: medical
                ? L.t(
                    'Chest pain, shortness of breath, dizziness or an irregular heartbeat need a doctor before any exercise. If it is happening now or is severe, call emergency services.',
                    'ألم الصدر أو ضيق النفس أو الدوخة أو عدم انتظام النبض بدهم طبيب قبل أي تمرين. إذا هلّق صاير أو قوي، اتصل بالطوارئ.',
                  )
                : L.t(
                    'With a fever or whole-body symptoms, training adds stress your body needs for recovery. Rest, and come back once you have been fever-free for a day or two — the first sessions back start lighter.',
                    'مع الحرارة أو الأعراض بكل الجسم، التمرين بيزيد الضغط على جسمك وهو بحاجة يتعافى. ارتاح، وارجع بعد يوم أو يومين بدون حرارة — وأول جلسات الرجعة بتكون أخف.',
                  ),
            children: [
              _option(PhosphorIconsDuotone.bed, L.t('Rest today', 'ارتاح اليوم'),
                  primary: true, onTap: () => _done(ReadinessChoice.rest)),
            ],
          );
        }
        final lighterOffered = r.verdict != ReadinessVerdict.go;
        final where = painRegionLabel(r.painRegion);
        final why = [for (final x in r.reasons) L.t(x.en, x.ar)];
        final lines = [
          if (why.isNotEmpty)
            L.t('Why: ${why.join(', ')}.', 'ليش: ${why.join('، ')}.'),
          if (r.pain)
            where.isEmpty
                ? L.t(
                    "Stop any movement that hurts today. ${widget.coachPlan ? 'Your coach' : 'Your coach, if you have one,'} is told so they can look at it.",
                    'وقّف أي حركة بتوجعك اليوم. ${widget.coachPlan ? 'مدربك' : 'مدربك (إذا عندك)'} وصله خبر ليراجع.',
                  )
                : L.t(
                    "Today's movements that load the $where are out${widget.coachPlan ? '' : ', and your plan rests it for two weeks'}. Your coach is told so they can look at it.",
                    'الحركات اللي بتضغط على $where طلعت من حصة اليوم${widget.coachPlan ? '' : '، وخطتك بتريّحها أسبوعين'}. ومدربك وصله خبر ليراجع.',
                  ),
          if (lighterOffered)
            L.t(
              'A tired day: a lighter session works better than a bad one — one set fewer, one more rep in reserve, no weight increase. Or start as planned: feeling tired is not always performing worse, and if the first set is harder than it should be, the app suggests easing off.',
              'يوم تعب: حصة أخف أحسن من حصة سيئة — جولة أقل بكل تمرين، عدّة زيادة بالخزان، وبدون زيادة وزن. أو ابدأ متل ما هي: الإحساس بالتعب مش دايماً أداء أضعف، وإذا أول جولة طلعت أصعب من المطلوب التطبيق بيقترح تخفيف.',
            ),
          // A head cold can be passed on: the gym is shared.
          if (_illness == 1)
            L.t(
              'If it could be contagious, think of the others at the gym: wipe the equipment, or train at home today.',
              'إذا ممكن يكون معدي، فكّر بالناس بالنادي: امسح الأجهزة بعدك، أو تمرّن بالبيت اليوم.',
            ),
        ];
        return _Step(
          title: r.pain
              ? L.t("Let's look after it", 'خلّينا ندير بالنا')
              : L.t('Take it easier today?', 'نخففها اليوم؟'),
          subtitle: lines.join('\n\n'),
          children: [
            if (lighterOffered)
              _option(PhosphorIconsDuotone.trendDown,
                  L.t('Yes, lighter today', 'إيه، خففها اليوم'),
                  primary: true,
                  onTap: () => _done(ReadinessChoice.lighter)),
            if (r.verdict == ReadinessVerdict.rest || r.pain)
              _option(PhosphorIconsDuotone.bed, L.t('Rest today', 'ارتاح اليوم'),
                  hint: L.t('The workout waits for your next day',
                      'التمرين بيستناك لليوم الجاي'),
                  onTap: () => _done(ReadinessChoice.rest)),
            _option(
              PhosphorIconsDuotone.play,
              r.pain && !lighterOffered
                  ? L.t('Start', 'بلّش')
                  : L.t('No, as planned', 'لا، متل ما هي'),
              primary: !lighterOffered,
              onTap: () => _done(ReadinessChoice.asPlanned),
            ),
          ],
        );
    }
  }
}

// ── «رجعت بعد انقطاع؟» ─────────────────────────────────────────────────────

class ComebackAnswer {
  const ComebackAnswer({
    required this.reason,
    required this.tired,
    required this.pain,
    this.region = '',
  });

  /// 'busy' | 'sick' | 'injury'.
  final String reason;
  final bool tired;
  final bool pain;

  /// Where it hurts (a PainRegion id, '' = elsewhere), when [pain].
  final String region;

  /// What the coach should look at: pain now, or a break for an injury.
  bool get coachReview => pain || reason == 'injury';
}

/// The two questions after a break of [days] days. Null = closed.
Future<ComebackAnswer?> askComeback(BuildContext context, {required int days}) =>
    _sheet(context, _ComebackSheet(days: days));

class _ComebackSheet extends StatefulWidget {
  const _ComebackSheet({required this.days});
  final int days;

  @override
  State<_ComebackSheet> createState() => _ComebackSheetState();
}

class _ComebackSheetState extends State<_ComebackSheet> {
  int _step = 0;
  String _reason = 'busy';

  @override
  Widget build(BuildContext context) {
    switch (_step) {
      case 0:
        return _Step(
          title: L.t('Why the break?', 'ليش انقطعت؟'),
          subtitle: L.t(
            '${widget.days} days since your last workout. Two questions and the way back is set.',
            '${widget.days} يوم من آخر تمرين. سؤالين وبنرتّبلك الرجعة.',
          ),
          step: '1/2',
          children: [
            for (final (id, icon, en, ar) in [
              ('busy', PhosphorIconsDuotone.briefcase, 'Busy / travelling',
                  'انشغلت أو سافرت'),
              ('sick', PhosphorIconsDuotone.thermometer, 'I was sick', 'كنت مريض'),
              ('injury', PhosphorIconsDuotone.bandaids, 'An injury', 'إصابة'),
            ])
              _option(icon, L.t(en, ar), onTap: () {
                _reason = id;
                setState(() => _step = 1);
              }),
          ],
        );
      case 1:
        return _Step(
          title: L.t('How do you feel now?', 'كيف حاسس حالك هلّق؟'),
          step: '2/2',
          children: [
            _option(PhosphorIconsDuotone.smiley,
                L.t('Fine, ready', 'تمام، جاهز'),
                onTap: () => Navigator.pop(
                    context,
                    ComebackAnswer(
                        reason: _reason, tired: false, pain: false))),
            _option(PhosphorIconsDuotone.batteryMedium, L.t('A bit tired', 'تعبان شوي'),
                hint: L.t('The way back starts a notch lighter',
                    'الرجعة بتبلّش أخف بدرجة'),
                onTap: () => Navigator.pop(
                    context,
                    ComebackAnswer(
                        reason: _reason, tired: true, pain: false))),
            _option(PhosphorIconsDuotone.bandaids,
                L.t('Something still hurts', 'لسا في شي بيوجعني'),
                hint: L.t('Your coach looks at it', 'مدربك بيراجعها'),
                onTap: () => setState(() => _step = 2)),
          ],
        );
      default:
        return _Step(
          title: L.t('Where does it hurt?', 'وين بيوجعك؟'),
          children: [
            _regions((id) => Navigator.pop(
                  context,
                  ComebackAnswer(
                      reason: _reason, tired: true, pain: true, region: id),
                )),
          ],
        );
    }
  }
}
