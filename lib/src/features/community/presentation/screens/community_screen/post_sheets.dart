part of '../community_screen.dart';

extension _PostSheets on CommunityScreen {
  void _showEditPostBottomSheet(
    BuildContext context,
    WidgetRef ref,
    Post post,
  ) {
    final contentController = TextEditingController(text: post.content);
    String error = '';

    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).viewPadding.bottom + 2.h,
                left: 5.w,
                right: 5.w,
                top: 3.h,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'edit_post'.tr(context),
                        style: TextStyle(
                          fontSize: 19.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      IconButton(
                        icon: AppGlyph(PhosphorIconsDuotone.x, size: 20.sp),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  SizedBox(height: 2.h),
                  TextField(
                    controller: contentController,
                    maxLines: 5,
                    style: TextStyle(fontSize: 14.sp),
                    decoration: InputDecoration(
                      hintText: 'whats_on_your_mind'.tr(context),
                      hintStyle: TextStyle(
                        color: Hp.faint,
                        fontSize: 14.sp,
                      ),
                      border: InputBorder.none,
                    ),
                  ),
                  if (error.isNotEmpty) ...[
                    SizedBox(height: 1.h),
                    Text(
                      error,
                      style: TextStyle(
                        color: Hp.danger,
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  SizedBox(height: 2.h),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: ElevatedButton(
                      onPressed: () async {
                        final content = contentController.text.trim();
                        if (content.isEmpty) {
                          setState(
                            () => error = 'post_cannot_be_empty'.tr(context),
                          );
                          return;
                        }

                        Navigator.pop(ctx);

                        try {
                          await ref
                              .read(communityRepositoryProvider)
                              .updatePostContent(post.id, content);
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  "${'failed_to_edit_post'.tr(context)}$e",
                                ),
                              ),
                            );
                          }
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Hp.ink,
                        padding: EdgeInsets.symmetric(
                          horizontal: 6.w,
                          vertical: 1.5.h,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                      ),
                      child: Text(
                        'save_capital'.tr(context),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 4.h),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showCommentsBottomSheet(
    BuildContext context,
    WidgetRef ref,
    Post post,
  ) {
    showModalBottomSheet<void>(
      useSafeArea: true,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => _CommentsSheet(post: post),
    );
  }

  void _showCreatePostBottomSheet(BuildContext context, WidgetRef ref) {
    final authUser = ref.read(authStateProvider).asData?.value;
    final userModel = ref.read(currentUserModelProvider).asData?.value;
    final gymId = userModel?.gymId?.trim();

    if (authUser == null ||
        userModel == null ||
        gymId == null ||
        gymId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('join_gym_before_posting'.tr(context))),
      );
      return;
    }

    // A full screen, not a sheet: two steps, a photo picker, a poll editor and
    // two toggles do not fit above a keyboard.
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CreatePostScreen(
          gymId: gymId,
          user: userModel,
          authorUid: authUser.uid,
          authorName: _displayName(userModel),
        ),
      ),
    );
  }

  void _showCreateChallengeBottomSheet(BuildContext context, WidgetRef ref) {
    final authUser = ref.read(authStateProvider).asData?.value;
    final userModel = ref.read(currentUserModelProvider).asData?.value;
    final gymId = userModel?.gymId?.trim();

    if (authUser == null ||
        userModel == null ||
        gymId == null ||
        gymId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('join_gym_before_challenges'.tr(context))),
      );
      return;
    }
    if (!_canCreateChallenge(userModel.role)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('only_gym_owners_add_challenges'.tr(context))),
      );
      return;
    }

    final titleController = TextEditingController();
    final descriptionController = TextEditingController();
    String error = '';

    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).viewPadding.bottom + 2.h,
                left: 5.w,
                right: 5.w,
                top: 3.h,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'create_challenge'.tr(context),
                        style: TextStyle(
                          fontSize: 19.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      IconButton(
                        icon: AppGlyph(PhosphorIconsDuotone.x, size: 20.sp),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  SizedBox(height: 2.h),
                  TextField(
                    controller: titleController,
                    style: TextStyle(fontSize: 14.sp),
                    decoration: InputDecoration(
                      hintText: 'challenge_title'.tr(context),
                      hintStyle: TextStyle(
                        color: Hp.faint,
                        fontSize: 14.sp,
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  SizedBox(height: 1.5.h),
                  TextField(
                    controller: descriptionController,
                    maxLines: 4,
                    style: TextStyle(fontSize: 14.sp),
                    decoration: InputDecoration(
                      hintText: 'challenge_details'.tr(context),
                      hintStyle: TextStyle(
                        color: Hp.faint,
                        fontSize: 14.sp,
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (error.isNotEmpty) ...[
                    SizedBox(height: 1.h),
                    Text(
                      error,
                      style: TextStyle(
                        color: Hp.danger,
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  SizedBox(height: 2.h),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: ElevatedButton(
                      onPressed: () async {
                        final title = titleController.text.trim();
                        final description = descriptionController.text.trim();
                        if (title.isEmpty || description.isEmpty) {
                          setState(() {
                            error = 'fill_challenge_details'.tr(context);
                          });
                          return;
                        }

                        final now = DateTime.now();
                        final challenge = Challenge(
                          id: now.millisecondsSinceEpoch.toString(),
                          gymId: gymId,
                          createdByUid: authUser.uid,
                          createdByName: _displayName(userModel),
                          createdByRole: userModel.role,
                          title: title,
                          description: description,
                          createdAt: now,
                          startDate: now,
                          endDate: now.add(const Duration(days: 7)),
                        );

                        Navigator.pop(ctx);

                        try {
                          await ref
                              .read(communityRepositoryProvider)
                              .createChallenge(challenge);
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  "${'failed_to_create_challenge'.tr(context)}$e",
                                ),
                              ),
                            );
                          }
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Hp.ink,
                        padding: EdgeInsets.symmetric(
                          horizontal: 6.w,
                          vertical: 1.5.h,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                      ),
                      child: Text(
                        'create_capital'.tr(context),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 4.h),
                ],
              ),
            );
          },
        );
      },
    );
  }

  bool _canCreateChallenge(String? role) {
    final normalized = role?.trim().toLowerCase();
    return normalized == 'owner' ||
        normalized == 'admin' ||
        normalized == 'coach' ||
        normalized == 'superadmin';
  }
}
