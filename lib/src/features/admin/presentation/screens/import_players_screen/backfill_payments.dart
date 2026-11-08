part of '../import_players_screen.dart';

extension _ImportPlayersScreenStateBackfillPayments on _ImportPlayersScreenState {
  // ── Backfill payment records ─────────────────────────────────────────────
  Future<void> _backfillPayments() async {
    final user  = ref.read(currentUserModelProvider).asData?.value;
    if (user == null) return;
    final gymId = widget.overrideGymId ?? user.gymId ?? '';
    if (gymId.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(L.t('Fix revenue', 'إصلاح الإيرادات'), style: const TextStyle(color: Hp.ink)),
        content: Text(
          L.t("Payment records will be created for players who have paid amounts but don't show in the revenue report.", 'سيتم إنشاء سجلات دفع للاعبين الذين لديهم مبالغ مدفوعة ولا يظهرون في تقرير الإيرادات.'),
          style: const TextStyle(color: Hp.inkSoft, fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
            child: Text(L.t('Cancel', 'إلغاء'), style: const TextStyle(color: Hp.muted))),
          TextButton(onPressed: () => Navigator.pop(context, true),
            child: Text(L.t('Fix', 'إصلاح'), style: const TextStyle(color: Hp.goodText))),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    _rebuild(() => _isMigrating = true);
    try {
      final result = await ref.read(adminRepositoryProvider).backfillPaymentRecords(gymId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            L.t("Created ${result['created']} payment records · skipped ${result['skipped']}", 'تم إنشاء ${result['created']} سجل دفع · تخطّى ${result['skipped']}'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          backgroundColor: Hp.good,
          duration: const Duration(seconds: 5),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(L.t('Error: $e', 'خطأ: $e')),
          backgroundColor: Hp.orange,
        ));
      }
    } finally {
      if (mounted) _rebuild(() => _isMigrating = false);
    }
  }

  // ── Migrate old .nexus emails ───────────────────────────────────────────
  Future<void> _migrateEmails() async {
    final user  = ref.read(currentUserModelProvider).asData?.value;
    if (user == null) return;
    final gymId = widget.overrideGymId ?? user.gymId ?? '';
    if (gymId.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(L.t('Update emails', 'تحديث الإيميلات'), style: const TextStyle(color: Hp.ink)),
        content: Text(
          L.t('Old emails (gym.nexus) will be converted to the format\nfirstname.lastname.xxxx@gmail.com\n\nOnly players with a temporary password are updated.', 'سيتم تحويل الإيميلات القديمة (gym.nexus) إلى صيغة\nfirstname.lastname.xxxx@gmail.com\n\nفقط اللاعبين الذين لديهم كلمة مرور مؤقتة سيُحدَّثون.'),
          style: const TextStyle(color: Hp.inkSoft, fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
            child: Text(L.t('Cancel', 'إلغاء'), style: const TextStyle(color: Hp.muted))),
          TextButton(onPressed: () => Navigator.pop(context, true),
            child: Text(L.t('Update', 'تحديث'), style: const TextStyle(color: Hp.blueText))),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    _rebuild(() => _isMigrating = true);
    try {
      final result = await ref.read(adminRepositoryProvider).migratePlayerEmails(gymId);
      ref.invalidate(adminPlayersProvider(gymId));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            L.t("Updated ${result['migrated']} emails · skipped ${result['skipped']} · failed ${result['failed']}", 'تم تحديث ${result['migrated']} إيميل · تخطّى ${result['skipped']} · فشل ${result['failed']}'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          backgroundColor: Hp.good,
          duration: const Duration(seconds: 5),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(L.t('Error: $e', 'خطأ: $e')),
          backgroundColor: Hp.orange,
        ));
      }
    } finally {
      if (mounted) _rebuild(() => _isMigrating = false);
    }
  }

  // ── Clean junk Auth accounts (preview → confirm → delete orphans) ─────────
  Future<void> _cleanupAccounts() async {
    _rebuild(() => _isMigrating = true);
    try {
      final report = await ref
          .read(adminRepositoryProvider)
          .auditPlayerAccounts(deleteOrphans: false);
      final linked = (report['linked'] ?? 0);
      final orphans = (report['orphans'] ?? 0);
      final mislinked = (report['mislinked'] ?? 0);
      if (!mounted) return;
      _rebuild(() => _isMigrating = false);

      final confirm = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: Colors.white,
          title: Text(L.t('Clean up accounts', 'تنظيف الحسابات'),
              style: const TextStyle(color: Hp.ink)),
          content: Text(
            L.t('Linked correctly: $linked\nOrphans (no data): $orphans\nMislinked (to review): $mislinked\n\nOnly the orphan accounts (with no player data at all) are deleted. Nothing else is touched.', 'مربوطة صح: $linked\nيتيمة (بلا قيمة): $orphans\nربط غلط (للمراجعة): $mislinked\n\nرح يُحذف فقط الحسابات اليتيمة (بلا أي بيانات لاعب). الباقي ما بنلمسه.'),
            style: const TextStyle(color: Hp.inkSoft, fontSize: 13),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(L.t('Cancel', 'إلغاء'),
                    style: const TextStyle(color: Hp.muted))),
            if (orphans is num && orphans > 0)
              TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(L.t('Delete orphans ($orphans)', 'احذف اليتيمة ($orphans)'),
                      style: const TextStyle(color: Hp.danger))),
          ],
        ),
      );
      if (confirm != true || !mounted) return;

      _rebuild(() => _isMigrating = true);
      final result = await ref
          .read(adminRepositoryProvider)
          .auditPlayerAccounts(deleteOrphans: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            L.t("Deleted ${result['deleted']} orphan accounts · failed ${result['deleteFailed']} · mislinked ${result['mislinked']}", 'حُذف ${result['deleted']} حساب يتيم · فشل ${result['deleteFailed']} · ربط غلط ${result['mislinked']}'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          backgroundColor: Hp.good,
          duration: const Duration(seconds: 6),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(L.t('Error: $e', 'خطأ: $e')),
          backgroundColor: Hp.orange,
        ));
      }
    } finally {
      if (mounted) _rebuild(() => _isMigrating = false);
    }
  }

  // ── Merge duplicates ────────────────────────────────────────────────────
  Future<void> _showMergePreview() async {
    final user  = ref.read(currentUserModelProvider).asData?.value;
    if (user == null) return;
    final gymId = widget.overrideGymId ?? user.gymId ?? '';
    if (gymId.isEmpty) return;

    _rebuild(() => _isMerging = true);
    try {
      final repo   = ref.read(adminRepositoryProvider);
      final groups = await repo.getDuplicateGroups(gymId);
      if (!mounted) return;
      _rebuild(() => _isMerging = false);

      if (groups.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(L.t('No duplicate names', 'لا توجد أسماء مكررة')),
          backgroundColor: Hp.good,
        ));
        return;
      }

      // Show preview sheet
      unawaited(showModalBottomSheet(useSafeArea: true, 
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _MergePreviewSheet(
          groups: groups,
          gymId:  gymId,
          onMerged: () => ref.invalidate(adminPlayersProvider(gymId)),
        ),
      ));
    } catch (e) {
      _rebuild(() => _isMerging = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(L.t('Error: $e', 'خطأ: $e')),
          backgroundColor: Hp.orange,
        ));
      }
    }
  }

  // ── File picking ────────────────────────────────────────────────────────

  Future<void> _pickFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'xlsx', 'xls'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file  = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) return;

    _rebuild(() { _isParsing = true; _fileName = file.name; });
    // Yield so the loading spinner renders before heavy parsing begins
    await Future<void>.delayed(const Duration(milliseconds: 80));

    try {
      final ext = file.extension?.toLowerCase() ?? '';
      List<_UpsertRow> parsed = [];
      if (ext == 'csv') {
        final content = String.fromCharCodes(bytes);
        parsed = _parseCsv(content);
      } else if (ext == 'xlsx' || ext == 'xls') {
        parsed = _parseExcel(bytes);
      }
      if (mounted) {
        if (parsed.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(L.t("No data found — check the file's columns", 'لم يتم العثور على بيانات — تحقق من أعمدة الملف')),
            backgroundColor: Hp.orange,
          ));
        } else {
          // Open preview sheet — user reviews/edits before uploading
          _rebuild(() => _isParsing = false);
          _showPreview(parsed);
          return; // skip finally setState since we already set it
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(L.t("Couldn't read the file: $e", 'خطأ في قراءة الملف: $e')),
          backgroundColor: Hp.orange,
        ));
      }
    } finally {
      if (mounted) _rebuild(() => _isParsing = false);
    }
  }

  // ── Excel parser (manual XML — avoids excel package's XFD column bug) ────

  /// Convert Excel column letters to 0-based index  (A→0, B→1, AA→26 …)
  int _colLetterIdx(String col) {
    int v = 0;
    for (final ch in col.codeUnits) {
      v = v * 26 + (ch - 64);
    }
    return v - 1;
  }

  String _xmlUnescape(String s) => s
      .replaceAll('&amp;',  '&')
      .replaceAll('&lt;',   '<')
      .replaceAll('&gt;',   '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'");

  List<_UpsertRow> _parseExcel(Uint8List bytes) {
    final arc = ZipDecoder().decodeBytes(bytes);

    // ── Shared strings ─────────────────────────────────────────────────────
    final sharedStrings = <String>[];
    final ssFile = arc.findFile('xl/sharedStrings.xml');
    if (ssFile != null) {
      final xml = utf8.decode(ssFile.content as List<int>, allowMalformed: true);
      final siRe = RegExp(r'<si>(.*?)</si>', dotAll: true);
      final tRe  = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true);
      for (final si in siRe.allMatches(xml)) {
        final buf = StringBuffer();
        for (final t in tRe.allMatches(si.group(1)!)) {
          buf.write(_xmlUnescape(t.group(1)!));
        }
        sharedStrings.add(buf.toString());
      }
    }

    // ── Date style detection ───────────────────────────────────────────────
    final dateStyleIdx = <int>{};
    final stylesFile = arc.findFile('xl/styles.xml');
    if (stylesFile != null) {
      final xml = utf8.decode(stylesFile.content as List<int>, allowMalformed: true);
      final customDate = <int>{};
      for (final m in RegExp(r'numFmtId="(\d+)" formatCode="([^"]*)"').allMatches(xml)) {
        final code = m.group(2)!.toLowerCase();
        if (code.contains('y') || (code.contains('d') && code.contains('m'))) {
          customDate.add(int.parse(m.group(1)!));
        }
      }
      const stdDate = {14, 15, 16, 17, 18, 19, 20, 21, 22, 45, 46, 47};
      final xfsMatch = RegExp(r'<cellXfs>(.*?)</cellXfs>', dotAll: true).firstMatch(xml);
      if (xfsMatch != null) {
        int idx = 0;
        for (final m in RegExp(r'<xf\b[^>]*numFmtId="(\d+)"').allMatches(xfsMatch.group(1)!)) {
          final fmtId = int.parse(m.group(1)!);
          if (stdDate.contains(fmtId) || customDate.contains(fmtId)) dateStyleIdx.add(idx);
          idx++;
        }
      }
    }

    // ── Sheet XML ──────────────────────────────────────────────────────────
    ArchiveFile? sheetFile;
    for (final f in arc.files) {
      if (f.isFile && f.name.contains('worksheets/') && f.name.endsWith('.xml')) {
        sheetFile = f; break;
      }
    }
    if (sheetFile == null) return [];

    final sheetXml = utf8.decode(sheetFile.content as List<int>, allowMalformed: true);

    // ── Fast string-split parser (avoids catastrophic regex backtracking) ──
    // Split by '<row ' — each chunk[i≥1] starts with row attributes.
    final grid = <int, Map<int, String>>{};

    // Small helpers — only used on short per-cell strings, so regex is fine.
    String attrVal(String attrs, String name) {
      final i = attrs.indexOf('$name="');
      if (i < 0) return '';
      final start = i + name.length + 2;
      final end   = attrs.indexOf('"', start);
      return end < 0 ? '' : attrs.substring(start, end);
    }

    String between(String s, String open, String close) {
      final i = s.indexOf(open);
      if (i < 0) return '';
      final j = s.indexOf(close, i + open.length);
      return j < 0 ? '' : s.substring(i + open.length, j);
    }

    final rowChunks = sheetXml.split('<row ');
    for (int ri = 1; ri < rowChunks.length; ri++) {
      final chunk = rowChunks[ri];
      // Row attrs end at the first '>'
      final gtIdx = chunk.indexOf('>');
      if (gtIdx < 0) continue;
      final rowAttrs  = chunk.substring(0, gtIdx);
      final rowEndIdx = chunk.indexOf('</row>');
      final rowBody   = rowEndIdx < 0
          ? chunk.substring(gtIdx + 1)
          : chunk.substring(gtIdx + 1, rowEndIdx);

      final rStr = attrVal(rowAttrs, 'r');
      final rowNum = int.tryParse(rStr);
      if (rowNum == null) continue;
      final rowIdx = rowNum - 1; // 0-based
      final cells  = grid.putIfAbsent(rowIdx, () => {});

      // Split row body by '<c ' to get per-cell chunks
      final cellChunks = rowBody.split('<c ');
      for (int ci = 1; ci < cellChunks.length; ci++) {
        final cc = cellChunks[ci];
        // Cell attrs end at first '>'
        final cgt = cc.indexOf('>');
        if (cgt < 0) continue;
        final cAttrs = cc.substring(0, cgt);

        // Cell ref like r="B3"
        final ref = attrVal(cAttrs, 'r');
        if (ref.isEmpty) continue;
        // Extract column letters (leading alpha chars)
        int alphaEnd = 0;
        while (alphaEnd < ref.length && ref.codeUnitAt(alphaEnd) >= 65) {
          alphaEnd++;
        }
        if (alphaEnd == 0) continue;
        final colIdx = _colLetterIdx(ref.substring(0, alphaEnd));

        final type     = attrVal(cAttrs, 't');
        final styleStr = attrVal(cAttrs, 's');
        final styleNum = int.tryParse(styleStr);

        // Value between <v>…</v>
        final raw = between(cc, '<v>', '</v>');
        if (raw.isEmpty) continue;

        String val;
        if (type == 's') {
          final idx = int.tryParse(raw) ?? -1;
          val = (idx >= 0 && idx < sharedStrings.length) ? sharedStrings[idx] : '';
        } else if (type == 'str' || type == 'inlineStr') {
          val = _xmlUnescape(raw);
        } else if (type == 'b') {
          val = raw == '1' ? 'true' : 'false';
        } else {
          if (styleNum != null && dateStyleIdx.contains(styleNum)) {
            final serial = double.tryParse(raw);
            if (serial != null) {
              final dt = DateTime(1899, 12, 30).add(Duration(days: serial.toInt()));
              val = DateFormat('dd/MM/yyyy').format(dt);
            } else {
              val = raw;
            }
          } else {
            val = raw;
          }
        }
        cells[colIdx] = val;
      }
    }

    if (grid.length < 2) return [];

    // ── Column mapping ─────────────────────────────────────────────────────
    final hRow    = grid[0] ?? {};
    final maxHCol = hRow.isEmpty ? 0 : hRow.keys.reduce((a, b) => a > b ? a : b) + 1;
    final headers = List.generate(maxHCol, (c) => (hRow[c] ?? '').trim().toLowerCase());

    String gc(int r, int c) => c < 0 ? '' : (grid[r]?[c] ?? '').trim();

    final iEmail   = _col(headers, ['email', 'ايميل', 'البريد']);
    final iPhone   = _col(headers, ['phone', 'هاتف', 'جوال', 'mobile', 'الجوال']);
    final iFirst   = _col(headers, ['first', 'fname', 'الاسم_الأول', 'الاسم الاول']);
    final iLast    = _col(headers, ['last',  'lname', 'الاسم_الاخير', 'الاسم الاخير']);
    final iName    = _col(headers, ['name', 'player', 'الاسم', 'اسم'],
        exclude: ['plan', 'خطة', 'اشتراك', 'coach', 'مدرب']);
    final iPlan    = _col(headers, ['plan', 'خطة', 'الخطة', 'اشتراك'],
        exclude: _ImportPlayersScreenState._dateWords);
    final iStart   = _col(headers, ['start', 'بداية', 'البداية', 'تاريخ'],
        exclude: _ImportPlayersScreenState._endWords);
    final iEnd     = _col(headers, ['end', 'نهاية', 'انتهاء', 'النهاية']);
    final iTotal   = _col(headers, ['total', 'إجمالي', 'المبلغ', 'مجموع'],
        exclude: _ImportPlayersScreenState._notTotalWords);
    final iPaid    = _col(headers, ['paid', 'مدفوع', 'المدفوع'],
        exclude: ['unpaid', 'غير']);
    final iRemain  = _col(headers, ['remain', 'متبقي', 'المتبقي', 'باقي']);
    final iDisc    = _col(headers, ['disc', 'خصم', 'discount', 'الخصم']);
    final iPayment = _col(headers, ['payment', 'طريقة', 'الطريقة']);
    final iWeight  = _col(headers, ['weight', 'وزن', 'الوزن']);
    final iHeight  = _col(headers, ['height', 'طول', 'الطول']);
    final iMuscle  = _col(headers, ['muscle', 'عضلي', 'كتلة']);
    final iFat     = _col(headers, ['fat', 'دهون']);

    final result = <_UpsertRow>[];
    final maxRow = grid.keys.reduce((a, b) => a > b ? a : b);
    for (int r = 1; r <= maxRow; r++) {
      final name  = gc(r, iName);
      final email = gc(r, iEmail);
      final phone = gc(r, iPhone);
      if (name.isEmpty && email.isEmpty && phone.isEmpty) continue;

      final paid   = double.tryParse(gc(r, iPaid));
      final remain = double.tryParse(gc(r, iRemain));
      final total  = double.tryParse(gc(r, iTotal)) ??
          (paid != null && remain != null ? paid + remain : null);

      String first = '', last = '';
      if (iFirst >= 0) {
        first = gc(r, iFirst);
        last  = gc(r, iLast);
      } else if (name.isNotEmpty) {
        final parts = name.split(' ');
        first = parts.first;
        last  = parts.length > 1 ? parts.skip(1).join(' ') : '';
      }

      result.add(_UpsertRow(
        email:             email,
        phone:             phone,
        firstName:         first,
        lastName:          last,
        subscriptionPlan:  gc(r, iPlan).isEmpty    ? null : gc(r, iPlan),
        subscriptionStart: _parseDate(gc(r, iStart)),
        subscriptionEnd:   _parseDate(gc(r, iEnd)),
        totalAmount:       total,
        amountPaid:        paid,
        discount:          double.tryParse(gc(r, iDisc)),
        paymentMethod:     gc(r, iPayment).isEmpty ? null : gc(r, iPayment),
        weight:            double.tryParse(gc(r, iWeight)),
        height:            double.tryParse(gc(r, iHeight)),
        muscleMass:        double.tryParse(gc(r, iMuscle)),
        fatPercentage:     double.tryParse(gc(r, iFat)),
      ));
    }
    return result;
  }

  // ── CSV parser ───────────────────────────────────────────────────────────

  List<String> _splitRow(String line) =>
      line.split(',').map((c) => c.trim().replaceAll('"', '')).toList();

  /// The column whose header names this field. An exact header wins; then
  /// one that contains a name — but never one that also contains an
  /// [exclude] word. Without that, «تاريخ الاشتراك» (a date) was taken as the
  /// plan because it contains «اشتراك», and every imported player got a plan
  /// called 46215 — an Excel day number.
  int _col(List<String> headers, List<String> names,
      {List<String> exclude = const []}) {
    for (final n in names) {
      final i = headers.indexWhere((h) => h.trim() == n);
      if (i >= 0) return i;
    }
    for (final n in names) {
      final i = headers.indexWhere(
          (h) => h.contains(n) && !exclude.any((x) => h.contains(x)));
      if (i >= 0) return i;
    }
    return -1;
  }

  String _cell(List<String> row, int idx) =>
      (idx >= 0 && idx < row.length) ? row[idx] : '';

  DateTime? _parseDate(String s) {
    if (s.isEmpty) return null;
    // A date cell that reached us as Excel's day number (46215 = 2026-07-12).
    final serial = double.tryParse(s);
    if (serial != null && serial > 20000 && serial < 80000) {
      return DateTime(1899, 12, 30).add(Duration(days: serial.toInt()));
    }
    for (final fmt in ['dd/MM/yyyy', 'yyyy-MM-dd', 'MM/dd/yyyy', 'd/M/yyyy']) {
      final d = DateFormat(fmt).tryParse(s);
      if (d != null) return d;
    }
    return null;
  }

  List<_UpsertRow> _parseCsv(String content) {
    final lines   = content.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.length < 2) return [];
    final headers = _splitRow(lines.first).map((h) => h.toLowerCase()).toList();

    final iEmail   = _col(headers, ['email', 'ايميل', 'البريد']);
    final iPhone   = _col(headers, ['phone', 'جوال', 'mobile', 'الجوال']);
    final iFirst   = _col(headers, ['first', 'fname', 'الاسم_الأول', 'الاسم الاول']);
    final iLast    = _col(headers, ['last',  'lname', 'الاسم_الاخير', 'الاسم الاخير']);
    final iName    = _col(headers, ['name', 'player', 'الاسم'],
        exclude: ['plan', 'خطة', 'اشتراك', 'coach', 'مدرب']);
    final iPlan    = _col(headers, ['plan', 'خطة', 'الخطة'],
        exclude: _ImportPlayersScreenState._dateWords);
    final iStart   = _col(headers, ['start', 'بداية', 'البداية'],
        exclude: _ImportPlayersScreenState._endWords);
    final iEnd     = _col(headers, ['end', 'نهاية', 'انتهاء', 'النهاية']);
    final iTotal   = _col(headers, ['total', 'إجمالي', 'المبلغ'],
        exclude: _ImportPlayersScreenState._notTotalWords);
    final iPaid    = _col(headers, ['paid', 'مدفوع', 'المدفوع'],
        exclude: ['unpaid', 'غير']);
    final iDisc    = _col(headers, ['disc', 'خصم', 'discount', 'الخصم']);
    final iPayment = _col(headers, ['payment', 'طريقة', 'الطريقة']);
    final iWeight  = _col(headers, ['weight', 'وزن', 'الوزن']);
    final iHeight  = _col(headers, ['height', 'طول', 'الطول']);
    final iMuscle  = _col(headers, ['muscle', 'عضلي', 'كتلة']);
    final iFat     = _col(headers, ['fat', 'دهون']);

    final result = <_UpsertRow>[];
    for (final line in lines.skip(1)) {
      final row   = _splitRow(line);
      final email = _cell(row, iEmail);
      final phone = _cell(row, iPhone);
      if (email.isEmpty && phone.isEmpty) continue;

      String first = '', last = '';
      if (iFirst >= 0) {
        first = _cell(row, iFirst);
        last  = _cell(row, iLast);
      } else if (iName >= 0) {
        final parts = _cell(row, iName).split(' ');
        first = parts.first;
        last  = parts.length > 1 ? parts.skip(1).join(' ') : '';
      }

      result.add(_UpsertRow(
        email:            email,
        phone:            phone,
        firstName:        first,
        lastName:         last,
        subscriptionPlan: _cell(row, iPlan).isEmpty    ? null : _cell(row, iPlan),
        subscriptionStart: _parseDate(_cell(row, iStart)),
        subscriptionEnd:   _parseDate(_cell(row, iEnd)),
        totalAmount:       double.tryParse(_cell(row, iTotal)),
        amountPaid:        double.tryParse(_cell(row, iPaid)),
        discount:          double.tryParse(_cell(row, iDisc)),
        paymentMethod:     _cell(row, iPayment).isEmpty ? null : _cell(row, iPayment),
        weight:            double.tryParse(_cell(row, iWeight)),
        height:            double.tryParse(_cell(row, iHeight)),
        muscleMass:        double.tryParse(_cell(row, iMuscle)),
        fatPercentage:     double.tryParse(_cell(row, iFat)),
      ));
    }
    return result;
  }

  void _showPreview(List<_UpsertRow> parsed) {
    final user  = ref.read(currentUserModelProvider).asData?.value;
    if (user == null) return;
    final gymId = widget.overrideGymId ?? user.gymId ?? '';
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PreviewSheet(
        rows:       parsed,
        gymId:      gymId,
        addedByUid: user.uid,
        fileName:   _fileName ?? L.t('Unknown file', 'ملف غير معروف'),
        onUploaded: (results) => _showResults(results, gymId: gymId, addedByUid: user.uid),
      ),
    );
  }

  void _showResults(List<_RowResult> results, {required String gymId, required String addedByUid}) {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ResultsSheet(results: results, gymId: gymId, addedByUid: addedByUid),
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────
}
