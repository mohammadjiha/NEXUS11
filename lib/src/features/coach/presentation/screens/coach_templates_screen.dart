import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../smart_workout/models/routine_model.dart';
import '../../../smart_workout/providers/coach_plan_provider.dart';
import '../../../user/models/user_model.dart';
import '../../data/coach_repository.dart';
import 'coach_template_editor_screen.dart';
import 'coach_workout_builder_screen.dart';

/// Standalone "My Templates" screen for the coach: view every saved workout
/// template, preview its days/exercises, rename or delete it, and send it to a
/// group of players — all in one place, instead of only from a player's detail.
class CoachTemplatesScreen extends ConsumerWidget {
  const CoachTemplatesScreen({super.key});


  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templatesAsync = ref.watch(coachWorkoutTemplatesProvider);

    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: Text(L.t('My templates', 'قوالبي'), style: Hp.title),
        iconTheme: const IconThemeData(color: Hp.ink),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _createTemplate(context, ref),
        backgroundColor: Hp.orange,
        foregroundColor: Hp.onOrange,
        elevation: 2,
        icon: const AppGlyph(PhosphorIconsDuotone.plus),
        label: Text(L.t('New template', 'قالب جديد'),
            style: NxType.body.copyWith(fontWeight: NxType.strong, color: Hp.onOrange)),
      ),
      body: templatesAsync.when(
        loading: () => const SkeletonListPage(count: 5),
        error: (e, _) => Center(
          child: Padding(
            padding: EdgeInsets.all(NxSpace.xl),
            child: Text(L.t("Couldn't load templates: $e", 'تعذّر تحميل القوالب: $e'), style: Hp.caption.copyWith(color: Hp.danger)),
          ),
        ),
        data: (templates) {
          if (templates.isEmpty) return _emptyState();
          return ListView(
            // Bottom room for the «قالب جديد» button, so it never sits on the
            // last card's actions.
            padding: EdgeInsets.fromLTRB(NxSpace.gutter, NxSpace.md, NxSpace.gutter, 12.h),
            children: [
              Text(
                L.t('Ready-made workouts: send one to a group of players with a tap, or open it and edit it.', 'تمارين جاهزة: ابعتها لمجموعة لاعبين بكبسة، أو افتحها وعدّل عليها.'),
                style: Hp.caption,
              ),
              SizedBox(height: NxSpace.sm),
              for (final t in templates) _TemplateCard(template: t),
            ],
          );
        },
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(NxSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 20.w,
              height: 20.w,
              decoration: const BoxDecoration(color: Hp.orangeBg, shape: BoxShape.circle),
              child: AppGlyph(PhosphorIconsDuotone.bookmarkSimple, size: NxIconSize.lg, color: Hp.orangeText),
            ),
            SizedBox(height: NxSpace.md),
            Text(L.t("You don't have any saved templates yet", 'ما عندك قوالب محفوظة بعد'), style: Hp.heading, textAlign: TextAlign.center),
            SizedBox(height: NxSpace.sm),
            // How to make one — step by step, not one long sentence.
            for (final (i, step) in [
              L.t('Open any player from «My players»', 'افتح أي لاعب من «لاعبيني»'),
              L.t('Go to the «Workout» tab and set up their plan', 'روح لتبويب «التمرين» وجهّز جدوله'),
              L.t('Tap «Save as template» — and it shows up here', 'اكبس «حفظ كقالب» — وبيطلع هون'),
            ].indexed)
              Padding(
                padding: EdgeInsets.only(bottom: NxSpace.xs),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6.w,
                      height: 6.w,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: Hp.ink, shape: BoxShape.circle),
                      child: Text('${i + 1}',
                          style: NxType.caption.copyWith(color: Colors.white, fontWeight: NxType.strong)),
                    ),
                    SizedBox(width: NxSpace.xs),
                    Text(step, style: Hp.body.copyWith(color: Hp.inkSoft)),
                  ],
                ),
              ),
            SizedBox(height: NxSpace.sm),
            Text(L.t('Or tap «New template» and build it from scratch.', 'أو اكبس «قالب جديد» وابنيه من الصفر.'),
                style: Hp.caption, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

/// Build a template from nothing, without going through a player first.
///
/// Name first, then the first workout in the same builder the editor uses.
/// The template document is only written when that first workout is saved
/// (the create rule refuses an empty one), so backing out at either step
/// leaves nothing behind. Once it exists the coach lands in the template
/// editor, which is where the rest of the week's workouts are added.
Future<void> _createTemplate(BuildContext context, WidgetRef ref) async {
  final auth = ref.read(authStateProvider).asData?.value;
  final gymId = ref.read(currentUserModelProvider).asData?.value?.gymId;
  if (auth == null || gymId == null || gymId.isEmpty) {
    AppSnackbar.auto(context, L.t("Couldn't identify your club. Try again.", 'ما قدرنا نعرف ناديك. جرّب كمان مرة.'));
    return;
  }

  final name = await _askTemplateName(context);
  if (name == null || !context.mounted) return;

  final repo = ref.read(coachPlanRepositoryProvider);
  const firstSlot = 'SAT'; // CoachWorkoutTemplate.slotOrder.first
  String? newId;
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => CoachWorkoutBuilderScreen.forTemplate(
        dayName: firstSlot,
        initialRoutine: null,
        titleText: L.t('First workout · $name', 'أول تمرين · $name'),
        onSaveRoutine: (r) async {
          // A second save from the same builder (after a failed pop, say)
          // must update the template it made, not make another one.
          final id = newId;
          if (id != null) {
            await repo.updateTemplateDay(templateId: id, dayName: firstSlot, routine: r);
            return;
          }
          newId = await repo.createTemplate(
            name: name,
            gymId: gymId,
            coachId: auth.uid,
            dayName: firstSlot,
            firstRoutine: r,
          );
        },
      ),
    ),
  );

  final id = newId;
  if (id == null || !context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => CoachTemplateEditorScreen(templateId: id)),
  );
}

