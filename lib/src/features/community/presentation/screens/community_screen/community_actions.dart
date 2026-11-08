part of '../community_screen.dart';

/// The create-post sheet.
///
/// Stateful, unlike the one it replaces: that one was a plain builder holding
/// a TextEditingController that nothing ever disposed, and it could not show
/// a picked image because a builder has no state to put it in.
///

// ── Shared community actions ─────────────────────────────────────────────────
//
// Moved off the screen's State and up to the top level.
//
// They were private methods on the screen's State, which made them unreachable
// from _CommentsSheet — the comments sheet is its own widget now (see the note
// on that class), and Dart gives no way to call another class's private
// instance methods.
//
// Nothing was lost in the move: each already took `context` and `ref` as
// explicit parameters and touched no field of the class it lived on. They were
// static helpers wearing an instance method's clothes, and both the screen and
// the sheet call them exactly as before.

Future<void> _confirmReport(
  BuildContext context,
  WidgetRef ref, {
  required String targetType,
  required String targetId,
  String? postId,
  required String reportedUserId,
  String? reportedUserName,
  String? contentSnapshot,
}) async {
  final me = ref.read(currentUserModelProvider).asData?.value;
  final gymId = me?.gymId?.trim() ?? '';
  if (me == null || gymId.isEmpty) return;

  final reasons = <String, String>{
    'spam': L.t('Spam or misleading', 'محتوى مزعج أو مضلّل'),
    'harassment': L.t('Harassment or bullying', 'تنمّر أو مضايقة'),
    'inappropriate':
        L.t('Inappropriate or offensive', 'محتوى غير لائق أو مسيء'),
    'violence': L.t('Violence or dangerous', 'عنف أو محتوى خطير'),
    'other': L.t('Something else', 'سبب آخر'),
  };

  final chosen = await showModalBottomSheet<String>(
    useSafeArea: true,
    context: context,
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 2.5.h, 5.w, 0.5.h),
              child: Text(
                L.t('Report', 'الإبلاغ'),
                style:
                    TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.h),
              child: Text(
                L.t('Why are you reporting this?',
                    'ليش تبلّغ عن هذا المحتوى؟'),
                style: TextStyle(
                    fontSize: 12.5.sp, color: Hp.muted),
              ),
            ),
            ...reasons.entries.map(
              (e) => ListTile(
                title: Text(e.value, style: TextStyle(fontSize: 14.sp)),
                onTap: () => Navigator.pop(ctx, e.key),
              ),
            ),
            SizedBox(height: 1.h),
          ],
        ),
      );
    },
  );
  if (chosen == null || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(communityRepositoryProvider).reportContent(
          reporterId: me.uid,
          gymId: gymId,
          targetType: targetType,
          targetId: targetId,
          postId: postId,
          reportedUserId: reportedUserId,
          reportedUserName: reportedUserName,
          contentSnapshot: contentSnapshot,
          reason: chosen,
        );
    messenger.showSnackBar(SnackBar(
      content: Text(L.t(
          'Thanks for reporting. Our team will review this within 24 hours.',
          'شكرًا لإبلاغك. سيراجع فريقنا هذا خلال 24 ساعة.')),
    ));
  } catch (caught) {
    logIgnoredError(caught, 'community.community_actions');
    messenger.showSnackBar(SnackBar(
      content: Text(L.t('Could not send report. Try again.',
          'تعذّر إرسال البلاغ. حاول مرة أخرى.')),
    ));
  }
}

Future<void> _confirmBlockUser(
  BuildContext context,
  WidgetRef ref, {
  required String blockedUid,
  String? blockedName,
}) async {
  final me = ref.read(currentUserModelProvider).asData?.value;
  if (me == null || blockedUid.isEmpty || blockedUid == me.uid) return;

  final name = (blockedName == null || blockedName.trim().isEmpty)
      ? L.t('this user', 'هذا المستخدم')
      : blockedName;

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
      title: Text(L.t('Block $name?', 'حظر $name؟'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800)),
      content: Text(
        L.t("You won't see their posts or comments anymore.",
            'لن ترى منشوراته أو تعليقاته بعد الآن.'),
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
          child: Text(L.t('Block', 'حظر'),
              style: const TextStyle(
                  color: Hp.danger, fontWeight: FontWeight.w700)),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref
        .read(communityRepositoryProvider)
        .blockUser(me.uid, blockedUid);
    messenger.showSnackBar(SnackBar(
      content: Text(L.t('User blocked.', 'تم حظر المستخدم.')),
    ));
  } catch (caught) {
    logIgnoredError(caught, 'community.community_actions');
    messenger.showSnackBar(SnackBar(
      content: Text(L.t('Could not block. Try again.',
          'تعذّر الحظر. حاول مرة أخرى.')),
    ));
  }
}

Future<void> _confirmDeleteComment(
  BuildContext context,
  WidgetRef ref,
  Post post,
  Comment comment,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
      title: Text(L.t('Delete comment?', 'حذف التعليق؟'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800)),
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
    await ref
        .read(communityRepositoryProvider)
        .deleteComment(post.id, comment.id);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$errorPrefix$e')));
  }
}

void _showEditCommentSheet(
  BuildContext context,
  WidgetRef ref,
  Post post,
  Comment comment,
) {
  final ctrl = TextEditingController(text: comment.content);
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
      title: Text(L.t('Edit comment', 'تعديل التعليق'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800)),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        minLines: 1,
        maxLines: 4,
        style: TextStyle(fontSize: 14.sp),
        decoration: InputDecoration(
          filled: true,
          fillColor: Hp.fill,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.w),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text('cancel'.tr(context),
              style: const TextStyle(color: Hp.muted)),
        ),
        TextButton(
          onPressed: () async {
            final text = ctrl.text.trim();
            Navigator.pop(ctx);
            if (text.isEmpty || text == comment.content) return;
            try {
              await ref
                  .read(communityRepositoryProvider)
                  .updateCommentContent(post.id, comment.id, text);
            } catch (e, st) {
              reportSilentError(e, st, 'community.editComment');
            }
          },
          child: Text('save'.tr(context),
              style: const TextStyle(
                  color: Hp.ink, fontWeight: FontWeight.w800)),
        ),
      ],
    ),
  );
}

String _displayName(UserModel user) {
  final name = [user.firstName, user.lastName]
      .where((part) => part != null && part.trim().isNotEmpty)
      .map((part) => part!.trim())
      .join(' ');
  if (name.isNotEmpty) return name;
  if (user.email.trim().isNotEmpty) return user.email.split('@').first;
  return 'Player';
}

/// Opens [postId] with its comments — where a "new comment" or "new like"
/// notification leads, the way Facebook opens the post itself rather than
/// the feed. A post deleted since then says so instead of opening nothing.
Future<void> openPostComments(BuildContext context, String postId) async {
  DocumentSnapshot<Map<String, dynamic>>? snap;
  try {
    snap = await ProviderScope.containerOf(context, listen: false)
        .read(communityRepositoryProvider)
        .getPost(postId);
  } catch (e, st) {
    reportSilentError(e, st, 'community.openPost');
  }
  if (!context.mounted) return;
  if (snap == null || !snap.exists) {
    AppSnackbar.auto(
      context,
      L.t('This post is no longer here.', 'هالمنشور ما عاد موجود.'),
    );
    return;
  }
  final post = Post.fromFirestore(snap);
  await showModalBottomSheet<void>(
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
