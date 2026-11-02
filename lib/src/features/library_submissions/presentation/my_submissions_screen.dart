import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../data/library_submissions_repository.dart';
import 'suggest_exercise_screen.dart';
import 'suggest_food_screen.dart';
import 'widgets/lib_form.dart';

/// The user's own suggestions and where each one stands: waiting, added to
/// the library, or not accepted — with the super admin's reason.
///
/// Reached from the suggest forms, from settings, and from the push a
/// review sends (route /my_submissions).
class MySubmissionsScreen extends ConsumerWidget {
  const MySubmissionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mySubmissionsProvider);
    final list = async.asData?.value ?? const <LibrarySubmission>[];
    return LibFormScaffold(
      title: L.t('My suggestions', 'اقتراحاتي'),
      subtitle: L.t(
        'Exercises and foods you suggested for the library.',
        'التمارين والأطعمة اللي اقترحتها للمكتبة.',
      ),
      bottom: Row(
        children: [
          Expanded(
            child: _NewButton(
              icon: PhosphorIconsDuotone.barbell,
              label: L.t('Exercise', 'اقترح تمرين'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const SuggestExerciseScreen())),
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: _NewButton(
              icon: PhosphorIconsDuotone.forkKnife,
              label: L.t('Food', 'اقترح طعام'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const SuggestFoodScreen())),
            ),
          ),
        ],
      ),
      children: [
        if (async.isLoading)
          Padding(
            padding: EdgeInsets.only(top: 10.h),
            child: const Center(
              child: CircularProgressIndicator(color: Hp.orange),
            ),
          )
        else if (list.isEmpty)
          Padding(
            padding: EdgeInsets.only(top: 8.h),
            child: Text(
              L.t(
                "Nothing yet. Can't find an exercise or a food? Suggest it below.",
                'ما في اقتراحات لسا. ما لقيت تمرين أو أكلة؟ اقترحها من تحت.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14.sp, color: Hp.muted, height: 1.5),
            ),
          )
        else
          for (final s in list) _SubmissionCard(s),
      ],
    );
  }
}

class _NewButton extends StatelessWidget {
  const _NewButton({required this.icon, required this.label, required this.onTap});
  final DuoIcon icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: Hp.orange,
        padding: EdgeInsets.symmetric(vertical: 1.6.h),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
      ),
      onPressed: onTap,
      icon: AppGlyph(icon, size: 16.sp),
      label: Text(label,
          style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900)),
    );
  }
}

class _SubmissionCard extends StatelessWidget {
  const _SubmissionCard(this.s);
  final LibrarySubmission s;

  @override
  Widget build(BuildContext context) {
    final (label, color, bg) = switch (s.status) {
      'approved' => (L.t('Added to the library', 'انضاف للمكتبة'), Hp.goodText, Hp.goodBg),
      'rejected' => (L.t('Not accepted', 'ما انقبل'), Hp.danger, Hp.dangerBg),
      _ => (L.t('Awaiting approval', 'بانتظار الموافقة'), Hp.orangeText, Hp.orangeBg),
    };
    final emoji = s.isExercise ? '🏋️' : '${s.item['emoji'] ?? '🍽️'}';
    return Container(
      margin: EdgeInsets.only(bottom: 1.4.h),
      padding: EdgeInsets.all(4.w),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppGlyph.emoji(emoji, size: 22.sp),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.displayName(L.isAr),
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.ink,
                      ),
                    ),
                    Text(
                      s.isExercise ? L.t('Exercise', 'تمرين') : L.t('Food', 'طعام'),
                      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                    ),
                  ],
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.5.h),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          if (s.isPending) ...[
            SizedBox(height: 1.h),
            Text(
              L.t(
                'You can already use it yourself.',
                'بتقدر تستخدمه انت من هلأ.',
              ),
              style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
            ),
          ],
          if (s.status == 'rejected' &&
              (s.rejectReason ?? '').trim().isNotEmpty) ...[
            SizedBox(height: 1.h),
            Text(
              '${L.t('Reason', 'السبب')}: ${s.rejectReason}',
              style: TextStyle(fontSize: 13.sp, color: Hp.danger, height: 1.45),
            ),
          ],
        ],
      ),
    );
  }
}

/// «اقتراحاتي» in the suggest forms' header.
class MySubmissionsAction extends StatelessWidget {
  const MySubmissionsAction({super.key});

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const MySubmissionsScreen()),
      ),
      icon: const AppGlyph(PhosphorIconsDuotone.clockCounterClockwise, color: Colors.white),
      label: Text(
        L.t('My suggestions', 'اقتراحاتي'),
        style: TextStyle(
          color: Colors.white,
          fontSize: 13.5.sp,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Said once after sending, so it is clear what happens next.
Future<void> showSubmittedDialog(BuildContext context, {required bool exercise}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(L.t('Sent ✅', 'انبعت ✅')),
      content: Text(
        exercise
            ? L.t(
                "You can use it in your library now. Once the admin approves it, every player gets it — we'll let you know.",
                'بتقدر تستخدمه بمكتبتك من هلأ. لما توافق عليه الإدارة بيصير عند كل اللاعبين، وبيوصلك إشعار.',
              )
            : L.t(
                "It's in your food search now. Once the admin approves it, every player gets it — we'll let you know.",
                'صار موجود ببحث الأكل عندك. لما توافق عليه الإدارة بيصير عند كل اللاعبين، وبيوصلك إشعار.',
              ),
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Hp.orange),
          onPressed: () => Navigator.pop(ctx),
          child: Text(L.t('OK', 'تمام')),
        ),
      ],
    ),
  );
}
