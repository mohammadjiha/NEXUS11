part of '../ai_food_scanner_screen.dart';

extension _AifoodScannerScreenStatePickImage on _AIFoodScannerScreenState {
  Future<void> _pickImage(ImageSource source) async {
    try {
      // 1280 px: enough detail to tell rice from bulgur and to see the fork
      // used as a size reference, still a small upload.
      final pickedFile = await _picker.pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 85,
      );
      if (pickedFile != null) {
        final bytes = await pickedFile.readAsBytes();
        _hint.clear();
        _rebuild(() => _imageBytes = bytes);
        unawaited(ref.read(aiFoodScanStateProvider.notifier).scanImage(bytes));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${'error_picking_image'.tr(context)} $e')));
    }
  }

  void _reanalyze() {
    final bytes = _imageBytes;
    if (bytes == null) return;
    FocusScope.of(context).unfocus();
    ref.read(aiFoodScanStateProvider.notifier).scanImage(bytes, hint: _hint.text);
  }

  void _setGrams(int index, double grams) {
    _rebuild(() {
      _items = [..._items]..[index] = _items[index].withGrams(grams);
    });
  }

  void _remove(int index) {
    _rebuild(() => _items = [..._items]..removeAt(index));
  }

  // ── Saving ─────────────────────────────────────────────────────────────────

