part of '../community_screen.dart';

extension _PostDetails on CommunityScreen {
  Widget _buildWorkoutSummaryBox(Post post, BuildContext context) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: Hp.line),
      ),
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.all(3.w),
            decoration: BoxDecoration(
              color: Hp.ink,
              borderRadius: BorderRadius.vertical(top: Radius.circular(3.w)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'completed_workout_upper'.tr(context),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: Colors.white.withValues(alpha: 0.6),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      post.workoutTitle ?? 'workout_capital'.tr(context),
                      style: TextStyle(
                        fontSize: 16.sp,
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                if (post.formScore != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${post.formScore}',
                        style: TextStyle(
                          fontSize: 19.sp,
                          color: Hp.good,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        'form_score_upper'.tr(context),
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          color: Colors.white.withValues(alpha: 0.6),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.all(3.w),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildWorkoutStat(
                  '${post.durationMin ?? 0}m',
                  'duration_upper'.tr(context),
                ),
                _buildWorkoutStat(
                  '${post.setsCount ?? 0}',
                  'sets_upper'.tr(context),
                ),
                _buildWorkoutStat(
                  '${post.volume ?? 0}',
                  'volume_upper'.tr(context),
                ),
                _buildWorkoutStat(
                  '${post.calories ?? 0}',
                  'calories_upper'.tr(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkoutStat(String val, String label) {
    return Column(
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
          ),
        ),
        SizedBox(height: 0.3.h),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w700,
            color: Hp.muted,
          ),
        ),
      ],
    );
  }

  Widget _buildActionButton({
    required DuoIcon icon,
    required String count,
    required VoidCallback onTap,
    Color color = Hp.ink,
  }) {
    return Pressable(
      onTap: onTap,
      child: Row(
        children: [
          AppGlyph(icon, size: 20.sp, color: color),
          if (count.isNotEmpty) ...[
            SizedBox(width: 1.5.w),
            Text(
              count,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Report content (App Store Guideline 1.2). Presents a reason picker and
  /// files an immutable report for gym staff / super-admin to review.


  /// Block a user (App Store Guideline 1.2). Confirms, then adds them to the
  /// current user's block list so their content disappears from the feed.

  Future<void> _confirmDeletePost(
    BuildContext context,
    WidgetRef ref,
    Post post,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text(L.t('Delete post?', 'حذف المنشور؟'),
            style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800)),
        content: Text(
          L.t('This will permanently remove your post and its comments.',
              'سيُحذف منشورك وتعليقاته نهائيًا.'),
          style: TextStyle(fontSize: 14.sp, color: Hp.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('cancel'.tr(context),
                style: const TextStyle(color: Hp.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('delete'.tr(context),
                style: const TextStyle(
                    color: Hp.danger, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final errorPrefix = 'error_prefix'.tr(context);
    try {
      await ref.read(communityRepositoryProvider).deletePost(post.id);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$errorPrefix$e')));
    }
  }
}
