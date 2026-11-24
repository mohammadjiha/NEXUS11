part of '../import_players_screen.dart';

class _PreviewSheet extends ConsumerStatefulWidget {
  final List<_UpsertRow> rows;
  final String gymId;
  final String addedByUid;
  final String fileName;
  final void Function(List<_RowResult>) onUploaded;

  const _PreviewSheet({
    required this.rows,
    required this.gymId,
    required this.addedByUid,
    required this.fileName,
    required this.onUploaded,
  });

  @override
  ConsumerState<_PreviewSheet> createState() => _PreviewSheetState();
}

class _PreviewSheetState extends ConsumerState<_PreviewSheet> {
  late List<_PreviewRow> _pRows;
  int _checkedCount = 0;
  bool _isUploading = false;
  int  _uploadedCount = 0;

  @override
  void initState() {
    super.initState();
    _pRows = widget.rows.map((r) => _PreviewRow(row: r)).toList();
    _runChecks();
  }

  // ── Check all rows against Firestore (read-only) ─────────────────────────
  Future<void> _runChecks() async {
    final repo = ref.read(adminRepositoryProvider);
    for (int i = 0; i < _pRows.length; i++) {
      final pr = _pRows[i];
      final r  = pr.row;
      try {
        final res = await repo.checkPlayerExists(
          gymId:     widget.gymId,
          email:     r.email.isEmpty     ? null : r.email,
          phone:     r.phone.isEmpty     ? null : r.phone,
          firstName: r.firstName.isEmpty ? null : r.firstName,
          lastName:  r.lastName.isEmpty  ? null : r.lastName,
        );
        if (mounted) {
          setState(() {
          _pRows[i].checked      = true;
          _pRows[i].exists       = res.exists;
          _pRows[i].uid          = res.uid;
          _pRows[i].existingName = res.existingName;
          _checkedCount++;
        });
        }
      } catch (caught) {
        logIgnoredError(caught, 'admin.preview_sheet');
        if (mounted) {
          setState(() {
          _pRows[i].checked = true;
          _checkedCount++;
        });
        }
      }
    }
  }

  // ── Upload all rows to Firebase ──────────────────────────────────────────
  Future<void> _upload() async {
    // ── Commission payment for bulk import ────────────────────────────────
    final newPlayers = _pRows.where((pr) {
      final row = pr.row;
      return !pr.needsEmail && (row.totalAmount ?? 0) > 0;
    }).toList();

    if (newPlayers.isNotEmpty) {
      final players = newPlayers.map((pr) {
        final row = pr.row;
        final days = row.subscriptionEnd != null && row.subscriptionStart != null
            ? row.subscriptionEnd!.difference(row.subscriptionStart!).inDays
            : 30;
        final months = (days / 30).round().clamp(1, 120);
        final monthly = months > 0 ? (row.totalAmount ?? 0) / months : (row.totalAmount ?? 0);
        return {
          'monthlyPrice': double.parse(monthly.toStringAsFixed(2)),
          'months': months,
          'playerName': '${row.firstName} ${row.lastName}'.trim(),
        };
      }).toList();

      if (!mounted) return;
      final paid = await showBulkCommissionPaymentDialog(
        context: context,
        players: players,
        gymId: widget.gymId,
      );
      if (!paid) return;
    }
    // ─────────────────────────────────────────────────────────────────────

    setState(() { _isUploading = true; _uploadedCount = 0; });
    final repo    = ref.read(adminRepositoryProvider);
    final results = <_RowResult>[];

    for (final pr in _pRows) {
      final row = pr.row;
      // A new player needs their own email to get an account. Don't try to
      // add the row; list it as failed so it can be fixed and retried.
      if (pr.needsEmail) {
        results.add(_RowResult(
          name:    pr.displayName,
          detail:  row.phone,
          success: false,
          error:   row.email.trim().isEmpty
              ? L.t('No email: a new player needs their real email', 'لا يوجد إيميل: اللاعب الجديد يحتاج إيميله الحقيقي')
              : L.t('Invalid email: ${row.email}', 'إيميل غير صالح: ${row.email}'),
          row:     row,
        ));
        if (mounted) setState(() => _uploadedCount++);
        continue;
      }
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
        results.add(_RowResult(
          name:       res.name,
          detail:     row.displayId,
          success:    true,
          wasCreated: res.wasCreated,
          wasUpdated: res.wasUpdated,
          playerId:   res.uid,
          row:        row,
        ));
      } catch (e) {
        results.add(_RowResult(
          name:    pr.displayName,
          detail:  '',
          success: false,
          error:   e.toString(),
          row:     row,
        ));
      }
      if (mounted) setState(() => _uploadedCount++);
    }

