import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_design.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../domain/models/meal_vendor_models.dart';

/// Bulk-add dishes from a CSV (Excel → Save As → CSV UTF-8).
///
/// Columns are matched by header, in English or Arabic, in any order:
///   name/الاسم · price/السعر · calories/السعرات · protein/بروتين ·
///   carbs/كارب · fat/دهون · description/الوصف · portion/الحجم ·
///   category/التصنيف · allergens/الحساسية · daily/الكمية اليومية
/// Name, price and calories are required; a row missing one is skipped and
/// counted, never guessed. Everything lands as a single meal the kitchen can
/// then open and adjust in the normal editor.
Future<void> importVendorMenuCsv(BuildContext context, String vendorId) async {
  final res = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['csv'],
    withData: true,
  );
  final bytes = res?.files.firstOrNull?.bytes;
  if (bytes == null || !context.mounted) return;

  final parsed = parseVendorMenuCsv(
    utf8.decode(bytes, allowMalformed: true),
    vendorId,
  );
  if (parsed.items.isEmpty) {
    AppSnackbar.error(
      context,
      L.t(
        'No dishes found. The first row must be headers: name, price, calories…',
        'ما لقينا أصناف. أول سطر لازم يكون العناوين: الاسم، السعر، السعرات…',
      ),
    );
    return;
  }

  final ok = await showNxSheet<bool>(
    context,
    (ctx) => NxSheet(
      title: L.t('Import ${parsed.items.length} dishes?',
          'نضيف ${parsed.items.length} صنف؟'),
      subtitle: parsed.skipped > 0
          ? L.t('${parsed.skipped} rows skipped (missing name, price or calories)',
              '${parsed.skipped} سطر ما انضاف (ناقصه اسم أو سعر أو سعرات)')
          : null,
      children: [
        for (final p in parsed.items.take(8))
          Padding(
            padding: EdgeInsets.only(bottom: NxSpace.xs),
            child: Row(children: [
              Expanded(child: Text(p.name, style: NxType.body)),
              Text('${p.price.toStringAsFixed(2)} ${L.t('JD', 'د.أ')} · ${p.calories}',
                  style: NxType.caption),
            ]),
          ),
        if (parsed.items.length > 8)
          Text(L.t('…and ${parsed.items.length - 8} more',
              '…و${parsed.items.length - 8} كمان'), style: NxType.caption),
        SizedBox(height: NxSpace.lg),
        NxButton(
          label: L.t('Add them', 'أضفهم'),
          kind: NxButtonKind.brand,
          onPressed: () => Navigator.pop(ctx, true),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;

  try {
    final db = FirebaseFirestore.instance;
    final col = db.collection('vendorProducts');
    for (var i = 0; i < parsed.items.length; i += 400) {
      final batch = db.batch();
      for (final p in parsed.items.skip(i).take(400)) {
        batch.set(col.doc(), p.toMap());
      }
      await batch.commit();
    }
    if (context.mounted) {
      AppSnackbar.success(context,
          L.t('${parsed.items.length} dishes added', 'انضاف ${parsed.items.length} صنف'));
    }
  } catch (_) {
    if (context.mounted) {
      AppSnackbar.error(context, L.t('Could not import', 'تعذّر الاستيراد'));
    }
  }
}

/// Pure parser — kept separate so it can be tested without a file.
({List<VendorProduct> items, int skipped}) parseVendorMenuCsv(
  String content,
  String vendorId,
) {
  final lines = content
      .replaceAll('\r', '')
      .replaceFirst('﻿', '')
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .toList();
  if (lines.length < 2) return (items: const [], skipped: 0);

  final header = _splitRow(lines.first).map(_norm).toList();
  int col(List<String> keys) =>
      header.indexWhere((h) => keys.any((k) => h.contains(k)));

  final iName = col(['name', 'اسم', 'الصنف']);
  final iPrice = col(['price', 'سعر']);
  final iKcal = col(['calor', 'kcal', 'سعرات', 'سعره']);
  final iProt = col(['protein', 'بروتين']);
  final iCarb = col(['carb', 'كارب', 'كربوهيدرات']);
  final iFat = col(['fat', 'دهون']);
  final iDesc = col(['desc', 'وصف']);
  final iPortion = col(['portion', 'size', 'حجم', 'وزن']);
  final iCat = col(['categ', 'تصنيف', 'قسم']);
  final iAllergy = col(['allerg', 'حساسي']);
  final iDaily = col(['daily', 'يومي']);
  if (iName < 0 || iPrice < 0) return (items: const [], skipped: 0);

  double numAt(List<String> r, int i) {
    if (i < 0 || i >= r.length) return 0;
    return double.tryParse(_digits(r[i]).replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
  }

  String strAt(List<String> r, int i) => i < 0 || i >= r.length ? '' : r[i].trim();

  final items = <VendorProduct>[];
  var skipped = 0;
  for (final line in lines.skip(1).take(300)) {
    final r = _splitRow(line);
    final name = strAt(r, iName);
    final price = numAt(r, iPrice);
    final kcal = numAt(r, iKcal).round();
    if (name.isEmpty || price <= 0 || kcal <= 0) {
      skipped++;
      continue;
    }
    items.add(VendorProduct(
      id: '',
      vendorId: vendorId,
      name: name.length > 80 ? name.substring(0, 80) : name,
      kind: MealPlanKind.singleMeal,
      price: price,
      calories: kcal,
      protein: numAt(r, iProt),
      carbs: numAt(r, iCarb),
      fat: numAt(r, iFat),
      description: strAt(r, iDesc),
      portion: strAt(r, iPortion),
      category: strAt(r, iCat),
      allergens: strAt(r, iAllergy)
          .split(RegExp(r'[،;|/]'))
          .map((a) => a.trim())
          .where((a) => a.isNotEmpty)
          .toList(),
      dailyLimit: numAt(r, iDaily).round(),
    ));
  }
  return (items: items, skipped: skipped);
}

String _norm(String h) => h.trim().toLowerCase().replaceAll('ة', 'ه').replaceAll('أ', 'ا');

String _digits(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = ar.indexOf(ch);
    b.write(i >= 0 ? '$i' : (ch == '٫' ? '.' : ch));
  }
  return b.toString();
}

/// Splits one CSV row, honouring "quoted, cells".
List<String> _splitRow(String line) {
  final out = <String>[];
  final cur = StringBuffer();
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '"') {
      if (quoted && i + 1 < line.length && line[i + 1] == '"') {
        cur.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (c == ',' && !quoted) {
      out.add(cur.toString());
      cur.clear();
    } else {
      cur.write(c);
    }
  }
  out.add(cur.toString());
  return out;
}
