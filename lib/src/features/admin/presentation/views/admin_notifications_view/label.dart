part of '../admin_notifications_view.dart';

extension _AdminNotificationsViewStateLabel on _AdminNotificationsViewState {
  Widget _buildLabel(String text) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5.sp,
          fontWeight: FontWeight.w800,
          color: Hp.inkSoft,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  /// A recipient group: a quiet pill until chosen, then orange with a check
  /// (the same chip as the trial goals), with how many people it holds.
  Widget _buildGroupChip(String id, String label, _Audience audience,
      {DuoIcon? icon}) {
    final isSel = _selectedGroups.contains(id);
    final n = audience.count(id);
    return GestureDetector(
      onTap: () => _toggleGroup(id),
      child: AnimatedContainer(
        duration: NxMotion.fast,
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: isSel ? Hp.orangeBg : Hp.surface,
          borderRadius: NxRadius.pillAll,
          border: Border.all(
            color: isSel ? Hp.orange : Hp.line,
            width: isSel ? 1.6 : 1.2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isSel || icon != null) ...[
              AppGlyph(isSel ? PhosphorIconsDuotone.check : icon,
                  size: 14.sp, color: isSel ? Hp.orangeText : Hp.muted),
              SizedBox(width: 1.2.w),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                color: isSel ? Hp.orangeText : Hp.inkSoft,
              ),
            ),
            if (id != 'specific' || n > 0) ...[
              SizedBox(width: 1.5.w),
              Text(
                '$n',
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w800,
                  color: isSel ? Hp.orangeText : Hp.muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// A message type, each with its own icon and tone so the choice reads
  /// at a glance and matches the icon in the preview.
  Widget _buildTypePill(String id) {
    final type = _types[id]!;
    final isSel = _selectedType == id;
    return GestureDetector(
      onTap: () => _rebuild(() => _selectedType = id),
      child: AnimatedContainer(
        duration: NxMotion.fast,
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: isSel ? type.bg : Hp.surface,
          borderRadius: NxRadius.pillAll,
          border: Border.all(
            color: isSel ? type.text : Hp.line,
            width: isSel ? 1.6 : 1.2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppGlyph(type.icon,
                size: 14.sp, color: isSel ? type.text : Hp.muted),
            SizedBox(width: 1.2.w),
            Text(
              type.label,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                color: isSel ? type.text : Hp.inkSoft,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteHistoryItem(String? docId) async {
    if (docId == null) return;
    final gymId =
        ref.read(currentUserModelProvider).asData?.value?.gymId ?? '';
    if (gymId.isEmpty) return;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          isArabic ? 'حذف الإشعار؟' : 'Delete notification?',
          style: const TextStyle(
              color: Hp.ink, fontWeight: FontWeight.bold),
        ),
        content: Text(
          isArabic
              ? 'بينحذف من سجل الإرسال عندك فقط — اللاعبين اللي وصلهم ما بيتأثروا.'
              : 'Removes it from your sent history only — players who already received it are not affected.',
          style: const TextStyle(color: Hp.inkSoft),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(isArabic ? 'إلغاء' : 'Cancel',
                style: const TextStyle(color: Hp.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(isArabic ? 'حذف' : 'Delete',
                style: const TextStyle(color: Hp.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await ref
        .read(adminRepositoryProvider)
        .deleteNotificationHistoryItem(gymId, docId);
  }

  Widget _buildHistory(
      AsyncValue<List<Map<String, dynamic>>> historyAsync) {
    final count = historyAsync.asData?.value.length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(4.5.w, 2.h, 4.5.w, 1.2.h),
          child: Row(
            children: [
              Text(
                L.t('Sent history', 'سجل الإرسال'),
                style: Hp.heading.copyWith(fontSize: 14.5.sp),
              ),
              if (count > 0) ...[
                SizedBox(width: 2.w),
                Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 2.w, vertical: 0.2.h),
                  decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: NxRadius.pillAll,
                  ),
                  child: Text('$count',
                      style: TextStyle(
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.inkSoft)),
                ),
              ],
              const Spacer(),
              AppGlyph(PhosphorIconsDuotone.clockCounterClockwise, size: 13.sp, color: Hp.muted),
              SizedBox(width: 1.w),
              Text(L.t('Kept 30 days', 'يُحفظ 30 يوماً'),
                  style: Hp.caption.copyWith(fontSize: 11.sp)),
            ],
          ),
        ),
        historyAsync.when(
          data: (history) {
            if (history.isEmpty) return _buildHistoryEmpty();
            return Column(
              children: history.map((doc) {
                final ts = doc['sentAt'] as Timestamp?;
                final dateStr = ts != null
                    ? DateFormat('MMM d · HH:mm').format(ts.toDate())
                    : L.t('Just now', 'الآن');
                // Map raw keys → human-readable Arabic labels. The first
                // five are what the composer sends today; the rest are kept
                // for entries written by older builds.
                final groupLabels = <String, String>{
                  'all_players':          L.t('All players', 'كل اللاعبين'),
                  'active':               L.t('Active', 'النشطون'),
                  'expiring':             L.t('Expiring soon', 'ينتهي قريبًا'),
                  'all_coaches':          L.t('All coaches', 'كل المدربين'),
                  'specific':             L.t('Specific people', 'أشخاص محددون'),
                  'active_players':       L.t('Active players', 'اللاعبون النشطون'),
                  'expiring_soon':        L.t('Expiring soon', 'الاشتراكات المنتهية قريباً'),
                  'unpaid':               L.t('Unpaid', 'غير المدفوعين'),
                  'no_coach':             L.t('No coach', 'بدون كوتش'),
                  'coaches':              L.t('Coaches', 'الكوتشات'),
                  'specific_players':     L.t('Specific players', 'لاعبون محددون'),
                };
                final rawGroups = (doc['targetGroups'] as List?) ?? [];
                final targets = rawGroups
                    .map((g) => groupLabels[g.toString()] ?? g.toString())
                    .join(L.t(', ', '، '));
                final type = _types[doc['type']] ?? _types['general']!;
                return Container(
                  margin: EdgeInsets.only(
                      left: 4.w, right: 4.w, bottom: 1.h),
                  padding: EdgeInsets.all(3.5.w),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: NxRadius.lgAll,
                    boxShadow: Hp.cardShadow,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 10.w,
                        height: 10.w,
                        decoration: BoxDecoration(
                          color: type.bg,
                          borderRadius: NxRadius.mdAll,
                        ),
                        alignment: Alignment.center,
                        child: AppGlyph(type.icon,
                            size: 16.sp, color: type.text),
                      ),
                      SizedBox(width: 3.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    doc['title'] as String? ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 14.sp,
                                        fontWeight: FontWeight.w800,
                                        color: Hp.ink),
                                  ),
                                ),
                                SizedBox(width: 2.w),
                                Text(dateStr,
                                    style: TextStyle(
                                        fontSize: 11.sp,
                                        color: Hp.muted)),
                              ],
                            ),
                            SizedBox(height: 0.4.h),
                            Text(
                              doc['body'] as String? ?? '',
                              style: TextStyle(
                                  fontSize: 12.5.sp,
                                  height: 1.45,
                                  color: Hp.inkSoft),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            SizedBox(height: 1.h),
                            Row(
                              children: [
                                Flexible(
                                  child: Container(
                                    padding: EdgeInsets.symmetric(
                                        horizontal: 2.5.w, vertical: 0.4.h),
                                    decoration: BoxDecoration(
                                      color: Hp.goodBg,
                                      borderRadius: NxRadius.pillAll,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        AppGlyph(PhosphorIconsDuotone.checks,
                                            size: 12.sp,
                                            color: Hp.goodText),
                                        SizedBox(width: 1.w),
                                        Flexible(
                                          child: Text(
                                            targets,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 11.5.sp,
                                                fontWeight: FontWeight.w700,
                                                color: Hp.goodText),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                InkResponse(
                                  onTap: () => _confirmDeleteHistoryItem(
                                      doc['id'] as String?),
                                  radius: 20,
                                  child: Padding(
                                    padding: EdgeInsets.all(1.w),
                                    child: AppGlyph(
                                        PhosphorIconsDuotone.trash,
                                        size: 16.sp,
                                        color: Hp.danger
                                            .withValues(alpha: 0.7)),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            );
          },
          loading: () => const SkeletonListPage(),
          error: (e, _) =>
              Center(child: Text('error_with_detail'.trP(context, {'e': e}))),
        ),
      ],
    );
  }

  Widget _buildHistoryEmpty() {
    return Container(
      width: double.infinity,
      margin: EdgeInsets.symmetric(horizontal: 4.w),
      padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 3.5.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: NxRadius.lgAll,
        border: Border.all(color: Hp.line),
      ),
      child: Column(
        children: [
          Container(
            width: 16.w,
            height: 16.w,
            decoration: const BoxDecoration(
              color: Hp.orangeBg,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: AppGlyph(PhosphorIconsDuotone.trayArrowUp,
                size: 22.sp, color: Hp.orangeText),
          ),
          SizedBox(height: 1.5.h),
          Text(
            L.t('No sent notifications yet.', 'لا توجد إشعارات مرسلة بعد.'),
            textAlign: TextAlign.center,
            style: Hp.heading.copyWith(fontSize: 14.sp),
          ),
          SizedBox(height: 0.6.h),
          Text(
            L.t(
                'Every broadcast you send shows up here with its time and recipients.',
                'كل رسالة ترسلها ستظهر هنا مع وقتها والمستلمين.'),
            textAlign: TextAlign.center,
            style: Hp.caption,
          ),
        ],
      ),
    );
  }

  // ── Super Admin Inbox ─────────────────────────────────────────────────

  Widget _buildInbox(
      AsyncValue<List<Map<String, dynamic>>> inboxAsync, String gymId) {
    return inboxAsync.when(
      data: (messages) {
        if (messages.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppGlyph.emoji('📬', size: 48.sp),
                SizedBox(height: 2.h),
                Text(
                  L.t('No messages from Super Admin', 'لا توجد رسائل من السوبر أدمن'),
                  style: TextStyle(
                      color: Hp.muted,
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  L.t('System messages will appear here', 'ستظهر رسائل النظام هنا'),
                  style: TextStyle(
                      color: Hp.muted, fontSize: 12.5.sp),
                ),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
          itemCount: messages.length,
          itemBuilder: (_, i) {
            final msg = messages[i];
            final isUnread = msg['read'] != true;
            final ts = msg['sentAt'] as Timestamp?;
            final dateStr = ts != null
                ? DateFormat('MMM d, yyyy · HH:mm').format(ts.toDate())
                : '';
            final id = msg['id'] as String? ?? '';

            return GestureDetector(
              onTap: () {
                if (isUnread && id.isNotEmpty) {
                  ref
                      .read(adminRepositoryProvider)
                      .markSuperAdminMessageRead(gymId, id);
                }
                // Show full message
                showModalBottomSheet<void>(useSafeArea: true, 
                  context: context,
                  backgroundColor: Colors.transparent,
                  isScrollControlled: true,
                  builder: (_) => _MessageDetailSheet(msg: msg),
                );
              },
              child: Container(
                margin: EdgeInsets.only(bottom: 1.5.h),
                padding: EdgeInsets.all(5.w),
                decoration: BoxDecoration(
                  color: isUnread
                      ? Hp.blue.withValues(alpha: 0.08)
                      : Colors.white,
                  border: Border.all(
                    color: isUnread
                        ? Hp.blue.withValues(alpha: 0.25)
                        : Hp.line,
                    width: isUnread ? 1 : 0.5,
                  ),
                  borderRadius: BorderRadius.circular(4.w),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 14.w,
                      height: 14.w,
                      decoration: BoxDecoration(
                        color: Hp.blue.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child:
                          AppGlyph.emoji('🛡️', size: 22.sp),
                    ),
                    SizedBox(width: 4.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'nexus_super_admin'.tr(context),
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w700,
                                  color: Hp.blueText,
                                ),
                              ),
                              if (isUnread) ...[
                                SizedBox(width: 2.w),
                                Container(
                                  width: 2.w,
                                  height: 2.w,
                                  decoration: const BoxDecoration(
                                    color: Hp.blue,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          SizedBox(height: 0.7.h),
                          Text(
                            msg['title'] as String? ?? '',
                            style: TextStyle(
                              fontSize: 16.sp,
                              fontWeight: isUnread
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: Hp.ink,
                            ),
                          ),
                          SizedBox(height: 0.5.h),
                          Text(
                            msg['body'] as String? ?? '',
                            style: TextStyle(
                                fontSize: 14.sp,
                                color: Hp.muted),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          SizedBox(height: 0.8.h),
                          Text(
                            dateStr,
                            style: TextStyle(
                                fontSize: 12.sp,
                                color: Hp.faint),
                          ),
                        ],
                      ),
                    ),
                    AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                        color: Hp.muted, size: 18.sp),
                  ],
                ),
              ),
            );
          },
        );
      },
      loading: () => const SkeletonListPage(),
      error: (e, _) => Center(
          child: Text('error_with_detail'.trP(context, {'e': e}),
              style: const TextStyle(color: Hp.muted))),
    );
  }
}
