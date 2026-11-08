import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/utils/image_decode.dart';
import '../../../core/utils/subscription_action.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../auth/data/auth_repository.dart';
import '../../gym/models/exercise_model.dart';
import '../../smart_workout/models/routine_model.dart';
import '../../smart_workout/presentation/widgets/exercise_video_sheet.dart';
import '../../smart_workout/presentation/widgets/plan_suggestions_panel.dart'
    show muscleLabel;
import '../../smart_workout/providers/exercise_media_provider.dart';
import '../../smart_workout/providers/week_pool_provider.dart';
import '../data/machines_repository.dart';
import '../models/machine_models.dart';
import '../services/machine_matching.dart';
import 'gym_machines_screen.dart'
    show MachinePhoto, machineStatusColors, machineStatusLabel, machineTypeName;
import 'machine_exercise_screen.dart';

/// What the player chose on a machine from inside a session: use [machine]
/// for [exercise] — today's own, or ([swapped]) one of its approved
/// alternatives done on this machine.
class MachineChoice {
  const MachineChoice(this.machine, this.exercise, {this.swapped = false});
  final GymMachine machine;
  final String exercise;
  final bool swapped;
}

/// The machine's page after a scan (or a search).
///
/// From a session ([forExercise] set): whether it fits today's exercise —
/// "Use this machine", one of the coach's approved alternatives on it, or
/// only the approved alternatives elsewhere; the plan is never changed by
/// itself. Pops a [MachineChoice].
///
/// Without a session: what it is, its exercises, and starting one of them as
/// a stand-alone workout.
class MachineProfileScreen extends ConsumerStatefulWidget {
  const MachineProfileScreen({
    super.key,
    required this.machine,
    this.forExercise,
    this.approved = const [],
    this.lastTime,
  });

  final GymMachine machine;
  final String? forExercise;

  /// The coach-approved alternatives of [forExercise], in order.
  final List<String> approved;

  /// "Last time" line for [forExercise] (the session works it out).
  final String? lastTime;

  @override
  ConsumerState<MachineProfileScreen> createState() =>
      _MachineProfileScreenState();
}

class _MachineProfileScreenState extends ConsumerState<MachineProfileScreen> {
  bool _showOthers = false;

  GymMachine get m => widget.machine;

  String _exName(String name, String lang) =>
      ref.read(exerciseByNameProvider(name))?.localizedName(lang) ??
      cleanExerciseName(name);

