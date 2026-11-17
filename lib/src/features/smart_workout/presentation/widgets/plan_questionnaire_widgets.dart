import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../profile/data/body_data.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../providers/cycle_review_provider.dart';
import '../../providers/plan_questionnaire_provider.dart';
import '../../providers/split_setup_provider.dart';
import 'training_profile_form.dart';

/// Where the plan questionnaire shows up, and when (see
/// plan_questionnaire_provider.dart for what "complete" means):
///
///   • A new player meets it inside the setup wizard, before the first
///     plan — nothing else asks them.
///   • A player who already had a plan when this arrived, with something
///     missing: ONE invitation, once ever on this phone —
///     [PlanQuestionnairePrompt]. «ابدأ» opens only what is missing.
///   • After «لاحقاً», and from then on: a card on the home screen
///     ([PlanQuestionnaireHomeCard]) and the «ملفي التدريبي» section on the
///     profile ([PlanQuestionnaireProfileSection]). No box on every open.
///   • Reconfirming (a month on, or after a sore area): the same card, never
///     a popup.

/// The opening line under the card titles: the facts the player would be
/// confirming, so «كله صح» is a choice made looking at them.
String _factsLine(BodyMetrics m, SplitSetupData s, bool coachPlan) {
  String n(double v) => v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);
  return [
    if (m.weight > 0) '${n(m.weight)} ${L.t('kg', 'كغ')}',
    if (m.height > 0) '${n(m.height)} ${L.t('cm', 'سم')}',
    if (canonicalBodyGoal(m.goal).isNotEmpty) bodyGoalLabel(m.goal),
    if (!coachPlan && s.daysPerWeek > 0)
      L.t('${s.daysPerWeek} days a week', '${s.daysPerWeek} أيام بالأسبوع'),
    if (!coachPlan) s.trainingPlace == 'home' ? L.t('Home', 'بالبيت') : L.t('Gym', 'بالنادي'),
  ].join(' · ');
}

/// The same facts as [_factsLine], one chip each, with an icon that says
/// what the number is so it needs no label.
List<(DuoIcon, String)> _factItems(
    BodyMetrics m, SplitSetupData s, bool coachPlan) {
  String n(double v) => v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);
  return [
    if (m.weight > 0)
      (PhosphorIconsDuotone.scales, '${n(m.weight)} ${L.t('kg', 'كغ')}'),
    if (m.height > 0)
      (PhosphorIconsDuotone.ruler, '${n(m.height)} ${L.t('cm', 'سم')}'),
    if (canonicalBodyGoal(m.goal).isNotEmpty)
      (PhosphorIconsDuotone.flag, bodyGoalLabel(m.goal)),
    if (!coachPlan && s.daysPerWeek > 0)
      (
        PhosphorIconsDuotone.calendarBlank,
        L.t('${s.daysPerWeek} days a week', '${s.daysPerWeek} أيام بالأسبوع'),
      ),
    if (!coachPlan)
      s.trainingPlace == 'home'
          ? (PhosphorIconsDuotone.house, L.t('Home', 'بالبيت'))
          : (PhosphorIconsDuotone.barbell, L.t('Gym', 'بالنادي')),
  ];
}

Future<void> _confirmAsIs(BuildContext context, WidgetRef ref) async {
  final uid = ref.read(authStateProvider).asData?.value?.uid;
  if (uid == null) return;
  try {
    await markBodyDataConfirmed(uid);
    if (context.mounted) {
      AppSnackbar.success(context, L.t('Thanks — noted', 'تمام، انسجّلت'));
    }
  } catch (caught) {
    logIgnoredError(caught, 'smart_workout.plan_questionnaire_widgets');
    if (context.mounted) {
      AppSnackbar.show(
        context,
        L.t('Couldn\'t save — try again.', 'ما انحفظت، جرّب كمان مرة.'),
        type: SnackType.error,
      );
    }
  }
}

// ── The one-time invitation ─────────────────────────────────────────────────

