part of '../import_players_screen.dart';

class _ResultsSheet extends ConsumerStatefulWidget {
  final List<_RowResult> results;
  final String gymId;
  final String addedByUid;
  const _ResultsSheet({required this.results, required this.gymId, required this.addedByUid});

  @override
  ConsumerState<_ResultsSheet> createState() => _ResultsSheetState();
}

class _ResultsSheetState extends ConsumerState<_ResultsSheet> {
  late List<_RowResult> _results;
  bool _isRetrying = false;

  @override
  void initState() {
    super.initState();
    _results = List.of(widget.results);
  }

  String _buildCopyText() {
    final created  = _results.where((r) => r.success && r.wasCreated);
    final updated  = _results.where((r) => r.success && !r.wasCreated && r.wasUpdated);
    final existing = _results.where((r) => r.success && !r.wasCreated && !r.wasUpdated);
    final failed   = _results.where((r) => !r.success);
    final buf = StringBuffer();
    if (created.isNotEmpty) {
      buf.writeln(L.t('=== Newly added ===', '=== مضافون جدد ==='));
      for (final r in created) {
        buf.writeln('${r.name} | ${r.detail}');
      }
      buf.writeln();
    }
    if (updated.isNotEmpty) {
      buf.writeln(L.t('=== Updated ===', '=== تم تحديثهم ==='));
      for (final r in updated) {
        buf.writeln('${r.name} | ${r.detail}');
      }
      buf.writeln();
    }
    if (existing.isNotEmpty) {
      buf.writeln(L.t('=== Existing (unchanged) ===', '=== موجودون (بدون تغيير) ==='));
      for (final r in existing) {
        buf.writeln(r.name);
      }
      buf.writeln();
    }
    if (failed.isNotEmpty) {
      buf.writeln(L.t('=== Failed ===', '=== فاشلون ==='));
      for (final r in failed) {
        buf.writeln('${r.name} | ${r.error}');
      }
    }
    return buf.toString();
  }

  // ── Retry ONLY failed rows ────────────────────────────────────────────────
  Future<void> _retryFailed() async {
    setState(() => _isRetrying = true);
    final repo = ref.read(adminRepositoryProvider);
    for (int i = 0; i < _results.length; i++) {
      final r = _results[i];
      if (r.success || r.row == null) continue; // skip successful rows
      final row = r.row!;
      try {
        final res = await repo.upsertPlayerFromCsv(
          gymId:             widget.gymId,
          addedByUid:        widget.addedByUid,
          email:             row.email.isEmpty     ? null : row.email,
          phone:             row.phone.isEmpty     ? null : row.phone,
          firstName:         row.firstName.isEmpty ? null : row.firstName,
          lastName:          row.lastName.isEmpty  ? null : row.lastName,
          subscriptionPlan:  row.subscriptionPlan,
          subscriptionStart: row.subscriptionStart,
          subscriptionEnd:   row.subscriptionEnd,
          totalAmount:       row.totalAmount,
          amountPaid:        row.amountPaid,
          discount:          row.discount,
          paymentMethod:     row.paymentMethod,
          weight:            row.weight,
          height:            row.height,
          muscleMass:        row.muscleMass,
          fatPercentage:     row.fatPercentage,
        );
        setState(() {
          _results[i] = _RowResult(
            name:       res.name,
            detail:     row.displayId,
            success:    true,
            wasCreated: res.wasCreated,
            wasUpdated: res.wasUpdated,
            playerId:   res.uid,
            row:        row,
          );
        });
      } catch (e) {
        setState(() {
          _results[i] = _RowResult(
            name:    r.name,
            detail:  '',
            success: false,
            error:   e.toString(),
            row:     row,
          );
        });
      }
    }
    if (mounted) {
      setState(() => _isRetrying = false);
      ref.invalidate(adminPlayersProvider(widget.gymId));
    }
  }

