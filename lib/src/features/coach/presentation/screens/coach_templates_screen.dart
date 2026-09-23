import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../smart_workout/models/routine_model.dart';
import '../../../smart_workout/providers/coach_plan_provider.dart';
import '../../../user/models/user_model.dart';
import '../../data/coach_repository.dart';
import 'coach_template_editor_screen.dart';

/// Standalone "My Templates" screen for the coach: view every saved workout
/// template, preview its days/exercises, rename or delete it, and send it to a
/// group of players — all in one place, instead of only from a player's detail.
class CoachTemplatesScreen extends ConsumerWidget {
  const CoachTemplatesScreen({super.key});


  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templatesAsync = ref.watch(coachWorkoutTemplatesProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F7),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'قوالبي',
          style: TextStyle(
            color: const Color(0xFF1C1C1E),
            fontSize: 17.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
        iconTheme: const IconThemeData(color: Color(0xFF1C1C1E)),
      ),
      body: templatesAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: Color(0xFFFF9500)),
        ),
        error: (e, _) => Center(
          child: Padding(
            padding: EdgeInsets.all(6.w),
            child: Text('تعذّر تحميل القوالب: $e',
                style: TextStyle(color: Colors.red, fontSize: 12.sp)),
          ),
        ),
        data: (templates) {
          if (templates.isEmpty) return _emptyState();
          return ListView.builder(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 4.h),
            itemCount: templates.length,
            itemBuilder: (context, i) =>
                _TemplateCard(template: templates[i]),
          );
        },
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(8.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bookmark_border_rounded,
                size: 48.sp, color: const Color(0xFF8E8E93)),
            SizedBox(height: 2.h),
            Text(
              'ما عندك قوالب محفوظة بعد',
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF1C1C1E),
              ),
            ),
            SizedBox(height: 1.h),
            Text(
              'افتح أي لاعب، جهّز جدوله، بعدين اضغط "حفظ كقالب" — وبيظهر هون.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.sp, color: const Color(0xFF8E8E93)),
            ),
          ],
        ),
      ),
    );
  }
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
        title: const Text('إعادة تسمية القالب'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'اسم القالب'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('حفظ'),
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
      if (mounted) _toast('تم تغيير الاسم ✅');
    } catch (e) {
      if (mounted) _toast('تعذّر تغيير الاسم: $e');
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('حذف القالب'),
        content: Text('بدك تحذف "${t.name}"؟ اللاعبين اللي استلموه ما رح يتأثروا.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف', style: TextStyle(color: Color(0xFFFF3B30))),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(coachPlanRepositoryProvider).deleteTemplate(t.id);
      if (mounted) _toast('تم حذف القالب 🗑️');
    } catch (e) {
      if (mounted) _toast('تعذّر الحذف: $e');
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
      _toast('ما قدرنا نعرف ناديك. جرّب كمان مرة.');
      return;
    }
    try {
      await FirebaseFirestore.instance.collection('coachWorkoutTemplates').add({
        'name': _copyName(t.name),
        'coachId': auth.uid,
        'gymId': gymId,
        'days': {
          for (final e in t.days.entries) e.key: e.value.toJson(),
        },
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      _toast('انتسخ لقوالبك. عدّل عليه براحتك.');
    } catch (e) {
      _toast('ما زبط النسخ. جرّب كمان مرة.');
    }
  }

  /// "قاما ٦ أيام" → "قاما ٦ أيام (نسخة)".
  ///
  /// Capped at the 80 characters the create rule allows, counted on the
  /// FINAL string: appending to a name already near the limit is what would
  /// otherwise fail the write, and only on the templates with the longest
  /// names.
  static String _copyName(String original) {
    const suffix = ' (نسخة)';
    const room = 80 - suffix.length;
    final base =
        original.length > room ? original.substring(0, room).trim() : original;
    return '$base$suffix';
  }

  @override
  Widget build(BuildContext context) {
    final days = t.trainingDays;
    final mine = t.canEdit(ref.watch(authStateProvider).asData?.value?.uid);
    return Container(
      margin: EdgeInsets.only(bottom: 1.6.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.5.w),
        border: Border.all(color: const Color(0xFFECECEC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(3.5.w),
            child: Padding(
              padding: EdgeInsets.all(4.w),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF9500).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(2.5.w),
                    ),
                    child: const Icon(Icons.fitness_center_rounded,
                        color: Color(0xFFFF9500), size: 20),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.name,
                          style: TextStyle(
                            fontSize: 17.5.sp,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF1C1C1E),
                          ),
                        ),
                        SizedBox(height: 0.4.h),
                        Row(
                          children: [
                            Text(
                              '${days.length} ${days.length == 1 ? 'تمرين' : 'تمارين'} بالأسبوع',
                              style: TextStyle(
                                fontSize: 14.sp,
                                color: const Color(0xFF8E8E93),
                              ),
                            ),
                            // Says whose template this is, so the short menu
                            // reads as a rule rather than a missing feature.
                            if (t.isFromStaff) ...[
                              SizedBox(width: 2.w),
                              Container(
                                padding: EdgeInsets.symmetric(
                                    horizontal: 2.w, vertical: 0.2.h),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0A64B0)
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  'من الإدارة',
                                  style: TextStyle(
                                    fontSize: 10.5.sp,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFF0A64B0),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert_rounded,
                        color: Color(0xFF8E8E93)),
                    onSelected: (v) {
                      if (v == 'edit') _editExercises();
                      if (v == 'send') _send();
                      if (v == 'rename') _rename();
                      if (v == 'delete') _delete();
                      if (v == 'copy') _copyToMine();
                    },
                    // Built per template, not const.
                    //
                    // A template shared down from the admin panel belongs to
                    // whoever wrote it: the Firestore rule refuses an update
                    // or delete from anyone else, so offering Edit, Rename
                    // and Delete here would be offering three buttons that
                    // end in permission-denied. Copy is what a coach can
                    // actually do with one — take it and make it theirs.
                    itemBuilder: (_) => [
                      if (mine) ...const [
                        PopupMenuItem(
                            value: 'edit', child: Text('🏋️  تعديل التمارين')),
                      ],
                      const PopupMenuItem(
                          value: 'send', child: Text('📤  إرسال لمجموعة')),
                      const PopupMenuItem(
                          value: 'copy', child: Text('📋  نسخ لقوالبي')),
                      if (mine) ...const [
                        PopupMenuItem(
                            value: 'rename', child: Text('✏️  إعادة تسمية')),
                        PopupMenuItem(value: 'delete', child: Text('🗑️  حذف')),
                      ],
                    ],
                  ),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: const Color(0xFF8E8E93),
                  ),
                ],
              ),
            ),
          ),

          // Expanded preview
          if (_expanded) ...[
            const Divider(height: 1, color: Color(0xFFECECEC)),
            Padding(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < days.length; i++)
                    _workoutBlock(i, t.days[days[i]]),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 3.w),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _send,
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: const Text('إرسال لمجموعة'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1C1C1E),
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(vertical: 1.4.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3.w),
                    ),
                    elevation: 0,
                  ),
                ),
              ),
            ),
          ],
        ],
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
        (name.isEmpty || generic.contains(name)) ? 'تمرين ${index + 1}' : name;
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
                  color: const Color(0xFF1C1C1E),
                  borderRadius: BorderRadius.circular(2.w),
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
                    color: const Color(0xFF1C1C1E),
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          SizedBox(height: 0.6.h),
          if (exercises.isEmpty)
            Text('لا يوجد تمارين',
                style: TextStyle(fontSize: 13.sp, color: const Color(0xFFB0B0B5)))
          else
            for (final e in exercises)
              Padding(
                padding: EdgeInsets.only(bottom: 0.3.h, right: 2.w),
                child: Text(
                  '• ${e.name}  —  ${e.sets}×${e.reps}'
                  '${e.weight > 0 ? ' · ${e.weight % 1 == 0 ? e.weight.toInt() : e.weight} kg' : ''}',
                  style: TextStyle(
                    fontSize: 15.sp,
                    color: const Color(0xFF1C1C1E),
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
      _toast('تعذّر تحديد حساب المدرب');
      return;
    }
    if (_selected.isEmpty) {
      _toast('اختار لاعب واحد على الأقل');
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
        content: Text('تم إرسال ${widget.template.name} إلى ${_selected.length} لاعب ✅'),
      ));
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        _toast('تعذّر الإرسال: $e');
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
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
          ),
          padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 2.h),
          child: Column(
            children: [
              Container(
                width: 12.w,
                height: 4,
                margin: EdgeInsets.only(bottom: 2.h),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Text(
                'إرسال «${widget.template.name}»',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(height: 1.5.h),
              TextField(
                onChanged: (v) => setState(() => _query = v),
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'ابحث عن لاعب…',
                  hintStyle: const TextStyle(color: Colors.white38),
                  prefixIcon:
                      const Icon(Icons.search_rounded, color: Colors.white38),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.06),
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
                        child: Text('لا يوجد لاعبون',
                            style: TextStyle(
                                color: Colors.white38, fontSize: 12.sp)),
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
                            activeColor: const Color(0xFFFF9500),
                            checkColor: Colors.black,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(
                              _name(p).isEmpty ? p.email : _name(p),
                              style: const TextStyle(color: Colors.white),
                            ),
                            subtitle: Text(
                              p.email,
                              style: const TextStyle(color: Colors.white38),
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
                    backgroundColor: const Color(0xFFFF9500),
                    disabledBackgroundColor:
                        const Color(0xFFFF9500).withValues(alpha: 0.5),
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
                                AlwaysStoppedAnimation<Color>(Colors.black),
                          ),
                        )
                      : Text(
                          _selected.isEmpty
                              ? 'اختر لاعبين'
                              : 'إرسال إلى ${_selected.length} لاعب',
                          style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w800,
                            color: Colors.black,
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
