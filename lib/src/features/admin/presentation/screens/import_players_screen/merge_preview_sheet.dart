part of '../import_players_screen.dart';

class _MergePreviewSheet extends ConsumerStatefulWidget {
  final List<Map<String, dynamic>> groups;
  final String gymId;
  final VoidCallback onMerged;

  const _MergePreviewSheet({
    required this.groups,
    required this.gymId,
    required this.onMerged,
  });

  @override
  ConsumerState<_MergePreviewSheet> createState() => _MergePreviewSheetState();
}

class _MergePreviewSheetState extends ConsumerState<_MergePreviewSheet> {
  bool _isMerging = false;

  Future<void> _doMerge() async {
    setState(() => _isMerging = true);
    try {
      final deleted = await ref.read(adminRepositoryProvider)
          .deduplicatePlayers(widget.gymId);
      widget.onMerged();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(L.t('Merged and deleted $deleted duplicate records', 'تم دمج وحذف $deleted سجل مكرر')),
          backgroundColor: Hp.good,
        ));
      }
    } catch (e) {
      setState(() => _isMerging = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(L.t('Error: $e', 'خطأ: $e')),
          backgroundColor: Hp.orange,
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalDupes = widget.groups.fold<int>(
        0, (total, g) => total + ((g['count'] as int) - 1));

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: Column(children: [
        // Handle
        Center(child: Container(
          margin: EdgeInsets.only(top: 1.h, bottom: 1.5.h),
          width: 12.w, height: 4,
          decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(10)),
        )),
        // Header
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(L.t('Duplicate names', 'أسماء مكررة'), style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
              Text(L.t('${widget.groups.length} names · $totalDupes records will be deleted', '${widget.groups.length} اسم · $totalDupes سجل سيُحذف'),
                style: TextStyle(fontSize: 12.sp, color: Hp.muted)),
            ])),
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(color: Hp.fill, shape: BoxShape.circle),
                child: AppGlyph(PhosphorIconsDuotone.x, color: Hp.muted, size: 14.sp),
              ),
            ),
          ]),
        ),
        // Info banner
        Padding(
          padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
            decoration: BoxDecoration(
              color: Hp.orange.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(2.w),
              border: Border.all(color: Hp.orange.withValues(alpha: 0.3)),
            ),
            child: Row(children: [
              const AppGlyph(PhosphorIconsDuotone.info, color: Hp.orangeText, size: 16),
              SizedBox(width: 2.w),
              Expanded(child: Text(
                L.t("The newest is kept with the others' data merged into it; the rest are deleted for good", 'سيتم الإبقاء على الأحدث ودمج بياناته، وحذف الباقي نهائياً'),
                style: TextStyle(fontSize: 12.sp, color: Hp.orangeText),
              )),
            ]),
          ),
        ),
        SizedBox(height: 1.h),
        // List
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.symmetric(horizontal: 4.w),
            itemCount: widget.groups.length,
            itemBuilder: (ctx, i) {
              final g    = widget.groups[i];
              final name  = g['name'] as String;
              final count = g['count'] as int;
              final docs  = g['docs'] as List;
              return Container(
                margin: EdgeInsets.only(bottom: 1.h),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(3.w),
                  border: Border.all(color: Hp.orange.withValues(alpha: 0.2)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // Name row
                  Padding(
                    padding: EdgeInsets.fromLTRB(3.w, 1.2.h, 3.w, 0.5.h),
                    child: Row(children: [
                      Expanded(child: Text(name,
                        style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800, color: Hp.ink))),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Hp.orange.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(L.t('$count copies', '$count نسخ'), style: TextStyle(fontSize: 11.5.sp, color: Hp.orangeText, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  ),
                  // Entries
                  ...docs.asMap().entries.map((e) {
                    final isKeep = e.key == 0;
                    final d = e.value as Map;
                    final ts = d['updatedAt'] as Timestamp?;
                    final date = ts != null
                        ? '${ts.toDate().day}/${ts.toDate().month}/${ts.toDate().year}'
                        : '—';
                    final phone = (d['phone'] as String? ?? '').isNotEmpty ? d['phone'] : null;
                    final plan  = (d['subscriptionPlan'] as String? ?? '').isNotEmpty ? d['subscriptionPlan'] : null;
                    return Container(
                      margin: EdgeInsets.fromLTRB(3.w, 0, 3.w, 0.6.h),
                      padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.8.h),
                      decoration: BoxDecoration(
                        color: isKeep
                            ? Hp.good.withValues(alpha: 0.07)
                            : Hp.orange.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(2.w),
                        border: Border(left: BorderSide(
                          color: isKeep ? Hp.good : Hp.orange,
                          width: 3,
                        )),
                      ),
                      child: Row(children: [
                        EmojiLabel(isKeep ? L.t('✅ Keep', '✅ يُبقى') : L.t('🗑 Delete', '🗑 يُحذف'),
                          style: TextStyle(fontSize: 11.5.sp, color: isKeep ? Hp.goodText : Hp.danger)),
                        SizedBox(width: 2.w),
                        Expanded(child: Text(
                          [?phone, ?plan, date]
                              .join(' · '),
                          style: TextStyle(fontSize: 11.5.sp, color: Hp.muted),
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                        )),
                      ]),
                    );
                  }),
                  SizedBox(height: 0.5.h),
                ]),
              );
            },
          ),
        ),
        // Merge button
        Padding(
          padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 3.h),
          child: SizedBox(
            width: double.infinity, height: 6.h,
            child: ElevatedButton.icon(
              onPressed: _isMerging ? null : _doMerge,
              style: ElevatedButton.styleFrom(
                backgroundColor: Hp.orange,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3.w)),
              ),
              icon: _isMerging
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Hp.ink))
                  : AppGlyph(PhosphorIconsDuotone.gitMerge, color: Hp.ink, size: 16.sp),
              label: Text(
                _isMerging ? L.t('Merging...', 'جاري الدمج...') : L.t('Merge and delete $totalDupes duplicate records', 'دمج وحذف $totalDupes سجل مكرر'),
                style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700, color: Hp.ink),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

// ─── Preview Sheet ────────────────────────────────────────────────────────────
// Shows parsed rows with Firestore check results (new/existing).
// User can edit any row, then press "رفع" to actually write to Firebase.
