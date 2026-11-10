import 'package:flutter/services.dart' show rootBundle;
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/machine_models.dart';

/// NEXUS Scan stickers: one A6-ish card per machine — the NEXUS logo, the
/// machine's name and short code, and its QR. The code and the name are big
/// enough for staff to tell the machine even when the QR won't scan. Print
/// on waterproof sticker paper.
Future<void> printMachineStickers(
  List<GymMachine> machines, {
  String gymName = '',
}) async {
  if (machines.isEmpty) return;
  final regular =
      pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Regular.ttf'));
  final bold =
      pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Bold.ttf'));
  pw.MemoryImage? logo;
  try {
    logo = pw.MemoryImage(
      (await rootBundle.load('assets/images/nexus_logo_circle.png'))
          .buffer
          .asUint8List(),
    );
  } catch (e, s) {
    reportSilentError(e, s, 'machine_stickers.printMachineStickers');
  }

  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
  );
  pw.Widget sticker(GymMachine m) => pw.Container(
        padding: const pw.EdgeInsets.all(14),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.grey700),
          borderRadius: pw.BorderRadius.circular(10),
        ),
        child: pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                if (logo != null)
                  pw.Image(logo, height: 22)
                else
                  pw.Text('NEXUS',
                      style: pw.TextStyle(
                          fontSize: 16, fontWeight: pw.FontWeight.bold)),
                pw.Text('NEXUS Scan',
                    style: const pw.TextStyle(
                        fontSize: 10, color: PdfColors.grey700)),
              ],
            ),
            pw.SizedBox(height: 10),
            pw.BarcodeWidget(
              // High error correction: a scuffed gym sticker still scans.
              barcode: pw.Barcode.qrCode(
                  errorCorrectLevel: pw.BarcodeQRCorrectionLevel.high),
              data: machineQrPayload(m.qrToken),
              width: 150,
              height: 150,
            ),
            pw.SizedBox(height: 10),
            pw.Text(
              m.name,
              textAlign: pw.TextAlign.center,
              textDirection: pw.TextDirection.rtl,
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              m.code,
              style: pw.TextStyle(
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                  letterSpacing: 2),
            ),
            if (m.location.isNotEmpty || gymName.isNotEmpty) ...[
              pw.SizedBox(height: 4),
              pw.Text(
                [gymName, m.location].where((s) => s.isNotEmpty).join(' — '),
                textAlign: pw.TextAlign.center,
                textDirection: pw.TextDirection.rtl,
                style:
                    const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
              ),
            ],
            pw.SizedBox(height: 6),
            pw.Text(
              L.t('Scan the code in the NEXUS app', 'امسح الرمز من تطبيق NEXUS'),
              textDirection: pw.TextDirection.rtl,
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
            ),
          ],
        ),
      );

  // Four stickers to an A4 page, two by two.
  for (var i = 0; i < machines.length; i += 4) {
    final page = machines.skip(i).take(4).toList();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => pw.GridView(
          crossAxisCount: 2,
          childAspectRatio: 1.25,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
          children: [for (final m in page) sticker(m)],
        ),
      ),
    );
  }
  await Printing.layoutPdf(
    name: machines.length == 1
        ? 'NEXUS-${machines.first.code}.pdf'
        : 'NEXUS-machines.pdf',
    onLayout: (_) => doc.save(),
  );
}
