part of '../import_players_screen.dart';

extension _ImportPlayersScreenStateTopbar on _ImportPlayersScreenState {
  Widget _buildTopbar() {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 0.5.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  width: 9.w, height: 9.w,
                  decoration: const BoxDecoration(
                    color: Hp.fill, shape: BoxShape.circle),
                  child: AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true,
                      color: Hp.ink, size: 12.sp),
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(L.t('Import / update players', 'استيراد / تحديث لاعبين'),
                      style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                    if (_fileName != null)
                      Text(_fileName!, style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                // Backfill payments button
                GestureDetector(
                  onTap: _isMigrating ? null : _backfillPayments,
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
                    decoration: BoxDecoration(
                      color: Hp.good.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: _isMigrating
                        ? SizedBox(width: 6.w, height: 6.w,
                            child: const CircularProgressIndicator(strokeWidth: 2, color: Hp.goodText))
                        : Row(children: [
                            AppGlyph(PhosphorIconsDuotone.currencyDollar, color: Hp.goodText, size: 18.sp),
                            SizedBox(width: 1.5.w),
                            Text(L.t('Fix', 'إصلاح'), style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700, color: Hp.goodText)),
                          ]),
                  ),
                ),
                SizedBox(width: 2.w),
                // Migrate emails button
                GestureDetector(
                  onTap: _isMigrating ? null : _migrateEmails,
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
                    decoration: BoxDecoration(
                      color: Hp.blue.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: _isMigrating
                        ? SizedBox(width: 6.w, height: 6.w,
                            child: const CircularProgressIndicator(strokeWidth: 2, color: Hp.blueText))
                        : Row(children: [
                            AppGlyph(PhosphorIconsDuotone.at, color: Hp.blueText, size: 18.sp),
                            SizedBox(width: 1.5.w),
                            Text(L.t('Emails', 'إيميلات'), style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700, color: Hp.blueText)),
                          ]),
                  ),
                ),
                SizedBox(width: 2.w),
                // Merge duplicates button
                GestureDetector(
                  onTap: _isMerging ? null : _showMergePreview,
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
                    decoration: BoxDecoration(
                      color: Hp.orange.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: _isMerging
                        ? SizedBox(width: 6.w, height: 6.w,
                            child: const CircularProgressIndicator(strokeWidth: 2, color: Hp.orangeText))
                        : Row(children: [
                            AppGlyph(PhosphorIconsDuotone.gitMerge, color: Hp.orangeText, size: 18.sp),
                            SizedBox(width: 1.5.w),
                            Text(L.t('Merge copies', 'دمج نسخ'), style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700, color: Hp.orangeText)),
                          ]),
                  ),
                ),
                SizedBox(width: 2.w),
                // Clean junk accounts button
                GestureDetector(
                  onTap: _isMigrating ? null : _cleanupAccounts,
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
                    decoration: BoxDecoration(
                      color: Hp.danger.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: Row(children: [
                      AppGlyph(PhosphorIconsDuotone.broom,
                          color: Hp.danger, size: 18.sp),
                      SizedBox(width: 1.5.w),
                      Text(L.t('Clean up', 'تنظيف'),
                          style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w700,
                              color: Hp.danger)),
                    ]),
                  ),
                ),
                SizedBox(width: 2.w),
                // Upload button
                GestureDetector(
                  onTap: _pickFile,
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
                    decoration: BoxDecoration(
                      color: Hp.orange.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: Row(children: [
                      AppGlyph(PhosphorIconsDuotone.fileArrowUp, color: Hp.orangeText, size: 18.sp),
                      SizedBox(width: 1.5.w),
                      Text(L.t('Upload file', 'رفع ملف'), style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700, color: Hp.orangeText)),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormatHint() {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(2.w),
          border: Border.all(color: Hp.line),
        ),
        child: Column(
          children: [
            Row(children: [
              AppGlyph(PhosphorIconsDuotone.info, color: Hp.muted, size: 18.sp),
              SizedBox(width: 2.w),
              Text(L.t('Available columns (CSV / Excel)', 'الأعمدة المتاحة (CSV / Excel)'), style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w700, color: Hp.muted)),
            ]),
            SizedBox(height: 1.h),
            Text(
              L.t('Required: email or phone\nOptional: first/last/name · plan · start · end · total · paid · discount · payment\nBody: weight · height · muscle · fat', 'مطلوب: email أو phone\n'
              'اختياري: first/last/name · plan · start · end · total · paid · discount · payment\n'
              'جسدي: weight · height · muscle · fat'),
              style: TextStyle(fontSize: 14.sp, color: Hp.faint, height: 1.5),
            ),
            SizedBox(height: 0.5.h),
            Row(
              children: [
                _badge(L.t('Exists → update', 'موجود → تحديث'), Hp.blue),
                SizedBox(width: 2.w),
                _badge(L.t("Doesn't exist → add", 'غير موجود → إضافة'), Hp.good),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String t, Color c) => Container(
    padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(3.w),
      border: Border.all(color: c.withValues(alpha: 0.3)),
    ),
    child: EmojiLabel(t, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: c)),
  );

  Widget _fileTypeBadge(String ext, Color c) => Container(
    padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.8.h),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(2.w),
      border: Border.all(color: c.withValues(alpha: 0.4)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppGlyph(PhosphorIconsDuotone.fileText, size: 12.sp, color: c),
        SizedBox(width: 1.5.w),
        Text(ext, style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w800, color: c)),
      ],
    ),
  );

  Widget _buildEmpty() {
    return Center(
      // Scrolls instead of overflowing on short screens.
      child: SingleChildScrollView(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppGlyph.emoji('📂', size: 60.sp),
          SizedBox(height: 2.5.h),
          Text(L.t('Upload a CSV or Excel file', 'ارفع ملف CSV أو Excel'),
            style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w700, color: Hp.ink)),
          SizedBox(height: 1.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _fileTypeBadge('CSV', Hp.blue),
              SizedBox(width: 2.w),
              _fileTypeBadge('XLSX', Hp.good),
              SizedBox(width: 2.w),
              _fileTypeBadge('XLS', Hp.orange),
            ],
          ),
          SizedBox(height: 1.5.h),
          Text(L.t('Existing players → update  |  New → added automatically', 'لاعبين موجودين → تحديث  |  جدد → إضافة تلقائي'),
            style: TextStyle(fontSize: 13.sp, color: Hp.muted)),
          SizedBox(height: 4.h),
          GestureDetector(
            onTap: _pickFile,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 1.8.h),
              decoration: BoxDecoration(
                color: Hp.orange,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Text(L.t('Choose file', 'اختر ملف'),
                style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
            ),
          ),
        ],
      ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildHistoryBody(List<ImportHistoryEntry> entries) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Upload button row
        Padding(
          padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0.5.h),
          child: Row(children: [
            Expanded(
              child: Text(L.t('Upload history', 'سجل الرفعات'),
                style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
            ),
            GestureDetector(
              onTap: _pickFile,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
                decoration: BoxDecoration(
                  color: Hp.orange,
                  borderRadius: BorderRadius.circular(2.w),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  AppGlyph(PhosphorIconsDuotone.fileArrowUp, color: Hp.ink, size: 14.sp),
                  SizedBox(width: 1.5.w),
                  Text(L.t('Upload a new file', 'رفع ملف جديد'),
                    style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.ink)),
                ]),
              ),
            ),
          ]),
        ),
        // History list
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(4.w, 0.5.h, 4.w, 4.h),
            itemCount: entries.length,
            itemBuilder: (ctx, i) => _buildHistoryCard(entries[i]),
          ),
        ),
      ],
    );
  }

  Widget _buildHistoryCard(ImportHistoryEntry e) {
    final now  = DateTime.now();
    final diff = now.difference(e.uploadedAt);
    String timeAgo;
    if (diff.inMinutes < 1) {
      timeAgo = L.t('Just now', 'الآن');
    } else if (diff.inMinutes < 60) {
      timeAgo = L.t('${diff.inMinutes} min ago', 'منذ ${diff.inMinutes} دقيقة');
    } else if (diff.inHours < 24) {
      timeAgo = L.t('${diff.inHours} h ago', 'منذ ${diff.inHours} ساعة');
    } else if (diff.inDays == 1) {
      timeAgo = L.t('Yesterday', 'أمس');
    } else {
      timeAgo = L.t('${diff.inDays} days ago', 'منذ ${diff.inDays} يوم');
    }

    final hasFailed = e.failedCount > 0;

    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(
          color: hasFailed
              ? Hp.danger.withValues(alpha: 0.25)
              : Hp.line,
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // File name + time
        Row(children: [
          AppGlyph(PhosphorIconsDuotone.fileText,
            color: e.fileName.endsWith('.xlsx') || e.fileName.endsWith('.xls')
                ? Hp.goodText
                : Hp.blueText,
            size: 20.sp),
          SizedBox(width: 3.w),
          Expanded(child: Text(e.fileName,
            style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w700, color: Hp.ink),
            maxLines: 1, overflow: TextOverflow.ellipsis)),
          Text(timeAgo, style: TextStyle(fontSize: 12.sp, color: Hp.muted)),
        ]),
        SizedBox(height: 1.h),
        // Stats row
        Wrap(spacing: 6, runSpacing: 4, children: [
          if (e.newCount > 0)
            _ImportPlayersScreenState._histTag(L.t('✨ ${e.newCount} new', '✨ ${e.newCount} جديد'), Hp.good),
          if (e.updatedCount > 0)
            _ImportPlayersScreenState._histTag(L.t('✏️ ${e.updatedCount} updated', '✏️ ${e.updatedCount} محدّث'), Hp.blue),
          if (e.existingCount > 0)
            _ImportPlayersScreenState._histTag(L.t('✓ ${e.existingCount} existing', '✓ ${e.existingCount} موجود'), Hp.muted),
          if (e.failedCount > 0)
            _ImportPlayersScreenState._histTag(L.t('❌ ${e.failedCount} failed', '❌ ${e.failedCount} فاشل'), Hp.danger),
        ]),
        SizedBox(height: 1.h),
        Text(L.t('Total: ${e.totalCount} records', 'إجمالي: ${e.totalCount} سجل'),
          style: TextStyle(fontSize: 13.sp, color: Hp.muted)),
      ]),
    );
  }
}
