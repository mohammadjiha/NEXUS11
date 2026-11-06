part of '../community_screen.dart';

/// The comments sheet, as a widget that OWNS its controllers.
///
/// WHY THIS IS NOT A CLOSURE ANY MORE
/// ──────────────────────────────────
/// It used to be built inline, with the controllers created beside
/// showModalBottomSheet and torn down in `.whenComplete`:
///
///     ).whenComplete(() {
///       scrollController.dispose();
///       commentController.dispose();
///     });
///
/// whenComplete fires the moment Navigator.pop is called — NOT when the
/// closing animation ends. The sheet is still on screen and the TextField is
/// still mounted and still listening, so disposing its controller there pulls
/// the ground out from under a live widget:
///
///     'package:flutter/src/widgets/framework.dart':
///     Failed assertion: '_dependents.isEmpty': is not true
///
/// The TextField then reports an infinite height mid-layout, which is the
/// "RenderFlex overflowed by Infinity pixels" that follows. It only appeared
/// when the sheet was flicked down FAST: wait for the animation and the widget
/// is already gone before the dispose lands, so the race never opens.
///
/// A State's dispose() runs after the element is unmounted, which is the one
/// moment that is always safe. Same fix as the weight-logging sheet.
///
/// ConsumerStatefulWidget rather than StatefulWidget: the tree below hands
/// `ref` to the shared action helpers, and a plain State has none.
class _CommentsSheet extends ConsumerStatefulWidget {
  const _CommentsSheet({required this.post});

  final Post post;

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  final commentController = TextEditingController();
  final scrollController = ScrollController();

  /// Pagination: start with 15 comments, load 15 more on scroll-to-bottom.
  static const pageSize = 15;
  final limitN = ValueNotifier<int>(pageSize);

  /// How many are currently loaded — set by the builder below.
  int lastCount = 0;

