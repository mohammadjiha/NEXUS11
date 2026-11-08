import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../shop/data/shop_product_model.dart';
import '../../../shop/data/shop_service.dart';

class ShopProductsScreen extends StatelessWidget {
  const ShopProductsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.hero,
        elevation: 0,
        title: Text(
          L.t('Nexus shop products', 'منتجات متجر Nexus'),
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w900,
            color: Colors.white,
          ),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Ax.warn,
        onPressed: () => _showProductEditor(context),
        icon: const Icon(Icons.add_rounded, color: Colors.white),
        label: Text(
          L.t('New product', 'منتج جديد'),
          style: TextStyle(
            color: Colors.white,
            fontSize: 13.5.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: StreamBuilder<List<ShopProduct>>(
        stream: ShopService.allProductsStream(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SkeletonListPage();
          }
          final products = snapshot.data ?? const [];
          if (products.isEmpty) {
            return Center(
              child: Text(
                L.t('No products — tap "New product" to start', 'لا توجد منتجات — اضغط "منتج جديد" للبدء'),
                style: TextStyle(color: Ax.muted, fontSize: 13.5.sp),
              ),
            );
          }
          return ListView.separated(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 12.h),
            itemCount: products.length,
            separatorBuilder: (_, _) => SizedBox(height: 2.5.w),
            itemBuilder: (context, i) =>
                _ProductRow(product: products[i]),
          );
        },
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  final ShopProduct product;
  const _ProductRow({required this.product});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _showProductEditor(context, existing: product),
      child: Container(
        padding: EdgeInsets.all(3.w),
        decoration: BoxDecoration(
          color: Ax.surface,
          borderRadius: BorderRadius.circular(4.w),
          border: Border.all(color: Ax.line),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(2.5.w),
              child: Container(
                width: 15.w,
                height: 15.w,
                color: Ax.fill,
                child: product.primaryImage.isNotEmpty
                    ? Image(
                        image: netImage(product.primaryImage, cacheWidth: 400),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.image_not_supported_rounded, color: Ax.faint))
                    : const Icon(Icons.shopping_bag_rounded, color: Ax.faint),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5.sp,
                      fontWeight: FontWeight.w700,
                      color: Ax.ink,
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Row(
                    children: [
                      Text(
                        L.t('${product.effectivePrice.toStringAsFixed(2)} JD', '${product.effectivePrice.toStringAsFixed(2)} د.أ'),
                        style: TextStyle(
                          fontSize: 13.5.sp,
                          fontWeight: FontWeight.w700,
                          color: Ax.warn,
                        ),
                      ),
                      if (product.hasDiscount) ...[
                        SizedBox(width: 1.5.w),
                        Text(
                          '(-${product.discountPercent.toStringAsFixed(0)}%)',
                          style: TextStyle(fontSize: 13.sp, color: Ax.muted),
                        ),
                      ],
                      SizedBox(width: 2.w),
                      Text(
                        L.t('· Stock: ${product.stock}', '·  مخزون: ${product.stock}'),
                        style: TextStyle(fontSize: 13.sp, color: Ax.muted),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Switch(
              value: product.isActive,
              activeThumbColor: Ax.good,
              onChanged: (v) => ShopService.setProductActive(product.id, v),
            ),
            GestureDetector(
              onTap: () => _confirmDelete(context, product),
              child: const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Icon(Icons.delete_outline_rounded,
                    color: Ax.danger, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDelete(BuildContext context, ShopProduct product) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Ax.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(L.t('Delete the product?', 'حذف المنتج؟'), style: const TextStyle(color: Ax.ink)),
        content: Text(L.t('"${product.name}" will be deleted for good.', 'سيتم حذف "${product.name}" نهائياً.'),
            style: const TextStyle(color: Ax.muted)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(L.t('Cancel', 'إلغاء'), style: const TextStyle(color: Ax.muted)),
          ),
          TextButton(
            onPressed: () {
              ShopService.deleteProduct(product.id);
              Navigator.pop(ctx);
            },
            child: Text(L.t('Delete', 'حذف'), style: const TextStyle(color: Ax.danger)),
          ),
        ],
      ),
    );
  }
}

void _showProductEditor(BuildContext context, {ShopProduct? existing}) {
  showModalBottomSheet<void>(useSafeArea: true, 
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ProductEditorSheet(existing: existing),
  );
}

class _ProductEditorSheet extends StatefulWidget {
  final ShopProduct? existing;
  const _ProductEditorSheet({this.existing});

  @override
  State<_ProductEditorSheet> createState() => _ProductEditorSheetState();
}

class _ProductEditorSheetState extends State<_ProductEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _discountCtrl;
  late final TextEditingController _stockCtrl;
  late final TextEditingController _categoryCtrl;
  late List<String> _images;
  bool _saving = false;
  bool _uploadingImage = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _descCtrl = TextEditingController(text: e?.description ?? '');
    _priceCtrl = TextEditingController(text: e != null ? e.price.toStringAsFixed(2) : '');
    _discountCtrl =
        TextEditingController(text: e != null && e.discountPercent > 0 ? e.discountPercent.toStringAsFixed(0) : '');
    _stockCtrl = TextEditingController(text: e != null ? e.stock.toString() : '');
    _categoryCtrl = TextEditingController(text: e?.category ?? '');
    _images = List.of(e?.images ?? const []);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _priceCtrl.dispose();
    _discountCtrl.dispose();
    _stockCtrl.dispose();
    _categoryCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) => Container(
        decoration: const BoxDecoration(
          color: Ax.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          controller: scrollController,
          padding: EdgeInsets.fromLTRB(
              5.w,
              2.h,
              5.w,
              MediaQuery.of(context).viewInsets.bottom +
                  MediaQuery.of(context).viewPadding.bottom +
                  2.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 10.w,
                  height: 0.5.h,
                  decoration: BoxDecoration(
                    color: Ax.faint,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              SizedBox(height: 2.h),
              Text(
                widget.existing == null ? L.t('New product', 'منتج جديد') : L.t('Edit product', 'تعديل المنتج'),
                style: TextStyle(
                  fontSize: 17.sp,
                  fontWeight: FontWeight.w800,
                  color: Ax.ink,
                ),
              ),
              SizedBox(height: 2.5.h),
              _imagesPicker(),
              SizedBox(height: 2.5.h),
              _field(L.t('Product name', 'اسم المنتج'), _nameCtrl),
              SizedBox(height: 1.5.h),
              _field(L.t('Description', 'الوصف'), _descCtrl, maxLines: 4),
              SizedBox(height: 1.5.h),
              _field(L.t('Category (optional — e.g. protein, supplements)', 'الفئة (اختياري — مثلاً: بروتين، مكملات)'), _categoryCtrl),
              SizedBox(height: 1.5.h),
              Row(
                children: [
                  Expanded(
                      child: _field(L.t('Price (JD)', 'السعر (د.أ)'), _priceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true))),
                  SizedBox(width: 3.w),
                  Expanded(
                      child: _field(L.t('Discount % (optional)', 'الخصم % (اختياري)'), _discountCtrl,
                          keyboardType: TextInputType.number)),
                ],
              ),
              SizedBox(height: 1.5.h),
              _field(L.t('Quantity available (stock)', 'الكمية المتوفرة (المخزون)'), _stockCtrl,
                  keyboardType: TextInputType.number),
              if (_error != null) ...[
                SizedBox(height: 1.5.h),
                Text(_error!, style: const TextStyle(color: Ax.danger, fontSize: 15)),
              ],
              SizedBox(height: 3.h),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _saving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Ax.warn,
                    padding: EdgeInsets.symmetric(vertical: 1.8.h),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3.5.w)),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 18, height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : Text(L.t('Save', 'حفظ'),
                          style: TextStyle(
                              fontSize: 15.sp, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _imagesPicker() {
    return SizedBox(
      height: 22.w,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          ..._images.map((url) => Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3.w),
                      child: Image(
                          image: netImage(url, cacheWidth: 300),
                          width: 22.w, height: 22.w, fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                              width: 22.w, height: 22.w, color: Ax.fill,
                              child: const Icon(Icons.broken_image, color: Ax.faint))),
                    ),
                    PositionedDirectional(
                      top: 2,
                      end: 2,
                      child: GestureDetector(
                        onTap: () => setState(() => _images.remove(url)),
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: const BoxDecoration(
                              color: Colors.black87, shape: BoxShape.circle),
                          child: const Icon(Icons.close_rounded, color: Colors.white, size: 14),
                        ),
                      ),
                    ),
                  ],
                ),
              )),
          GestureDetector(
            onTap: _uploadingImage ? null : _pickImage,
            child: Container(
              width: 22.w,
              height: 22.w,
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(3.w),
                border: Border.all(color: Ax.faint),
              ),
              child: _uploadingImage
                  ? const Center(
                      child: SizedBox(
                          width: 18, height: 18,
                          child: CircularProgressIndicator(color: Ax.warn, strokeWidth: 2)))
                  : const Icon(Icons.add_photo_alternate_rounded, color: Ax.muted),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickImage() async {
    // 1200px max width @ 82% JPEG quality — sharp on retina product cards
    // without bloating upload time or Storage costs; matches the same
    // resolution/quality tradeoff already used for profile photos.
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 82,
      maxWidth: 1200,
    );
    if (image == null) return;

    setState(() => _uploadingImage = true);
    final bytes = await image.readAsBytes();
    final url = await ShopService.uploadProductImage(bytes, image.name);
    setState(() => _uploadingImage = false);

    if (url == null) {
      setState(() => _error = L.t('Image upload failed, try again', 'فشل رفع الصورة، حاول مرة أخرى'));
      return;
    }
    setState(() {
      _images.add(url);
      _error = null;
    });
  }

