import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import '../../core/units/weight_unit.dart';
import '../../core/widgets/app_snackbar.dart';
import '../admin/data/admin_repository.dart';
import '../auth/data/auth_repository.dart';
import '../gym/models/exercise_model.dart' show cleanExerciseName;
import '../smart_workout/data/training_repository.dart';
import '../smart_workout/presentation/widgets/ai_text_sheet.dart';
import '../smart_workout/services/ai_training_text.dart' show monthlyFallback;
import '../user/models/user_model.dart';
import 'progress_report_data.dart';
import 'progress_report_pdf.dart';

/// Progress Passport: one month of a player's progress — training, body,
/// strength and the coach's note — shareable as a PDF.
///
/// The player opens it for themselves ([player] null); a coach opens it from
/// the player's page with [player] set, and can write the month's note.
class ProgressReportScreen extends ConsumerStatefulWidget {
  const ProgressReportScreen({super.key, this.player});
  final UserModel? player;

  @override
  ConsumerState<ProgressReportScreen> createState() =>
      _ProgressReportScreenState();
}

class _ProgressReportScreenState extends ConsumerState<ProgressReportScreen> {
  late String _month = monthKey(DateTime.now());
  final _noteCtrl = TextEditingController();
  String? _noteLoadedFor;
  bool _savingNote = false;
  bool _sharing = false;

  /// The month whose AI summary was asked for (on demand — it costs a call).
  String? _summaryFor;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  List<String> get _months {
    final now = DateTime.now();
    return [for (var i = 0; i < 6; i++) monthKey(DateTime(now.year, now.month - i))];
  }

  String _name(UserModel p) {
    final n = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    return n.isEmpty ? p.email.split('@').first : n;
  }

