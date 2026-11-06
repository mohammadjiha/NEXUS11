part of '../community_screen.dart';

extension _PostCard on CommunityScreen {
  Widget _buildPostCard(
    BuildContext context,
    WidgetRef ref,
    Post post,
    String currentUserId,
  ) {
    final isLiked = post.likedBy.contains(currentUserId);

    return Container(
      margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.6.h),
      decoration: BoxDecoration(
        // White card on the ice ground, with the shared soft shadow — the
        // grey block on a white page looked like a disabled field.
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.8.h),
            child: Row(
              children: [
                // UserAvatar, not a bare CircleAvatar: post.userAvatar may
                // now hold an ASSET path (a chosen avatar) as well as a URL,
                // and NetworkImage cannot load the first. It also handles the
                // initials fallback, including the empty/whitespace-name case
                // that used to throw a RangeError here.
                UserAvatar(
                  size: 12.w,
                  imageRef: post.userAvatar,
                  initials: post.userName.trim().isEmpty
                      ? ''
                      : String.fromCharCode(post.userName.trim().runes.first),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        post.userName,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                      Text(
                        "${post.gymName != null ? '${post.gymName} · ' : ''}${_ago(post.createdAt)}",
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          color: Hp.muted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                if (post.userId == currentUserId)
                  PopupMenuButton<String>(
                    icon: AppGlyph(
                      PhosphorIconsDuotone.dotsThree,
                      color: Hp.muted,
                      size: 18.sp,
                    ),
                    onSelected: (value) {
                      if (value == 'edit') {
                        _showEditPostBottomSheet(context, ref, post);
                      } else if (value == 'delete') {
                        _confirmDeletePost(context, ref, post);
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'edit',
                        child: Text('edit_post'.tr(context)),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          L.t('Delete post', 'حذف المنشور'),
                          style: const TextStyle(color: Hp.danger),
                        ),
                      ),
                    ],
                  )
                else
                  PopupMenuButton<String>(
                    icon: AppGlyph(
                      PhosphorIconsDuotone.dotsThree,
                      color: Hp.muted,
                      size: 18.sp,
                    ),
                    onSelected: (value) {
                      if (value == 'report') {
                        _confirmReport(
                          context,
                          ref,
                          targetType: 'post',
                          targetId: post.id,
                          reportedUserId: post.userId,
                          reportedUserName: post.userName,
                          contentSnapshot: post.content,
                        );
                      } else if (value == 'block') {
                        _confirmBlockUser(
                          context,
                          ref,
                          blockedUid: post.userId,
                          blockedName: post.userName,
                        );
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'report',
                        child: Text(L.t('Report post', 'الإبلاغ عن المنشور')),
                      ),
                      PopupMenuItem(
                        value: 'block',
                        child: Text(
                          L.t('Block user', 'حظر المستخدم'),
                          style: const TextStyle(color: Hp.danger),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          // Badges: pinned, private, category.
          //
          // "Only you" is for the author — nobody else can read the card at
          // all, since the rules deny it — and it explains why no one is
          // replying to it.
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 0.8.h),
            child: Wrap(
              spacing: 1.5.w,
              runSpacing: 0.6.h,
              children: [
                if (post.isPinned)
                  _postBadge(PhosphorIconsDuotone.pushPin, L.t('Pinned', 'مثبّت')),
                if (post.isPrivate)
                  _postBadge(PhosphorIconsDuotone.lock, L.t('Only you', 'أنت فقط')),
                _postBadge(null, _postCategoryLabel(post.category)),
              ],
            ),
          ),

          // Caption
          if (post.content.isNotEmpty)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
              child: Text(
                post.content,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                  color: Hp.ink,
                  height: 1.5,
                ),
              ),
            ),

          if (post.isPoll) _buildPoll(context, ref, post, currentUserId),

          SizedBox(height: 1.h),

          // Image (if any)
          if (post.imageUrl != null && post.imageUrl!.isNotEmpty)
            Container(
              width: double.infinity,
              height: 35.h,
              decoration: BoxDecoration(
                color: Hp.line,
                image: DecorationImage(
                  // Was a bare NetworkImage: no disk cache, and no decode cap
                  // either — a 4000px phone photo was decoded at full size
                  // into a 35%-height slot, for every post in the feed.
                  image: netImage(post.imageUrl!, cacheWidth: 1080),
                  fit: BoxFit.cover,
                ),
              ),
            ),

          // Workout Summary Box (if applicable)
          if (post.isWorkout) _buildWorkoutSummaryBox(post, context),

          // Actions Row
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
            child: Row(
              children: [
                _buildActionButton(
                  icon: isLiked
                      ? PhosphorIconsDuotone.heart
                      : PhosphorIconsDuotone.heart,
                  color: isLiked
                      ? Hp.danger
                      : Hp.ink,
                  count: post.likesCount.toString(),
                  onTap: () {
                    if (currentUserId.isEmpty) return;
                    // Fire-and-forget: the local cache updates on this frame,
                    // so the heart fills immediately. Errors are swallowed
                    // because the cache rolls the like back on its own if the
                    // server rejects the write — showing an error dialog for a
                    // like would be more disruptive than the failure itself.
                    unawaited(
                      ref
                          .read(communityRepositoryProvider)
                          .toggleLike(
                            post.id,
                            currentUserId,
                            isCurrentlyLiked: isLiked,
                          )
                          .catchError((_) {}),
                    );
                  },
                ),
                SizedBox(width: 4.w),
                _buildActionButton(
                  icon: PhosphorIconsDuotone.chatCircle,
                  count: post.commentsCount.toString(),
                  onTap: () {
                    _showCommentsBottomSheet(context, ref, post);
                  },
                ),
                // Share + bookmark removed (they were dead no-op buttons).
              ],
            ),
          ),
          // (The 1.5px rule that closed every card is gone: inside a
          // rounded card it drew a grey band along the bottom edge.)
        ],
      ),
    );
  }

  /// A small white pill on the card fill.
  ///
  /// [icon] null for the category, which needs no glyph — the word is the
  /// whole content, and an icon per category would be ten more decisions.
  Widget _postBadge(DuoIcon? icon, String label) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.4.h),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            AppGlyph(icon, size: 11.sp, color: Hp.orangeText),
            SizedBox(width: 1.2.w),
          ],
          Text(
            label,
            // 12.5, up from 10.5 — the smallest text on the screen was the
            // category, which is exactly what someone scanning a feed reads.
            style: NxType.caption.copyWith(
              fontWeight: NxType.strong,
              color: icon != null ? Hp.orangeText : Hp.muted,
            ),
          ),
        ],
      ),
    );
  }

  String _postCategoryLabel(PostCategory c) => switch (c) {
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

  /// A poll's options, as bars that fill with the share of the vote.
  ///
  /// Results are visible before voting rather than after. Hiding them is the
  /// usual choice — it stops the leader pulling more votes — but it also means
  /// a member who has already voted from another device sees an empty poll and
  /// votes again. Showing them keeps the card honest at the cost of some
  /// bandwagoning, which is the better trade for a gym of a few dozen people.
  Widget _buildPoll(
    BuildContext context,
    WidgetRef ref,
    Post post,
    String currentUserId,
  ) {
    final myChoice = post.pollChoiceOf(currentUserId);
    final total = post.pollTotalVotes;

    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
      child: Column(
        children: [
          ...List.generate(post.pollOptions.length, (i) {
            final votes = post.pollVotesFor(i);
            // Guard the divide: a poll with no votes yet would be 0/0.
            final share = total == 0 ? 0.0 : votes / total;
            final mine = myChoice == i;

            return Padding(
              padding: EdgeInsets.only(bottom: 1.h),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: currentUserId.isEmpty
                    ? null
                    : () => ref.read(communityRepositoryProvider).votePoll(
                          postId: post.id,
                          uid: currentUserId,
                          optionIndex: i,
                        ),
                child: Stack(
                  children: [
                    // The filled portion, drawn UNDER the label so the text
                    // stays legible whatever the share.
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3.w),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FractionallySizedBox(
                            widthFactor: share.clamp(0.0, 1.0),
                            child: ColoredBox(
                              color: Hp.orange.withValues(
                                alpha: mine ? 0.30 : 0.14,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 3.5.w,
                        vertical: 1.3.h,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.0),
                        borderRadius: BorderRadius.circular(3.w),
                        border: Border.all(
                          color: mine ? Hp.orange : Hp.line,
                          width: 1.6,
                        ),
                      ),
                      child: Row(
                        children: [
                          if (mine) ...[
                            AppGlyph(
                              PhosphorIconsDuotone.checkCircle,
                              size: 16.sp,
                              color: Hp.orangeText,
                            ),
                            SizedBox(width: 1.5.w),
                          ],
                          Expanded(
                            child: Text(
                              post.pollOptions[i],
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.w800,
                                color: Hp.ink,
                              ),
                            ),
                          ),
                          SizedBox(width: 2.w),
                          Text(
                            '${(share * 100).round()}%',
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w900,
                              color: mine ? Hp.orangeText : Hp.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              total == 1
                  ? L.t('1 vote', 'صوت واحد')
                  : L.t('$total votes', '$total أصوات'),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
                color: Hp.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