  // ── Edit dialog — saves locally only, upload happens via _uploadPendingEdits ─
  Future<void> _openEditDialog(int idx) async {
    final r   = _results[idx];
    final row = r.row;

    final firstCtrl  = TextEditingController(text: row?.firstName ?? r.name.split(' ').first);
    final lastCtrl   = TextEditingController(text: row?.lastName  ?? (r.name.split(' ')..removeAt(0)).join(' '));
    final emailCtrl  = TextEditingController(text: row?.email     ?? '');
    final phoneCtrl  = TextEditingController(text: row?.phone     ?? r.detail);
    final planCtrl   = TextEditingController(text: row?.subscriptionPlan ?? '');
    final totalCtrl  = TextEditingController(text: row?.totalAmount?.toStringAsFixed(0) ?? '');
    final paidCtrl   = TextEditingController(text: row?.amountPaid?.toStringAsFixed(0)  ?? '');
    final weightCtrl = TextEditingController(text: row?.weight?.toStringAsFixed(1) ?? '');
    final heightCtrl = TextEditingController(text: row?.height?.toStringAsFixed(1) ?? '');
    DateTime? subStart = row?.subscriptionStart;
    DateTime? subEnd   = row?.subscriptionEnd;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          Widget field(String label, TextEditingController ctrl, {TextInputType? type}) =>
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: ctrl,
                keyboardType: type,
                style: const TextStyle(color: Hp.ink, fontSize: 14),
                decoration: InputDecoration(
                  labelText: label,
                  labelStyle: const TextStyle(color: Hp.muted, fontSize: 13),
                  filled: true,
                  fillColor: Hp.fill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
            );

          Widget dateRow(String label, DateTime? dt, ValueChanged<DateTime?> onPicked) =>
            GestureDetector(
              onTap: () async {
                final picked = await showDatePicker(
                  context: ctx,
                  initialDate: dt ?? DateTime.now(),
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                );
                if (picked != null) onPicked(picked);
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                decoration: BoxDecoration(
                  color: Hp.fill,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(children: [
                  const AppGlyph(PhosphorIconsDuotone.calendarBlank, color: Hp.muted, size: 16),
                  const SizedBox(width: 10),
                  Expanded(child: Text(
                    dt != null ? '${dt.day}/${dt.month}/${dt.year}' : label,
                    style: TextStyle(color: dt != null ? Hp.ink : Hp.muted, fontSize: 14),
                  )),
                ]),
              ),
            );

          return Dialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(L.t('Edit player details', 'تعديل بيانات اللاعب'),
                  style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                const SizedBox(height: 4),
                Text(r.name, style: TextStyle(fontSize: 12.sp, color: Hp.muted)),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Hp.orange.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(L.t('It uploads when you tap "Upload edited"', 'سيتم الرفع عند الضغط على زر "رفع المعدّلين"'),
                    style: TextStyle(fontSize: 12.sp, color: Hp.orangeText)),
                ),
                const SizedBox(height: 14),
                field(L.t('First name', 'الاسم الأول'), firstCtrl),
                field(L.t('Last name', 'الاسم الأخير'), lastCtrl),
                field(L.t('Email', 'الإيميل'), emailCtrl, type: TextInputType.emailAddress),
                field(L.t('Phone number', 'رقم الهاتف'), phoneCtrl, type: TextInputType.phone),
                field(L.t('Plan', 'الخطة'), planCtrl),
                field(L.t('Total amount', 'المبلغ الكلي'), totalCtrl, type: TextInputType.number),
                field(L.t('Amount paid', 'المبلغ المدفوع'), paidCtrl, type: TextInputType.number),
                field(L.t('Weight (kg)', 'الوزن (kg)'), weightCtrl, type: TextInputType.number),
                field(L.t('Height (cm)', 'الطول (cm)'), heightCtrl, type: TextInputType.number),
                dateRow(L.t('Start date', 'تاريخ البداية'), subStart, (d) => setSt(() => subStart = d)),
                dateRow(L.t('End date', 'تاريخ الانتهاء'), subEnd,   (d) => setSt(() => subEnd   = d)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(L.t('Cancel', 'إلغاء'), style: const TextStyle(color: Hp.muted)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        // Save locally only — no Firebase call here
                        final newRow = _UpsertRow(
                          firstName:         firstCtrl.text.trim(),
                          lastName:          lastCtrl.text.trim(),
                          phone:             phoneCtrl.text.trim(),
                          subscriptionPlan:  planCtrl.text.trim().isEmpty ? null : planCtrl.text.trim(),
                          totalAmount:       double.tryParse(totalCtrl.text),
                          amountPaid:        double.tryParse(paidCtrl.text),
                          weight:            double.tryParse(weightCtrl.text),
                          height:            double.tryParse(heightCtrl.text),
                          subscriptionStart: subStart,
                          subscriptionEnd:   subEnd,
                          email:             emailCtrl.text.trim().toLowerCase(),
                        );
                        setState(() {
                          _results[idx] = _RowResult(
                            name:          '${newRow.firstName} ${newRow.lastName}'.trim(),
                            detail:        newRow.phone.isNotEmpty ? newRow.phone : r.detail,
                            success:       r.success,
                            wasCreated:    r.wasCreated,
                            wasUpdated:    r.wasUpdated,
                            error:         r.error,
                            playerId:      r.playerId,
                            row:           newRow,
                            isPendingEdit: true,
                          );
                        });
                        Navigator.pop(ctx);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Hp.orange,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: Text(L.t('Save locally', 'حفظ محلياً'), style: const TextStyle(color: Hp.ink, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ]),
              ]),
            ),
          );
        },
      ),
    );
  }

  // ── Upload all locally-edited rows to Firebase ───────────────────────────
  Future<void> _uploadPendingEdits() async {
    final pendingIdx = _results.asMap().entries
        .where((e) => e.value.isPendingEdit)
        .map((e) => e.key)
        .toList();
    if (pendingIdx.isEmpty) return;

    setState(() => _isRetrying = true);
    final repo = ref.read(adminRepositoryProvider);

    for (final idx in pendingIdx) {
      final r   = _results[idx];
      final row = r.row;
      if (row == null) continue;
      try {
        if (r.playerId != null && r.playerId!.isNotEmpty) {
          // Existing player → update directly
          final fields = <String, dynamic>{
            'firstName': row.firstName,
            'lastName':  row.lastName,
            'phone':     row.phone,
            if (row.subscriptionPlan  != null) 'subscriptionPlan':  row.subscriptionPlan,
            if (row.totalAmount       != null) 'totalAmount':       row.totalAmount,
            if (row.amountPaid        != null) 'amountPaid':        row.amountPaid,
            if (row.weight            != null) 'weight':            row.weight,
            if (row.height            != null) 'height':            row.height,
            if (row.subscriptionStart != null) 'subscriptionStart': Timestamp.fromDate(row.subscriptionStart!),
            if (row.subscriptionEnd   != null) 'subscriptionEnd':   subscriptionEndTimestamp(row.subscriptionEnd!),
          };
          await repo.updatePlayerFields(r.playerId!, fields);
          setState(() {
            _results[idx] = _RowResult(
              name:       r.name,
              detail:     r.detail,
              success:    true,
              wasCreated: r.wasCreated,
              wasUpdated: true,
              playerId:   r.playerId,
              row:        row,
            );
          });
        } else {
          // Failed row → upsert
          final res = await repo.upsertPlayerFromCsv(
            gymId:             widget.gymId,
            addedByUid:        widget.addedByUid,
            email:             row.email.isEmpty     ? null : row.email,
            phone:             row.phone.isEmpty     ? null : row.phone,
            firstName:         row.firstName.isEmpty ? null : row.firstName,
            lastName:          row.lastName.isEmpty  ? null : row.lastName,
            subscriptionPlan:  row.subscriptionPlan,
            subscriptionStart: row.subscriptionStart,
            subscriptionEnd:   row.subscriptionEnd,
            totalAmount:       row.totalAmount,
            amountPaid:        row.amountPaid,
            discount:          row.discount,
            paymentMethod:     row.paymentMethod,
            weight:            row.weight,
            height:            row.height,
            muscleMass:        row.muscleMass,
            fatPercentage:     row.fatPercentage,
          );
          setState(() {
            _results[idx] = _RowResult(
              name:       res.name,
              detail:     row.displayId,
              success:    true,
              wasCreated: res.wasCreated,
              wasUpdated: true,
              playerId:   res.uid,
              row:        row,
            );
          });
        }
      } catch (e) {
        setState(() {
          _results[idx] = _RowResult(
            name:          r.name,
            detail:        r.detail,
            success:       false,
            error:         e.toString(),
            row:           row,
            isPendingEdit: true, // keep pending — let user fix and retry
          );
        });
      }
    }

    if (mounted) {
      setState(() => _isRetrying = false);
      ref.invalidate(adminPlayersProvider(widget.gymId));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          L.t('Uploaded ${pendingIdx.length} edited players', 'تم رفع ${pendingIdx.length} لاعب معدّل'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        backgroundColor: Hp.good,
        duration: const Duration(seconds: 3),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final created      = _results.where((r) => r.success && r.wasCreated && !r.isPendingEdit).toList();
    final updated      = _results.where((r) => r.success && !r.wasCreated && r.wasUpdated && !r.isPendingEdit).toList();
    final existing     = _results.where((r) => r.success && !r.wasCreated && !r.wasUpdated && !r.isPendingEdit).toList();
    final failed       = _results.where((r) => !r.success && !r.isPendingEdit).toList();
    final pendingEdits = _results.where((r) => r.isPendingEdit).toList();
    final pendingCount = pendingEdits.length;

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: Column(
        children: [
          // ── Handle ────────────────────────────────────────────────────────
          Center(
            child: Container(
              margin: EdgeInsets.only(top: 1.h, bottom: 1.5.h),
              width: 12.w, height: 4,
              decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(10)),
            ),
          ),
          // ── Header ────────────────────────────────────────────────────────
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w),
            child: Row(
              children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(L.t('Results', 'النتائج'),
                      style: TextStyle(fontSize: 20.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      if (created.isNotEmpty)      _tag(L.t('${created.length} new', '${created.length} جديد'),        Hp.good),
                      if (updated.isNotEmpty)      _tag(L.t('${updated.length} updated', '${updated.length} محدّث'),       Hp.blue),
                      if (existing.isNotEmpty)     _tag(L.t('${existing.length} existing', '${existing.length} موجود'),      Hp.fill),
                      if (failed.isNotEmpty)       _tag(L.t('${failed.length} errors', '${failed.length} خطأ'),          Hp.danger),
                      if (pendingCount > 0)        _tag(L.t('⏳ $pendingCount edited locally', '⏳ $pendingCount معدّل محلياً'), Hp.orange),
                    ]),
                  ]),
                ),
                // Share
                _iconBtn(
                  icon: PhosphorIconsDuotone.shareNetwork,
                  color: Hp.good,
                  label: L.t('Share', 'مشاركة'),
                  onTap: () => SharePlus.instance.share(
                    ShareParams(text: _buildCopyText(), subject: L.t('Import results', 'نتائج الاستيراد')),
                  ),
                ),
                SizedBox(width: 2.w),
                // Copy
                _iconBtn(
                  icon: PhosphorIconsDuotone.copy,
                  color: Hp.blue,
                  label: L.t('Copy', 'نسخ'),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: _buildCopyText()));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(L.t('Copied', 'تم النسخ'))));
                  },
                ),
              ],
            ),
          ),
          // ── Upload pending edits button ────────────────────────────────────
          if (pendingCount > 0) Padding(
            padding: EdgeInsets.fromLTRB(4.w, 1.2.h, 4.w, 0),
            child: SizedBox(
              width: double.infinity, height: 5.5.h,
              child: ElevatedButton.icon(
                onPressed: _isRetrying ? null : _uploadPendingEdits,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Hp.blue,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3.w)),
                ),
                icon: _isRetrying
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Hp.ink))
                    : AppGlyph(PhosphorIconsDuotone.cloudArrowUp, size: 16.sp, color: Hp.ink),
                label: Text(
                  _isRetrying ? L.t('Uploading...', 'جاري الرفع...') : L.t('Upload $pendingCount edited players', 'رفع $pendingCount لاعب معدّل'),
                  style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w700, color: Hp.ink),
                ),
              ),
            ),
          ),
          // ── Retry failed rows (only shown when there are failures) ─────────
          if (failed.isNotEmpty) Padding(
            padding: EdgeInsets.fromLTRB(4.w, 0.8.h, 4.w, 0),
            child: SizedBox(
              width: double.infinity, height: 5.5.h,
              child: ElevatedButton.icon(
                onPressed: _isRetrying ? null : _retryFailed,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Hp.orange,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3.w)),
                ),
                icon: _isRetrying
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Hp.ink))
                    : AppGlyph(PhosphorIconsDuotone.cloudArrowUp, size: 16.sp, color: Hp.ink),
                label: Text(
                  _isRetrying
                      ? L.t('Uploading...', 'جاري الرفع...')
                      : L.t('Retry failed (${failed.length} records)', 'إعادة رفع الفاشلين (${failed.length} سجل)'),
                  style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w700, color: Hp.ink),
                ),
              ),
            ),
          ),
          SizedBox(height: 1.h),
          // ── Table header ─────────────────────────────────────────────────
          Container(
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 0.8.h),
            child: Row(children: [
              _th(L.t('Name', 'الاسم'), flex: 3),
              _th(L.t('Phone / email', 'الجوال / البريد'), flex: 4),
              _th('', flex: 2),
            ]),
          ),
          // ── List ─────────────────────────────────────────────────────────
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.only(bottom: 3.h),
              itemCount: _results.length,
              itemBuilder: (ctx, i) {
                final r = _results[i];
                Color leftColor = r.isPendingEdit
                    ? Hp.orange            // معدّل محلياً → برتقالي
                    : r.success
                        ? (r.wasCreated
                            ? Hp.good    // جديد → أخضر
                            : (r.wasUpdated
                                ? Hp.blue// محدّث → أزرق
                                : Hp.muted))       // موجود → رمادي
                        : Hp.orange;       // خطأ → أحمر

                return Container(
                  decoration: BoxDecoration(
                    color: r.isPendingEdit
                        ? Hp.orange.withValues(alpha: 0.06)
                        : r.success ? Colors.transparent : Colors.red.withValues(alpha: 0.06),
                    border: Border(
                      left: BorderSide(color: leftColor, width: 3),
                      bottom: const BorderSide(color: Hp.line),
                    ),
                  ),
                  padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.h),
                  child: Row(children: [
                    _tdw(r.name, flex: 3, bold: true),
                    if (r.isPendingEdit) ...[
                      _tdw(r.detail, flex: 4, color: Hp.fill),
                      Expanded(
                        flex: 2,
                        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                          AppGlyph.emoji('⏳', size: 14.sp),
                          SizedBox(width: 2.w),
                          GestureDetector(
                            onTap: () => _openEditDialog(i),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: Hp.orange.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: AppGlyph(PhosphorIconsDuotone.pencilSimple, size: 14.sp, color: Hp.orangeText),
                            ),
                          ),
                        ]),
                      ),
                    ] else if (r.success) ...[
                      _tdw(r.detail, flex: 4, color: Hp.fill),
                      Expanded(
                        flex: 2,
                        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                          r.wasCreated || r.wasUpdated
                              ? AppGlyph.emoji(r.wasCreated ? '✨' : '✏️', size: 14.sp, color: r.wasCreated ? Hp.good : Hp.blue)
                              : AppGlyph(PhosphorIconsDuotone.check, size: 14.sp, color: Hp.muted),
                          SizedBox(width: 2.w),
                          GestureDetector(
                            onTap: () => _openEditDialog(i),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: Hp.fill,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: AppGlyph(PhosphorIconsDuotone.pencilSimple, size: 14.sp, color: Hp.muted),
                            ),
                          ),
                        ]),
                      ),
                    ] else ...[
                      Expanded(
                        flex: 5,
                        child: Row(children: [
                          Expanded(
                            child: EmojiLabel('❌ ${r.error ?? 'خطأ'}',
                              style: TextStyle(fontSize: 12.sp, color: Hp.danger),
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                          ),
                          GestureDetector(
                            onTap: () => _openEditDialog(i),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: Hp.blue.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: AppGlyph(PhosphorIconsDuotone.pencilSimple, size: 14.sp, color: Hp.blueText),
                            ),
                          ),
                        ]),
                      ),
                    ],
                  ]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static Widget _tag(String t, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
    child: EmojiLabel(t, style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: c)),
  );

  static Widget _iconBtn({required DuoIcon icon, required Color color, required String label, required VoidCallback onTap}) =>
    GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          AppGlyph(icon, color: color, size: 13.sp),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: color)),
        ]),
      ),
    );

  static Widget _th(String t, {int flex = 1}) => Expanded(
    flex: flex,
    child: EmojiLabel(t, style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.muted)),
  );

  static Widget _tdw(String t, {int flex = 1, bool bold = false, Color? color}) => Expanded(
    flex: flex,
    child: Text(t,
      maxLines: 1, overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12.sp,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        color: color ?? (bold ? Hp.ink : Hp.muted))),
  );
}
