import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../data/library_submissions_repository.dart';
import '../../domain/library_rules.dart';
import 'lib_form.dart';

/// Who sent a suggestion and when — the review screen's subtitle.
String reviewSubtitle(LibrarySubmission s) {
  final role = switch (s.submitterRole) {
    'coach' => L.t('a coach', 'مدرب'),
    'independent' => L.t('an independent player', 'لاعب مستقل'),
    _ => L.t('a player', 'لاعب'),
  };
  final d = s.createdAt;
  final when = d == null ? '' : ' · ${d.day}/${d.month}/${d.year}';
  final who = s.submitterName.isEmpty ? role : '${s.submitterName} ($role)';
  return L.t('From $who$when\nEdit what you want before publishing — what you publish shows for every player.', 'من $who$when\nعدّل اللي بدك ياه قبل النشر — اللي بتنشره بيظهر لكل اللاعبين.');
}

/// Approve / reject, for the super admin. Approving sends the form as it now
/// stands, so a corrected name or step is what gets published; the server
/// validates it again before writing anything.
class ReviewActions extends ConsumerStatefulWidget {
  const ReviewActions({
    super.key,
    required this.submission,
    required this.validate,
    required this.item,
  });

  final LibrarySubmission submission;
  final bool Function() validate;
  final Map<String, dynamic> Function() item;

  @override
  ConsumerState<ReviewActions> createState() => _ReviewActionsState();
}

class _ReviewActionsState extends ConsumerState<ReviewActions> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() f, String done) async {
    setState(() => _busy = true);
    try {
      await f();
      if (!mounted) return;
      AppSnackbar.auto(context, done);
      Navigator.of(context).pop();
    } on LibrarySubmissionException catch (e) {
      if (mounted) AppSnackbar.auto(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _approve() async {
    if (!widget.validate()) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Publish for everyone?', 'نشر للكل؟')),
        content: Text(
          L.t('It gets added to the library for every player in every club, and the person who suggested it gets a notification.', 'رح ينضاف للمكتبة ويظهر لكل اللاعبين بكل الأندية، وبيوصل للّي اقترحه إشعار.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Ax.good),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('Publish', 'انشر')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(
      () => ref.read(librarySubmissionsRepositoryProvider).review(
            id: widget.submission.id,
            approve: true,
            item: widget.item(),
          ),
      L.t('Added to the library ✅', 'انضاف للمكتبة ✅'),
    );
  }

  Future<void> _reject() async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _RejectDialog(),
    );
    if (reason == null) return;
    await _run(
      () => ref.read(librarySubmissionsRepositoryProvider).review(
            id: widget.submission.id,
            approve: false,
            reason: reason,
          ),
      L.t('Rejected, and they got the reason', 'انرفض، ووصله السبب'),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: Ax.danger,
              side: const BorderSide(color: Ax.danger),
              padding: EdgeInsets.symmetric(vertical: 1.6.h),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4.w),
              ),
            ),
            onPressed: _busy ? null : _reject,
            child: Text(
              L.t('Reject', 'ارفض'),
              style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900),
            ),
          ),
        ),
        SizedBox(width: 3.w),
        Expanded(
          flex: 2,
          child: LibPrimaryButton(
            label: L.t('Approve and publish', 'وافق وانشر'),
            busy: _busy,
            color: Ax.good,
            onPressed: _approve,
          ),
        ),
      ],
    );
  }
}

class _RejectDialog extends StatefulWidget {
  const _RejectDialog();

  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  final _c = TextEditingController();

  static List<String> get _quick => [
    L.t('Already in the library', 'موجود بالمكتبة'),
    L.t("The information isn't accurate", 'المعلومات غير دقيقة'),
    L.t("The video doesn't show the exercise clearly", 'الفيديو ما بوضّح التمرين'),
    L.t('Inappropriate content', 'محتوى غير مناسب'),
  ];

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(L.t('Reason for rejecting', 'سبب الرفض')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 1.5.w,
            runSpacing: 0.6.h,
            children: [
              for (final q in _quick)
                ActionChip(
                  label: Text(q, style: TextStyle(fontSize: 12.sp)),
                  onPressed: () => setState(() => _c.text = q),
                ),
            ],
          ),
          SizedBox(height: 1.2.h),
          TextField(
            controller: _c,
            maxLines: 3,
            maxLength: LibLimits.reason,
            decoration: InputDecoration(
              hintText: L.t('The player will see this reason', 'اللاعب رح يشوف هالسبب'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(L.t('Cancel', 'إلغاء')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Ax.danger),
          onPressed: () => Navigator.pop(context, _c.text.trim()),
          child: Text(L.t('Reject', 'ارفض')),
        ),
      ],
    );
  }
}
