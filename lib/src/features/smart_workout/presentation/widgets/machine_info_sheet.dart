import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../machines/data/machines_repository.dart';
import '../../../machines/models/machine_models.dart';
import '../../models/routine_model.dart';

/// «معلومات الجهاز» — the coach writes it per exercise (in a template or a
/// player's plan), the player opens it from the session.
///
/// Both sides are here so the dialog the player sees is always the shape of
/// what the coach was asked for.

// ── Player ──────────────────────────────────────────────────────────────────

/// The machine info of [ex] when the signed-in member's club should see it,
/// otherwise null — no button, no gap.
ExerciseMachineInfo? visibleMachineInfo(WidgetRef ref, RoutineExercise ex) {
  final info = ex.machineInfo;
  if (info == null) return null;
  final gymId = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId));
  return info.shownIn(gymId) ? info : null;
}

/// The window the player opens from the session: number, photo, place and
/// the coach's note. A dialog over the session — closing it leaves the
/// timer and the logged sets exactly where they were.
Future<void> showMachineInfoDialog(
  BuildContext context,
  ExerciseMachineInfo info, {
  required String exerciseName,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) =>
        _MachineInfoDialog(info: info, exerciseName: exerciseName),
  );
}

class _MachineInfoDialog extends ConsumerWidget {
  const _MachineInfoDialog({required this.info, required this.exerciseName});

  final ExerciseMachineInfo info;
  final String exerciseName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Picked from the club's machines: a photo or place the staff added
    // later still reaches the player.
    GymMachine? live;
    if (info.machineId.isNotEmpty) {
      for (final m
          in ref.watch(gymMachinesProvider).asData?.value ??
              const <GymMachine>[]) {
        if (m.id == info.machineId) {
          live = m;
          break;
        }
      }
    }
    final photo = info.photoUrl.isNotEmpty
        ? info.photoUrl
        : (live?.photoUrl ?? '');
    final location = info.location.isNotEmpty
        ? info.location
        : (live?.location ?? '');

