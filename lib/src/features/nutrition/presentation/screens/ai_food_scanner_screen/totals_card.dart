part of '../ai_food_scanner_screen.dart';

extension _AifoodScannerScreenStateTotalsCard on _AIFoodScannerScreenState {
  /// The plate's calories big, and the three macros as coloured tiles.
  Widget _totalsCard(BuildContext context, MealScan scan) {
    Widget macro(String label, String value, Color color) => Expanded(
          child: Container(
            padding: EdgeInsets.symmetric(vertical: 1.4.h),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(4.w)),
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(value, style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: color, height: 1.1)),
                ),
                SizedBox(height: 0.3.h),
                Text(label, style: TextStyle(fontSize: 11.sp, fontWeight: FontWeight.w700, color: Hp.muted)),
              ],
            ),
          ),
        );

    return Container(
      padding: EdgeInsets.fromLTRB(5.w, 2.6.h, 5.w, 2.2.h),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(6.w), boxShadow: Hp.cardShadow),
      child: Column(
        children: [
          Text('scan_total'.tr(context), style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.muted)),
          SizedBox(height: 0.6.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('${scan.calories.round()}', style: TextStyle(fontSize: 34.sp, fontWeight: FontWeight.w900, color: Hp.ink, height: 1, letterSpacing: -1)),
              SizedBox(width: 1.5.w),
              Text('scan_kcal'.tr(context), style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.orange)),
            ],
          ),
          SizedBox(height: 1.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.5.h),
            decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(20)),
            child: Text('${scan.grams.round()} g', style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w800, color: Hp.inkSoft)),
          ),
          SizedBox(height: 2.h),
          Row(
            children: [
              macro('protein_upper'.tr(context), '${scan.protein.round()}g', NexusPalette.protein),
              SizedBox(width: 2.5.w),
              macro('carbs_upper'.tr(context), '${scan.carbs.round()}g', NexusPalette.carbs),
              SizedBox(width: 2.5.w),
              macro('fat_upper'.tr(context), '${scan.fat.round()}g', NexusPalette.fat),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildItem(BuildContext context, int index, ScannedFoodItem item, String locale) {
    final unsure = item.confidence < 0.6;
    final step = item.grams >= 200 ? 25.0 : 10.0;

    return Container(
      margin: EdgeInsets.only(bottom: 1.4.h),
      padding: EdgeInsets.fromLTRB(4.w, 1.8.h, 4.w, 1.h),
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
        border: unsure ? Border.all(color: Hp.warn.withValues(alpha: 0.45)) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(3.5.w)),
                alignment: Alignment.center,
                child: Text(item.emoji, style: TextStyle(fontSize: 17.sp)),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.name(locale), style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                    SizedBox(height: 0.3.h),
                    Text(
                      'P ${item.protein.round()} · C ${item.carbs.round()} · F ${item.fat.round()}',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(fontSize: 11.sp, fontWeight: FontWeight.w600, color: Hp.muted),
                    ),
                    if (unsure) ...[
                      SizedBox(height: 0.6.h),
                      _chip('scan_low_confidence'.tr(context), Hp.warn, Hp.warnBg),
                    ],
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${item.calories.round()}', style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.ink, height: 1.1)),
                  Text('scan_kcal'.tr(context), style: TextStyle(fontSize: 10.5.sp, fontWeight: FontWeight.w700, color: Hp.orange)),
                ],
              ),
            ],
          ),
          SizedBox(height: 1.4.h),
          Row(
            children: [
              _stepButton(PhosphorIconsDuotone.minus, () => _setGrams(index, item.grams - step)),
              GestureDetector(
                onTap: () => _editGrams(index, item),
                child: Container(
                  margin: EdgeInsets.symmetric(horizontal: 2.w),
                  padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.9.h),
                  decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(3.w)),
                  child: Text('${item.grams.round()} g', style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
                ),
              ),
              _stepButton(PhosphorIconsDuotone.plus, () => _setGrams(index, item.grams + step)),
              const Spacer(),
              IconButton(
                tooltip: 'delete'.tr(context),
                onPressed: () => _remove(index),
                icon: AppGlyph(PhosphorIconsDuotone.trash, size: 16.sp, color: Hp.danger),
              ),
            ],
          ),
          if (item.gramsLow != null && item.gramsHigh != null && item.gramsHigh! > item.gramsLow!)
            Padding(
              padding: EdgeInsets.only(top: 0.6.h),
              child: Text(
                'scan_range'.tr(context)
                    .replaceAll('{low}', '${item.gramsLow!.round()}')
                    .replaceAll('{high}', '${item.gramsHigh!.round()}'),
                style: TextStyle(fontSize: 11.sp, color: Hp.muted),
              ),
            ),
          if (item.portions.isNotEmpty) ...[
            SizedBox(height: 1.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 0.8.h,
              children: [
                for (final p in item.portions)
                  ChoiceChip(
                    label: Text('${p.localizedLabel(locale)} · ${p.grams.round()}g', style: TextStyle(fontSize: 11.5.sp)),
                    selected: (item.grams - p.grams).abs() < 0.5,
                    selectedColor: Hp.orangeBg,
                    onSelected: (_) => _setGrams(index, p.grams),
                  ),
              ],
            ),
          ],
          Divider(height: 2.h, color: Hp.line),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
              onPressed: () => _suggestToLibrary(item),
              icon: AppGlyph(PhosphorIconsDuotone.plusCircle, size: 14.sp, color: Hp.orange),
              label: Text('scan_suggest_library'.tr(context), style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w800, color: Hp.orange)),
            ),
          ),
        ],
      ),
    );
  }

  /// Opens the regular "suggest a food" form filled with this item's name and
  /// per-100 g values. The player checks it and sends it; it joins the shared
  /// library only once the super admin approves (library_submissions).
  Future<void> _suggestToLibrary(ScannedFoodItem item) async {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => SuggestFoodScreen(
          prefill: {
            'name': item.nameEn,
            'nameAr': item.nameAr,
            'calories': item.per100.calories,
            'protein': item.per100.protein,
            'carbs': item.per100.carbs,
            'fat': item.per100.fat,
            'fiber': item.per100.fiber,
          },
        ),
      ),
    );
  }

  Widget _chip(String text, Color fg, Color bg) => Container(
        padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.3.h),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(fontSize: 10.5.sp, fontWeight: FontWeight.w800, color: fg)),
      );

  Widget _stepButton(DuoIcon icon, VoidCallback onTap) => Material(
        color: Hp.orangeBg,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 9.5.w,
            height: 9.5.w,
            child: Center(child: AppGlyph(icon, size: 14.sp, color: Hp.orange)),
          ),
        ),
      );

  Future<void> _editGrams(int index, ScannedFoodItem item) async {
    final ctrl = TextEditingController(text: item.grams.round().toString());
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Hp.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6.w)),
        title: Text(item.name(ref.read(localeProvider).languageCode), style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            suffixText: 'g',
            filled: true,
            fillColor: Hp.fill,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(3.w), borderSide: BorderSide.none),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('cancel'.tr(ctx), style: const TextStyle(color: Hp.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(ctrl.text.trim())),
            child: Text('save'.tr(ctx), style: const TextStyle(color: Hp.orange, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (value != null && value > 0) _setGrams(index, value);
  }

  Widget _buildHint(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(5.w), boxShadow: Hp.cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _iconTile(PhosphorIconsDuotone.pencilSimple, Hp.orange, size: 9.w),
              SizedBox(width: 2.5.w),
              Expanded(
                child: Text('scan_hint_label'.tr(context), style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
              ),
            ],
          ),
          SizedBox(height: 1.2.h),
          TextField(
            controller: _hint,
            maxLength: 200,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _reanalyze(),
            style: TextStyle(fontSize: 13.sp, color: Hp.ink),
            decoration: InputDecoration(
              hintText: 'scan_hint_placeholder'.tr(context),
              hintStyle: TextStyle(fontSize: 12.5.sp, color: Hp.faint),
              counterText: '',
              isDense: true,
              filled: true,
              fillColor: Hp.fill,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(3.w), borderSide: BorderSide.none),
            ),
          ),
          SizedBox(height: 1.h),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: Hp.orangeBg,
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.8.h),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
              onPressed: _reanalyze,
              icon: AppGlyph(PhosphorIconsDuotone.arrowsClockwise, size: 13.sp, color: Hp.orange),
              label: Text('scan_reanalyze'.tr(context), style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: Hp.orange)),
            ),
          ),
        ],
      ),
    );
  }
}
