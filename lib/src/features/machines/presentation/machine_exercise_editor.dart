import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../auth/data/auth_repository.dart';
import '../data/machines_repository.dart';
import '../models/machine_models.dart';
import 'machine_exercise_screen.dart' show CoachVideoPlayer;

/// The coach's video, target and notes for one exercise on a machine.
/// Returns the new detail (empty = cleared); null = closed without saving.
/// Saved with the machine.
Future<MachineExerciseDetail?> editMachineExercise(
  BuildContext context, {
  required String exercise,
  required String title,
  MachineExerciseDetail? detail,
}) => Navigator.of(context).push<MachineExerciseDetail>(
  MaterialPageRoute(
    builder: (_) => _MachineExerciseEditor(
      exercise: exercise,
      title: title,
      detail: detail,
    ),
  ),
);

/// Big enough for a few minutes of phone video, small enough not to fill the
/// gym's storage with raw 4K.
const _kMaxVideoBytes = 150 * 1024 * 1024;

class _MachineExerciseEditor extends ConsumerStatefulWidget {
  const _MachineExerciseEditor({
    required this.exercise,
    required this.title,
    this.detail,
  });

  final String exercise;
  final String title;
  final MachineExerciseDetail? detail;

  @override
  ConsumerState<_MachineExerciseEditor> createState() =>
      _MachineExerciseEditorState();
}

