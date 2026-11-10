import 'package:flutter/services.dart' show rootBundle;
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/units/weight_unit.dart';
import 'progress_report_data.dart';

const _navy = PdfColor.fromInt(0xFF0B1B3F);
const _orange = PdfColor.fromInt(0xFFF97316);
const _ice = PdfColor.fromInt(0xFFF3F6FB);
const _line = PdfColor.fromInt(0xFFE3E9F3);
const _muted = PdfColor.fromInt(0xFF5B6B8C);
const _onNavyMuted = PdfColor.fromInt(0xFF9FB0D6);

const _monthsAr = [
  'كانون الثاني', 'شباط', 'آذار', 'نيسان', 'أيار', 'حزيران',
  'تموز', 'آب', 'أيلول', 'تشرين الأول', 'تشرين الثاني', 'كانون الأول',
];

/// 'yyyy-MM' → "أيلول 2026"
String monthTitleAr(String key) {
  final d = monthStart(key);
  return '${_monthsAr[d.month - 1]} ${d.year}';
}

String _kg(double v) =>
    v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

String _signed(double v, {String unit = ''}) {
  final s = v > 0 ? '+' : (v < 0 ? '−' : '');
  return '$s${_kg(v.abs())}$unit';
}

/// Builds the report as a PDF (Arabic, right-to-left) and opens the share
/// sheet.
Future<void> shareProgressReportPdf({
  required ProgressReport r,
  required String playerName,
  String gymName = '',
  String coachName = '',
  /// Training weights in the reader's unit (body weight stays kg).
  WeightUnit unit = WeightUnit.kg,
}) async {
  String tw(double kg) => unit.show(kg);
  final tu = unit == WeightUnit.kg ? L.t('kg', 'كغ') : L.t('lb', 'باوند');
  final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Bold.ttf'));
  final logo = pw.MemoryImage(
    (await rootBundle.load('assets/images/nexus_logo_circle_white.png')).buffer.asUint8List(),
  );

  final doc = pw.Document(
    title: 'NEXUS · ${monthTitleAr(r.month)}',
    author: 'NEXUS',
  );

  pw.TextStyle t(double size, {bool b = false, PdfColor color = _navy}) =>
      pw.TextStyle(font: b ? bold : regular, fontSize: size, color: color);

  pw.Widget section(String title, pw.Widget child) => pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 14),
    padding: const pw.EdgeInsets.all(14),
    decoration: pw.BoxDecoration(
      color: PdfColors.white,
      border: pw.Border.all(color: _line),
      borderRadius: pw.BorderRadius.circular(10),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(title, style: t(13, b: true)),
        pw.SizedBox(height: 8),
        child,
      ],
    ),
  );

  pw.Widget stat(String value, String label, {String? sub}) => pw.Expanded(
    child: pw.Container(
      margin: const pw.EdgeInsets.symmetric(horizontal: 4),
      padding: const pw.EdgeInsets.symmetric(vertical: 12, horizontal: 6),
      decoration: pw.BoxDecoration(
        color: _ice,
        borderRadius: pw.BorderRadius.circular(10),
      ),
      child: pw.Column(
        children: [
          pw.Text(value, style: t(20, b: true)),
          pw.SizedBox(height: 2),
          pw.Text(label, style: t(9.5, color: _muted), textAlign: pw.TextAlign.center),
          if (sub != null) ...[
            pw.SizedBox(height: 2),
            pw.Text(sub, style: t(8.5, color: _muted), textAlign: pw.TextAlign.center),
          ],
        ],
      ),
    ),
  );

  pw.Widget empty(String text) => pw.Text(text, style: t(10.5, color: _muted));

  // ── Training numbers ─────────────────────────────────────────────────────
  final sessionDelta = r.sessions - r.prevSessions;
  final completion = r.setCompletion;

  // ── Body rows ────────────────────────────────────────────────────────────
  final bodyRows = <List<String>>[];
  if (r.bodyEnd != null) {
    final s = r.bodyStart;
    final e = r.bodyEnd!;
    void row(String label, double? a, double b, String unit) {
      if (b <= 0) return;
      bodyRows.add([
        label,
        a == null || a <= 0 ? '—' : '${_kg(a)}$unit',
        '${_kg(b)}$unit',
        a == null || a <= 0 ? '—' : _signed(b - a, unit: unit),
      ]);
    }
    row(L.t('Weight', 'الوزن'), s?.weight, e.weight, L.t(' kg', ' كغ'));
    row(L.t('Body fat', 'نسبة الدهون'), s?.bodyFat, e.bodyFat, '%');
    row(L.t('Muscle mass', 'الكتلة العضلية'), s?.muscleMass, e.muscleMass, L.t(' kg', ' كغ'));
  }

  final lastMeasuredLine = r.lastMeasured == null
      ? L.t('No measurements recorded yet.', 'ما في قياسات مسجّلة لسا.')
      : L.t('Last measured: ${dayKeyOf(r.lastMeasured!)} (${daysSince(r.lastMeasured!)} days ago)', 'آخر قياس: ${dayKeyOf(r.lastMeasured!)} (قبل ${daysSince(r.lastMeasured!)} يوم)');

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 24, 28, 24),
      textDirection: pw.TextDirection.rtl,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      footer: (ctx) => pw.Container(
        alignment: pw.Alignment.center,
        margin: const pw.EdgeInsets.only(top: 8),
        child: pw.Text(
          L.t('Generated by the NEXUS app · ${dayKeyOf(DateTime.now())}', 'صادر من تطبيق NEXUS · ${dayKeyOf(DateTime.now())}'),
          style: t(8.5, color: _muted),
        ),
      ),
      build: (ctx) => [
        // ── Header ───────────────────────────────────────────────────────
        pw.Container(
          padding: const pw.EdgeInsets.all(18),
          decoration: pw.BoxDecoration(
            color: _navy,
            borderRadius: pw.BorderRadius.circular(14),
          ),
          child: pw.Row(
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(L.t('Monthly progress report', 'تقرير التقدّم الشهري'),
                        style: t(11, color: _onNavyMuted)),
                    pw.SizedBox(height: 4),
                    pw.Text(playerName, style: t(22, b: true, color: PdfColors.white)),
                    pw.SizedBox(height: 4),
                    pw.Row(
                      children: [
                        pw.Container(
                          padding: const pw.EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: pw.BoxDecoration(
                            color: _orange,
                            borderRadius: pw.BorderRadius.circular(20),
                          ),
                          child: pw.Text(
                            monthTitleAr(r.month) +
                                (r.isCurrentMonth ? L.t(' (so far)', ' (لحد اليوم)') : ''),
                            style: t(10, b: true),
                          ),
                        ),
                        if (gymName.isNotEmpty) ...[
                          pw.SizedBox(width: 8),
                          pw.Text(gymName, style: t(10.5, color: _onNavyMuted)),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 12),
              pw.SizedBox(height: 46, width: 46, child: pw.Image(logo)),
            ],
          ),
        ),
        pw.SizedBox(height: 14),

        // ── Training ─────────────────────────────────────────────────────
        section(
          L.t('Training consistency', 'الالتزام بالتمرين'),
          r.hasTraining
              ? pw.Row(
                  children: [
                    stat('${r.sessions}', L.t('sessions', 'جلسة'),
                        sub: r.prevSessions == 0
                            ? null
                            : L.t("Last month ${r.prevSessions} (${sessionDelta >= 0 ? '+' : '−'}${sessionDelta.abs()})", 'الشهر الماضي ${r.prevSessions} (${sessionDelta >= 0 ? '+' : '−'}${sessionDelta.abs()})')),
                    stat('${r.activeWeeks}/${r.weeks}', L.t('weeks with training', 'أسابيع فيها تمرين')),
                    stat(completion == null ? '—' : '${(completion * 100).round()}%',
                        L.t('Completed rounds', 'الجولات المكتملة')),
                    stat(r.volumeKg <= 0 ? '—' : unit.fromKg(r.volumeKg).round().toString(),
                        L.t('Total volume ($tu)', 'الحجم الكلي ($tu)')),
                  ],
                )
              : empty(L.t('No sessions logged this month.', 'ما في جلسات مسجّلة بهالشهر.')),
        ),

        // ── Body ─────────────────────────────────────────────────────────
        section(
          L.t('Measurements', 'القياسات'),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (bodyRows.isEmpty)
                empty(L.t('No measurements this month.', 'ما في قياسات بهالشهر.'))
              else
                pw.TableHelper.fromTextArray(
                  headers: ['', L.t('Start', 'البداية'), L.t('End', 'النهاية'), L.t('Change', 'التغيّر')],
                  data: bodyRows,
                  headerStyle: t(10, b: true, color: _muted),
                  cellStyle: t(11),
                  headerDecoration: const pw.BoxDecoration(color: _ice),
                  border: const pw.TableBorder(
                    horizontalInside: pw.BorderSide(color: _line),
                  ),
                  cellAlignment: pw.Alignment.centerRight,
                  cellPadding: const pw.EdgeInsets.symmetric(
                      horizontal: 8, vertical: 6),
                ),
              pw.SizedBox(height: 8),
              pw.Text(lastMeasuredLine, style: t(9.5, color: _muted)),
            ],
          ),
        ),

        // ── Strength ─────────────────────────────────────────────────────
        section(
          L.t('Training numbers', 'أرقام التمرين'),
          r.lifts.isEmpty && r.prs.isEmpty
              ? empty(L.t('No weights logged this month.', 'ما في أوزان مسجّلة بهالشهر.'))
              : pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    if (r.prs.isNotEmpty) ...[
                      pw.Text(L.t('New personal records', 'أرقام شخصية جديدة'), style: t(10.5, b: true, color: _orange)),
                      pw.SizedBox(height: 4),
                      for (final p in r.prs.take(6))
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(bottom: 2),
                          child: pw.Text('${p.name} — ${tw(p.weight)} $tu',
                              style: t(10.5)),
                        ),
                      pw.SizedBox(height: 8),
                    ],
                    if (r.lifts.isNotEmpty)
                      pw.TableHelper.fromTextArray(
                        headers: [L.t('Exercise', 'التمرين'), L.t('Best weight', 'أفضل وزن'), L.t('Last month', 'الشهر الماضي'), L.t('Difference', 'الفرق')],
                        data: [
                          for (final l in r.lifts.take(8))
                            [
                              l.name,
                              '${tw(l.best)} $tu',
                              l.prevBest == null ? '—' : '${tw(l.prevBest!)} $tu',
                              l.gain == null
                                  ? '—'
                                  : '${l.gain! > 0 ? '+' : (l.gain! < 0 ? '−' : '')}${tw(l.gain!.abs())} $tu',
                            ],
                        ],
                        headerStyle: t(10, b: true, color: _muted),
                        cellStyle: t(10.5),
                        headerDecoration: const pw.BoxDecoration(color: _ice),
                        border: const pw.TableBorder(
                          horizontalInside: pw.BorderSide(color: _line),
                        ),
                        cellAlignment: pw.Alignment.centerRight,
                        cellPadding: const pw.EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                      ),
                  ],
                ),
        ),

        // ── Coach note ───────────────────────────────────────────────────
        section(
          L.t("Coach's note", 'ملاحظة المدرب'),
          r.note == null
              ? empty(L.t('No note from the coach this month.', 'ما في ملاحظة من المدرب لهالشهر.'))
              : pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(r.note!.text, style: t(11.5)),
                    pw.SizedBox(height: 6),
                    pw.Text(
                      '— ${r.note!.coachName.isNotEmpty ? r.note!.coachName : (coachName.isNotEmpty ? coachName : 'المدرب')}',
                      style: t(10, b: true, color: _muted),
                    ),
                  ],
                ),
        ),
      ],
    ),
  );

  final bytes = await doc.save();
  await Printing.sharePdf(
    bytes: bytes,
    filename: 'NEXUS-progress-${r.month}.pdf',
  );
}