  @override
  void initState() {
    super.initState();
    scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!scrollController.hasClients) return;
    final pos = scrollController.position;
    // Near the bottom AND the last batch filled the limit (so there may be
    // more) → request the next page.
    if (pos.pixels >= pos.maxScrollExtent - 200 && lastCount >= limitN.value) {
      limitN.value += pageSize;
    }
  }

  @override
  void dispose() {
    // Removed before disposing: the listener was attached to a local variable
    // with nothing ever detaching it, and its lifetime is now the State's.
    scrollController.removeListener(_onScroll);
    scrollController.dispose();
    limitN.dispose();
    commentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    return ValueListenableBuilder<int>(
      valueListenable: limitN,
      builder: (ctx, limit, _) => Consumer(
      builder: (context, sheetRef, _) {
        final commentsAsync = sheetRef.watch(
          commentsStreamProvider((postId: post.id, limit: limit)),
        );

        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).viewPadding.bottom + 2.h,
          ),
          child: SizedBox(
            height: 72.h,
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(5.w, 2.h, 3.w, 1.h),
                  child: Row(
                    children: [
                      Text('comments_capital'.tr(context), style: Hp.title),
                      const Spacer(),
                      Pressable(
                        onTap: () => Navigator.pop(ctx),
                        child: Container(
                          width: 10.w,
                          height: 10.w,
                          decoration: const BoxDecoration(
                            color: Hp.fill,
                            shape: BoxShape.circle,
                          ),
                          child: AppGlyph(
                            PhosphorIconsDuotone.x,
                            size: NxIconSize.sm,
                            color: Hp.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Hp.line),
                Expanded(
                  child: commentsAsync.when(
                    loading: () => const SkeletonListPage(count: 5),
                    error: (e, st) => Center(
                      child: Text(
                        "${'error_loading_comments'.tr(context)}$e",
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          color: Hp.muted,
                        ),
                      ),
                    ),
                    data: (comments) {
                      lastCount = comments.length;
                      final myUid = sheetRef
                          .read(authStateProvider)
                          .asData
                          ?.value
                          ?.uid;
                      // Hide comments from blocked users (App Store 1.2).
                      final blocked = sheetRef
                              .read(currentUserModelProvider)
                              .asData
                              ?.value
                              ?.blockedUsers ??
                          const <String>[];
                      if (blocked.isNotEmpty) {
                        comments = comments
                            .where((c) => !blocked.contains(c.userId))
                            .toList();
                      }
                      if (comments.isEmpty) {
                        return Center(
                          child: Text(
                            'no_comments_yet_capital'.tr(context),
                            style: TextStyle(
                              fontSize: 14.sp,
                              color: Hp.muted,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        );
                      }

                      // Full batch → there may be more to page in.
                      final hasMore = comments.length >= limit;
                      return ListView.separated(
                        controller: scrollController,
                        padding: EdgeInsets.symmetric(
                          horizontal: 5.w,
                          vertical: 2.h,
                        ),
                        itemCount: comments.length + (hasMore ? 1 : 0),
                        separatorBuilder: (context, index) =>
                            SizedBox(height: 1.5.h),
                        itemBuilder: (context, index) {
                          if (index >= comments.length) {
                            return Padding(
                              padding: EdgeInsets.symmetric(vertical: 2.h),
                              child: const Center(
                                child: SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Hp.muted,
                                  ),
                                ),
                              ),
                            );
                          }
                          final comment = comments[index];
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              UserAvatar(
                                size: 9.w,
                                imageRef: comment.userAvatar,
                                initials: comment.userName.trim().isEmpty
                                    ? ''
                                    : String.fromCharCode(
                                        comment.userName.trim().runes.first,
                                      ),
                              ),
                              SizedBox(width: 2.w),
                              // A bubble, the shape every messaging app gives a
                              // reply. Bare text beside an avatar read as a
                              // line of a list, not as something someone SAID.
                              Expanded(
                                child: Container(
                                  padding: EdgeInsets.fromLTRB(
                                    NxSpace.sm,
                                    NxSpace.xs,
                                    NxSpace.sm,
                                    NxSpace.xs,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Hp.fill,
                                    borderRadius: BorderRadiusDirectional.only(
                                      topEnd: Radius.circular(NxRadius.lg),
                                      bottomStart: Radius.circular(NxRadius.lg),
                                      bottomEnd: Radius.circular(NxRadius.lg),
                                      topStart: const Radius.circular(4),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              comment.userName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: NxType.body.copyWith(
                                                fontWeight: NxType.strong,
                                                color: Hp.ink,
                                                height: 1.3,
                                              ),
                                            ),
                                          ),
                                          SizedBox(width: NxSpace.xs),
                                          Text(
                                            _ago(comment.createdAt),
                                            style: Hp.caption,
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: NxSpace.xxs * 0.5),
                                      Text(comment.content, style: Hp.body),
                                    ],
                                  ),
                                ),
                              ),
                              // Owner-only edit/delete for this comment.
                              if (comment.userId == myUid)
                                PopupMenuButton<String>(
                                  padding: EdgeInsets.zero,
                                  icon: AppGlyph(PhosphorIconsDuotone.dotsThree,
                                      size: 16.sp,
                                      color: Hp.muted),
                                  onSelected: (v) {
                                    if (v == 'edit') {
                                      _showEditCommentSheet(
                                          context, ref, post, comment);
                                    } else if (v == 'delete') {
                                      _confirmDeleteComment(
                                          context, ref, post, comment);
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    PopupMenuItem(
                                      value: 'edit',
                                      child: Text(L.t('Edit', 'تعديل')),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text(
                                        L.t('Delete', 'حذف'),
                                        style: const TextStyle(
                                            color: Hp.danger),
                                      ),
                                    ),
                                  ],
                                )
                              // Non-owner: report the comment or block
                              // its author (App Store 1.2).
                              else
                                PopupMenuButton<String>(
                                  padding: EdgeInsets.zero,
                                  icon: AppGlyph(PhosphorIconsDuotone.dotsThree,
                                      size: 16.sp,
                                      color: Hp.muted),
                                  onSelected: (v) {
                                    if (v == 'report') {
                                      _confirmReport(
                                        context,
                                        ref,
                                        targetType: 'comment',
                                        targetId: comment.id,
                                        postId: post.id,
                                        reportedUserId: comment.userId,
                                        reportedUserName: comment.userName,
                                        contentSnapshot: comment.content,
                                      );
                                    } else if (v == 'block') {
                                      _confirmBlockUser(
                                        context,
                                        ref,
                                        blockedUid: comment.userId,
                                        blockedName: comment.userName,
                                      );
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    PopupMenuItem(
                                      value: 'report',
                                      child: Text(L.t(
                                          'Report', 'إبلاغ')),
                                    ),
                                    PopupMenuItem(
                                      value: 'block',
                                      child: Text(
                                        L.t('Block user', 'حظر المستخدم'),
                                        style: const TextStyle(
                                            color: Hp.danger),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
                const Divider(height: 1, color: Hp.line),
                Padding(
                  padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 2.h),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: commentController,
                          minLines: 1,
                          maxLines: 3,
                          style: TextStyle(fontSize: 14.sp),
                          decoration: InputDecoration(
                            hintText: 'write_a_comment'.tr(context),
                            hintStyle: TextStyle(
                              color: Hp.faint,
                              fontSize: 14.sp,
                            ),
                            filled: true,
                            fillColor: Hp.fill,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(5.w),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 4.w,
                              vertical: 1.3.h,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 2.w),
                      IconButton(
                        onPressed: () async {
                          final content = commentController.text.trim();
                          if (content.isEmpty) return;

                          final authUser = sheetRef
                              .read(authStateProvider)
                              .asData
                              ?.value;
                          final userModel = sheetRef
                              .read(currentUserModelProvider)
                              .asData
                              ?.value;
                          if (authUser == null || userModel == null) {
                            return;
                          }

                          final now = DateTime.now();
                          final comment = Comment(
                            id: now.millisecondsSinceEpoch.toString(),
                            gymId: post.gymId,
                            postId: post.id,
                            userId: authUser.uid,
                            userName: _displayName(userModel),
                            // The ref, so a chosen avatar travels with the
                            // comment the same way it does with a post.
                            userAvatar: avatarRef(
                              photoUrl: userModel.photoUrl,
                              avatarId: userModel.avatarId,
                            ),
                            content: content,
                            createdAt: now,
                          );

                          commentController.clear();

                          try {
                            await sheetRef
                                .read(communityRepositoryProvider)
                                .addComment(post.id, comment);
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    "${'failed_to_comment'.tr(context)}$e",
                                  ),
                                ),
                              );
                            }
                          }
                        },
                        // The send button looks like the one action it is:
                        // an indigo disc, white glyph (mirrors in Arabic).
                        icon: Container(
                          width: 11.w,
                          height: 11.w,
                          decoration: const BoxDecoration(
                            color: Hp.orange,
                            shape: BoxShape.circle,
                          ),
                          child: AppGlyph(
                            PhosphorIconsDuotone.paperPlaneRight, matchTextDirection: true,
                            size: NxIconSize.sm,
                            color: Hp.onOrange,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
      ),
    );
  }
}