  Widget _field(String label, TextEditingController controller,
      {int maxLines = 1, TextInputType? keyboardType}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13.sp, fontWeight: FontWeight.w700, color: Ax.muted)),
        SizedBox(height: 0.7.h),
        TextField(
          controller: controller,
          maxLines: maxLines,
          keyboardType: keyboardType,
          style: const TextStyle(color: Ax.ink, fontSize: 15),
          decoration: InputDecoration(
            filled: true,
            fillColor: Ax.fill,
            contentPadding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.5.h),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(3.w), borderSide: BorderSide.none),
          ),
        ),
      ],
    );
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final price = double.tryParse(_priceCtrl.text.trim());
    if (name.isEmpty) {
      setState(() => _error = L.t('The product name is required', 'اسم المنتج مطلوب'));
      return;
    }
    if (price == null || price <= 0) {
      setState(() => _error = L.t("The price isn't valid", 'السعر غير صحيح'));
      return;
    }
    final discount = double.tryParse(_discountCtrl.text.trim()) ?? 0;
    final stock = int.tryParse(_stockCtrl.text.trim()) ?? 0;

    setState(() {
      _saving = true;
      _error = null;
    });

    final product = ShopProduct(
      id: widget.existing?.id ?? '',
      name: name,
      description: _descCtrl.text.trim(),
      price: price,
      discountPercent: discount.clamp(0, 100),
      images: _images,
      category: _categoryCtrl.text.trim(),
      stock: stock < 0 ? 0 : stock,
      isActive: widget.existing?.isActive ?? true,
    );

    try {
      if (widget.existing == null) {
        await ShopService.createProduct(product);
      } else {
        await ShopService.updateProduct(widget.existing!.id, product);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() {
        _saving = false;
        _error = L.t("Save failed: ${e.toString().replaceAll('Exception: ', '')}", 'فشل الحفظ: ${e.toString().replaceAll('Exception: ', '')}');
      });
    }
  }
}