  Future<void> _save() async {
    if (_items.isEmpty || _saving) return;
    _rebuild(() => _saving = true);
    final locale = ref.read(localeProvider).languageCode;
    final scan = MealScan(_items);
    final food = scan.toFoodModel(locale, fallbackName: 'scanned_food'.tr(context));

    final prefs = await SharedPreferences.getInstance();
    final mealsList = jsonDecode(prefs.getString('custom_meals') ?? '[]') as List<dynamic>;
    mealsList.add({
      'name': locale == 'ar' && food.nameAr != null ? food.nameAr : food.name,
      'calories': food.calories,
      'protein': food.protein,
      'carbs': food.carbs,
      'fat': food.fat,
      'emoji': food.emoji,
      'tags': food.tags,
      'servingSize': food.servingSize,
      'gymScore': food.gymScore,
    });
    await prefs.setString('custom_meals', jsonEncode(mealsList));
    _logCorrection();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('saved_to_custom_meals'.tr(context))));
    Navigator.pop(context, food);
  }

  /// What the model said next to what the player saved: real labelled data
  /// for checking (and later improving) the scanner. No photo is stored.
  /// Best effort: a failure here never blocks logging the meal.
  void _logCorrection() {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) return;
    ref.read(foodRepositoryProvider).logScanCorrection(uid, {
      'hint': _hint.text.trim(),
      'ai': _original.map((i) => i.toMap()).toList(),
      'saved': _items.map((i) => i.toMap()).toList(),
      'edited': !_sameAsOriginal(),
    }).then<void>((_) {},
        onError: (Object e) => logIgnoredError(e, 'ai_food_scanner.logCorrection'));
  }

  bool _sameAsOriginal() {
    if (_items.length != _original.length) return false;
    for (var i = 0; i < _items.length; i++) {
      if (_items[i].foodId != _original[i].foodId) return false;
      if ((_items[i].grams - _original[i].grams).abs() > 0.5) return false;
    }
    return true;
  }


  // ── Picking a photo ────────────────────────────────────────────────────────

  void _showImageSourceActionSheet(BuildContext context) {
    showModalBottomSheet<void>(
      useSafeArea: true,
      context: context,
      backgroundColor: Hp.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(7.w))),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(5.w, 1.2.h, 5.w, 2.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 11.w,
                  height: 0.55.h,
                  decoration: BoxDecoration(color: Hp.line, borderRadius: BorderRadius.circular(8)),
                ),
              ),
              SizedBox(height: 2.2.h),
              Text(
                'scan_food_title'.tr(sheet),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w800, color: Hp.ink, letterSpacing: -0.3),
              ),
              SizedBox(height: 0.8.h),
              Text(
                'scan_photo_tip'.tr(sheet),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.sp, color: Hp.muted, height: 1.4),
              ),
              SizedBox(height: 2.4.h),
              _sourceOption(
                icon: PhosphorIconsDuotone.camera,
                label: 'take_photo'.tr(sheet),
                onTap: () {
                  Navigator.pop(sheet);
                  _pickImage(ImageSource.camera);
                },
              ),
              SizedBox(height: 1.2.h),
              _sourceOption(
                icon: PhosphorIconsDuotone.images,
                label: 'choose_from_gallery'.tr(sheet),
                onTap: () {
                  Navigator.pop(sheet);
                  _pickImage(ImageSource.gallery);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// One row of the photo-source sheet: indigo icon tile, label, chevron.
  Widget _sourceOption({required DuoIcon icon, required String label, required VoidCallback onTap}) {
    return Material(
      color: Hp.fill,
      borderRadius: BorderRadius.circular(5.w),
      child: InkWell(
        borderRadius: BorderRadius.circular(5.w),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
          child: Row(
            children: [
              _iconTile(icon, Hp.orange),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Text(label, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: Hp.ink)),
              ),
              AppGlyph(PhosphorIconsDuotone.caretRight, size: 14.sp, color: Hp.faint, matchTextDirection: true),
            ],
          ),
        ),
      ),
    );
  }

  Widget _iconTile(DuoIcon icon, Color color, {double? size}) => Container(
        width: size ?? 11.w,
        height: size ?? 11.w,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(3.5.w),
        ),
        alignment: Alignment.center,
        child: AppGlyph(icon, size: 16.sp, color: color),
      );

  // ── UI ─────────────────────────────────────────────────────────────────────

  Widget _topBar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 0),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: MaterialLocalizations.of(context).backButtonTooltip,
            child: SizedBox(
              width: 12.w,
              height: 12.w,
              child: Material(
                color: Hp.surface,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.of(context).maybePop(),
                  // AppGlyph mirrors arrowLeft in Arabic on its own.
                  child: Center(child: AppGlyph(PhosphorIconsDuotone.arrowLeft, size: 16.sp, color: Hp.ink)),
                ),
              ),
            ),
          ),
          Expanded(
            child: Text(
              'ai_food_scanner_title'.tr(context),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w800, color: Hp.ink, letterSpacing: -0.3),
            ),
          ),
          SizedBox(width: 12.w),
        ],
      ),
    );
  }

  /// Before any photo: what the scanner does, and the two ways in.
  Widget _introCard(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(5.w, 3.5.h, 5.w, 2.6.h),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(6.w), boxShadow: Hp.cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 24.w,
              height: 24.w,
              decoration: BoxDecoration(color: Hp.orangeBg, borderRadius: BorderRadius.circular(8.w)),
              alignment: Alignment.center,
              child: AppGlyph(PhosphorIconsDuotone.camera, size: 30.sp, color: Hp.orange),
            ),
          ),
          SizedBox(height: 2.2.h),
          Text(
            'scan_intro_title'.tr(context),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink, letterSpacing: -0.3),
          ),
          SizedBox(height: 0.8.h),
          Text(
            'scan_intro_sub'.tr(context),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.45),
          ),
          SizedBox(height: 2.4.h),
          _introButtons(context),
          SizedBox(height: 1.6.h),
          Container(
            padding: EdgeInsets.all(3.5.w),
            decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(4.w)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppGlyph(PhosphorIconsDuotone.lightbulb, size: 15.sp, color: Hp.orange),
                SizedBox(width: 2.5.w),
                Expanded(
                  child: Text('scan_photo_tip'.tr(context), style: TextStyle(fontSize: 11.5.sp, color: Hp.inkSoft, height: 1.45)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _introButtons(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _primaryButton(
          icon: PhosphorIconsDuotone.camera,
          label: 'take_photo'.tr(context),
          onTap: () => _pickImage(ImageSource.camera),
        ),
        SizedBox(height: 1.2.h),
        SizedBox(
          height: 6.2.h,
          child: OutlinedButton.icon(
            onPressed: () => _pickImage(ImageSource.gallery),
            style: OutlinedButton.styleFrom(
              foregroundColor: Hp.orange,
              backgroundColor: Hp.orangeBg,
              side: BorderSide.none,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
            ),
            icon: AppGlyph(PhosphorIconsDuotone.images, size: 15.sp, color: Hp.orange),
            label: Text('choose_from_gallery'.tr(context), style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w800)),
          ),
        ),
      ],
    );
  }

  Widget _primaryButton({required DuoIcon icon, required String label, required VoidCallback? onTap}) {
    return Container(
      height: 6.4.h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4.w),
        boxShadow: onTap == null ? null : Hp.orangeShadow,
      ),
      child: ElevatedButton.icon(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: Hp.orange,
          foregroundColor: Hp.onOrange,
          disabledBackgroundColor: Hp.faint,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        ),
        icon: AppGlyph(icon, size: 15.sp, color: Hp.onOrange),
        label: Text(label, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.onOrange)),
      ),
    );
  }

  Widget _photoCard(BuildContext context) {
    return Container(
      height: 28.h,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(6.w), boxShadow: Hp.cardShadow),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(_imageBytes!, fit: BoxFit.cover, gaplessPlayback: true),
          PositionedDirectional(
            end: 3.w,
            bottom: 3.w,
            child: Material(
              color: Hp.surface.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _showImageSourceActionSheet(context),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.9.h),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppGlyph(PhosphorIconsDuotone.camera, size: 13.sp, color: Hp.orange),
                      SizedBox(width: 1.5.w),
                      Text('scan_change_photo'.tr(context), style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _loadingCard(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 3.5.h),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(6.w), boxShadow: Hp.cardShadow),
      child: Column(
        children: [
          SizedBox(
            width: 12.w,
            height: 12.w,
            child: const CircularProgressIndicator(color: Hp.orange, backgroundColor: Hp.orangeBg, strokeWidth: 4),
          ),
          SizedBox(height: 2.h),
          Text('ai_analyzing_food'.tr(context), textAlign: TextAlign.center, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
        ],
      ),
    );
  }

  Widget _errorCard(BuildContext context, Object e) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 3.h),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(6.w), boxShadow: Hp.cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: _iconTile(PhosphorIconsDuotone.warningCircle, Hp.danger, size: 14.w)),
          SizedBox(height: 1.6.h),
          Text(
            // Only ever show a curated message. Printing the raw error object
            // here is what put a Dart stack trace (extractReplyValueOrThrow,
            // pigeon internals…) on screen in front of end users.
            e is AiServiceException ? e.message : L.t('Something went wrong. Please try again.', 'تعذّر إتمام العملية. حاول مرة أخرى.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Hp.ink, fontSize: 13.sp, fontWeight: FontWeight.w600, height: 1.4),
          ),
          SizedBox(height: 2.h),
          _primaryButton(icon: PhosphorIconsDuotone.arrowClockwise, label: 'retry'.tr(context), onTap: _reanalyze),
        ],
      ),
    );
  }

  Widget _buildResult(BuildContext context, MealScan scan) {
    final locale = ref.watch(localeProvider).languageCode;
    final current = MealScan(_items);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (scan.isEmpty && _items.isEmpty)
          Container(
            padding: EdgeInsets.all(4.w),
            decoration: BoxDecoration(color: Hp.dangerBg, borderRadius: BorderRadius.circular(5.w)),
            child: Row(
              children: [
                AppGlyph(PhosphorIconsDuotone.warningCircle, size: 16.sp, color: Hp.danger),
                SizedBox(width: 2.5.w),
                Expanded(
                  child: Text('scan_no_food'.tr(context), style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w700, color: Hp.danger)),
                ),
              ],
            ),
          )
        else ...[
          _totalsCard(context, current),
          SizedBox(height: 2.2.h),
          Row(
            children: [
              Text('scan_items_title'.tr(context), style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
              SizedBox(width: 2.w),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.2.h),
                decoration: BoxDecoration(color: Hp.orangeBg, borderRadius: BorderRadius.circular(20)),
                child: Text('${_items.length}', style: TextStyle(fontSize: 11.5.sp, fontWeight: FontWeight.w800, color: Hp.orange)),
              ),
            ],
          ),
          SizedBox(height: 0.6.h),
          Text('scan_check_amounts'.tr(context), style: TextStyle(fontSize: 11.5.sp, color: Hp.muted)),
          SizedBox(height: 1.4.h),
          for (var i = 0; i < _items.length; i++) _buildItem(context, i, _items[i], locale),
        ],
        SizedBox(height: 0.6.h),
        _buildHint(context),
        SizedBox(height: 2.6.h),
        _primaryButton(
          icon: PhosphorIconsDuotone.checkCircle,
          label: 'add_to_meal'.tr(context),
          onTap: _items.isEmpty || _saving ? null : _save,
        ),
      ],
    );
  }
}