Future<String?> _askTemplateName(BuildContext context) async {
  final ctrl = TextEditingController();
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      title: Text(L.t('New template', 'قالب جديد')),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        maxLength: 80, // matches the firestore rule on create
        decoration: InputDecoration(hintText: L.t('Template name, e.g. Full body, 6 days', 'اسم القالب، مثلاً: قاما ٦ أيام')),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(L.t('Cancel', 'إلغاء')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, ctrl.text),
          child: Text(L.t('Next', 'التالي')),
        ),
      ],
    ),
  );
  // Same delayed dispose as the rename dialog below.
  Future.delayed(const Duration(milliseconds: 500), ctrl.dispose);
  final clean = name?.trim() ?? '';
  return clean.isEmpty ? null : clean;
}

class _TemplateCard extends ConsumerStatefulWidget {
  final CoachWorkoutTemplate template;
  const _TemplateCard({required this.template});

  @override
  ConsumerState<_TemplateCard> createState() => _TemplateCardState();
}

class _TemplateCardState extends ConsumerState<_TemplateCard> {
  bool _expanded = false;

  CoachWorkoutTemplate get t => widget.template;

  void _toast(String m) => AppSnackbar.auto(context, m);

  Future<void> _rename() async {
    final ctrl = TextEditingController(text: t.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(L.t('Rename template', 'إعادة تسمية القالب')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: L.t('Template name', 'اسم القالب')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(L.t('Save', 'حفظ')),
          ),
        ],
      ),
    );
    // Dispose after the dialog's close animation (not synchronously) so the
    // still-animating TextField never touches a disposed controller.
    Future.delayed(const Duration(milliseconds: 500), ctrl.dispose);
    if (newName == null || newName.isEmpty || newName == t.name) return;
    try {
      await ref
          .read(coachPlanRepositoryProvider)
          .renameTemplate(templateId: t.id, newName: newName);
      if (mounted) _toast(L.t('Name changed', 'تم تغيير الاسم'));
    } catch (e) {
      if (mounted) _toast(L.t("Couldn't rename: $e", 'تعذّر تغيير الاسم: $e'));
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(L.t('Delete template', 'حذف القالب')),
        content: Text(L.t('Delete "${t.name}"? Players who already got it won\'t be affected.', 'بدك تحذف "${t.name}"؟ اللاعبين اللي استلموه ما رح يتأثروا.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('Delete', 'حذف'), style: const TextStyle(color: Hp.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(coachPlanRepositoryProvider).deleteTemplate(t.id);
      if (mounted) _toast(L.t('Template deleted', 'تم حذف القالب'));
    } catch (e) {
      if (mounted) _toast(L.t("Couldn't delete: $e", 'تعذّر الحذف: $e'));
    }
  }

  void _editExercises() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CoachTemplateEditorScreen(templateId: t.id),
      ),
    );
  }

  Future<void> _send() async {
    await showModalBottomSheet<void>(useSafeArea: true,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SendTemplateSheet(template: t),
    );
  }

  /// Take a template that is not yours and make one that is.
  ///
  /// The only thing a coach can do to a shared template other than send it.
  /// The copy is an ordinary template of theirs — no visibleToGyms, no
  /// createdByRole, which is also exactly what the create rule demands — so
  /// from that moment it is theirs to edit, rename and delete, and the
  /// original is untouched by any of it.
  ///
  /// The days are copied by value. Sharing the RoutineModel objects would
  /// have been cheaper and wrong: two templates would point at one program,
  /// and the coach's first edit would silently rewrite the admin's.
  Future<void> _copyToMine() async {
    final auth = ref.read(authStateProvider).asData?.value;
    final gymId = ref.read(currentUserModelProvider).asData?.value?.gymId;
    if (auth == null || gymId == null || gymId.isEmpty) {
      _toast(L.t("Couldn't identify your club. Try again.", 'ما قدرنا نعرف ناديك. جرّب كمان مرة.'));
      return;
    }
    try {
      await FirebaseFirestore.instance.collection('coachWorkoutTemplates').add({
        'name': _copyName(t.name),
        'coachId': auth.uid,
        'gymId': gymId,
        // Machine numbers and places are the source club's: the copy keeps
        // the exercises and leaves another club's machine info behind.
        'days': {
          for (final e in t.days.entries) e.key: e.value.forGym(gymId).toJson(),
        },
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      _toast(L.t('Copied to your templates. Edit it as you like.', 'انتسخ لقوالبك. عدّل عليه براحتك.'));
    } catch (e) {
      _toast(L.t("Copy didn't work. Try again.", 'ما زبط النسخ. جرّب كمان مرة.'));
    }
  }

  /// "قاما ٦ أيام" → "قاما ٦ أيام (نسخة)".
  ///
  /// Capped at the 80 characters the create rule allows, counted on the
  /// FINAL string: appending to a name already near the limit is what would
  /// otherwise fail the write, and only on the templates with the longest
  /// names.
  static String _copyName(String original) {
    final suffix = L.t(' (copy)', ' (نسخة)');
    final room = 80 - suffix.length;
    final base =
        original.length > room ? original.substring(0, room).trim() : original;
    return '$base$suffix';
  }

  /// Every action a coach takes on a template is a visible button now.
  /// They used to live in a "⋮" menu (and «إرسال» also at the bottom of the
  /// collapsed preview). Rename / delete — the rare, destructive ones — stay
  /// in the menu. Same rules on whose template allows what.
  @override
  Widget build(BuildContext context) {
    final days = t.trainingDays;
    final mine = t.canEdit(ref.watch(authStateProvider.select((u) => u.asData?.value?.uid)));
    return Container(
      margin: EdgeInsets.only(bottom: NxSpace.sm),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(NxSpace.md, NxSpace.md, NxSpace.xxs, 0),
            child: Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(color: Hp.orangeBg, borderRadius: NxRadius.mdAll),
                  child: AppGlyph(PhosphorIconsDuotone.barbell, color: Hp.orangeText, size: NxIconSize.md),
                ),
                SizedBox(width: NxSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.name, style: Hp.heading),
                      SizedBox(height: NxSpace.xxs * 0.5),
                      Wrap(
                        spacing: NxSpace.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(L.t("${days.length} ${days.length == 1 ? 'workout' : 'workouts'} a week", '${days.length} ${days.length == 1 ? 'تمرين' : 'تمارين'} بالأسبوع'), style: Hp.caption),
                          // Says whose template this is, so the shorter set of
                          // buttons reads as a rule rather than a missing feature.
                          if (t.isFromStaff)
                            Container(
                              padding: EdgeInsets.symmetric(horizontal: NxSpace.xs, vertical: 1),
                              decoration: BoxDecoration(color: Hp.blueBg, borderRadius: NxRadius.pillAll),
                              child: Text(L.t('From the club admin', 'من الإدارة'),
                                  style: NxType.caption.copyWith(fontWeight: NxType.strong, color: Hp.blueText)),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (mine)
                  PopupMenuButton<String>(
                    icon: const AppGlyph(PhosphorIconsDuotone.dotsThreeVertical, color: Hp.muted),
                    color: Colors.white,
                    onSelected: (v) {
                      if (v == 'rename') _rename();
                      if (v == 'delete') _delete();
                      if (v == 'copy') _copyToMine();
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'copy', child: EmojiLabel(L.t('📋 Copy to my templates', '📋 نسخ لقوالبي'))),
                      PopupMenuItem(value: 'rename', child: EmojiLabel(L.t('✏️ Rename', '✏️ إعادة تسمية'))),
                      PopupMenuItem(value: 'delete', child: EmojiLabel(L.t('🗑️ Delete', '🗑️ حذف'))),
                    ],
                  ),
              ],
            ),
          ),
          SizedBox(height: NxSpace.sm),

          // The actions, in reach.
          Padding(
            padding: EdgeInsets.symmetric(horizontal: NxSpace.md),
            child: Row(
              children: [
                Expanded(
                  child: _action(
                    icon: PhosphorIconsDuotone.paperPlaneRight,
                    label: L.t('Send to a group', 'إرسال لمجموعة'),
                    onTap: _send,
                    primary: true,
                  ),
                ),
                SizedBox(width: NxSpace.xs),
                Expanded(
                  child: mine
                      ? _action(icon: PhosphorIconsDuotone.pencilSimple, label: L.t('Edit exercises', 'تعديل التمارين'), onTap: _editExercises)
                      : _action(icon: PhosphorIconsDuotone.copy, label: L.t('Copy to my templates', 'نسخ لقوالبي'), onTap: _copyToMine),
                ),
              ],
            ),
          ),

          // Preview toggle
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: NxSpace.md, vertical: NxSpace.sm),
              child: Row(
                children: [
                  Text(_expanded ? L.t('Hide exercises', 'إخفاء التمارين') : L.t('Show exercises', 'عرض التمارين'),
                      style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: Hp.blueText)),
                  AppGlyph(
                    _expanded ? PhosphorIconsDuotone.caretUp : PhosphorIconsDuotone.caretDown,
                    color: Hp.blueText,
                    size: NxIconSize.sm,
                  ),
                ],
              ),
            ),
          ),

          if (_expanded) ...[
            const Divider(height: 1, color: Hp.line),
            Padding(
              padding: EdgeInsets.fromLTRB(NxSpace.md, NxSpace.sm, NxSpace.md, NxSpace.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < days.length; i++) _workoutBlock(i, t.days[days[i]]),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _action({
    required DuoIcon icon,
    required String label,
    required VoidCallback onTap,
    bool primary = false,
  }) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: NxSpace.sm),
        decoration: BoxDecoration(
          color: primary ? Hp.orange : Hp.fill,
          borderRadius: NxRadius.mdAll,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppGlyph(icon, size: NxIconSize.sm, color: primary ? Hp.onOrange : Hp.ink),
            SizedBox(width: NxSpace.xxs),
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NxType.caption.copyWith(fontWeight: NxType.strong, color: primary ? Hp.onOrange : Hp.ink)),
            ),
          ],
        ),
      ),
    );
  }

  /// One workout in the template's pool.
  ///
  /// The badge used to carry a weekday name. The player's week is a pool now —
  /// they train any untrained workout on any day and the weekday keys are
  /// ignored — so the badge carries the workout's position instead, and the
  /// name beside it is what the player actually picks from.
  Widget _workoutBlock(int index, RoutineModel? routine) {
    final label = '${index + 1}';
    final name = routine?.routineName.trim() ?? '';
    const generic = {'خطة المدرّب', "Coach's Workout"};
    final title =
        (name.isEmpty || generic.contains(name)) ? L.t('Workout ${index + 1}', 'تمرين ${index + 1}') : name;
    final exercises = routine?.exercises ?? const <RoutineExercise>[];
    return Padding(
      padding: EdgeInsets.only(bottom: 1.4.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.4.h),
                decoration: BoxDecoration(
                  color: Hp.ink,
                  borderRadius: NxRadius.smAll,
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.sp,
                    color: Hp.ink,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          SizedBox(height: 0.6.h),
          if (exercises.isEmpty)
            Text(L.t('No exercises', 'لا يوجد تمارين'),
                style: TextStyle(fontSize: 13.sp, color: Hp.faint))
          else
            for (final e in exercises)
              Padding(
                padding: EdgeInsets.only(bottom: 0.3.h, right: 2.w),
                child: Text(
                  '• ${e.name}  —  ${e.sets}×${e.reps}'
                  '${e.weight > 0 ? ' · ${ref.read(weightUnitProvider).withUnit(e.weight)}' : ''}',
                  style: TextStyle(
                    fontSize: 15.sp,
                    color: Hp.ink,
                    height: 1.4,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// Bottom sheet: pick players (multi-select) and push a specific template.
class _SendTemplateSheet extends ConsumerStatefulWidget {
  final CoachWorkoutTemplate template;
  const _SendTemplateSheet({required this.template});

  @override
  ConsumerState<_SendTemplateSheet> createState() => _SendTemplateSheetState();
}

class _SendTemplateSheetState extends ConsumerState<_SendTemplateSheet> {
  final Set<String> _selected = {};
  String _query = '';
  bool _sending = false;

  String _name(UserModel p) =>
      '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();

  Future<void> _send() async {
    final coachId = ref.read(authStateProvider).asData?.value?.uid;
    if (coachId == null || coachId.isEmpty) {
      _toast(L.t("Couldn't identify the coach account", 'تعذّر تحديد حساب المدرب'));
      return;
    }
    if (_selected.isEmpty) {
      _toast(L.t('Pick at least one player', 'اختار لاعب واحد على الأقل'));
      return;
    }
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ref.read(coachPlanRepositoryProvider).pushTemplateToPlayers(
            template: widget.template,
            playerIds: _selected.toList(),
            coachId: coachId,
          );
      navigator.pop();
      messenger.showSnackBar(SnackBar(
        content: Text(L.t('Sent ${widget.template.name} to ${_selected.length} players', 'تم إرسال ${widget.template.name} إلى ${_selected.length} لاعب')),
      ));
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        _toast(L.t("Couldn't send: $e", 'تعذّر الإرسال: $e'));
      }
    }
  }

  void _toast(String m) => AppSnackbar.auto(context, m);

  @override
  Widget build(BuildContext context) {
    final membersAsync = ref.watch(coachMembersProvider);
    final all = membersAsync.asData?.value ?? const <UserModel>[];
    final q = _query.trim().toLowerCase();
    final players = q.isEmpty
        ? all
        : all
            .where((p) =>
                _name(p).toLowerCase().contains(q) ||
                p.email.toLowerCase().contains(q))
            .toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (ctx, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(NxRadius.sheet)),
          ),
          padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 2.h),
          child: Column(
            children: [
              Container(
                width: 12.w,
                height: 4,
                margin: EdgeInsets.only(bottom: 2.h),
                decoration: BoxDecoration(
                  color: Hp.line,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Text(
                L.t('Send «${widget.template.name}»', 'إرسال «${widget.template.name}»'),
                style: Hp.title,
              ),
              SizedBox(height: NxSpace.xxs),
              Text(L.t('Pick the players you want to send the plan to', 'اختار اللاعبين يلي بدك تبعتلهم الخطة'), style: Hp.caption),
              SizedBox(height: 1.5.h),
              TextField(
                onChanged: (v) => debounceSetState(this, () => setState(() => _query = v)),
                style: Hp.body,
                decoration: InputDecoration(
                  hintText: L.t('Search for a player…', 'ابحث عن لاعب…'),
                  hintStyle: Hp.body.copyWith(color: Hp.muted),
                  prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Hp.muted),
                  filled: true,
                  fillColor: Hp.fill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(3.w),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              SizedBox(height: 1.h),
              Expanded(
                child: players.isEmpty
                    ? Center(
                        child: Text(L.t('No players', 'لا يوجد لاعبون'),
                            style: Hp.caption),
                      )
                    : ListView.builder(
                        controller: scrollController,
                        itemCount: players.length,
                        itemBuilder: (context, i) {
                          final p = players[i];
                          final selected = _selected.contains(p.uid);
                          return CheckboxListTile(
                            value: selected,
                            onChanged: (_) => setState(() {
                              if (selected) {
                                _selected.remove(p.uid);
                              } else {
                                _selected.add(p.uid);
                              }
                            }),
                            activeColor: Hp.orange,
                            checkColor: Hp.ink,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(
                              _name(p).isEmpty ? p.email : _name(p),
                              style: Hp.body.copyWith(fontWeight: NxType.emphasis),
                            ),
                            subtitle: Text(
                              p.email,
                              style: Hp.caption,
                            ),
                          );
                        },
                      ),
              ),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _sending ? null : _send,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
                    disabledBackgroundColor: Hp.orange.withValues(alpha: 0.5),
                    padding: EdgeInsets.symmetric(vertical: 1.8.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3.w),
                    ),
                    elevation: 0,
                  ),
                  child: _sending
                      ? SizedBox(
                          height: 2.4.h,
                          width: 2.4.h,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2.4,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Hp.ink),
                          ),
                        )
                      : Text(
                          _selected.isEmpty
                              ? L.t('Pick players', 'اختر لاعبين')
                              : L.t('Send to ${_selected.length} players', 'إرسال إلى ${_selected.length} لاعب'),
                          style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w800,
                            color: Hp.ink,
                          ),
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