  Future<void> _report() async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t("What's wrong with it?", 'شو فيه الجهاز؟')),
        content: TextField(
          controller: note,
          maxLength: 300,
          maxLines: 3,
          decoration: InputDecoration(
            hintText: L.t('e.g. the cable is frayed', 'مثلاً: الكيبل مقطوع'),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(L.t('Send', 'ابعت'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final me = ref.read(currentUserModelProvider).asData?.value;
    final gymId = me?.gymId ?? '';
    if (me == null || gymId.isEmpty) return;
    try {
      await ref
          .read(machinesRepositoryProvider)
          .reportBroken(gymId, me.uid, m.id, note.text);
      if (!mounted) return;
      AppSnackbar.success(
          context,
          L.t('Sent to the gym staff — thank you.',
              'وصل البلاغ لإدارة النادي — شكراً إلك.'));
      setState(() => _showOthers = true);
    } catch (caught) {
      logIgnoredError(caught, 'machines.machine_profile_screen');
      if (mounted) AppSnackbar.error(context, L.t("Couldn't send", 'ما انبعت'));
    }
  }

  Future<void> _openVideo(String url) async {
    final u = Uri.tryParse(url);
    if (u == null || !(u.scheme == 'https' || u.scheme == 'http')) return;
    await launchUrl(u, mode: LaunchMode.externalApplication);
  }

  /// A stand-alone workout of [exercise] on this machine (no session open).
  void _startAlone(String exercise) {
    final week = ref.read(weekPoolProvider);
    if (week.trainedToday) {
      AppSnackbar.info(
        context,
        L.t('You already trained today — see the machine, and come back tomorrow.',
            'تمرّنت اليوم — شوف الجهاز، وارجع بكرا.'),
      );
      return;
    }
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('A stand-alone workout', 'تمرين حر')),
        content: Text(L.t(
          "It's logged on its own: it counts as today's session, and doesn't tick a workout off your plan.",
          'بينسجّل لحاله: بينحسب حصة اليوم، وما بيشطب تمرين من جدولك.',
        )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(L.t('Start', 'بلّش'))),
        ],
      ),
    ).then((ok) {
      if (ok != true || !mounted) return;
      final ex = ref.read(exerciseByNameProvider(exercise));
      final lang = Localizations.localeOf(context).languageCode;
      // The coach's target for it on this machine, when they set one.
      final d = m.detailOf(exercise);
      final routine = RoutineModel(
        id: 'custom_scan_${m.id}',
        category: 'scan',
        routineName: '${_exName(exercise, lang)} · ${m.name}',
        description: 'NEXUS Scan',
        exercises: [
          RoutineExercise(
            name: exercise,
            sets: (d?.sets ?? 0) > 0 ? d!.sets : 3,
            reps: (d?.reps ?? '').isNotEmpty ? d!.reps : '8-12',
            weight: 0,
            restTime: (d?.restSec ?? 0) > 0 ? d!.restSec : 90,
            muscleGroup: ex?.targetMuscleGroup,
          ),
        ],
      );
      runIfSubscriptionActive(ref, context, () {
        context.push('/active-session', extra: {
          'routine': routine,
          // The player's own doing, whichever plan they follow.
          'source': 'self',
          'machine': {'id': m.id, 'name': m.name, 'exercise': exercise},
        });
      });
    });
  }

  void _showPhoto(String url) => showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.all(3.w),
          child: GestureDetector(
            onTap: () => Navigator.pop(ctx),
            child: InteractiveViewer(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4.w),
                child: Image(image: netImage(url), fit: BoxFit.contain),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final types = ref.watch(machineTypesProvider).asData?.value;
    final type = machineTypeOf(types, m.typeId);
    final all = ref.watch(gymMachinesProvider).asData?.value ?? const [];
    final others = otherMachinesFor(m, all);
    final (fg, bg) = machineStatusColors(m.status);
    final howTo = m.howTo.isNotEmpty
        ? m.howTo
        : (type == null ? '' : (L.isAr ? type.howToAr : type.howToEn));
    final video = m.videoUrl.isNotEmpty ? m.videoUrl : (type?.videoUrl ?? '');
    final forEx = widget.forExercise;
    final fit = forEx == null
        ? null
        : machineFit(m, forEx, approved: widget.approved);
    final showOthers = _showOthers || !m.usable;

    Widget section(String title, Widget child) => Padding(
          padding: EdgeInsets.only(top: 2.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.ink)),
              SizedBox(height: 0.8.h),
              child,
            ],
          ),
        );

    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        foregroundColor: Ax.ink,
        elevation: 0,
        title: Text(m.code,
            style: TextStyle(
                fontSize: 16.sp, fontWeight: FontWeight.w900, letterSpacing: 1)),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 0.5.h, 4.w, 6.h),
        children: [
          if (m.photoUrl.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: 1.6.h),
              child: GestureDetector(
                onTap: () => _showPhoto(m.photoUrl),
                child: MachinePhoto(
                  url: m.photoUrl,
                  size: 92.w,
                  radius: 4.w,
                ),
              ),
            ),
          Text(m.name,
              style: TextStyle(
                  fontSize: 20.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
          SizedBox(height: 0.4.h),
          Text(
            [
              machineTypeName(type),
              if (m.location.isNotEmpty) m.location,
            ].where((s) => s.isNotEmpty).join(' · '),
            style: TextStyle(fontSize: 13.5.sp, color: Ax.muted),
          ),
          SizedBox(height: 1.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 0.8.h,
            children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.6.h),
                decoration: BoxDecoration(
                    color: bg, borderRadius: BorderRadius.circular(99)),
                child: Text(machineStatusLabel(m.status),
                    style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: fg)),
              ),
              if (m.flagged)
                Container(
                  padding:
                      EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.6.h),
                  decoration: BoxDecoration(
                      color: Ax.warnBg,
                      borderRadius: BorderRadius.circular(99)),
                  child: Text(
                      L.t('Fault reported — being checked',
                          'في بلاغ عطل — قيد التحقق'),
                      style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Ax.warn)),
                ),
              for (final mu in type?.muscles ?? const <String>[])
                Chip(
                  label: Text(muscleLabel(mu),
                      style: TextStyle(fontSize: 12.sp)),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),

          // ── From a session: does it fit today's exercise? ──
          if (forEx != null && fit != null)
            Container(
              margin: EdgeInsets.only(top: 2.h),
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: fit.fit == MachineFit.fits ? Ax.goodBg : Ax.orangeBg,
                borderRadius: BorderRadius.circular(4.w),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    switch (fit.fit) {
                      MachineFit.fits => L.t(
                          'Right machine for ${_exName(forEx, lang)}',
                          'الجهاز المناسب لـ ${_exName(forEx, lang)}'),
                      MachineFit.alternative => L.t(
                          "Not for ${_exName(forEx, lang)} — but your coach's alternative is done here",
                          'مش مناسب لـ ${_exName(forEx, lang)} — بس بديل مدربك بينعمل عليه'),
                      MachineFit.no => m.usable
                          ? L.t(
                              "This machine doesn't fit today's exercise.",
                              'هالجهاز مش مناسب لتمرين اليوم.')
                          : L.t("This machine can't be used now.",
                              'هالجهاز مش متاح هلّق.'),
                    },
                    style: TextStyle(
                        fontSize: 14.5.sp,
                        fontWeight: FontWeight.w900,
                        color: Ax.ink),
                  ),
                  if (widget.lastTime != null) ...[
                    SizedBox(height: 0.6.h),
                    Text(widget.lastTime!,
                        style: TextStyle(
                            fontSize: 13.sp, color: Ax.inkSoft, height: 1.4)),
                  ],
                  SizedBox(height: 1.2.h),
                  if (fit.fit == MachineFit.fits)
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: Ax.orange),
                      onPressed: () =>
                          Navigator.pop(context, MachineChoice(m, forEx)),
                      child: Text(L.t('Use this machine', 'استخدم هالجهاز'),
                          style: TextStyle(
                              fontSize: 14.5.sp,
                              fontWeight: FontWeight.w900,
                              color: Ax.onOrange)),
                    ),
                  if (fit.fit == MachineFit.alternative)
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: Ax.orange),
                      onPressed: () => Navigator.pop(context,
                          MachineChoice(m, fit.exercise!, swapped: true)),
                      child: Text(
                          L.t('Do ${_exName(fit.exercise!, lang)} on it',
                              'اعمل ${_exName(fit.exercise!, lang)} عليه'),
                          style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w900,
                              color: Ax.onOrange)),
                    ),
                  if (fit.fit == MachineFit.no) ...[
                    Text(
                      widget.approved.isEmpty
                          ? L.t('No alternatives approved — ask your coach, or swap it from the session.',
                              'ما في بدائل معتمدة — اسأل مدربك، أو بدّله من الحصة.')
                          : L.t(
                              "Today's alternatives: ${widget.approved.take(3).map((a) => _exName(a, lang)).join(' / ')}",
                              'بدائل اليوم: ${widget.approved.take(3).map((a) => _exName(a, lang)).join(' أو ')}'),
                      style: TextStyle(
                          fontSize: 13.sp, color: Ax.inkSoft, height: 1.4),
                    ),
                    for (final a in widget.approved.take(3))
                      for (final x in machinesFor(a, all).take(1))
                        TextButton(
                          onPressed: () => Navigator.pop(
                              context, MachineChoice(x, a, swapped: true)),
                          child: Text(
                            L.t('${_exName(a, lang)} on ${x.name} (${x.code})',
                                '${_exName(a, lang)} على ${x.name} (${x.code})'),
                            style: TextStyle(
                                fontSize: 13.sp, fontWeight: FontWeight.w800),
                          ),
                        ),
                  ],
                ],
              ),
            ),

          if (howTo.isNotEmpty)
            section(
              L.t('How to use it', 'طريقة الاستخدام'),
              Text(howTo,
                  style: TextStyle(
                      fontSize: 13.5.sp, color: Ax.inkSoft, height: 1.5)),
            ),
          if (video.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: 1.h),
              child: OutlinedButton.icon(
                onPressed: () => _openVideo(video),
                icon: const AppGlyph(PhosphorIconsDuotone.playCircle),
                label: Text(L.t('Watch how', 'شوف الفيديو'),
                    style: TextStyle(
                        fontSize: 13.5.sp, fontWeight: FontWeight.w800)),
              ),
            ),
          if (m.exercises.isNotEmpty)
            section(
              L.t('Exercises on it', 'التمارين عليه'),
              Column(
                children: [
                  for (final e in m.exercises)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      // The whole exercise: video, target and notes.
                      onTap: () => MachineExerciseScreen.open(context, m, e,
                          onStart: forEx == null && m.usable
                              ? () => _startAlone(e)
                              : null),
                      title: Text(_exName(e, lang),
                          style: TextStyle(
                              fontSize: 14.sp, fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        [
                          muscleLabel(ref
                                  .read(exerciseByNameProvider(e))
                                  ?.targetMuscleGroup ??
                              ''),
                          if ((m.detailOf(e)?.videoUrl ?? '').isNotEmpty)
                            L.t("Coach's video", 'فيديو المدرب'),
                        ].where((s) => s.isNotEmpty).join(' · '),
                        style: TextStyle(fontSize: 12.sp, color: Ax.muted),
                      ),
                      leading: IconButton(
                        tooltip: L.t('Watch', 'شوف التمرين'),
                        icon: const AppGlyph(PhosphorIconsDuotone.playCircle),
                        onPressed: () => (m.detailOf(e)?.videoUrl ?? '')
                                .isNotEmpty
                            ? MachineExerciseScreen.open(context, m, e,
                                onStart: forEx == null && m.usable
                                    ? () => _startAlone(e)
                                    : null)
                            : ExerciseVideoSheet.show(context, e),
                      ),
                      trailing: forEx == null && m.usable
                          ? TextButton(
                              onPressed: () => _startAlone(e),
                              child: Text(L.t('Start', 'ابدأ'),
                                  style: TextStyle(
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w900)),
                            )
                          : null,
                    ),
                ],
              ),
            ),

          // ── Busy or down: somewhere else ──
          if (showOthers)
            section(
              L.t('Other machines for this', 'أجهزة بديلة'),
              others.isEmpty
                  ? Text(
                      L.t('No other free machine for it in your gym.',
                          'ما في جهاز تاني متاح لهالشي بناديك.'),
                      style: TextStyle(fontSize: 13.sp, color: Ax.muted))
                  : Column(
                      children: [
                        for (final x in others.take(5))
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Text(x.code,
                                style: TextStyle(
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w900)),
                            title: Text(x.name,
                                style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w700)),
                            subtitle: x.location.isEmpty
                                ? null
                                : Text(x.location,
                                    style: TextStyle(
                                        fontSize: 12.sp, color: Ax.muted)),
                            onTap: () async {
                              final c = await Navigator.of(context)
                                  .push<MachineChoice>(MaterialPageRoute(
                                builder: (_) => MachineProfileScreen(
                                  machine: x,
                                  forExercise: widget.forExercise,
                                  approved: widget.approved,
                                ),
                              ));
                              if (c != null && context.mounted) {
                                Navigator.pop(context, c);
                              }
                            },
                          ),
                      ],
                    ),
            ),

          SizedBox(height: 2.4.h),
          Row(
            children: [
              if (m.usable)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() => _showOthers = true),
                    icon: const AppGlyph(PhosphorIconsDuotone.hourglassHigh),
                    label: Text(L.t("It's busy", 'الجهاز مشغول'),
                        style: TextStyle(
                            fontSize: 13.sp, fontWeight: FontWeight.w800)),
                  ),
                ),
              if (m.usable) SizedBox(width: 2.w),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _report,
                  icon: const AppGlyph(PhosphorIconsDuotone.wrench),
                  label: Text(L.t('Something is broken', 'فيه عطل'),
                      style: TextStyle(
                          fontSize: 13.sp, fontWeight: FontWeight.w800)),
                  style: OutlinedButton.styleFrom(foregroundColor: Ax.warn),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Scan → the machine's page, for the workout tab (no session open).
Future<void> openMachineFromScan(BuildContext context, GymMachine m) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => MachineProfileScreen(machine: m)),
    );
