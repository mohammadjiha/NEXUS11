part of '../admin_finance_view.dart';

extension _PdfReport on _AdminFinanceViewState {
  Future<Uint8List> _buildPdfBytes({
    required String gymId,
    required String periodTitle,
    required List<UserModel> players,
    required List<PaymentRecord> payments,
    required List<Map<String, dynamic>> expenses,
    required DateTime filterFrom,
    required DateTime filterTo,
    required double revPeriod,
    required double expPeriod,
  }) async {
    // No passwords in here: this report gets shared (WhatsApp, e-mail), and
    // the players' temporary passwords used to ride along in it.

    // ── Arabic-supporting font (Cairo via Google Fonts) ───────────────────
    final arabicFont     = await PdfGoogleFonts.cairoRegular();
    final arabicFontBold = await PdfGoogleFonts.cairoBold();

    // Helper: text style with Arabic font
    pw.TextStyle ar({
      double size = 10,
      bool bold = false,
      PdfColor color = PdfColors.black,
    }) =>
        pw.TextStyle(
          font:     bold ? arabicFontBold : arabicFont,
          fontSize: size,
          color:    color,
        );

    // Helper: pw.Text with RTL direction (Arabic text always needs this)
    pw.Widget arTxt(
      String text, {
      double size = 10,
      bool bold = false,
      PdfColor color = PdfColors.black,
      pw.TextAlign align = pw.TextAlign.right,
    }) =>
        pw.Text(
          text,
          style: ar(size: size, bold: bold, color: color),
          textDirection: pw.TextDirection.rtl,
          textAlign: align,
        );


    final doc = pw.Document();
    final netProfit = revPeriod - expPeriod;
    final totalPending =
        players.fold(0.0, (s, p) => s + (p.amountRemaining ?? 0));

    final monthPayments = payments
        .where((p) =>
            p.amount != 0 &&
            !p.date.isBefore(filterFrom) && !p.date.isAfter(filterTo))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final monthExpenses = expenses.where((e) {
      final ts = e['date'];
      DateTime? d;
      try {
        d = (ts as dynamic).toDate() as DateTime;
      } catch (_) {}
      return d != null && !d.isBefore(filterFrom) && !d.isAfter(filterTo);
    }).toList();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (ctx) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('NEXUS GYM',
                      style: pw.TextStyle(
                          fontSize: 22,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.red800)),
                  pw.Text('Finance Report — $periodTitle',
                      textDirection: pw.TextDirection.rtl,
                      style: pw.TextStyle(
                          font: arabicFont,
                          fontSize: 12,
                          color: PdfColors.grey600)),
                ],
              ),
              pw.Text('Gym: $gymId',
                  style: pw.TextStyle(
                      font: arabicFont,
                      fontSize: 10,
                      color: PdfColors.grey600)),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.Divider(),
          pw.SizedBox(height: 12),
          pw.Text('FINANCIAL SUMMARY',
              style: pw.TextStyle(
                  font: arabicFont,
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.grey600),
              textDirection: pw.TextDirection.ltr),
          pw.SizedBox(height: 8),
          // Row 1: Revenue, Expenses, Net Profit
          pw.Row(children: [
            _pdfStatBox(L.t('Revenue', 'الإيرادات'),
                '${_money(revPeriod)} JD', PdfColors.green800,
                font: arabicFont),
            pw.SizedBox(width: 12),
            _pdfStatBox(L.t('Expenses', 'المصاريف'),
                '${_money(expPeriod)} JD', PdfColors.red700,
                font: arabicFont),
            pw.SizedBox(width: 12),
            _pdfStatBox(
                L.t('Net Profit', 'صافي الربح'),
                '${_money(netProfit)} JD',
                netProfit >= 0 ? PdfColors.green900 : PdfColors.red900,
                font: arabicFont),
          ]),
          pw.SizedBox(height: 8),
          // Row 2: what the players still owe (all periods)
          pw.Row(children: [
            _pdfStatBox(L.t('Owed to you', 'المستحقات (لك)'),
                '${_money(totalPending)} JD', PdfColors.orange700,
                font: arabicFont),
            pw.SizedBox(width: 12),
            pw.Expanded(child: pw.SizedBox()), // spacer
            pw.SizedBox(width: 12),
            pw.Expanded(child: pw.SizedBox()), // spacer
          ]),
          pw.SizedBox(height: 20),
          if (monthPayments.isNotEmpty) ...[
            arTxt(L.t('Payments — $periodTitle (${monthPayments.length})', 'المدفوعات — $periodTitle (${monthPayments.length})'),
                size: 11, bold: true, color: PdfColors.grey600),
            pw.SizedBox(height: 6),
            // ── Color legend ────────────────────────────────────────────────
            pw.Row(children: [
              _AdminFinanceViewState._pdfLegendChip(L.t('Renewal', 'تجديد'), PdfColors.green100, font: arabicFont),
              pw.SizedBox(width: 8),
              _AdminFinanceViewState._pdfLegendChip(L.t('New subscription', 'اشتراك جديد'), PdfColors.blue50, font: arabicFont),
              pw.SizedBox(width: 8),
              _AdminFinanceViewState._pdfLegendChip(L.t('Payment update', 'تعديل دفع'), PdfColors.orange50, font: arabicFont),
            ]),
            pw.SizedBox(height: 8),
            // ── Color-coded payments table ───────────────────────────────────
            pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
                columnWidths: const {
                  0: pw.FlexColumnWidth(2.2),
                  1: pw.FlexColumnWidth(2.0),
                  2: pw.FlexColumnWidth(1.2),
                  3: pw.FlexColumnWidth(1.5),
                  4: pw.FlexColumnWidth(1.3),
                },
                children: [
                  // Header row
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(color: PdfColors.grey800),
                    children: [L.t('Player', 'اللاعب'), L.t('Plan', 'الخطة'), L.t('Amount', 'المبلغ'), L.t('Payment method', 'طريقة الدفع'), L.t('Date', 'التاريخ')]
                        .map((h) => pw.Padding(
                              padding: const pw.EdgeInsets.symmetric(
                                  vertical: 5, horizontal: 4),
                              child: pw.Text(h,
                                  style: ar(size: 9, bold: true, color: PdfColors.white),
                                  textDirection: pw.TextDirection.rtl,
                                  textAlign: pw.TextAlign.center),
                            ))
                        .toList(),
                  ),
                  // Data rows — color by type
                  ...monthPayments.map((p) {
                    final bg = _AdminFinanceViewState._paymentTypePdfColor(p.type);
                    final cells = [
                      p.playerName.isEmpty ? 'N/A' : p.playerName,
                      p.planName,
                      '${_money(p.amount)} JD',
                      p.paymentMethod,
                      DateFormat('MMM d').format(p.date),
                    ];
                    return pw.TableRow(
                      decoration: pw.BoxDecoration(color: bg),
                      children: cells
                          .map((c) => pw.Padding(
                                padding: const pw.EdgeInsets.symmetric(
                                    vertical: 4, horizontal: 4),
                                child: pw.Text(c,
                                    style: ar(size: 8.5),
                                    textDirection: pw.TextDirection.rtl,
                                    textAlign: pw.TextAlign.center),
                              ))
                          .toList(),
                    );
                  }),
                ],
              ),
            ),
            pw.SizedBox(height: 20),
          ],
          if (monthExpenses.isNotEmpty) ...[
            arTxt(L.t('Expenses — $periodTitle', 'المصروفات — $periodTitle'),
                size: 11, bold: true, color: PdfColors.grey600),
            pw.SizedBox(height: 8),
            pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.TableHelper.fromTextArray(
                headers: [L.t('Date', 'التاريخ'), L.t('Amount', 'المبلغ'), L.t('Description', 'الوصف'), L.t('Category', 'الفئة')],
                data: monthExpenses.map((e) {
                  final ts = e['date'];
                  DateTime? d;
                  try {
                    d = (ts as dynamic).toDate() as DateTime;
                  } catch (_) {}
                  return [
                    d != null ? DateFormat('MMM d').format(d) : '-',
                    '${_money(((e['amount'] as num?)?.toDouble() ?? 0))} JD',
                    e['description'] ?? '',
                    e['category'] ?? 'Other',
                  ];
                }).toList(),
                headerStyle: pw.TextStyle(
                    font: arabicFontBold,
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 9,
                    color: PdfColors.white),
                headerDecoration:
                    const pw.BoxDecoration(color: PdfColors.red700),
                cellStyle: pw.TextStyle(font: arabicFont, fontSize: 9),
                cellHeight: 20,
              ),
            ),
            pw.SizedBox(height: 20),
          ],
          arTxt(L.t("Players' payment status", 'حالة مدفوعات اللاعبين'),
              size: 11, bold: true, color: PdfColors.grey600),
          pw.SizedBox(height: 8),
          pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.TableHelper.fromTextArray(
              // RTL order: first column appears on the RIGHT
              headers: [L.t('Name', 'الاسم'), L.t('Phone', 'الهاتف'), L.t('Plan', 'الخطة'), L.t('Total', 'الإجمالي'), L.t('Paid', 'المدفوع'), L.t('Remaining', 'المتبقي'), L.t('Subscription end', 'نهاية الاشتراك'), L.t('Email', 'البريد')],
              data: players.map((p) {
                final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
                final endStr = p.subscriptionEnd != null
                    ? DateFormat('dd/MM/yyyy').format(p.subscriptionEnd!)
                    : '-';
                return [
                  name.isEmpty ? p.email : name,
                  p.phone ?? '-',
                  p.subscriptionPlan ?? '-',
                  '${_money((p.totalAmount ?? 0))} JD',
                  '${_money((p.amountPaid ?? 0))} JD',
                  '${_money((p.amountRemaining ?? 0))} JD',
                  endStr,
                  p.email,
                ];
              }).toList(),
              headerStyle: pw.TextStyle(font: arabicFontBold, fontWeight: pw.FontWeight.bold, fontSize: 7, color: PdfColors.white),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey800),
              cellStyle: pw.TextStyle(font: arabicFont, fontSize: 7),
              cellHeight: 20,
              columnWidths: {
                0: const pw.FlexColumnWidth(2.0), // الاسم
                1: const pw.FlexColumnWidth(1.5), // الهاتف
                2: const pw.FlexColumnWidth(1.5), // الخطة
                3: const pw.FlexColumnWidth(), // الإجمالي
                4: const pw.FlexColumnWidth(), // المدفوع
                5: const pw.FlexColumnWidth(), // المتبقي
                6: const pw.FlexColumnWidth(1.5), // نهاية الاشتراك
                7: const pw.FlexColumnWidth(2.5), // البريد
              },
            ),
          ),
          pw.SizedBox(height: 24),
          pw.Divider(),
          pw.Text(
            'Generated by NEXUS on ${DateFormat('MMM d, yyyy HH:mm').format(DateTime.now())}',
            style: pw.TextStyle(font: arabicFont, fontSize: 8, color: PdfColors.grey500),
          ),
        ],
      ),
    );
    return doc.save();
  }

  pw.Widget _pdfStatBox(String label, String value, PdfColor color,
      {pw.Font? font}) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: color),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(value,
                textDirection: pw.TextDirection.ltr,
                style: pw.TextStyle(
                    font: font,
                    fontSize: 14,
                    fontWeight: pw.FontWeight.bold,
                    color: color)),
            pw.SizedBox(height: 2),
            pw.Text(label,
                textDirection: pw.TextDirection.rtl,
                style: pw.TextStyle(
                    font: font,
                    fontSize: 9,
                    color: PdfColors.grey600)),
          ],
        ),
      ),
    );
  }
}
