part of '../create_post_screen.dart';

DuoIcon _categoryIcon(PostCategory c) => switch (c) {
  PostCategory.general => PhosphorIconsDuotone.chatCircle,
  PostCategory.fitness => PhosphorIconsDuotone.barbell,
  PostCategory.healthcare => PhosphorIconsDuotone.firstAid,
  PostCategory.weightLoss => PhosphorIconsDuotone.scales,
  PostCategory.recipe => PhosphorIconsDuotone.receipt,
  PostCategory.nutrition => PhosphorIconsDuotone.forkKnife,
  PostCategory.diet => PhosphorIconsDuotone.leaf,
  PostCategory.meditation => PhosphorIconsDuotone.personSimpleTaiChi,
  PostCategory.supplement => PhosphorIconsDuotone.pill,
  PostCategory.aiMl => PhosphorIconsDuotone.sparkle,
};

String _categoryLabel(PostCategory c) => switch (c) {
  PostCategory.general => L.t('General', 'عام'),
  PostCategory.fitness => L.t('Fitness', 'لياقة'),
  PostCategory.healthcare => L.t('Healthcare', 'صحة'),
  PostCategory.weightLoss => L.t('Weight loss', 'خسارة وزن'),
  PostCategory.recipe => L.t('Recipe', 'وصفة'),
  PostCategory.nutrition => L.t('Nutrition', 'تغذية'),
  PostCategory.diet => L.t('Diet', 'حِمية'),
  PostCategory.meditation => L.t('Meditation', 'تأمّل'),
  PostCategory.supplement => L.t('Supplement', 'مكمّلات'),
  PostCategory.aiMl => L.t('AI', 'ذكاء اصطناعي'),
};

/// A small on/off pill in the app's own language.
///
/// Display only: the whole row is the tap target, so this never needs its own
/// gesture handler — two nested ones would let a tap land on the switch and do
/// nothing while the same tap on the label worked.
class _Toggle extends StatelessWidget {
  const _Toggle({required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      width: 12.w,
      height: 6.4.w,
      padding: EdgeInsets.all(0.7.w),
      decoration: BoxDecoration(
        color: value ? Hp.orange : Hp.line,
        borderRadius: BorderRadius.circular(99),
      ),
      alignment: value
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        width: 5.w,
        height: 5.w,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}
