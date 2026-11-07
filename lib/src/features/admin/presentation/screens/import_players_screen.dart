import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/subscription_dates.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../payment/commission_payment_dialog.dart';
import '../../data/admin_repository.dart';

part 'import_players_screen/merge_preview_sheet.dart';
part 'import_players_screen/preview_sheet.dart';
part 'import_players_screen/results_sheet.dart';

// ─── Upsert row ───────────────────────────────────────────────────────────────
// One row covers both "create new" and "update existing".
// Identifier: email OR phone (at least one required).
// Name fields are only needed when the player doesn't exist yet.

class _UpsertRow {
  // Identifiers
  String email;
  String phone;
  // Name (for new players)
  String firstName;
  String lastName;
  // Subscription / payment
  String? subscriptionPlan;
  String? paymentMethod;
  DateTime? subscriptionStart;
  DateTime? subscriptionEnd;
  double? totalAmount;
  double? amountPaid;
  double? discount;
  // Physical
  double? weight;
  double? height;
  double? muscleMass;
  double? fatPercentage;

  _UpsertRow({
    this.email        = '',
    this.phone        = '',
    this.firstName    = '',
    this.lastName     = '',
    this.subscriptionPlan,
    this.paymentMethod,
    this.subscriptionStart,
    this.subscriptionEnd,
    this.totalAmount,
    this.amountPaid,
    this.discount,
    this.weight,
    this.height,
    this.muscleMass,
    this.fatPercentage,
  });

  bool get hasIdentifier => email.trim().isNotEmpty || phone.trim().isNotEmpty;
  String get displayId   => email.isNotEmpty ? email : phone;
}

// ─── Result ───────────────────────────────────────────────────────────────────

class _RowResult {
  final String name;
  final String detail;       // email/phone when created; email when updated
  final bool success;
  final bool wasCreated;     // true = new player, false = existed before
  final bool wasUpdated;     // true = fields changed, false = data identical (موجود)
  final bool isPendingEdit;  // edited locally, waiting for user to press upload
  final String? error;
  final String? playerId;    // Firestore uid (available on success)
  final _UpsertRow? row;     // original row — for retry after edit

  const _RowResult({
    required this.name,
    required this.detail,
    required this.success,
    this.wasCreated     = false,
    this.wasUpdated     = false,
    this.isPendingEdit  = false,
    this.error,
    this.playerId,
    this.row,
  });
}

// ─── Preview Row ─────────────────────────────────────────────────────────────
// Wraps an _UpsertRow with the check result (new vs existing) and edit state.

class _PreviewRow {
  _UpsertRow row;          // current (possibly edited) row data
  bool checked   = false;  // has Firestore check completed?
  bool exists    = false;  // player already in Firestore?
  String uid     = '';     // Firestore uid if exists
  String existingName = '';

  _PreviewRow({required this.row});

  String get displayName => row.firstName.isNotEmpty
      ? '${row.firstName} ${row.lastName}'.trim()
      : row.displayId;
}

// ─── Screen ───────────────────────────────────────────────────────────────────

class ImportPlayersScreen extends ConsumerStatefulWidget {
  final String? overrideGymId;
  const ImportPlayersScreen({super.key, this.overrideGymId});

  @override
  ConsumerState<ImportPlayersScreen> createState() => _ImportPlayersScreenState();
}

class _ImportPlayersScreenState extends ConsumerState<ImportPlayersScreen> {
  bool             _isParsing    = false;
  bool             _isMerging    = false;
  bool             _isMigrating  = false;
  String?          _fileName;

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

    setState(() => _isMigrating = true);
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
      if (mounted) setState(() => _isMigrating = false);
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

