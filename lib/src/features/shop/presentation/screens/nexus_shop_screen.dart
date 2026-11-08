import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../data/shop_product_model.dart';
import '../../data/shop_service.dart';
import 'my_shop_orders_screen.dart';

class NexusShopScreen extends ConsumerWidget {
  const NexusShopScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: Ax.ground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 1.h),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 10.w,
                      height: 10.w,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.04),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                          size: 16.sp, color: Ax.ink),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          L.t('Nexus Shop', 'متجر نيكسس'),
                          style: TextStyle(
                            fontSize: 19.sp,
                            fontWeight: FontWeight.w800,
                            color: Ax.ink,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.push(context,
                        MaterialPageRoute<void>(builder: (_) => const MyShopOrdersScreen())),
                    child: Container(
                      width: 10.w,
                      height: 10.w,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.04),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: AppGlyph(PhosphorIconsDuotone.receipt,
                          size: 17.sp, color: Ax.ink),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<List<ShopProduct>>(
                stream: ShopService.activeProductsStream(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const SkeletonListPage(count: 5);
                  }
                  final products = snapshot.data ?? const [];
                  if (products.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10.w),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppGlyph(PhosphorIconsDuotone.storefront,
                                size: 42.sp, color: Ax.faint),
                            SizedBox(height: 2.h),
                            Text(
                              'shop_no_products'.tr(context),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w600,
                                color: Ax.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return GridView.builder(
                    padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 4.h),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 3.5.w,
                      mainAxisSpacing: 3.5.w,
                      childAspectRatio: 0.68,
                    ),
                    itemCount: products.length,
                    itemBuilder: (context, i) =>
                        _ProductCard(product: products[i]),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  final ShopProduct product;
  const _ProductCard({required this.product});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => showModalBottomSheet<void>(useSafeArea: true, 
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _ProductDetailSheet(product: product),
      ),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4.w),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    color: Ax.fill,
                    child: product.primaryImage.isNotEmpty
                        ? Image(
                            // Decode at roughly display size instead of full
                            // resolution — a 3000px product photo otherwise
                            // costs ~36 MB of RAM per visible tile — and keep
                            // the file on disk between launches.
                            image: netImage(product.primaryImage,
                                cacheWidth: 600),
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => AppGlyph(
                                PhosphorIconsDuotone.imageBroken,
                                color: Ax.faint, size: 26.sp))
                        : AppGlyph(PhosphorIconsDuotone.shoppingBag,
                            color: Ax.faint, size: 30.sp),
                  ),
                  if (product.hasDiscount)
                    PositionedDirectional(
                      top: 2.w,
                      start: 2.w,
                      child: Container(
                        padding:
                            EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.6.h),
                        decoration: BoxDecoration(
                          color: Ax.danger,
                          borderRadius: BorderRadius.circular(2.w),
                        ),
                        child: Text(
                          '-${product.discountPercent.toStringAsFixed(0)}%',
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  if (product.isSoldOut)
                    Container(
                      color: Colors.black.withValues(alpha: 0.45),
                      alignment: Alignment.center,
                      child: Text(
                        'shop_sold_out'.tr(context),
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.all(3.w),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: Ax.ink,
                    ),
                  ),
                  SizedBox(height: 0.6.h),
                  Row(
                    children: [
                      Text(
                        L.t('${product.effectivePrice.toStringAsFixed(2)} JD', '${product.effectivePrice.toStringAsFixed(2)} د.أ'),
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Ax.ink,
                        ),
                      ),
                      if (product.hasDiscount) ...[
                        SizedBox(width: 1.5.w),
                        Text(
                          product.price.toStringAsFixed(2),
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            color: Ax.faint,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductDetailSheet extends ConsumerStatefulWidget {
  final ShopProduct product;
  const _ProductDetailSheet({required this.product});

  @override
  ConsumerState<_ProductDetailSheet> createState() => _ProductDetailSheetState();
}

class _ProductDetailSheetState extends ConsumerState<_ProductDetailSheet> {
  int _quantity = 1;
  bool _processing = false;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _phoneCtrl;

  @override
  void initState() {
    super.initState();
    final userModel = ref.read(currentUserModelProvider).asData?.value;
    _addressCtrl = TextEditingController();
    _phoneCtrl = TextEditingController(text: userModel?.phone ?? '');
  }

  @override
  void dispose() {
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final maxQty = p.stock.clamp(0, 99);

    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          controller: scrollController,
          padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 10.w,
                  height: 0.5.h,
                  decoration: BoxDecoration(
                    color: Ax.line,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              SizedBox(height: 2.h),
              ClipRRect(
                borderRadius: BorderRadius.circular(4.w),
                child: AspectRatio(
                  aspectRatio: 1.3,
                  child: Container(
                    color: Ax.fill,
                    child: p.primaryImage.isNotEmpty
                        ? Image(
                            image: netImage(p.primaryImage, cacheWidth: 900),
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => AppGlyph(
                                PhosphorIconsDuotone.imageBroken,
                                color: Ax.faint, size: 32.sp))
                        : AppGlyph(PhosphorIconsDuotone.shoppingBag,
                            color: Ax.faint, size: 36.sp),
                  ),
                ),
              ),
              SizedBox(height: 2.5.h),
              Text(
                p.name,
                style: TextStyle(
                  fontSize: 19.sp,
                  fontWeight: FontWeight.w800,
                  color: Ax.ink,
                  letterSpacing: -0.4,
                ),
              ),
              SizedBox(height: 1.h),
              Row(
                children: [
                  Text(
                    L.t('${p.effectivePrice.toStringAsFixed(2)} JD', '${p.effectivePrice.toStringAsFixed(2)} د.أ'),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.orangeText,
                    ),
                  ),
                  if (p.hasDiscount) ...[
                    SizedBox(width: 2.w),
                    Text(
                      p.price.toStringAsFixed(2),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: Ax.faint,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                    SizedBox(width: 2.w),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.4.h),
                      decoration: BoxDecoration(
                        color: Ax.danger.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(1.5.w),
                      ),
                      child: Text(
                        '${'shop_save_prefix'.tr(context)}${p.discountPercent.toStringAsFixed(0)}%',
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w700,
                          color: Ax.danger,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              SizedBox(height: 2.5.h),
              if (p.description.trim().isNotEmpty) ...[
                Text(
                  'shop_description_label'.tr(context),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.muted,
                    letterSpacing: 0.4,
                  ),
                ),
                SizedBox(height: 1.h),
                Text(
                  p.description,
                  style: TextStyle(
                    fontSize: 14.sp,
                    color: Ax.inkSoft,
                    height: 1.6,
                  ),
                ),
                SizedBox(height: 2.5.h),
              ],
              if (p.isSoldOut)
                Container(
                  padding: EdgeInsets.symmetric(vertical: 1.8.h),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Ax.fill,
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  child: Text(
                    'shop_sold_out_product'.tr(context),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: Ax.muted,
                    ),
                  ),
                )
              else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'shop_quantity_label'.tr(context),
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                        color: Ax.ink,
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: Ax.fill,
                        borderRadius: BorderRadius.circular(3.w),
                      ),
                      child: Row(
                        children: [
                          _qtyBtn(PhosphorIconsDuotone.minus,
                              onTap: _quantity > 1
                                  ? () => setState(() => _quantity--)
                                  : null),
                          SizedBox(
                            width: 8.w,
                            child: Text(
                              '$_quantity',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w800,
                                color: Ax.ink,
                              ),
                            ),
                          ),
                          _qtyBtn(PhosphorIconsDuotone.plus,
                              onTap: _quantity < maxQty
                                  ? () => setState(() => _quantity++)
                                  : null),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 2.5.h),
                Text(
                  'shop_delivery_address_label'.tr(context),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.muted,
                    letterSpacing: 0.4,
                  ),
                ),
                SizedBox(height: 1.h),
                TextField(
                  controller: _addressCtrl,
                  maxLines: 2,
                  minLines: 1,
                  decoration: InputDecoration(
                    hintText: 'shop_address_hint'.tr(context),
                    filled: true,
                    fillColor: Ax.fill,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.5.h),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(3.w),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  style: TextStyle(fontSize: 12.5.sp, color: Ax.ink),
                ),
                SizedBox(height: 1.8.h),
                Text(
                  'shop_phone_label'.tr(context),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.muted,
                    letterSpacing: 0.4,
                  ),
                ),
                SizedBox(height: 1.h),
                TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    hintText: '07XXXXXXXX',
                    filled: true,
                    fillColor: Ax.fill,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.5.h),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(3.w),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  style: TextStyle(fontSize: 12.5.sp, color: Ax.ink),
                ),
                SizedBox(height: 2.5.h),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _processing ? null : _buyNow,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Ax.ink,
                      padding: EdgeInsets.symmetric(vertical: 2.h),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.5.w)),
                    ),
                    child: _processing
                        ? SizedBox(
                            width: 16.sp,
                            height: 16.sp,
                            child: const CircularProgressIndicator(
                                color: Colors.white, strokeWidth: 2),
                          )
                        : Text(
                            L.t("${'shop_buy_now_prefix'.tr(context)}${(p.effectivePrice * _quantity).toStringAsFixed(2)} JD", '${'shop_buy_now_prefix'.tr(context)}${(p.effectivePrice * _quantity).toStringAsFixed(2)} د.أ'),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _qtyBtn(DuoIcon icon, {VoidCallback? onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.all(2.2.w),
        child: AppGlyph(icon,
            size: 15.sp,
            color: onTap == null
                ? Ax.faint
                : Ax.ink),
      ),
    );
  }

  Future<void> _buyNow() async {
    final deliveryAddress = _addressCtrl.text.trim();
    final deliveryPhone = _phoneCtrl.text.trim();
    if (deliveryAddress.isEmpty) {
      _showError('shop_enter_address_error'.tr(context));
      return;
    }
    if (deliveryPhone.isEmpty) {
      _showError('shop_enter_phone_error'.tr(context));
      return;
    }

    final createError = 'shop_payment_create_error'.tr(context);
    setState(() => _processing = true);
    try {
      final result = await ShopService.createPayment(
        productId: widget.product.id,
        quantity: _quantity,
        deliveryAddress: deliveryAddress,
        deliveryPhone: deliveryPhone,
      );

      if (result.clientSecret == null || result.paymentIntentId == null) {
        throw Exception(createError);
      }

      if (!mounted) return;
      await ShopService.showPaymentSheet(clientSecret: result.clientSecret!);

      if (!mounted) return;
      final orderId =
          await ShopService.verifyPayment(paymentIntentId: result.paymentIntentId!);

      if (!mounted) return;
      if (orderId != null) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('shop_payment_success'.tr(context)),
            backgroundColor: Ax.goodText,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3.w)),
          ),
        );
      } else {
        throw Exception('shop_payment_confirm_error'.tr(context));
      }
    } on StripeException catch (e) {
      _showError(e.error.localizedMessage ?? 'shop_payment_failed'.tr(context));
    } catch (e) {
      _showError(e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Ax.danger,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3.w)),
      ),
    );
  }
}