    if (mounted) {
      setState(() => _isUploading = false);
      ref.invalidate(adminPlayersProvider(widget.gymId));

      // ── Summary snackbar ─────────────────────────────────────────────────
      final successCount = results.where((r) => r.success).length;
      final failedCount  = results.where((r) => !r.success).length;
      final newCount     = results.where((r) => r.success && r.wasCreated).length;
      final updCount     = results.where((r) => r.success && !r.wasCreated && r.wasUpdated).length;
      final existCount   = results.where((r) => r.success && !r.wasCreated && !r.wasUpdated).length;
      final msg = failedCount == 0
          ? L.t('Uploaded $successCount records — $newCount new · $updCount updated · $existCount unchanged', 'تم رفع $successCount سجل — $newCount جديد · $updCount محدّث · $existCount موجود')
          : L.t('$successCount succeeded · $failedCount failed — tap for details', '$successCount ناجح · $failedCount فاشل — اضغط لرؤية التفاصيل');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w700)),
        backgroundColor: failedCount == 0 ? Hp.good : Hp.orange,
        duration: const Duration(seconds: 5),
      ));

      // ── Save to history (only if something actually changed) ─────────────
      if (newCount > 0 || updCount > 0 || failedCount > 0) {
        try {
          await ref.read(adminRepositoryProvider).saveImportHistory(
            gymId:         widget.gymId,
            addedByUid:    widget.addedByUid,
            fileName:      widget.fileName,
            newCount:      newCount,
            updatedCount:  updCount,
            existingCount: existCount,
            failedCount:   failedCount,
          );
        } catch (caught) {
          logIgnoredError(caught, 'admin.preview_sheet');
          /* non-critical — don't block UX */
        }
      }

      if (mounted) Navigator.pop(context);
      widget.onUploaded(results);
    }
  }

  // ── Edit dialog for one row ──────────────────────────────────────────────
  Future<void> _openEdit(int idx) async {
    final pr = _pRows[idx];
    final r  = pr.row;

    final firstCtrl  = TextEditingController(text: r.firstName);
    final lastCtrl   = TextEditingController(text: r.lastName);
    final emailCtrl  = TextEditingController(text: r.email);
    final phoneCtrl  = TextEditingController(text: r.phone);
    final planCtrl   = TextEditingController(text: r.subscriptionPlan ?? '');
    final totalCtrl  = TextEditingController(text: r.totalAmount?.toStringAsFixed(0) ?? '');
    final paidCtrl   = TextEditingController(text: r.amountPaid?.toStringAsFixed(0)  ?? '');
    final weightCtrl = TextEditingController(text: r.weight?.toStringAsFixed(1) ?? '');
    final heightCtrl = TextEditingController(text: r.height?.toStringAsFixed(1) ?? '');
    DateTime? subStart = r.subscriptionStart;
    DateTime? subEnd   = r.subscriptionEnd;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          Widget field(String label, TextEditingController ctrl, {TextInputType? type}) =>
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                controller: ctrl,
                keyboardType: type,
                style: const TextStyle(color: Hp.ink, fontSize: 13),
                decoration: InputDecoration(
                  labelText: label,
                  labelStyle: const TextStyle(color: Hp.muted, fontSize: 12),
                  filled: true,
                  fillColor: Hp.fill,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
            );

          Widget dateRow(String label, DateTime? dt, ValueChanged<DateTime?> onPicked) =>
            GestureDetector(
              onTap: () async {
                final p = await showDatePicker(
                  context: ctx,
                  initialDate: dt ?? DateTime.now(),
                  firstDate: DateTime(2000), lastDate: DateTime(2100),
                );
                if (p != null) onPicked(p);
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  const AppGlyph(PhosphorIconsDuotone.calendarBlank, color: Hp.muted, size: 14),
                  const SizedBox(width: 8),
                  Text(dt != null ? '${dt.day}/${dt.month}/${dt.year}' : label,
                    style: TextStyle(color: dt != null ? Hp.ink : Hp.muted, fontSize: 13)),
                ]),
              ),
            );

          return Dialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(L.t('Edit record', 'تعديل السجل'),
                  style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                const SizedBox(height: 14),
                field(L.t('First name', 'الاسم الأول'), firstCtrl),
                field(L.t('Last name', 'الاسم الأخير'), lastCtrl),
                field(L.t('Email', 'الإيميل'), emailCtrl, type: TextInputType.emailAddress),
                field(L.t('Phone', 'الهاتف'), phoneCtrl, type: TextInputType.phone),
                field(L.t('Plan', 'الخطة'), planCtrl),
                field(L.t('Total amount', 'المبلغ الكلي'), totalCtrl, type: TextInputType.number),
                field(L.t('Paid', 'المدفوع'), paidCtrl, type: TextInputType.number),
                field(L.t('Weight', 'الوزن'), weightCtrl, type: TextInputType.number),
                field(L.t('Height', 'الطول'), heightCtrl, type: TextInputType.number),
                dateRow(L.t('Start date', 'تاريخ البداية'), subStart, (d) => setSt(() => subStart = d)),
                dateRow(L.t('End date', 'تاريخ الانتهاء'), subEnd,   (d) => setSt(() => subEnd   = d)),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(child: TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(L.t('Cancel', 'إلغاء'), style: const TextStyle(color: Hp.muted)),
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: ElevatedButton(
                    onPressed: () {
                      setState(() {
                        _pRows[idx].row = _UpsertRow(
                          email:             emailCtrl.text.trim().toLowerCase(),
                          phone:             phoneCtrl.text.trim(),
                          firstName:         firstCtrl.text.trim(),
                          lastName:          lastCtrl.text.trim(),
                          subscriptionPlan:  planCtrl.text.trim().isEmpty ? null : planCtrl.text.trim(),
                          totalAmount:       double.tryParse(totalCtrl.text),
                          amountPaid:        double.tryParse(paidCtrl.text),
                          weight:            double.tryParse(weightCtrl.text),
                          height:            double.tryParse(heightCtrl.text),
                          subscriptionStart: subStart,
                          subscriptionEnd:   subEnd,
                        );
                      });
                      Navigator.pop(ctx);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Hp.blue,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Text(L.t('Save', 'حفظ'), style: const TextStyle(color: Hp.ink, fontWeight: FontWeight.w700)),
                  )),
                ]),
              ]),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final noEmailCount  = _pRows.where((r) => r.needsEmail).length;
    final newCount      = _pRows.where((r) => r.checked && !r.exists).length - noEmailCount;
    final updateCount   = _pRows.where((r) => r.checked &&  r.exists).length;
    final pendingCount  = _pRows.where((r) => !r.checked).length;
    final allChecked    = _checkedCount >= _pRows.length;

    // Column widths for horizontal scroll
    const double wName   = 160;
    const double wPhone  = 120;
    const double wPlan   = 100;
    const double wStart  = 90;
    const double wEnd    = 90;
    const double wTotal  = 70;
    const double wPaid   = 70;
    const double wStatus = 60;
    const double wEdit   = 44;
    const double rowH    = 44.0;
    const double totalW  = wName + wPhone + wPlan + wStart + wEnd + wTotal + wPaid + wStatus + wEdit;

    Widget hCell(String t, double w) => SizedBox(
      width: w,
      child: EmojiLabel(t, style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w700, color: Hp.muted),
        maxLines: 1, overflow: TextOverflow.ellipsis),
    );

    Widget cell(String t, double w, {bool bold = false, Color? color}) => SizedBox(
      width: w,
      child: Text(t,
        maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5.sp,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          color: color ?? (bold ? Hp.ink : Hp.muted))),
    );

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: Column(children: [
        // Handle
        Center(child: Container(
          margin: EdgeInsets.only(top: 1.h, bottom: 1.h),
          width: 12.w, height: 4,
          decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(10)),
        )),

        // Header
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(L.t('Review data', 'مراجعة البيانات'),
                style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
              SizedBox(height: 0.4.h),
              Wrap(runSpacing: 4, children: [
                if (pendingCount > 0) ...[
                  _stag(L.t('Checking... $pendingCount', 'جاري الفحص... $pendingCount'), Hp.orange),
                  SizedBox(width: 2.w),
                ],
                if (newCount > 0) ...[
                  _stag(L.t('$newCount new ✨', '$newCount جديد ✨'), Hp.good),
                  SizedBox(width: 2.w),
                ],
                if (updateCount > 0) ...[
                  _stag(L.t('$updateCount existing ✏️', '$updateCount موجود ✏️'), Hp.blue),
                  SizedBox(width: 2.w),
                ],
                if (noEmailCount > 0)
                  _stag(L.t('$noEmailCount no email ✉️', '$noEmailCount بدون إيميل ✉️'), Hp.danger),
              ]),
              if (noEmailCount > 0) ...[
                SizedBox(height: 0.4.h),
                Text(
                  L.t('New players without a real email won\'t be added. Tap ✏️ to add their email.',
                      'لن تتم إضافة اللاعبين الجدد بدون إيميل حقيقي. اضغط ✏️ لإضافة إيميلهم.'),
                  style: TextStyle(fontSize: 11.5.sp, color: Hp.danger),
                ),
              ],
            ])),
            // Check progress
            if (!allChecked)
              SizedBox(
                width: 8.w, height: 8.w,
                child: CircularProgressIndicator(
                  value: _pRows.isEmpty ? 0 : _checkedCount / _pRows.length,
                  color: Hp.orangeText,
                  strokeWidth: 2.5,
                ),
              ),
          ]),
        ),

        SizedBox(height: 1.h),

        // ── Horizontal-scrollable table ──────────────────────────────────
        // Header row
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: totalW,
              child: Row(children: [
                hCell(L.t('Name', 'الاسم'),    wName),
                hCell(L.t('Phone', 'الهاتف'),   wPhone),
                hCell(L.t('Plan', 'الخطة'),   wPlan),
                hCell(L.t('Start', 'بداية'),   wStart),
                hCell(L.t('End', 'نهاية'),   wEnd),
                hCell(L.t('Total', 'الكلي'),   wTotal),
                hCell(L.t('Paid', 'دفع'),     wPaid),
                hCell(L.t('Status', 'الحالة'),  wStatus),
                const SizedBox(width: wEdit),
              ]),
            ),
          ),
        ),

        // Data rows
        Expanded(
          child: ListView.builder(
            itemCount: _pRows.length,
            itemExtent: rowH,
            itemBuilder: (ctx, i) {
              final pr = _pRows[i];
              final r  = pr.row;
              final df = DateFormat('dd/MM/yy');

              Color statusColor = !pr.checked
                  ? Hp.muted
                  : pr.needsEmail
                      ? Hp.danger
                      : (pr.exists ? Hp.blue : Hp.good);
              String statusLabel = !pr.checked
                  ? '⏳'
                  : pr.needsEmail
                      ? '✉️'
                      : (pr.exists ? '✏️' : '✨');

              return Container(
                decoration: BoxDecoration(
                  color: i.isOdd ? Colors.white : Colors.transparent,
                  border: const Border(bottom: BorderSide(color: Hp.line)),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: totalW,
                    child: Row(children: [
                      cell('${r.firstName} ${r.lastName}'.trim(), wName, bold: true),
                      cell(r.phone.isEmpty ? '—' : r.phone, wPhone),
                      cell(r.subscriptionPlan ?? '—', wPlan),
                      cell(r.subscriptionStart != null ? df.format(r.subscriptionStart!) : '—', wStart),
                      cell(r.subscriptionEnd   != null ? df.format(r.subscriptionEnd!)   : '—', wEnd),
                      cell(r.totalAmount != null ? r.totalAmount!.toStringAsFixed(0) : '—', wTotal),
                      cell(r.amountPaid  != null ? r.amountPaid!.toStringAsFixed(0)  : '—', wPaid),
                      SizedBox(
                        width: wStatus,
                        child: Center(
                          child: AppGlyph.emoji(statusLabel, size: 16.sp, color: statusColor),
                        ),
                      ),
                      // Edit button
                      GestureDetector(
                        onTap: () => _openEdit(i),
                        child: Container(
                          width: wEdit,
                          alignment: Alignment.center,
                          child: Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: Hp.fill,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: AppGlyph(PhosphorIconsDuotone.pencilSimple, size: 13.sp, color: Hp.muted),
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),

        // ── Upload button ────────────────────────────────────────────────
        Container(
          padding: EdgeInsets.fromLTRB(4.w, 1.2.h, 4.w, 3.h),
          decoration: const BoxDecoration(
            color: Hp.ground,
            border: Border(top: BorderSide(color: Hp.line)),
          ),
          child: _isUploading
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(L.t('Uploading... $_uploadedCount / ${_pRows.length}', 'جاري الرفع... $_uploadedCount / ${_pRows.length}'),
                    style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
                  SizedBox(height: 1.h),
                  LinearProgressIndicator(
                    value: _pRows.isEmpty ? 0 : _uploadedCount / _pRows.length,
                    color: Hp.orangeText,
                    backgroundColor: Hp.fill,
                  ),
                ])
              : SizedBox(
                  width: double.infinity, height: 6.h,
                  child: ElevatedButton.icon(
                    onPressed: allChecked ? _upload : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Hp.orange,
                      disabledBackgroundColor: Hp.fill,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3.w)),
                    ),
                    icon: AppGlyph(PhosphorIconsDuotone.cloudArrowUp, size: 16.sp, color: Hp.ink),
                    label: Text(
                      allChecked
                          ? L.t('Upload ${_pRows.length - noEmailCount} records ($newCount new · $updateCount updates)', 'رفع ${_pRows.length - noEmailCount} سجل للفايربيس ($newCount جديد · $updateCount تحديث)')
                          : L.t('Checking...', 'جاري الفحص...'),
                      style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                    ),
                  ),
                ),
        ),
      ]),
    );
  }

  static Widget _stag(String t, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(color: c.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(6)),
    child: EmojiLabel(t, style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w700, color: c)),
  );
}

// ─── Results Sheet ────────────────────────────────────────────────────────────