    setState(() => _isMigrating = true);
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
      if (mounted) setState(() => _isMigrating = false);
    }
  }

  // ── Clean junk Auth accounts (preview → confirm → delete orphans) ─────────
  Future<void> _cleanupAccounts() async {
    setState(() => _isMigrating = true);
    try {
      final report = await ref
          .read(adminRepositoryProvider)
          .auditPlayerAccounts(deleteOrphans: false);
      final linked = (report['linked'] ?? 0);
      final orphans = (report['orphans'] ?? 0);
      final mislinked = (report['mislinked'] ?? 0);
      if (!mounted) return;
      setState(() => _isMigrating = false);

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

      setState(() => _isMigrating = true);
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
      if (mounted) setState(() => _isMigrating = false);
    }
  }

  // ── Merge duplicates ────────────────────────────────────────────────────
  Future<void> _showMergePreview() async {
    final user  = ref.read(currentUserModelProvider).asData?.value;
    if (user == null) return;
    final gymId = widget.overrideGymId ?? user.gymId ?? '';
    if (gymId.isEmpty) return;

    setState(() => _isMerging = true);
    try {
      final repo   = ref.read(adminRepositoryProvider);
      final groups = await repo.getDuplicateGroups(gymId);
      if (!mounted) return;
      setState(() => _isMerging = false);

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
      setState(() => _isMerging = false);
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

    setState(() { _isParsing = true; _fileName = file.name; });
    // Yield so the loading spinner renders before heavy parsing begins
    await Future.delayed(const Duration(milliseconds: 80));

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
          setState(() => _isParsing = false);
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
      if (mounted) setState(() => _isParsing = false);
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
        exclude: _dateWords);
    final iStart   = _col(headers, ['start', 'بداية', 'البداية', 'تاريخ'],
        exclude: _endWords);
    final iEnd     = _col(headers, ['end', 'نهاية', 'انتهاء', 'النهاية']);
    final iTotal   = _col(headers, ['total', 'إجمالي', 'المبلغ', 'مجموع'],
        exclude: _notTotalWords);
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

  static const _dateWords = [
    'date', 'start', 'end', 'تاريخ', 'بداية', 'البداية', 'نهاية', 'النهاية',
    'انتهاء',
  ];
  static const _endWords = ['end', 'نهاية', 'النهاية', 'انتهاء'];
  static const _notTotalWords = [
    'paid', 'مدفوع', 'remain', 'متبقي', 'باقي', 'disc', 'خصم',
  ];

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
      try { return DateFormat(fmt).parse(s); } catch (_) {}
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
        exclude: _dateWords);
    final iStart   = _col(headers, ['start', 'بداية', 'البداية'],
        exclude: _endWords);
    final iEnd     = _col(headers, ['end', 'نهاية', 'انتهاء', 'النهاية']);
    final iTotal   = _col(headers, ['total', 'إجمالي', 'المبلغ'],
        exclude: _notTotalWords);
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
    showModalBottomSheet(useSafeArea: true, 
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
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ResultsSheet(results: results, gymId: gymId, addedByUid: addedByUid),
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final user   = ref.watch(currentUserModelProvider).asData?.value;
    final gymId  = widget.overrideGymId ?? user?.gymId ?? '';
    final history = ref.watch(importHistoryProvider(gymId));

    return Scaffold(
      backgroundColor: Hp.ground,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopbar(),
            _buildFormatHint(),
            Expanded(
              child: _isParsing
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const CircularProgressIndicator(color: Hp.orangeText),
                        SizedBox(height: 2.h),
                        Text(L.t('Reading the file...', 'جاري قراءة الملف...'),
                            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
                      ]),
                    )
                  : history.when(
                      loading: () => _buildEmpty(),
                      error:   (_, _) => _buildEmpty(),
                      data: (entries) => entries.isEmpty
                          ? _buildEmpty()
                          : _buildHistoryBody(entries),
                    ),
            ),
          ],
        ),
      ),
    );
  }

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
            _histTag(L.t('✨ ${e.newCount} new', '✨ ${e.newCount} جديد'), Hp.good),
          if (e.updatedCount > 0)
            _histTag(L.t('✏️ ${e.updatedCount} updated', '✏️ ${e.updatedCount} محدّث'), Hp.blue),
          if (e.existingCount > 0)
            _histTag(L.t('✓ ${e.existingCount} existing', '✓ ${e.existingCount} موجود'), Hp.muted),
          if (e.failedCount > 0)
            _histTag(L.t('❌ ${e.failedCount} failed', '❌ ${e.failedCount} فاشل'), Hp.danger),
        ]),
        SizedBox(height: 1.h),
        Text(L.t('Total: ${e.totalCount} records', 'إجمالي: ${e.totalCount} سجل'),
          style: TextStyle(fontSize: 13.sp, color: Hp.muted)),
      ]),
    );
  }

  static Widget _histTag(String t, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(6),
    ),
    child: EmojiLabel(t, style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700, color: c)),
  );

}

// ─── Merge Preview Sheet ──────────────────────────────────────────────────────