/// Put once on the player's home screen (in place of the old prompt that
/// asked on every open). Asks at most ONCE on this phone, and only:
///   • a player (not staff), who
///   • already has a plan (a new one is asked inside the setup wizard), and
///   • has something missing.
/// A month-old confirmation does not open anything — that is the home card.
class PlanQuestionnairePrompt extends ConsumerStatefulWidget {
  const PlanQuestionnairePrompt({super.key});

  @override
  ConsumerState<PlanQuestionnairePrompt> createState() =>
      _PlanQuestionnairePromptState();
}

class _PlanQuestionnairePromptState
    extends ConsumerState<PlanQuestionnairePrompt> {
  static final _checked = <String>{};
  bool _scheduled = false;

  static String _key(String uid) => 'plan_questionnaire_invited_$uid';

  Future<void> _check() async {
    // Let the home screen settle and the live data arrive first.
    await Future<void>.delayed(const Duration(milliseconds: 1800));
    if (!mounted) return;
    final user = ref.read(currentUserModelProvider).asData?.value;
    if (user == null) {
      _scheduled = false; // try again on the next build
      return;
    }
    if (_checked.contains(user.uid)) return;
    if ((user.role ?? '').toLowerCase() != 'player') return;
    final q = ref.read(planQuestionnaireProvider);
    if (!q.loaded) {
      _scheduled = false; // try again on the next build
      return;
    }
    _checked.add(user.uid);
    if (q.complete || !q.hasPlan) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_key(user.uid)) ?? false) return;
      await prefs.setBool(_key(user.uid), true);
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.plan_questionnaire_widgets');
      return; // unsure whether it was shown: better not than twice
    }
    if (!mounted) return;
    final start = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _InviteSheet(q: q),
    );
    if ((start ?? false) && mounted) {
      await openPlanQuestionnaire(context, mode: QuestionnaireMode.missing);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watched so a first build before the data arrives tries again.
    final q = ref.watch(planQuestionnaireProvider);
    if (q.loaded && !_scheduled) {
      _scheduled = true;
      _check();
    }
    return const SizedBox.shrink();
  }
}

class _InviteSheet extends StatelessWidget {
  const _InviteSheet({required this.q});

  final PlanQuestionnaire q;

