import 'package:flutter/services.dart' show rootBundle;
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../domain/models/meal_vendor_models.dart';

/// Kitchen tickets / labels — one per order, 80 mm roll (fits a receipt or
/// label printer, and prints fine on A4 too). Opens the system print sheet,
/// so AirPrint, Android print services and "save as PDF" all work.
///
/// For a weekly bundle only [dayKey]'s dish is printed.
Future<void> printKitchenTickets(
  List<MealOrder> orders, {
  required String kitchenName,
  required String dayKey,
  String Function(MealOrder)? dueLabel,
}) async {
  if (orders.isEmpty) return;
  final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Tajawal-Bold.ttf'));

  pw.TextStyle t(double size, {bool b = false, PdfColor color = PdfColors.black}) =>
      pw.TextStyle(font: b ? bold : regular, fontSize: size, color: color);

  final doc = pw.Document(title: 'NEXUS tickets', author: 'NEXUS');

  for (final o in orders) {
    final day = o.dayFor(dayKey);
    final allergy = o.allergies.trim();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        margin: const pw.EdgeInsets.all(10),
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: regular, bold: bold),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text(kitchenName, style: t(11, b: true), textAlign: pw.TextAlign.center),
            pw.Text('#${o.id.substring(0, o.id.length.clamp(0, 6)).toUpperCase()}',
                style: t(9), textAlign: pw.TextAlign.center),
            pw.Divider(thickness: 0.8),
            pw.Text(o.playerName, style: t(15, b: true)),
            pw.Text(
              [
                o.isPickup ? L.t('Pickup from the kitchen', 'استلام من المطبخ') : L.t('Delivery', 'توصيل'),
                if (dueLabel != null) dueLabel(o),
                if (o.isBundle) L.t('Weekly bundle · $dayKey', 'باقة أسبوعية · $dayKey'),
              ].where((e) => e.isNotEmpty).join(' · '),
              style: t(10),
            ),
            if (!o.isPickup && o.address.isNotEmpty) pw.Text(o.address, style: t(9)),
            pw.SizedBox(height: 6),
            if (allergy.isNotEmpty)
              pw.Container(
                padding: const pw.EdgeInsets.all(6),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(width: 2),
                  color: PdfColors.grey300,
                ),
                child: pw.Text(L.t('!! Allergy: $allergy', '!! حساسية: $allergy'), style: t(13, b: true)),
              ),
            pw.SizedBox(height: 6),
            if (day != null)
              pw.Text('1 × ${day.productName}', style: t(13, b: true))
            else
              for (final l in o.lines) ...[
                pw.Text('${l.quantity} × ${l.productName}', style: t(13, b: true)),
                for (final opt in l.options) pw.Text('   + ${opt.name}', style: t(10)),
                if (l.note.trim().isNotEmpty) pw.Text(L.t('   Note: ${l.note}', '   ملاحظة: ${l.note}'), style: t(10)),
              ],
            if (o.note.trim().isNotEmpty) ...[
              pw.SizedBox(height: 4),
              pw.Text(L.t('Order note: ${o.note}', 'ملاحظة الطلب: ${o.note}'), style: t(10)),
            ],
            pw.Divider(thickness: 0.8),
            pw.Text(
              o.isBundle
                  ? L.t('Paid in the bundle (cash weekly)', 'مدفوع ضمن الباقة (نقداً أسبوعياً)')
                  : L.t('Cash: ${o.totalAmount.toStringAsFixed(2)} JD', 'نقداً: ${o.totalAmount.toStringAsFixed(2)} د.أ'),
              style: t(11, b: true),
            ),
            pw.Text(L.t('Phone: ${o.phone}', 'هاتف: ${o.phone}'), style: t(9)),
          ],
        ),
      ),
    );
  }

  await Printing.layoutPdf(
    onLayout: (_) async => doc.save(),
    name: 'NEXUS-tickets-$dayKey',
  );
}
