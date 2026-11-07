import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:nexus/core/localization/app_localizations.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/debounce.dart';
import '../../../shop/data/shop_product_model.dart';
import '../../../shop/data/shop_service.dart';
import '../../data/super_admin_repository.dart';
import '../shell/sa_ui.dart';
import '../shell/sa_user_screen.dart';
import 'sa_data_views.dart';

/// NEXUS shop orders — every buyer, every state — with the super admin's
/// actions (the same Cloud Functions the shop already uses: they restock and
/// refund through Stripe where needed).
class SaShopOrdersScreen extends StatefulWidget {
  const SaShopOrdersScreen({super.key});

  @override
  State<SaShopOrdersScreen> createState() => _SaShopOrdersScreenState();
}

class _SaShopOrdersScreenState extends State<SaShopOrdersScreen> {
  String _status = 'open';
  String _q = '';

  late final _query = saRead(context, superAdminRepositoryProvider)
      .browse('shopOrders', orderBy: 'createdAt');

  bool _keep(Map<String, dynamic> d) {
    final s = '${d['status'] ?? ''}';
    final ok = switch (_status) {
      'open' => s == 'pending_delivery' || s == 'preparing',
      'cancelReq' => d['cancelRequested'] == true && s != 'cancelled',
      'delivered' => s == 'delivered',
      'cancelled' => s == 'cancelled',
      _ => true,
    };
    if (!ok) return false;
    final q = _q.trim().toLowerCase();
    if (q.isEmpty) return true;
    return '${d['buyerName'] ?? ''} ${d['productName'] ?? ''} ${d['deliveryPhone'] ?? ''}'
        .toLowerCase()
        .contains(q);
  }

  String _statusText(ShopOrder o) => switch (o.status) {
        'pending_delivery' => L.t('New', 'جديد'),
        'preparing' => L.t('Preparing', 'عم يتحضّر'),
        'delivered' => L.t('Delivered', 'وصل'),
        'cancelled' => o.refunded
            ? L.t('Cancelled and refunded', 'ملغي ومسترجع')
            : (o.refundFailed ? L.t('Cancelled — refund failed', 'ملغي — الاسترجاع فشل') : L.t('Cancelled', 'ملغي')),
        _ => o.status,
      };

  @override
  Widget build(BuildContext context) {
    return SaPage(
      title: L.t('NEXUS shop orders', 'طلبات متجر NEXUS'),
      heroChild: SaSearchField(
        hint: L.t('Search by buyer, product or number', 'ابحث بالمشتري أو المنتج أو الرقم'),
        onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
      ),
      body: SaLiveList(
        query: _query,
        orderedByQuery: true,
        limit: 500,
        filter: _keep,
        header: SaChips(
          value: _status,
          onChanged: (v) => setState(() => _status = v),
          options: {
            'open': L.t('Open', 'مفتوحة'),
            'cancelReq': L.t('Cancel request', 'طلب إلغاء'),
            'delivered': L.t('Delivered', 'وصلت'),
            'cancelled': L.t('Cancelled', 'ملغية'),
            'all': L.t('All', 'الكل'),
          },
        ),
        tile: (context, doc) {
          final o = ShopOrder.fromMap(doc.id, doc.data() ?? const {});
          return SaTile(
            icon: Icons.shopping_bag_rounded,
            color: o.isCancelled
                ? Ax.muted
                : o.cancelRequested
                    ? Ax.danger
                    : o.isDelivered
                        ? Ax.goodText
                        : Ax.orangeText,
            title: L.t('${o.productName} × ${o.quantity} · ${saMoney(o.totalAmount)} JD', '${o.productName} × ${o.quantity} · ${saMoney(o.totalAmount)} د.أ'),
            subtitle: [
              o.buyerName,
              _statusText(o),
              if (o.cancelRequested && !o.isCancelled) L.t('Wants to cancel', 'بدّه يلغي'),
              if (o.stockIssue) L.t('Stock issue', 'مشكلة مخزون'),
              saWhen(o.createdAt),
            ].join(' · '),
            onTap: () => _sheet(context, doc.reference, o),
          );
        },
      ),
    );
  }

  void _sheet(BuildContext context, DocumentReference<Map<String, dynamic>> ref,
      ShopOrder o) {
    Future<void> act(String label, Future<void> Function() f) async {
      Navigator.of(context).pop();
      await saRun(context, () async {
        await f();
        unawaited(SaAudit.log(
          action: 'shop.order',
          targetType: 'shopOrder',
          targetId: o.id,
          targetLabel: '${o.buyerName} · ${o.productName}',
          details: {'action': label},
        ));
      });
    }

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(
            title: Text('${o.productName} × ${o.quantity}'),
            subtitle: Text(
                '${o.buyerName} · ${o.deliveryPhone}\n${o.deliveryAddress}'),
          ),
          if (o.status == 'pending_delivery')
            ListTile(
              leading: const Icon(Icons.inventory_2_rounded),
              title: Text(L.t('Preparing', 'عم يتحضّر')),
              onTap: () => act('preparing', () => ShopService.markPreparing(o.id)),
            ),
          if (!o.isDelivered && !o.isCancelled)
            ListTile(
              leading: const Icon(Icons.check_circle_rounded, color: Ax.goodText),
              title: Text(L.t('Delivered', 'وصل')),
              onTap: () => act('delivered', () => ShopService.markDelivered(o.id)),
            ),
          if (o.cancelRequested && !o.isCancelled) ...[
            ListTile(
              leading: const Icon(Icons.undo_rounded, color: Ax.danger),
              title: Text(L.t('Approve the cancellation (and refund)', 'وافق على الإلغاء (واسترجع المبلغ)')),
              onTap: () => act('cancel-approve',
                  () => ShopService.respondToCancellation(o.id, true)),
            ),
            ListTile(
              leading: const Icon(Icons.block_rounded),
              title: Text(L.t('Reject the cancellation', 'ارفض الإلغاء')),
              onTap: () => act('cancel-reject',
                  () => ShopService.respondToCancellation(o.id, false)),
            ),
          ] else if (!o.isCancelled && !o.isDelivered)
            ListTile(
              leading: const Icon(Icons.cancel_rounded, color: Ax.danger),
              title: Text(L.t('Cancel and refund', 'إلغاء واسترجاع')),
              onTap: () => act('cancel', () => ShopService.cancelOrder(o.id)),
            ),
          ListTile(
            leading: const Icon(Icons.person_rounded),
            title: Text(L.t("Buyer's page", 'صفحة المشتري')),
            onTap: () {
              Navigator.pop(ctx);
              saPush(context, SaUserScreen(uid: o.uid));
            },
          ),
          ListTile(
            leading: const Icon(Icons.data_object_rounded),
            title: Text(L.t('All order details', 'كل تفاصيل الطلب')),
            onTap: () {
              Navigator.pop(ctx);
              saPush(context, SaDocScreen(title: L.t('Shop order', 'طلب متجر'), ref: ref));
            },
          ),
        ]),
      ),
    );
  }
}