class _MachineExerciseEditorState
    extends ConsumerState<_MachineExerciseEditor> {
  late final _video = TextEditingController(
    text: widget.detail?.videoUrl ?? '',
  );
  late final _sets = TextEditingController(
    text: (widget.detail?.sets ?? 0) > 0 ? '${widget.detail!.sets}' : '',
  );
  late final _reps = TextEditingController(text: widget.detail?.reps ?? '');
  late final _rest = TextEditingController(
    text: (widget.detail?.restSec ?? 0) > 0 ? '${widget.detail!.restSec}' : '',
  );
  late final _tips = TextEditingController(text: widget.detail?.tips ?? '');

  /// Upload progress, 0–1; null when nothing is uploading.
  double? _progress;

  /// The video shown above — not rebuilt on every key typed in the link.
  late String _preview = widget.detail?.videoUrl ?? '';

  @override
  void dispose() {
    for (final c in [_video, _sets, _reps, _rest, _tips]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _upload() async {
    final gymId = ref.read(currentUserModelProvider).asData?.value?.gymId ?? '';
    if (gymId.isEmpty) return;
    final XFile? picked;
    try {
      picked = await ImagePicker().pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(minutes: 5),
      );
    } catch (caught) {
      logIgnoredError(caught, 'machines.machine_exercise_editor');
      if (mounted) {
        AppSnackbar.error(
          context,
          L.t("Couldn't open your videos", 'ما قدرنا نفتح الفيديوهات'),
        );
      }
      return;
    }
    if (picked == null || !mounted) return;
    final file = File(picked.path);
    if (await file.length() > _kMaxVideoBytes) {
      if (mounted) {
        AppSnackbar.warning(
          context,
          L.t(
            'The video is too big (150 MB at most) — trim it first.',
            'الفيديو كبير كتير (150 ميغا كحد أقصى) — قصّه أول.',
          ),
        );
      }
      return;
    }
    setState(() => _progress = 0);
    try {
      final url = await ref
          .read(machinesRepositoryProvider)
          .uploadExerciseVideo(
            gymId,
            file,
            onProgress: (p) {
              if (mounted) setState(() => _progress = p);
            },
          );
      if (!mounted) return;
      setState(() {
        _video.text = url;
        _preview = url;
        _progress = null;
      });
      AppSnackbar.success(context, L.t('Video uploaded', 'انرفع الفيديو'));
    } catch (caught) {
      logIgnoredError(caught, 'machines.machine_exercise_editor');
      if (!mounted) return;
      setState(() => _progress = null);
      AppSnackbar.error(context, L.t("Couldn't upload", 'ما انرفع الفيديو'));
    }
  }

  void _save() {
    final link = _video.text.trim();
    if (link.isNotEmpty && !(Uri.tryParse(link)?.isScheme('https') ?? false)) {
      AppSnackbar.warning(
        context,
        L.t(
          'The video link must start with https://',
          'رابط الفيديو لازم يبلّش بـ https://',
        ),
      );
      return;
    }
    Navigator.pop(
      context,
      MachineExerciseDetail(
        exercise: widget.exercise,
        videoUrl: link,
        sets: (int.tryParse(_sets.text.trim()) ?? 0).clamp(0, 20),
        reps: _reps.text.trim(),
        restSec: (int.tryParse(_rest.text.trim()) ?? 0).clamp(0, 900),
        tips: _tips.text.trim(),
      ),
    );
  }

  Widget _field(
    TextEditingController c,
    String label, {
    String? hint,
    int lines = 1,
    int? max,
    bool digits = false,
    ValueChanged<String>? onSubmitted,
  }) => Padding(
    padding: EdgeInsets.only(bottom: 1.4.h),
    child: TextField(
      controller: c,
      maxLines: lines,
      maxLength: max,
      keyboardType: digits ? TextInputType.number : null,
      inputFormatters: digits ? [FilteringTextInputFormatter.digitsOnly] : null,
      onChanged: (_) => setState(() {}),
      onSubmitted: onSubmitted,
      style: TextStyle(fontSize: 14.sp, color: Ax.ink),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3.w),
          borderSide: const BorderSide(color: Ax.line),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final link = _video.text.trim();
    final uploading = _progress != null;
    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        foregroundColor: Ax.ink,
        elevation: 0,
        title: Text(
          widget.title,
          style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
        children: [
          Text(
            L.t(
              'What players see when they scan this machine and open this exercise. Left empty, they see the NEXUS library video and tips.',
              'هاد اللي بيشوفه اللاعب لما يمسح الجهاز ويفتح هالتمرين. إذا تركته فاضي، بيشوف فيديو ونصائح مكتبة NEXUS.',
            ),
            style: TextStyle(fontSize: 13.sp, color: Ax.muted, height: 1.5),
          ),
          SizedBox(height: 2.h),
          Text(
            L.t('Video', 'الفيديو'),
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w900,
              color: Ax.ink,
            ),
          ),
          SizedBox(height: 0.8.h),
          if (_preview.isNotEmpty &&
              _preview == link &&
              (Uri.tryParse(_preview)?.isScheme('https') ?? false))
            Padding(
              padding: EdgeInsets.only(bottom: 1.h),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4.w),
                child: ColoredBox(
                  color: Ax.hero,
                  child: CoachVideoPlayer(
                    key: ValueKey(_preview),
                    url: _preview,
                  ),
                ),
              ),
            ),
          if (uploading)
            Padding(
              padding: EdgeInsets.only(bottom: 1.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(value: _progress, color: Ax.orange),
                  SizedBox(height: 0.6.h),
                  Text(
                    L.t(
                      'Uploading… ${((_progress ?? 0) * 100).round()}%',
                      'عم يرفع… ${((_progress ?? 0) * 100).round()}%',
                    ),
                    style: TextStyle(fontSize: 12.5.sp, color: Ax.muted),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: uploading ? null : _upload,
                  icon: const AppGlyph(PhosphorIconsDuotone.filmStrip),
                  label: Text(
                    link.isEmpty
                        ? L.t('Upload a video', 'ارفع فيديو')
                        : L.t('Replace the video', 'بدّل الفيديو'),
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              if (link.isNotEmpty) ...[
                SizedBox(width: 2.w),
                IconButton(
                  tooltip: L.t('Remove the video', 'شيل الفيديو'),
                  onPressed: uploading
                      ? null
                      : () => setState(() {
                          _video.clear();
                          _preview = '';
                        }),
                  icon: const AppGlyph(
                    PhosphorIconsDuotone.trash,
                    color: Ax.danger,
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: 1.2.h),
          _field(
            _video,
            L.t('…or a video link', '…أو رابط فيديو (يوتيوب مثلاً)'),
            hint: 'https://',
            onSubmitted: (v) => setState(() => _preview = v.trim()),
          ),
          SizedBox(height: 0.6.h),
          Text(
            L.t('Target', 'الهدف'),
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w900,
              color: Ax.ink,
            ),
          ),
          SizedBox(height: 0.8.h),
          Row(
            children: [
              Expanded(
                child: _field(
                  _sets,
                  L.t('Sets', 'جولات'),
                  hint: '3',
                  digits: true,
                ),
              ),
              SizedBox(width: 2.w),
              Expanded(
                child: _field(
                  _reps,
                  L.t('Reps', 'تكرار'),
                  hint: '8-12',
                  max: 20,
                ),
              ),
              SizedBox(width: 2.w),
              Expanded(
                child: _field(
                  _rest,
                  L.t('Rest (s)', 'راحة (ث)'),
                  hint: '90',
                  digits: true,
                ),
              ),
            ],
          ),
          _field(
            _tips,
            L.t('Your notes for players', 'ملاحظاتك للاعبين'),
            lines: 5,
            max: 1000,
            hint: L.t(
              'Seat height, grip, breathing, common mistakes…',
              'ارتفاع المقعد، المسكة، التنفس، الأخطاء الشائعة…',
            ),
          ),
          SizedBox(height: 1.h),
          FilledButton(
            onPressed: uploading ? null : _save,
            style: FilledButton.styleFrom(
              backgroundColor: Ax.orange,
              padding: EdgeInsets.symmetric(vertical: 1.7.h),
            ),
            child: Text(
              L.t('Done', 'تم'),
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w900,
                color: Ax.onOrange,
              ),
            ),
          ),
          SizedBox(height: 0.8.h),
          Text(
            L.t(
              'Saved for players when you save the machine.',
              'بينحفظ للاعبين لما تحفظ الجهاز.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.sp, color: Ax.muted),
          ),
        ],
      ),
    );
  }
}
