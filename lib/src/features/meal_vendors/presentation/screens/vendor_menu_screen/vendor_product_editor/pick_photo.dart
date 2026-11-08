part of '../../vendor_menu_screen.dart';

extension _VendorProductEditorStatePickPhoto on _VendorProductEditorState {
  Future<void> _pickPhoto() async {
    final bytes = await pickVendorImage(context, VendorImageKind.dish);
    if (bytes == null || !mounted) return;
    _rebuild(() => _pendingPhoto = bytes);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final price = double.tryParse(_price.text.trim()) ?? 0;
    final kcal = int.tryParse(_kcal.text.trim()) ?? 0;

    // Calories are refused rather than defaulted. A listing with 0 kcal would
    // score 0 against every coach target and sink to the bottom of the menu
    // forever — visible in the editor, invisible in the app, with nothing
    // saying why.
    if (name.isEmpty) {
      _rebuild(() => _error = L.t('Name is required', 'الاسم مطلوب'));
      return;
    }
    if (price <= 0) {
      _rebuild(
        () => _error = L.t(
          'Price must be above zero',
          'السعر لازم يكون أكبر من صفر',
        ),
      );
      return;
    }
    if (kcal <= 0) {
      _rebuild(
        () => _error = L.t(
          'Calories are required — this is what a player matches against '
              'their plan',
          'السعرات مطلوبة — هي اللي بيطابق عليها اللاعب خطّته',
        ),
      );
      return;
    }

    _rebuild(() {
      _saving = true;
      _error = null;
    });

    final product = VendorProduct(
      id: widget.existing?.id ?? '',
      vendorId: widget.vendorId,
      name: name,
      description: _desc.text.trim(),
      kind: _kind,
      price: price,
      durationDays: int.tryParse(_days.text.trim()) ?? _kind.defaultDays,
      mealsPerDay: int.tryParse(_meals.text.trim()) ?? 1,
      calories: kcal,
      protein: double.tryParse(_protein.text.trim()) ?? 0,
      carbs: double.tryParse(_carbs.text.trim()) ?? 0,
      fat: double.tryParse(_fat.text.trim()) ?? 0,
      ingredients: _ingredients.text.trim(),
      allergens: _allergens.text
          .split(RegExp(r'[,،]'))
          .map((a) => a.trim())
          .where((a) => a.isNotEmpty)
          .toList(),
      // Hidden while the recipe is unconfirmed — see _needsConfirm.
      isActive: _active && !(_needsConfirm && !_recipeConfirmed),
      isDraft: (widget.existing?.isDraft ?? false) && !_recipeConfirmed,
      needsReview: _needsConfirm && !_recipeConfirmed && widget.existing?.isDraft != true,
      bundleMeals: _kind == MealPlanKind.weekly
          ? (int.tryParse(_bundleMeals.text.trim()) ?? 0).clamp(0, 14)
          : 0,
      bundleChoices: widget.existing?.bundleChoices ?? const [],
      // Both were left out, and toMap() writes them: every edit — a new
      // price, a typo — saved the dish with no photo and no extras.
      images: widget.existing?.images ?? const [],
      options: _options,
      createdAt: widget.existing?.createdAt,
      portion: _portion.text.trim(),
      category: _category.text.trim(),
      dailyLimit: (int.tryParse(_dailyLimit.text.trim()) ?? 0).clamp(0, 9999),
    );

    try {
      final repo = ref.read(mealVendorRepositoryProvider);

      // Write first, upload second, then patch the URL in.
      //
      // WHY NOT UPLOAD BEFORE WRITING
      // ─────────────────────────────
      // A new listing has no id until Firestore assigns one, and the photo is
      // stored at vendorAssets/{vendorId}/{productId}.jpg so that re-uploading
      // REPLACES it instead of piling up orphaned files nobody references and
      // everybody pays for. Uploading first would mean inventing a name now
      // and reconciling it later — or uploading to a random name and leaking a
      // file every time a kitchen changes a photo.
      final id = widget.existing == null
          ? await repo.addProduct(product.toMap())
          : widget.existing!.id;
      if (widget.existing != null) {
        await repo.updateProduct(id, product.toMap());
        await _logRecipeChange(id, widget.existing!, product);
      }

      final pending = _pendingPhoto;
      if (pending != null) {
        // No separate _uploading flag: _saving is already true for the whole
        // of this method and already drives the button's spinner. A second
        // field that nothing reads is a state variable pretending to be one —
        // the analyzer caught it as an unused field, which is exactly what it
        // was.
        final url = await VendorImageService.upload(
          vendorId: widget.vendorId,
          slot: id,
          bytes: pending,
        );
        // A failed upload does NOT fail the save. The listing — name, price,
        // macros, the things a player is matched against — is already safely
        // written; losing it because a picture would not upload would be the
        // wrong trade. The kitchen sees the item saved without its photo and
        // can try again.
        if (url != null) {
          await repo.updateProduct(id, {
            'images': [url],
          });
        } else if (mounted) {
          AppSnackbar.error(
            context,
            L.t(
              'Saved, but the photo did not upload',
              'انحفظ، بس الصورة ما انرفعت',
            ),
          );
        }
      }

      if (mounted) {
        Navigator.pop(context);
        if (_needsConfirm && !_recipeConfirmed) {
          AppSnackbar.success(
            context,
            L.t('Saved — hidden until you confirm the recipe',
                'انحفظ — مخفي لحد ما تأكد الوصفة'),
          );
        } else {
          AppSnackbar.success(context, L.t('Saved', 'تم الحفظ'));
        }
      }
    } catch (e) {
      if (mounted) {
        _rebuild(() {
          _saving = false;
          _error = L.t('Could not save', 'تعذّر الحفظ');
        });
      }
    }
  }

