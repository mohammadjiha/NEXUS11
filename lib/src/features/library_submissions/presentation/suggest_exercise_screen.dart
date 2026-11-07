import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../../core/utils/image_decode.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../gym/data/exercises_repository.dart';
import '../../gym/models/exercise_model.dart';
import '../data/library_submissions_repository.dart';
import '../domain/library_rules.dart';
import 'my_submissions_screen.dart';
import 'widgets/lib_form.dart';
import 'widgets/review_actions.dart';

/// Suggest an exercise the library lacks — or, with [review], the super
/// admin's view of one waiting for approval.
///
/// Same fields as every exercise in all_exercises.json. Categories are picked
/// from the library's own values, never typed; the video is required and must
/// be YouTube. The server checks all of it again (library_moderation.js).
class SuggestExerciseScreen extends ConsumerStatefulWidget {
  const SuggestExerciseScreen({super.key, this.initialName = '', this.review});

  final String initialName;

  /// Set when the super admin opens a pending suggestion from the queue.
  final LibrarySubmission? review;

  @override
  ConsumerState<SuggestExerciseScreen> createState() =>
      _SuggestExerciseScreenState();
}

class _SuggestExerciseScreenState extends ConsumerState<SuggestExerciseScreen> {
  final _form = GlobalKey<FormState>();
  final _nameAr = TextEditingController();
  final _nameEn = TextEditingController();
  final _video = TextEditingController();
  final _warnings = TextEditingController();
  final _warningsAr = TextEditingController();
  final List<TextEditingController> _steps = [];
  final List<TextEditingController> _stepsAr = [];

  String? _target;
  String _type = 'Strength';
  String? _equipment;
  String? _mechanics;
  String? _force;
  String? _level;
  Set<String> _secondary = {};
  bool _busy = false;

  /// Review only: the library exercise sharing this name, re-checked when
  /// the super admin edits a name.
  Future<ExerciseModel?>? _dup;

  bool get _reviewing => widget.review != null;

  @override
  void initState() {
    super.initState();
    final r = widget.review?.item;
    if (r == null) {
      final n = widget.initialName;
      // Whatever they searched for, in the field that matches its script.
      if (RegExp('[\u0600-\u06FF]').hasMatch(n)) {
        _nameAr.text = n;
      } else {
        _nameEn.text = n;
      }
      _steps.add(TextEditingController());
      _stepsAr.add(TextEditingController());
      return;
    }
    String s(String k) {
      final v = '${r[k] ?? ''}'.trim();
      return v == 'None' ? '' : v;
    }

    _nameAr.text = s('NameAr');
    // An Arabic-only suggestion carries its Arabic name as Name until the
    // super admin gives it an English one here.
    final en = s('Name');
    _nameEn.text = en == _nameAr.text ? '' : en;
    _video.text = s('VideoLink');
    _warnings.text = s('Warnings');
    _warningsAr.text = s('WarningsAr');
    _target = _known(kTargetMuscles, s('TargetMuscleGroup'));
    _type = _known(kExerciseTypes, s('ExerciseType')) ?? 'Strength';
    _equipment = _known(kEquipment, s('EquipmentRequired'));
    _mechanics = _known(kMechanics, s('Mechanics'));
    _force = _known(kForceTypes, s('ForceType'));
    _level = _known(kLevels, s('ExperienceLevel'));
    _secondary = s('SecondaryMuscles')
        .split(',')
        .map((e) => e.trim())
        .where((e) => kSecondaryMuscles.any((o) => o.key == e))
        .toSet();
    for (final x in (r['Steps'] as List? ?? const [])) {
      _steps.add(TextEditingController(text: '$x'));
    }
    for (final x in (r['StepsAr'] as List? ?? const [])) {
      _stepsAr.add(TextEditingController(text: '$x'));
    }
    if (_steps.isEmpty) _steps.add(TextEditingController());
    if (_stepsAr.isEmpty) _stepsAr.add(TextEditingController());
    _dup = _existing();
  }

