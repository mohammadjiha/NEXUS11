part of '../../vendor_menu_screen.dart';

extension _VendorProductEditorStateEditOption on _VendorProductEditorState {
  /// Add ([index] null) or edit one extra. Names are unique per dish — the
  /// cart tells two bowls apart by which extras they carry, by name.
  Future<void> _editOption([int? index]) async {
    final cur = index == null ? null : _options[index];
    final name = TextEditingController(text: cur?.name ?? '');
    final price = TextEditingController(text: cur == null ? '' : _VendorProductEditorState._num(cur.price));
    final kcal = TextEditingController(
      text: cur == null || cur.calories == 0 ? '' : '${cur.calories}',
    );
    String? error;
    final digits = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    final result = await showDialog<ProductOption>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(
            index == null ? L.t('New extra', 'إضافة جديدة') : L.t('Edit extra', 'تعديل الإضافة'),
            style: NxType.title,
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                NxTextField(controller: name, label: L.t('Name (e.g. garlic bread)', 'الاسم (مثلاً خبز بالثوم)')),
                SizedBox(height: NxSpace.xs),
                NxTextField(
                  controller: price,
                  label: L.t('Extra price (JD) — 0 = free', 'السعر الإضافي (د.أ) — ٠ = مجاناً'),
                  keyboard: const TextInputType.numberWithOptions(decimal: true),
                  formatters: digits,
                ),
                SizedBox(height: NxSpace.xs),
                NxTextField(
                  controller: kcal,
                  label: L.t('Calories it adds', 'كم سعرة بيزيد'),
                  keyboard: TextInputType.number,
                  formatters: [FilteringTextInputFormatter.digitsOnly],
                ),
                if (error != null) ...[
                  SizedBox(height: NxSpace.xs),
                  Text(error!, style: NxType.caption.copyWith(color: NxColor.bad)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(L.t('Cancel', 'إلغاء')),
            ),
            TextButton(
              onPressed: () {
                final n = name.text.trim();
                final pr = double.tryParse(price.text.trim()) ?? 0;
                final kc = int.tryParse(kcal.text.trim()) ?? 0;
                final taken = _options.asMap().entries.any(
                  (e) => e.key != index && e.value.name.trim().toLowerCase() == n.toLowerCase(),
                );
                if (n.isEmpty) {
                  setLocal(() => error = L.t('Name is required', 'الاسم مطلوب'));
                } else if (taken) {
                  setLocal(() => error = L.t('This dish already has an extra with that name',
                      'في إضافة بنفس الاسم على هالصنف'));
                } else if (pr < 0 || pr > 100) {
                  setLocal(() => error = L.t('Check the price', 'راجع السعر'));
                } else {
                  Navigator.pop(ctx, ProductOption(name: n, price: pr, calories: kc.clamp(0, 5000)));
                }
              },
              child: Text(L.t('Save', 'حفظ')),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    price.dispose();
    kcal.dispose();
    if (result == null || !mounted) return;
    _rebuild(() {
      final next = [..._options];
      if (index == null) {
        next.add(result);
      } else {
        next[index] = result;
      }
      _options = next;
    });
  }

  Widget _field(
    TextEditingController c,
    String label, {
    bool number = false,
    int lines = 1,
  }) => Padding(
    padding: EdgeInsets.only(bottom: NxSpace.sm),
    child: NxTextField(
      controller: c,
      label: label,
      lines: lines,
      keyboard: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      formatters: number
          // Arabic-Indic digits reach double.tryParse as null, and the
          // field would silently save 0. Restricting the input is the
          // only place this can be caught before it becomes a listing
          // nobody can order.
          ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
          : null,
    ),
  );
}