  /// A draft, a dish already waiting for review, or a dish whose ingredients
  /// were just edited must be re-confirmed before players see it again.
  bool get _needsConfirm {
    final e = widget.existing;
    if (e == null) return false;
    if (e.isDraft || e.needsReview) return true;
    return _ingredients.text.trim() != e.ingredients.trim();
  }

  /// Recipe log: vendorProducts/{id}/history — what changed in ingredients,
  /// allergens or nutrition, when, and whether the kitchen confirmed it.
  Future<void> _logRecipeChange(String id, VendorProduct before, VendorProduct after) async {
    Map<String, dynamic> snap(VendorProduct p) => {
      'ingredients': p.ingredients,
      'allergens': p.allergens,
      'calories': p.calories,
      'protein': p.protein,
      'carbs': p.carbs,
      'fat': p.fat,
    };
    final b = snap(before), a = snap(after);
    final changed = [
      for (final k in a.keys)
        if ('${a[k]}' != '${b[k]}') k,
    ];
    if (changed.isEmpty) return;
    try {
      await ref.read(mealVendorRepositoryProvider).logProductChange(id, {
        'vendorId': widget.vendorId,
        'changed': changed,
        'before': b,
        'after': a,
        'confirmed': !_needsConfirm || _recipeConfirmed,
      });
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.vendor_product_editor');
      // The dish itself is saved; a missing log line is not worth failing
      // the save over.
    }
  }

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: NxColor.surface,
        shape: RoundedRectangleBorder(borderRadius: NxRadius.lgAll),
        title: Text(
          L.t('Delete this item?', 'تحذف هذا الصنف؟'),
          style: NxType.title,
        ),
        // Orders keep a copy of the product name and price, so deleting a
        // listing never rewrites an order that was already placed.
        content: Text(
          L.t(
            'Orders already placed keep their details.',
            'الطلبات اللي انعملت بتضلّ محتفظة بتفاصيلها.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              L.t('Delete', 'حذف'),
              style: NxType.body.copyWith(
                fontWeight: NxType.strong,
                color: NxColor.bad,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref
          .read(mealVendorRepositoryProvider)
          .deleteProduct(widget.existing!.id);
      if (mounted) Navigator.pop(context);
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.vendor_product_editor');
      if (mounted) {
        AppSnackbar.error(context, L.t('Could not delete', 'تعذّر الحذف'));
      }
    }
  }

  // ── Pieces ────────────────────────────────────────────────────────────────

  /// Optional, and it says so.
  ///
  /// The macros above are refused when missing because a listing without them
  /// cannot be ranked. A photo changes nothing about the ranking — so it is
  /// marked optional, and a kitchen in a hurry at 07:00 is not blocked from
  /// listing today's food by a picture it does not have.
  Widget _photoPicker() {
    final pending = _pendingPhoto;
    final has = pending != null || _photoUrl.isNotEmpty;
    final image = pending != null
        ? Image.memory(pending, fit: BoxFit.cover)
        : _photoUrl.isNotEmpty
        ? CachedNetworkImage(
            imageUrl: _photoUrl,
            fit: BoxFit.cover,
            errorWidget: (_, _, _) => _photoPrompt(),
          )
        : null;
    return Pressable(
      scale: 0.98,
      onTap: _saving ? null : _pickPhoto,
      child: has
          ? ClipRRect(
              borderRadius: NxRadius.lgAll,
              child: SizedBox(
                height: 48.w,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    image!,
                    // "Change" chip over the picture, so a set photo still
                    // says it can be tapped.
                    PositionedDirectional(
                      bottom: NxSpace.sm,
                      end: NxSpace.sm,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: NxSpace.sm,
                          vertical: NxSpace.xxs * 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: NxColor.night.withValues(alpha: 0.75),
                          borderRadius: NxRadius.pillAll,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.photo_camera_rounded,
                              size: NxIconSize.xs,
                              color: NxColor.onPanel,
                            ),
                            SizedBox(width: NxSpace.xxs),
                            Text(
                              L.t('Change', 'غيّر'),
                              style: NxType.caption.copyWith(
                                fontWeight: NxType.strong,
                                color: NxColor.onPanel,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : NxDropZone(height: 40.w, child: _photoPrompt()),
    );
  }

  Widget _photoPrompt() => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Container(
        width: 12.w,
        height: 12.w,
        decoration: BoxDecoration(
          color: NxColor.surface,
          shape: BoxShape.circle,
          boxShadow: NxShadow.card,
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.add_a_photo_rounded,
          size: NxIconSize.md,
          color: NxColor.ink,
        ),
      ),
      SizedBox(height: NxSpace.sm),
      Text(
        L.t('Add a photo', 'أضف صورة'),
        style: NxType.body.copyWith(fontWeight: NxType.emphasis),
      ),
      Text(
        L.t(
          'Optional — dishes with a photo sell better',
          'اختياري — الأصناف يلي إلها صورة بتنطلب أكثر',
        ),
        style: NxType.caption,
      ),
    ],
  );

  Widget _grabber() => Padding(
    padding: EdgeInsets.only(top: NxSpace.sm, bottom: NxSpace.xxs),
    child: Center(
      child: Container(
        width: 12.w,
        height: 1.2.w,
        decoration: BoxDecoration(
          color: NxColor.line,
          borderRadius: NxRadius.pillAll,
        ),
      ),
    ),
  );

  Widget _label(String text) => Padding(
    padding: EdgeInsets.only(top: NxSpace.xl, bottom: NxSpace.sm),
    child: Text(text, style: NxType.overline),
  );

  // ── Paid extras ────────────────────────────────────────────────────────────

  Widget _optionRow(int i) {
    final o = _options[i];
    final price = o.price > 0 ? '+${_VendorProductEditorState._num(o.price)} ${L.t('JD', 'د.أ')}' : L.t('free', 'مجاناً');
    final kcal = o.calories > 0 ? ' · ${o.calories} ${L.t('kcal', 'سعرة')}' : '';
    return Container(
      margin: EdgeInsets.only(bottom: NxSpace.xs),
      padding: EdgeInsetsDirectional.fromSTEB(NxSpace.sm, NxSpace.xs, NxSpace.xxs, NxSpace.xs),
      decoration: BoxDecoration(
        color: NxColor.inset,
        borderRadius: NxRadius.mdAll,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(o.name, style: NxType.body.copyWith(fontWeight: NxType.strong)),
                Text('$price$kcal', style: NxType.caption),
              ],
            ),
          ),
          IconButton(
            tooltip: L.t('Edit', 'تعديل'),
            icon: Icon(Icons.edit_rounded, size: NxIconSize.sm, color: NxColor.muted),
            onPressed: () => _editOption(i),
          ),
          IconButton(
            tooltip: L.t('Remove', 'احذف'),
            icon: Icon(Icons.close_rounded, size: NxIconSize.sm, color: NxColor.bad),
            onPressed: () => _rebuild(() => _options = [..._options]..removeAt(i)),
          ),
        ],
      ),
    );
  }
}