  @override
  Widget build(BuildContext context) {
    // Partly answered: say how little is left, and that nothing restarts.
    final total = q.coachPlan ? kQBasicItems.length : QItem.values.length;
    final partial = q.missing.length < total;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      padding: EdgeInsets.fromLTRB(6.w, 1.4.h, 6.w, 3.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 11.w,
              height: 0.55.h,
              decoration: BoxDecoration(
                color: Ax.line,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          SizedBox(height: 2.4.h),
          Center(
            child: Container(
              width: 16.w,
              height: 16.w,
              decoration: const BoxDecoration(
                color: Ax.orangeBg,
                shape: BoxShape.circle,
              ),
              child: AppGlyph(PhosphorIconsDuotone.clipboardText,
                  color: Ax.orangeText, size: 24.sp),
            ),
          ),
          SizedBox(height: 2.h),
          Text(
            L.t('Complete your details so we build a plan that fits you',
                'كمّل معلوماتك عشان نبني لك خطة مناسبة'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18.sp,
              fontWeight: FontWeight.w900,
              color: Ax.ink,
              height: 1.35,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            partial
                ? L.t(
                    'Only ${q.missing.length} left: ${q.missingText}. What you already answered is kept.',
                    'باقي ${q.missing.length} بس: ${q.missingText}. اللي جاوبته محفوظ.',
                  )
                : L.t(
                    'About two minutes: your basics, your goal and a few questions about how you train.',
                    'دقيقتين تقريباً: بياناتك الأساسية، هدفك، وكم سؤال عن تمرينك.',
                  ),
            textAlign: TextAlign.center,
            style: Ax.caption.copyWith(height: 1.55, color: Ax.inkSoft),
          ),
          SizedBox(height: 2.6.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(true),
            child: Container(
              padding: EdgeInsets.symmetric(vertical: 1.9.h),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Ax.orange,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                L.t('Start', 'ابدأ'),
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.onOrange,
                ),
              ),
            ),
          ),
          SizedBox(height: 0.6.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(false),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 1.3.h),
              child: Column(
                children: [
                  Text(
                    L.t('Later', 'لاحقاً'),
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.inkSoft,
                    ),
                  ),
                  SizedBox(height: 0.4.h),
                  Text(
                    L.t('It stays on your home screen and in your profile.',
                        'بتلاقيه بالرئيسية وبصفحة حسابي.'),
                    style: Ax.caption,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Home card ───────────────────────────────────────────────────────────────

/// On the home screen while there is something to do: «كمّل استبيانك
/// التدريبي» (missing), «سجّلت ألم» (a sore area after the last update), or
/// «راجع بيانات خطتك» (a month on). Gone once it is done — it is not a
/// banner that stays.
class PlanQuestionnaireHomeCard extends ConsumerWidget {
  const PlanQuestionnaireHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(planQuestionnaireProvider);
    if (!q.loaded || !q.hasPlan || !q.needsAttention) {
      return const SizedBox.shrink();
    }
    // The block review asks the same "has anything changed?" — one at a
    // time.
    if (q.complete &&
        q.review == QReview.due &&
        ref.watch(cycleReviewDueProvider) != null) {
      return const SizedBox.shrink();
    }
    final body = ref.watch(bodyMetricsProvider).asData?.value ?? const BodyMetrics();
    final setup = ref.watch(splitSetupDataProvider).asData?.value ?? SplitSetupData();

    final String title;
    final String text;
    final DuoIcon icon;
    final Color fg;
    final Color bg;
    final QuestionnaireMode mode;
    final String action;
    String? confirm;
    if (!q.complete) {
      title = L.t('Complete your training questionnaire', 'كمّل استبيانك التدريبي');
      text = L.t('Missing: ${q.missingText}. Your plan is built from it.',
          'ناقص: ${q.missingText}. خطتك بتنبني منه.');
      icon = PhosphorIconsDuotone.clipboardText;
      fg = Ax.orangeText;
      bg = Ax.orangeBg;
      mode = QuestionnaireMode.missing;
      action = L.t('Complete it', 'كمّله');
    } else if (q.review == QReview.pain) {
      title = L.t('You reported pain — ${q.painArea}', 'سجّلت ألم — ${q.painArea}');
      text = L.t(
          'If it is an injury, update your health check so your coach looks first.',
          'إذا إصابة، حدّث فحصك الصحي عشان مدربك يراجع أول.');
      icon = PhosphorIconsDuotone.bandaids;
      fg = Ax.warn;
      bg = Ax.warnBg;
      mode = QuestionnaireMode.review;
      action = L.t('Review', 'راجع');
      confirm = L.t('Not an injury', 'مش إصابة');
    } else {
      title = L.t('Review your plan data', 'راجع بيانات خطتك');
      final facts = _factsLine(body, setup, q.coachPlan);
      text = facts.isEmpty
          ? questionnaireUpdatedText(q.updatedAt)
          : '${questionnaireUpdatedText(q.updatedAt)} — $facts';
      icon = PhosphorIconsDuotone.listChecks;
      fg = Ax.blueText;
      bg = Ax.blueBg;
      mode = QuestionnaireMode.review;
      action = L.t('Review', 'راجع');
      confirm = L.t('All still right', 'كله صح');
    }

    return Container(
      margin: EdgeInsets.only(bottom: 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: Ax.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
                child: AppGlyph(icon, color: fg, size: 17.sp),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Ax.ink,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      text,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: Ax.muted,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.4.h),
          Row(
            children: [
              if (confirm != null) ...[
                Expanded(
                  child: _pill(
                    confirm,
                    filled: false,
                    onTap: () => _confirmAsIs(context, ref),
                  ),
                ),
                SizedBox(width: 2.w),
              ],
              Expanded(
                child: _pill(
                  action,
                  filled: true,
                  onTap: () => openPlanQuestionnaire(context, mode: mode),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Widget _pill(String label, {required bool filled, required VoidCallback onTap}) =>
    GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 1.2.h),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: filled ? Ax.orange : Ax.fill,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5.sp,
            fontWeight: FontWeight.w900,
            color: filled ? Ax.onOrange : Ax.inkSoft,
          ),
        ),
      ),
    );

// ── Profile section ─────────────────────────────────────────────────────────

/// «ملفي التدريبي» on the player's profile — always there: the state (with
/// «بيانات الخطة ناقصة» when something is missing), when it was last
/// updated, what it says, and «تعديل البيانات».
class PlanQuestionnaireProfileSection extends ConsumerWidget {
  const PlanQuestionnaireProfileSection({super.key, this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(planQuestionnaireProvider);
    if (!q.loaded) return const SizedBox.shrink();
    final user = ref.watch(currentUserModelProvider).asData?.value;
    if ((user?.role ?? '').toLowerCase() != 'player') {
      return const SizedBox.shrink();
    }
    final body = ref.watch(bodyMetricsProvider).asData?.value ?? const BodyMetrics();
    final setup = ref.watch(splitSetupDataProvider).asData?.value ?? SplitSetupData();

    final (String pill, Color fg, Color bg, DuoIcon icon) = !q.complete
        ? (L.t('Plan data missing', 'بيانات الخطة ناقصة'), Ax.orangeText,
            Ax.orangeBg, PhosphorIconsDuotone.warningCircle)
        : q.review != QReview.none
            ? (L.t('Worth a look', 'بدها مراجعة'), Ax.warn, Ax.warnBg,
                PhosphorIconsDuotone.clock)
            : (L.t('Complete', 'مكتمل'), Ax.goodText, Ax.goodBg,
                PhosphorIconsDuotone.checkCircle);
    final facts = _factItems(body, setup, q.coachPlan);

    return Container(
      margin: margin ?? EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.6.h),
      padding: EdgeInsets.all(NxSpace.md),
      decoration: Ax.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Icon tile, title over «آخر تحديث», and the state as a small
          // chip. When everything is in, «تعديل» lives up here as a quiet
          // link rather than a full-width orange button.
          Row(
            children: [
              Container(
                width: 10.w,
                height: 10.w,
                decoration: BoxDecoration(
                  color: Ax.orangeBg,
                  borderRadius: NxRadius.mdAll,
                ),
                child: AppGlyph(PhosphorIconsDuotone.identificationBadge,
                    color: Ax.orange, size: NxIconSize.md),
              ),
              SizedBox(width: NxSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      L.t('My training profile', 'ملفي التدريبي'),
                      style: Ax.heading,
                    ),
                    Text(
                      questionnaireUpdatedText(q.updatedAt),
                      style: Ax.caption,
                    ),
                  ],
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: NxSpace.xs,
                  vertical: NxSpace.xxs * 0.5,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: NxRadius.pillAll,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppGlyph(icon, size: NxIconSize.xs, color: fg),
                    SizedBox(width: NxSpace.xxs),
                    Text(
                      pill,
                      style: Ax.caption.copyWith(
                        color: fg,
                        fontWeight: NxType.emphasis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (facts.isNotEmpty) ...[
            SizedBox(height: NxSpace.md),
            Wrap(
              spacing: NxSpace.xs,
              runSpacing: NxSpace.xs,
              children: [
                for (final (factIcon, text) in facts)
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: NxSpace.sm,
                      vertical: NxSpace.xs,
                    ),
                    decoration: BoxDecoration(
                      color: Ax.fill,
                      borderRadius: NxRadius.pillAll,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppGlyph(factIcon, size: NxIconSize.sm, color: Ax.muted),
                        SizedBox(width: NxSpace.xxs),
                        Text(
                          text,
                          style: Ax.body.copyWith(fontWeight: NxType.emphasis),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          if (!q.complete) ...[
            SizedBox(height: NxSpace.sm),
            Text(
              L.t('Missing: ${q.missingText}', 'ناقص: ${q.missingText}'),
              style: Ax.caption.copyWith(
                color: Ax.orangeText,
                fontWeight: NxType.emphasis,
                height: 1.45,
              ),
            ),
          ],
          SizedBox(height: NxSpace.md),
          Container(height: 1, color: Ax.line),
          SizedBox(height: NxSpace.xs),
          // The one action row: «كمّل الناقص» stays orange while something
          // is missing; «تعديل البيانات» is a quiet line either way.
          Row(
            children: [
              if (!q.complete) ...[
                Expanded(
                  child: _pill(
                    L.t('Complete it', 'كمّل الناقص'),
                    filled: true,
                    onTap: () => openPlanQuestionnaire(context,
                        mode: QuestionnaireMode.missing),
                  ),
                ),
                SizedBox(width: NxSpace.xs),
              ],
              Expanded(
                child: Semantics(
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => openPlanQuestionnaire(context),
                    child: SizedBox(
                      height: kMinInteractiveDimension,
                      child: Row(
                        mainAxisAlignment: q.complete
                            ? MainAxisAlignment.spaceBetween
                            : MainAxisAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppGlyph(PhosphorIconsDuotone.pencilSimple,
                                  size: NxIconSize.sm, color: Ax.ink),
                              SizedBox(width: NxSpace.xs),
                              Text(
                                L.t('Edit details', 'تعديل البيانات'),
                                style: Ax.body.copyWith(
                                  fontWeight: NxType.emphasis,
                                ),
                              ),
                            ],
                          ),
                          if (q.complete)
                            // Mirrors on its own in Arabic.
                            AppGlyph(PhosphorIconsDuotone.caretRight,
                                size: NxIconSize.md,
                                color: Ax.muted),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Plan screen line ────────────────────────────────────────────────────────

/// One quiet line on the plan screen once it is complete: when the answers
/// the plan is built from were last updated, and a way to change them.
class PlanQuestionnaireUpdatedLine extends ConsumerWidget {
  const PlanQuestionnaireUpdatedLine({super.key, this.embedded = false});

  /// The foot of the «خطتك» card: no inset of its own, and no fill unless a
  /// review is due.
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(planQuestionnaireProvider);
    if (!q.loaded || !q.complete) return const SizedBox.shrink();
    final due = q.review == QReview.due;
    return Padding(
      padding: embedded
          ? EdgeInsets.zero
          : EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.6.h),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openPlanQuestionnaire(
          context,
          mode: due ? QuestionnaireMode.review : QuestionnaireMode.edit,
        ),
        child: Container(
          padding: embedded && !due
              ? EdgeInsets.symmetric(vertical: 0.4.h)
              : EdgeInsets.symmetric(horizontal: 3.6.w, vertical: 1.2.h),
          decoration: BoxDecoration(
            color: due ? Ax.warnBg : (embedded ? null : Ax.fill),
            borderRadius: BorderRadius.circular(3.5.w),
          ),
          child: Row(
            children: [
              due
                  ? AppGlyph(PhosphorIconsDuotone.clock,
                      size: 17.sp, color: Ax.warn)
                  : AppIcon(AppIcons.planCycle, size: 22.sp, tintable: false),
              SizedBox(width: 2.4.w),
              Expanded(
                child: Text(
                  L.t('Your plan data · ${questionnaireUpdatedText(q.updatedAt)}',
                      'بيانات خطتك · ${questionnaireUpdatedText(q.updatedAt)}'),
                  // Two lines allowed: at the larger size a long "updated"
                  // phrase must wrap, not lose its end to an ellipsis.
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    color: due ? Ax.warn : Ax.inkSoft,
                  ),
                ),
              ),
              Text(
                due ? L.t('Review', 'راجعها') : L.t('Edit', 'عدّل'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: due ? Ax.warn : Ax.orangeText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