  void _nameChanged(String _) {
    if (_reviewing) setState(() => _dup = _existing());
  }

  static String? _known(List<LibOption> options, String v) =>
      options.any((o) => o.key == v) ? v : null;

  @override
  void dispose() {
    for (final c in [
      _nameAr, _nameEn, _video, _warnings, _warningsAr, ..._steps, ..._stepsAr,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// In the form the person fills in, steps and warnings are asked once, in
  /// the language they use the app in. The review shows both languages.
  bool get _showEnText => _reviewing || !L.isAr;
  bool get _showArText => _reviewing || L.isAr;

  List<String> _texts(List<TextEditingController> cs) =>
      cs.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();

  Map<String, dynamic> _item() => {
        'Name': _nameEn.text.trim(),
        'NameAr': _nameAr.text.trim(),
        'TargetMuscleGroup': _target,
        'ExerciseType': _type,
        'EquipmentRequired': _equipment,
        'Mechanics': _mechanics,
        'ForceType': _force,
        'ExperienceLevel': _level,
        'SecondaryMuscles': _secondary.toList(),
        'VideoLink': _video.text.trim(),
        'Steps': _showEnText ? _texts(_steps) : <String>[],
        'StepsAr': _showArText ? _texts(_stepsAr) : <String>[],
        'Warnings': _showEnText ? _warnings.text.trim() : '',
        'WarningsAr': _showArText ? _warningsAr.text.trim() : '',
      };

  /// A library exercise with the same name, if any. Checked against the
  /// bundled library, which the server cannot see.
  Future<ExerciseModel?> _existing() async {
    final keys = {
      libNameKey(_nameEn.text),
      libNameKey(_nameAr.text),
    }..removeWhere((k) => k.length < 2);
    if (keys.isEmpty) return null;
    final groups = await ref.read(allExercisesProvider.future);
    for (final g in groups) {
      for (final e in g.exercises) {
        if (keys.contains(libNameKey(e.name)) ||
            keys.contains(libNameKey(cleanExerciseName(e.name))) ||
            (e.nameAr != null && keys.contains(libNameKey(e.nameAr!)))) {
          return e;
        }
      }
    }
    return null;
  }

  bool _validate() {
    final ok = _form.currentState?.validate() ?? false;
    if (!ok) {
      AppSnackbar.auto(context, L.t('Check the highlighted fields', 'راجع الحقول المعلّمة بالأحمر'));
      return false;
    }
    if (_texts(_steps).isEmpty && _texts(_stepsAr).isEmpty) {
      AppSnackbar.auto(context, L.t('Write at least one step', 'اكتب خطوة واحدة على الأقل لطريقة الأداء'));
      return false;
    }
    return true;
  }

  Future<void> _submit() async {
    if (!_validate()) return;
    setState(() => _busy = true);
    try {
      final dup = await _existing();
      if (dup != null) {
        if (mounted) {
          AppSnackbar.auto(
            context,
            L.t('Already in the library as "${dup.localizedName('en')}"',
                'موجود بالمكتبة باسم «${dup.localizedName('ar')}»'),
          );
        }
        return;
      }
      await ref
          .read(librarySubmissionsRepositoryProvider)
          .submit(kind: 'exercise', item: _item());
      if (!mounted) return;
      await showSubmittedDialog(context, exercise: true);
      if (mounted) Navigator.of(context).pop();
    } on LibrarySubmissionException catch (e) {
      if (mounted) AppSnackbar.auto(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = youtubeIdOf(_video.text);
    return Form(
      key: _form,
      child: LibFormScaffold(
        title: _reviewing
            ? L.t('Review exercise', 'مراجعة تمرين مقترح')
            : L.t('Suggest an exercise', 'اقترح تمرين'),
        subtitle: _reviewing
            ? reviewSubtitle(widget.review!)
            : L.t(
                'You can use it right away. Everyone else sees it once the admin approves it.',
                'بتقدر تستخدمه انت فوراً، وبيظهر لباقي اللاعبين بعد موافقة الإدارة.',
              ),
        action: _reviewing ? null : const MySubmissionsAction(),
        bottom: _reviewing
            ? ReviewActions(
                submission: widget.review!,
                validate: () {
                  if (!_validate()) return false;
                  if (_nameEn.text.trim().isEmpty) {
                    AppSnackbar.auto(context, L.t('Write the English name before publishing — videos and routines are linked by it', 'اكتب الاسم بالإنجليزي قبل النشر — عليه بتنربط الفيديوهات والروتينات'));
                    return false;
                  }
                  return true;
                },
                item: _item,
              )
            : LibPrimaryButton(
                label: L.t('Send for approval', 'أرسل للموافقة'),
                busy: _busy,
                onPressed: _submit,
              ),
        children: [
          if (_dup != null) _DuplicateWarning(future: _dup!),
          LibSection(
            title: L.t('Name', 'الاسم'),
            children: [
              LibTextField(
                controller: _nameAr,
                label: L.t('Name in Arabic', 'الاسم بالعربي'),
                maxLength: LibLimits.name,
                textDirection: TextDirection.rtl,
                onChanged: _nameChanged,
                validator: (v) {
                  if (v.isEmpty && _nameEn.text.trim().isEmpty) {
                    return L.t('Enter a name', 'اكتب اسم التمرين');
                  }
                  return nameProblem(v, L.t('Arabic name', 'الاسم بالعربي'));
                },
              ),
              LibTextField(
                controller: _nameEn,
                label: L.t('Name in English', 'الاسم بالإنجليزي'),
                helper: _reviewing
                    ? L.t("Required to publish: it's the key videos, favorites and routines are linked by", 'مطلوب للنشر: هو المفتاح اللي بتنربط عليه الفيديوهات والمفضلة والروتينات')
                    : L.t('Optional', 'اختياري — الإدارة بتكمّله إذا ما بتعرفه'),
                maxLength: LibLimits.name,
                textDirection: TextDirection.ltr,
                onChanged: _nameChanged,
                validator: (v) => nameProblem(
                  v,
                  L.t('English name', 'الاسم بالإنجليزي'),
                  latinOnly: true,
                ),
              ),
            ],
          ),
          LibSection(
            title: L.t('Muscles', 'العضلات'),
            children: [
              LibPicker(
                label: L.t('Target muscle', 'العضلة المستهدفة'),
                options: kTargetMuscles,
                value: _target,
                onChanged: (v) => setState(() {
                  _target = v;
                  _secondary.remove(v);
                }),
              ),
              LibMultiChips(
                label: L.t('Secondary muscles (optional)', 'العضلات المساعدة (اختياري)'),
                options:
                    kSecondaryMuscles.where((o) => o.key != _target).toList(),
                selected: _secondary,
                onChanged: (v) => setState(() => _secondary = v),
              ),
            ],
          ),
          LibSection(
            title: L.t('Details', 'التفاصيل'),
            children: [
              LibPicker(
                label: L.t('Equipment', 'المعدّات'),
                options: kEquipment,
                value: _equipment,
                onChanged: (v) => setState(() => _equipment = v),
              ),
              LibPicker(
                label: L.t('Exercise type', 'نوع التمرين'),
                options: kExerciseTypes,
                value: _type,
                onChanged: (v) => setState(() => _type = v),
              ),
              LibPicker(
                label: L.t('Mechanics', 'الميكانيكا'),
                options: kMechanics,
                value: _mechanics,
                onChanged: (v) => setState(() => _mechanics = v),
              ),
              LibPicker(
                label: L.t('Force type', 'نوع القوة'),
                options: kForceTypes,
                value: _force,
                onChanged: (v) => setState(() => _force = v),
              ),
              LibPicker(
                label: L.t('Level', 'المستوى'),
                options: kLevels,
                value: _level,
                onChanged: (v) => setState(() => _level = v),
              ),
            ],
          ),
          LibSection(
            title: L.t('Video', 'الفيديو'),
            children: [
              LibTextField(
                controller: _video,
                label: L.t('YouTube link', 'رابط YouTube'),
                hint: 'https://youtu.be/…',
                textDirection: TextDirection.ltr,
                onChanged: (_) => setState(() {}),
                validator: (v) => youtubeIdOf(v) == null
                    ? L.t('A YouTube link is required', 'رابط فيديو من YouTube مطلوب')
                    : null,
              ),
              if (id != null) _VideoPreview(id: id),
            ],
          ),
          LibSection(
            title: L.t('How to do it', 'طريقة الأداء'),
            children: [
              if (_showArText)
                LibStepsEditor(
                  label: _reviewing ? L.t('Step (Arabic)', 'الخطوة (عربي)') : L.t('Step', 'الخطوة'),
                  controllers: _stepsAr,
                  textDirection: TextDirection.rtl,
                  onChanged: () => setState(() {}),
                ),
              if (_showEnText)
                LibStepsEditor(
                  label: _reviewing ? 'Step (English)' : 'Step',
                  controllers: _steps,
                  textDirection: TextDirection.ltr,
                  onChanged: () => setState(() {}),
                ),
            ],
          ),
          LibSection(
            title: L.t('Safety notes (optional)', 'تحذيرات ونصائح (اختياري)'),
            children: [
              if (_showArText)
                LibTextField(
                  controller: _warningsAr,
                  label: _reviewing ? L.t('Warnings (Arabic)', 'تحذيرات (عربي)') : L.t('Warnings', 'تحذيرات'),
                  maxLines: 4,
                  maxLength: LibLimits.warnings,
                  textDirection: TextDirection.rtl,
                  validator: (v) => textProblem(v, L.t('Warnings', 'التحذيرات')),
                ),
              if (_showEnText)
                LibTextField(
                  controller: _warnings,
                  label: _reviewing ? 'Warnings (English)' : 'Warnings',
                  maxLines: 4,
                  maxLength: LibLimits.warnings,
                  textDirection: TextDirection.ltr,
                  validator: (v) => textProblem(v, 'Warnings'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VideoPreview extends StatelessWidget {
  const _VideoPreview({required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.4.h),
      child: InkWell(
        borderRadius: BorderRadius.circular(3.w),
        onTap: () => launchUrl(
          Uri.parse('https://www.youtube.com/watch?v=$id'),
          mode: LaunchMode.externalApplication,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3.w),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image(
                  image: netImage('https://img.youtube.com/vi/$id/hqdefault.jpg'),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(color: Hp.fill),
                ),
                const Center(
                  child: AppGlyph(PhosphorIconsDuotone.playCircle,
                      color: Colors.white, size: 56),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// For the super admin: a library exercise with the same name. Approving
/// would replace it for everyone (the library merges on the English name),
/// so it is said before the button is pressed.
class _DuplicateWarning extends StatelessWidget {
  const _DuplicateWarning({required this.future});
  final Future<ExerciseModel?> future;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ExerciseModel?>(
      future: future,
      builder: (context, snap) {
        final e = snap.data;
        if (e == null) return const SizedBox.shrink();
        return Container(
          margin: EdgeInsets.only(bottom: 2.h),
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Hp.warnBg,
            borderRadius: BorderRadius.circular(4.w),
          ),
          child: Text(
            L.t("⚠️ There's already a library exercise with this name: «${e.localizedName('ar')}» (${e.name}). If you publish with the same English name, it will replace it for everyone.", '⚠️ في تمرين بالمكتبة بنفس الاسم: «${e.localizedName('ar')}» '
            '(${e.name}). إذا نشرته بنفس الاسم الإنجليزي رح يحلّ محلّه عند الكل.'),
            style: TextStyle(fontSize: 13.sp, color: Hp.warn, height: 1.5),
          ),
        );
      },
    );
  }
}