    Widget line(DuoIcon icon, String label, String value) => Padding(
      padding: EdgeInsets.only(bottom: 1.2.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppGlyph(icon, size: 16.sp, color: Hp.orange),
          SizedBox(width: 2.5.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 11.5.sp, color: Hp.muted),
                ),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 6.h),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5.w)),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (photo.isNotEmpty)
              GestureDetector(
                onTap: () => _showPhotoFull(context, photo),
                child: CachedNetworkImage(
                  imageUrl: photo,
                  height: 28.h,
                  fit: BoxFit.cover,
                  placeholder: (_, _) => Container(
                    height: 28.h,
                    color: Hp.fill,
                    alignment: Alignment.center,
                    child: const CircularProgressIndicator(color: Hp.orange),
                  ),
                  errorWidget: (_, _, _) => Container(
                    height: 12.h,
                    color: Hp.fill,
                    alignment: Alignment.center,
                    child: AppGlyph(
                      PhosphorIconsDuotone.imageBroken,
                      color: Hp.muted,
                      size: 22.sp,
                    ),
                  ),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 2.2.h, 5.w, 1.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    L.t('Machine info', 'معلومات الجهاز'),
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.orangeText,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(exerciseName, style: Hp.title),
                  SizedBox(height: 1.8.h),
                  if (info.number.isNotEmpty)
                    line(
                      PhosphorIconsDuotone.hash,
                      L.t('Machine number', 'رقم الجهاز'),
                      info.number,
                    ),
                  if (location.isNotEmpty)
                    line(
                      PhosphorIconsDuotone.mapPin,
                      L.t('Where it is', 'مكانه بالنادي'),
                      location,
                    ),
                  if (info.note.isNotEmpty)
                    line(
                      PhosphorIconsDuotone.note,
                      L.t("Coach's note", 'ملاحظة المدرب'),
                      info.note,
                    ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 0, 5.w, 2.h),
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Hp.orange,
                  padding: EdgeInsets.symmetric(vertical: 1.4.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                ),
                child: Text(
                  L.t('Back to the workout', 'رجوع للتمرين'),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.onOrange,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showPhotoFull(BuildContext context, String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.pop(ctx),
        child: InteractiveViewer(
          child: Center(
            child: CachedNetworkImage(imageUrl: url, fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }
}

/// The small «معلومات الجهاز» chip next to an exercise. Only built when
/// [visibleMachineInfo] found something.
class MachineInfoChip extends StatelessWidget {
  const MachineInfoChip({
    super.key,
    required this.info,
    required this.exerciseName,
    this.onHero = false,
  });

  final ExerciseMachineInfo info;
  final String exerciseName;

  /// On the session's dark header rather than a white card.
  final bool onHero;

  @override
  Widget build(BuildContext context) {
    final label = info.number.isNotEmpty
        ? L.t('Machine ${info.number}', 'جهاز ${info.number}')
        : L.t('Machine info', 'معلومات الجهاز');
    final fg = onHero ? Colors.white : Hp.blueText;
    return GestureDetector(
      onTap: () =>
          showMachineInfoDialog(context, info, exerciseName: exerciseName),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.85.h),
        decoration: BoxDecoration(
          color: onHero ? Colors.white.withValues(alpha: 0.16) : Hp.blueBg,
          borderRadius: BorderRadius.circular(99),
          border: onHero
              ? Border.all(color: Colors.white.withValues(alpha: 0.28))
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppGlyph(PhosphorIconsDuotone.mapPin, color: fg, size: 15.sp),
            SizedBox(width: 1.w),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 26.w),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w900,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Coach ───────────────────────────────────────────────────────────────────

/// What the coach did in [editMachineInfo]: null when they backed out,
/// otherwise the info to keep ([info] null when they removed it).
typedef MachineInfoEdit = ({ExerciseMachineInfo? info});

/// The coach's sheet: pick one of the club's machines (fills the number,
/// photo and place) or type them in, and add a note. Everything optional.
Future<MachineInfoEdit?> editMachineInfo(
  BuildContext context, {
  required String gymId,
  required RoutineExercise exercise,
}) {
  return showModalBottomSheet<MachineInfoEdit>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _MachineInfoEditor(gymId: gymId, exercise: exercise),
  );
}

class _MachineInfoEditor extends ConsumerStatefulWidget {
  const _MachineInfoEditor({required this.gymId, required this.exercise});

  final String gymId;
  final RoutineExercise exercise;

  @override
  ConsumerState<_MachineInfoEditor> createState() => _MachineInfoEditorState();
}

class _MachineInfoEditorState extends ConsumerState<_MachineInfoEditor> {
  // Info written in another club is not this coach's to keep editing.
  late final ExerciseMachineInfo? _old =
      widget.exercise.machineInfo?.gymId == widget.gymId
      ? widget.exercise.machineInfo
      : null;
  late final _number = TextEditingController(text: _old?.number ?? '');
  late final _location = TextEditingController(text: _old?.location ?? '');
  late final _note = TextEditingController(text: _old?.note ?? '');
  late String _photo = _old?.photoUrl ?? '';
  late String _machineId = _old?.machineId ?? '';
  bool _uploading = false;

  @override
  void dispose() {
    _number.dispose();
    _location.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickClubMachine() async {
    final machines =
        ref.read(gymMachinesProvider).asData?.value ?? const <GymMachine>[];
    if (machines.isEmpty) {
      AppSnackbar.info(
        context,
        L.t(
          'No machines added for the club yet — type the details in.',
          'ما في أجهزة مضافة للنادي لسا — اكتب المعلومات بإيدك.',
        ),
      );
      return;
    }
    // The ones this exercise is done on first.
    final sorted = [
      ...machines.where((m) => m.has(widget.exercise.name)),
      ...machines.where((m) => !m.has(widget.exercise.name)),
    ];
    final picked = await showModalBottomSheet<GymMachine>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.92,
        builder: (c, scroll) => ListView(
          controller: scroll,
          padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 3.h),
          children: [
            Text(L.t('Club machines', 'أجهزة النادي'), style: Hp.title),
            SizedBox(height: 1.h),
            for (final m in sorted)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(2.w),
                  child: m.photoUrl.isEmpty
                      ? Container(
                          width: 12.w,
                          height: 12.w,
                          color: Hp.fill,
                          child: const AppGlyph(
                            PhosphorIconsDuotone.barbell,
                            color: Hp.muted,
                          ),
                        )
                      : CachedNetworkImage(
                          imageUrl: m.photoUrl,
                          width: 12.w,
                          height: 12.w,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) =>
                              Container(width: 12.w, color: Hp.fill),
                        ),
                ),
                title: Text(
                  m.name,
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                subtitle: Text(
                  [m.code, if (m.location.isNotEmpty) m.location].join(' · '),
                  style: TextStyle(fontSize: 12.sp, color: Hp.muted),
                ),
                trailing: m.has(widget.exercise.name)
                    ? const AppGlyph(PhosphorIconsDuotone.checkCircle, color: Hp.good)
                    : null,
                onTap: () => Navigator.pop(c, m),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _machineId = picked.id;
      if (picked.code.isNotEmpty) _number.text = picked.code;
      if (picked.location.isNotEmpty) _location.text = picked.location;
      if (picked.photoUrl.isNotEmpty) _photo = picked.photoUrl;
    });
  }

  Future<void> _pickPhoto(ImageSource source) async {
    final XFile? picked;
    try {
      picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 80,
      );
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.machine_info_sheet');
      if (mounted) {
        AppSnackbar.error(
          context,
          L.t("Couldn't open the photos", 'ما قدرنا نفتح الصور'),
        );
      }
      return;
    }
    if (picked == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final url = await ref
          .read(machinesRepositoryProvider)
          .uploadMachinePhoto(widget.gymId, File(picked.path));
      if (!mounted) return;
      setState(() {
        _photo = url;
        _uploading = false;
      });
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.machine_info_sheet');
      if (!mounted) return;
      setState(() => _uploading = false);
      AppSnackbar.error(context, L.t("Couldn't upload", 'ما انرفعت الصورة'));
    }
  }

  void _save() {
    final info = ExerciseMachineInfo(
      gymId: widget.gymId,
      machineId: _machineId,
      number: _number.text.trim(),
      photoUrl: _photo,
      location: _location.text.trim(),
      note: _note.text.trim(),
    );
    Navigator.pop<MachineInfoEdit>(context, (info: info.isEmpty ? null : info));
  }

  InputDecoration _field(String label, String hint) => InputDecoration(
    labelText: label,
    hintText: hint,
    filled: true,
    fillColor: Hp.fill,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(3.w),
      borderSide: BorderSide.none,
    ),
  );

  @override
  Widget build(BuildContext context) {
    ref.watch(gymMachinesProvider); // loaded for the picker
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(L.t('Machine info', 'معلومات الجهاز'), style: Hp.title),
            SizedBox(height: 0.4.h),
            Text(
              L.t(
                '${widget.exercise.shownName} · optional. The player sees it during the workout, in this club only.',
                '${widget.exercise.shownName} · اختياري. اللاعب بيشوفها وقت التمرين، وبس بهالنادي.',
              ),
              style: Hp.caption,
            ),
            SizedBox(height: 1.6.h),
            OutlinedButton.icon(
              onPressed: _pickClubMachine,
              icon: const AppGlyph(PhosphorIconsDuotone.qrCode),
              label: Text(
                _machineId.isEmpty
                    ? L.t('Pick from club machines', 'اختار من أجهزة النادي')
                    : L.t('Pick another machine', 'اختار جهاز تاني'),
                style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800),
              ),
            ),
            SizedBox(height: 1.6.h),
            TextField(
              controller: _number,
              maxLength: 20,
              decoration: _field(
                L.t('Machine number', 'رقم الجهاز'),
                L.t('e.g. 12', 'مثلاً: 12'),
              ),
            ),
            SizedBox(height: 0.6.h),
            TextField(
              controller: _location,
              maxLength: 120,
              decoration: _field(
                L.t('Where it is in the club', 'مكانه بالنادي'),
                L.t(
                  'e.g. Legs area — next to the leg press',
                  'مثلاً: قسم الأرجل — بجانب جهاز ضغط الأرجل',
                ),
              ),
            ),
            SizedBox(height: 0.6.h),
            TextField(
              controller: _note,
              maxLength: 160,
              maxLines: 2,
              decoration: _field(
                L.t('Note for the player', 'ملاحظة للاعب'),
                L.t('e.g. Use the top handle', 'مثلاً: استخدم المقبض العلوي'),
              ),
            ),
            SizedBox(height: 0.6.h),
            Row(
              children: [
                Expanded(
                  child: Text(
                    L.t('Machine photo', 'صورة الجهاز'),
                    style: Hp.heading,
                  ),
                ),
                if (_photo.isNotEmpty && !_uploading)
                  IconButton(
                    tooltip: L.t('Remove the photo', 'شيل الصورة'),
                    onPressed: () => setState(() => _photo = ''),
                    icon: const AppGlyph(
                      PhosphorIconsDuotone.trash,
                      color: Hp.danger,
                    ),
                  ),
              ],
            ),
            SizedBox(height: 0.8.h),
            if (_uploading)
              Container(
                height: 18.h,
                decoration: BoxDecoration(
                  color: Hp.fill,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                alignment: Alignment.center,
                child: const CircularProgressIndicator(color: Hp.orange),
              )
            else if (_photo.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(3.w),
                child: CachedNetworkImage(
                  imageUrl: _photo,
                  height: 18.h,
                  fit: BoxFit.cover,
                  placeholder: (_, _) =>
                      Container(height: 18.h, color: Hp.fill),
                  errorWidget: (_, _, _) =>
                      Container(height: 18.h, color: Hp.fill),
                ),
              ),
            SizedBox(height: 1.h),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _uploading
                        ? null
                        : () => _pickPhoto(ImageSource.camera),
                    icon: const AppGlyph(PhosphorIconsDuotone.camera),
                    label: Text(L.t('Take a photo', 'صوّر')),
                  ),
                ),
                SizedBox(width: 2.w),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _uploading
                        ? null
                        : () => _pickPhoto(ImageSource.gallery),
                    icon: const AppGlyph(PhosphorIconsDuotone.images),
                    label: Text(L.t('From gallery', 'من المعرض')),
                  ),
                ),
              ],
            ),
            SizedBox(height: 2.h),
            ElevatedButton(
              onPressed: _uploading ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: Hp.orange,
                padding: EdgeInsets.symmetric(vertical: 1.4.h),
              ),
              child: Text(
                L.t('Done', 'تم'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.onOrange,
                ),
              ),
            ),
            if (_old != null)
              TextButton(
                onPressed: () =>
                    Navigator.pop<MachineInfoEdit>(context, (info: null)),
                child: Text(
                  L.t('Remove machine info', 'احذف معلومات الجهاز'),
                  style: TextStyle(fontSize: 13.sp, color: Hp.danger),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