  String _monthLabel(String key) {
    if (L.isAr) return monthTitleAr(key);
    final d = monthStart(key);
    const en = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep',
        'Oct', 'Nov', 'Dec'];
    return '${en[d.month - 1]} ${d.year}';
  }

  static String _kg(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

  /// A TRAINING weight (stored in kg) in the reader's unit. Body weight
  /// and muscle mass stay in kg — they use [_kg].
  String _tw(double kg) => ref.read(weightUnitProvider).show(kg);
  String get _twUnit => ref.read(weightUnitProvider).word;

  @override
  Widget build(BuildContext context) {
    ref.watch(weightUnitProvider); // redraw training weights when kg|lb flips
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final player = widget.player ?? me;
    if (player == null) {
      return const Scaffold(
        backgroundColor: Hp.ground,
        body: Center(child: CircularProgressIndicator(color: Hp.orange)),
      );
    }
    final coachView = me != null && me.uid != player.uid;
    final async = ref.watch(progressReportProvider((player.uid, _month)));
    final gymId = player.gymId;
    final gymName = gymId == null || gymId.isEmpty
        ? ''
        : (() {
            final g = ref.watch(gymInfoProvider(gymId)).asData?.value ??
                const <String, dynamic>{};
            return (g['name'] as String?) ?? (g['gymName'] as String?) ?? '';
          })();

    // Seed the note editor once per month loaded.
    final r = async.asData?.value;
    if (coachView && r != null && _noteLoadedFor != r.month) {
      _noteLoadedFor = r.month;
      _noteCtrl.text = r.note?.text ?? '';
    }

    return Scaffold(
      backgroundColor: Hp.ground,
      // The navy hero (name + month chips) is pinned; only the report scrolls.
      body: Column(
        children: [
          _hero(context, player),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 4.h),
            child: async.when(
              loading: () => Padding(
                padding: EdgeInsets.symmetric(vertical: 10.h),
                child: const Center(
                  child: CircularProgressIndicator(color: Hp.orange),
                ),
              ),
              error: (e, _) => _card(
                child: Text(
                  L.t('Could not load the report.', 'تعذّر تحميل التقرير.'),
                  style: Hp.body,
                ),
              ),
              data: (r) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _training(r),
                  SizedBox(height: 1.6.h),
                  _body(r),
                  SizedBox(height: 1.6.h),
                  _strength(r),
                  if (r.hasTraining) ...[
                    SizedBox(height: 1.6.h),
                    _aiSummary(r, player.uid, coachView),
                  ],
                  SizedBox(height: 1.6.h),
                  _note(r, coachView, me),
                  SizedBox(height: 2.4.h),
                  _shareButton(r, player, gymName),
                ],
              ),
            ),
          ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Hero ──────────────────────────────────────────────────────────────────
  Widget _hero(BuildContext context, UserModel player) {
    final top = MediaQuery.of(context).padding.top;
    return Container(
      padding: EdgeInsets.fromLTRB(4.w, top + 1.h, 4.w, 2.2.h),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(7.w)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: Container(
                  width: 10.w,
                  height: 10.w,
                  decoration: const BoxDecoration(
                    color: Hp.heroRaised,
                    shape: BoxShape.circle,
                  ),
                  child: AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                      color: Colors.white, size: 17.sp),
                ),
              ),
              SizedBox(width: 3.w),
              Text(
                L.t('Progress report', 'تقرير التقدّم'),
                style: TextStyle(
                  color: Hp.onHeroMuted,
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.6.h),
          Text(
            _name(player),
            style: TextStyle(
              color: Colors.white,
              fontSize: 24.sp,
              fontWeight: FontWeight.w900,
            ),
          ),
          SizedBox(height: 1.6.h),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final m in _months) ...[
                  GestureDetector(
                    onTap: () => setState(() => _month = m),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                          horizontal: 3.6.w, vertical: 0.9.h),
                      decoration: BoxDecoration(
                        color: m == _month ? Hp.orange : Hp.heroRaised,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        m == monthKey(DateTime.now())
                            ? L.t('This month', 'هالشهر')
                            : _monthLabel(m),
                        style: TextStyle(
                          color: m == _month ? Hp.onOrange : Colors.white,
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Building blocks ───────────────────────────────────────────────────────
  Widget _card({required Widget child, String? title, Color? tint}) => Container(
    padding: EdgeInsets.all(4.w),
    decoration: Hp.card.copyWith(color: tint),
    child: title == null
        ? child
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Hp.heading),
              SizedBox(height: 1.2.h),
              child,
            ],
          ),
  );

  Widget _empty(String text) => Text(text, style: Hp.caption);

  Widget _stat(String value, String label, {String? sub, Color? subColor}) =>
      Expanded(
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.4.h, horizontal: 2.w),
          decoration: BoxDecoration(
            color: Hp.fill,
            borderRadius: BorderRadius.circular(3.w),
          ),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 19.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                  ),
                ),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
              ),
              if (sub != null)
                Text(
                  sub,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: subColor ?? Hp.muted,
                  ),
                ),
            ],
          ),
        ),
      );

  // ── Training ──────────────────────────────────────────────────────────────
  Widget _training(ProgressReport r) {
    if (!r.hasTraining) {
      return _card(
        title: L.t('Training', 'الالتزام بالتمرين'),
        child: _empty(L.t('No sessions logged this month.',
            'ما في جلسات مسجّلة بهالشهر.')),
      );
    }
    final delta = r.sessions - r.prevSessions;
    final completion = r.setCompletion;
    return _card(
      title: L.t('Training', 'الالتزام بالتمرين'),
      child: Column(
        children: [
          Row(
            children: [
              _stat(
                '${r.sessions}',
                L.t('sessions', 'جلسة'),
                sub: r.prevSessions == 0
                    ? null
                    : '${delta >= 0 ? '+' : '−'}${delta.abs()} ${L.t('vs last month', 'عن الشهر الماضي')}',
                subColor: delta >= 0 ? Hp.goodText : Hp.warn,
              ),
              SizedBox(width: 2.w),
              _stat('${r.activeWeeks}/${r.weeks}',
                  L.t('weeks trained', 'أسابيع فيها تمرين')),
            ],
          ),
          SizedBox(height: 1.h),
          Row(
            children: [
              _stat(
                completion == null ? '—' : '${(completion * 100).round()}%',
                L.t('sets completed', 'الجولات المكتملة'),
              ),
              SizedBox(width: 2.w),
              _stat(
                r.volumeKg <= 0
                    ? '—'
                    : ref.read(weightUnitProvider).fromKg(r.volumeKg).round().toString(),
                L.t('total volume (${ref.read(weightUnitProvider).label})', 'الحجم الكلي ($_twUnit)'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Body ──────────────────────────────────────────────────────────────────
  Widget _body(ProgressReport r) {
    final last = r.lastMeasured;
    final stale = last == null || daysSince(last) > 30;
    final lastLine = last == null
        ? L.t('No measurements logged yet.', 'ما في قياسات مسجّلة لسا.')
        : L.t('Last measured ${dayKeyOf(last)} (${daysSince(last)} days ago)',
            'آخر قياس: ${dayKeyOf(last)} (قبل ${daysSince(last)} يوم)');

    Widget row(String label, double? a, double b, String unit,
        {required bool downIsGood}) {
      if (b <= 0) return const SizedBox.shrink();
      final has = a != null && a > 0;
      final d = has ? b - a : 0.0;
      final good = d == 0 ? null : ((d < 0) == downIsGood);
      return Padding(
        padding: EdgeInsets.only(bottom: 1.h),
        child: Row(
          children: [
            Expanded(child: Text(label, style: Hp.body)),
            if (has) ...[
              Text('${_kg(a)}$unit', style: Hp.caption),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 1.5.w),
                child: AppGlyph(
                  PhosphorIconsDuotone.arrowRight,
                  size: 12.sp,
                  color: Hp.faint,
                ),
              ),
            ],
            Text(
              '${_kg(b)}$unit',
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: Hp.ink,
              ),
            ),
            if (has && d != 0) ...[
              SizedBox(width: 2.w),
              Text(
                '${d > 0 ? '+' : '−'}${_kg(d.abs())}',
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w800,
                  color: good ?? false ? Hp.goodText : Hp.warn,
                ),
              ),
            ],
          ],
        ),
      );
    }

    final s = r.bodyStart;
    final e = r.bodyEnd;
    return _card(
      title: L.t('Body', 'القياسات'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (e == null)
            _empty(L.t('No measurements this month.', 'ما في قياسات بهالشهر.'))
          else ...[
            row(L.t('Weight', 'الوزن'), s?.weight, e.weight, L.t(' kg', ' كغ'),
                downIsGood: true),
            row(L.t('Body fat', 'نسبة الدهون'), s?.bodyFat, e.bodyFat, '%',
                downIsGood: true),
            row(L.t('Muscle mass', 'الكتلة العضلية'), s?.muscleMass,
                e.muscleMass, L.t(' kg', ' كغ'),
                downIsGood: false),
          ],
          SizedBox(height: 0.6.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
            decoration: BoxDecoration(
              color: stale ? Hp.warnBg : Hp.fill,
              borderRadius: BorderRadius.circular(2.5.w),
            ),
            child: Row(
              children: [
                AppGlyph(PhosphorIconsDuotone.scales,
                    size: 14.sp, color: stale ? Hp.warn : Hp.muted),
                SizedBox(width: 2.w),
                Expanded(
                  child: Text(
                    stale && last != null
                        ? '$lastLine · ${L.t('update it for a sharper report', 'حدّث قياساتك لتقرير أدق')}'
                        : lastLine,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      color: stale ? Hp.warn : Hp.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Strength ──────────────────────────────────────────────────────────────
  Widget _strength(ProgressReport r) {
    if (r.lifts.isEmpty && r.prs.isEmpty) {
      return _card(
        title: L.t('Lifts', 'أرقام التمرين'),
        child: _empty(L.t('No weights logged this month.',
            'ما في أوزان مسجّلة بهالشهر.')),
      );
    }
    return _card(
      title: L.t('Lifts', 'أرقام التمرين'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (r.prs.isNotEmpty) ...[
            Text(
              L.t('New personal records', 'أرقام شخصية جديدة'),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w800,
                color: Hp.orangeText,
              ),
            ),
            SizedBox(height: 0.8.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 0.8.h,
              children: [
                for (final p in r.prs.take(6))
                  Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: 3.w, vertical: 0.6.h),
                    decoration: BoxDecoration(
                      color: Hp.orangeBg,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '\u2066${p.name}\u2069 · ${_tw(p.weight)} $_twUnit',
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.orangeText,
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 1.6.h),
          ],
          for (final l in r.lifts.take(8))
            Padding(
              padding: EdgeInsets.only(bottom: 1.h),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Hp.body,
                    ),
                  ),
                  Text(
                    '${_tw(l.best)} $_twUnit',
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(
                    width: 16.w,
                    child: Text(
                      l.gain == null || l.gain == 0
                          ? ''
                          : '${l.gain! > 0 ? '+' : '−'}${_tw(l.gain!.abs())}',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: (l.gain ?? 0) > 0 ? Hp.goodText : Hp.warn,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (r.lifts.any((l) => l.prevBest != null))
            Text(
              L.t('Change is against last month\'s best.',
                  'الفرق مقارنة بأفضل وزن بالشهر الماضي.'),
              style: Hp.caption,
            ),
        ],
      ),
    );
  }

  // ── Coach note ────────────────────────────────────────────────────────────
  /// The month in a few sentences — the AI only summarizes the numbers
  /// above; it doesn't suggest plan changes.
  Widget _aiSummary(ProgressReport r, String uid, bool coachView) {
    final facts = <String, dynamic>{
      'month': r.month,
      'sessions': r.sessions,
      'prevSessions': r.prevSessions,
      'activeWeeks': r.activeWeeks,
      'weeks': r.weeks,
      if (r.setCompletion != null)
        'setCompletionPct': (r.setCompletion! * 100).round(),
      'volumeKg': r.volumeKg.round(),
      'prevVolumeKg': r.prevVolumeKg.round(),
      'topLifts': [
        for (final l in r.lifts.take(5))
          {
            'name': cleanExerciseName(l.name),
            'bestKg': l.best,
            if (l.gain != null) 'gainKg': l.gain,
          },
      ],
      'prCount': r.prs.length,
      if (r.bodyStart != null && r.bodyEnd != null) ...{
        'bodyWeightStartKg': r.bodyStart!.weight,
        'bodyWeightEndKg': r.bodyEnd!.weight,
      },
    };
    final open = _summaryFor == r.month;
    return _card(
      title: L.t('Your month in a few words', 'شهرك بكم كلمة'),
      child: open
          ? AiTextBody(
              key: ValueKey('summary_${r.month}'),
              title: '',
              kind: 'monthly',
              facts: facts,
              fallback: monthlyFallback(facts),
              forUid: coachView ? uid : null,
              cacheKey: r.month,
              inSheet: false,
            )
          : Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => setState(() => _summaryFor = r.month),
                icon: const AppGlyph(PhosphorIconsDuotone.sparkle),
                label: Text(L.t('Summarize this month', 'لخّصلي الشهر')),
              ),
            ),
    );
  }

  Widget _note(ProgressReport r, bool coachView, UserModel? me) {
    if (!coachView) {
      return _card(
        title: L.t('Coach\'s note', 'ملاحظة المدرب'),
        child: r.note == null
            ? _empty(L.t('No note from your coach for this month yet.',
                'ما في ملاحظة من المدرب لهالشهر لسا.'))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.note!.text, style: Hp.body.copyWith(height: 1.5)),
                  if (r.note!.coachName.isNotEmpty) ...[
                    SizedBox(height: 0.8.h),
                    Text('— ${r.note!.coachName}', style: Hp.caption),
                  ],
                ],
              ),
      );
    }
    return _card(
      title: L.t('Your note for this month', 'ملاحظتك لهالشهر'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _noteCtrl,
            maxLines: 5,
            minLines: 3,
            maxLength: 1500,
            style: Hp.body,
            decoration: InputDecoration(
              hintText: L.t(
                'What went well, what to focus on next month…',
                'شو كان منيح، وعلى شو نركّز الشهر الجاي…',
              ),
              hintStyle: Hp.caption,
              filled: true,
              fillColor: Hp.fill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(3.w),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          SizedBox(height: 0.8.h),
          ElevatedButton(
            onPressed: _savingNote || me == null
                ? null
                : () => _saveNote(r.month, me),
            style: ElevatedButton.styleFrom(
              backgroundColor: Hp.ink,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: EdgeInsets.symmetric(vertical: 1.4.h),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(3.w),
              ),
            ),
            child: Text(
              _savingNote
                  ? L.t('Saving…', 'عم نحفظ…')
                  : L.t('Save and notify the player', 'احفظ وبلّغ اللاعب'),
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveNote(String month, UserModel me) async {
    final text = _noteCtrl.text.trim();
    if (text.isEmpty) {
      AppSnackbar.auto(context, L.t('Write the note first.', 'اكتب الملاحظة أول.'));
      return;
    }
    setState(() => _savingNote = true);
    try {
      await saveProgressNote(
        ref.read(trainingRepositoryProvider),
        playerId: widget.player!.uid,
        month: month,
        note: text,
        coachId: me.uid,
        coachName: _name(me),
      );
      ref.invalidate(progressReportProvider((widget.player!.uid, month)));
      if (mounted) {
        AppSnackbar.auto(context, L.t('Saved ✅', 'تم الحفظ ✅'));
      }
    } catch (e) {
      if (mounted) {
        AppSnackbar.auto(context, L.t('Could not save: $e', 'ما انحفظت: $e'));
      }
    } finally {
      if (mounted) setState(() => _savingNote = false);
    }
  }

  // ── Share ─────────────────────────────────────────────────────────────────
  Widget _shareButton(ProgressReport r, UserModel player, String gymName) {
    return GestureDetector(
      onTap: _sharing
          ? null
          : () async {
              setState(() => _sharing = true);
              try {
                await shareProgressReportPdf(
                  r: r,
                  playerName: _name(player),
                  gymName: gymName,
                  coachName: player.assignedCoachName ?? '',
                  unit: ref.read(weightUnitProvider),
                );
              } catch (e) {
                if (mounted) {
                  AppSnackbar.auto(context,
                      L.t('Could not create the PDF.', 'ما قدرنا نعمل الملف.'));
                }
              } finally {
                if (mounted) setState(() => _sharing = false);
              }
            },
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 1.8.h),
        decoration: BoxDecoration(
          color: Hp.orange,
          borderRadius: BorderRadius.circular(4.w),
          boxShadow: Hp.orangeShadow,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_sharing)
              SizedBox(
                width: 16.sp,
                height: 16.sp,
                child: const CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Hp.onOrange,
                ),
              )
            else
              AppGlyph(PhosphorIconsDuotone.export, color: Hp.onOrange, size: 17.sp),
            SizedBox(width: 2.5.w),
            Text(
              L.t('Share report (PDF)', 'شارك التقرير (PDF)'),
              style: TextStyle(
                color: Hp.onOrange,
                fontSize: 14.sp,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
