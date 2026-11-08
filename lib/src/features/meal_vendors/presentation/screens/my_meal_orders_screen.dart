import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../data/meal_vendor_repository.dart';
import '../../domain/models/meal_vendor_models.dart';
import 'vendor_storefront_screen.dart' show vendorMenuProvider;

part 'my_meal_orders_screen/order_card.dart';
part 'my_meal_orders_screen/rate_block_state.dart';

/// Everything this player has ordered, and the one screen where they answer
/// for it.
///
/// WHY THIS SCREEN HAD TO EXIST BEFORE THE REST OF THE FEATURE COULD
/// ─────────────────────────────────────────────────────────────────
/// Until now a player placed an order and it vanished. There was no list, no
/// status, and no cancel button — even though firestore.rules had allowed a
/// cancel from the start and MealOrderStatus.playerCanCancel existed to
/// describe when. Half the order lifecycle was implemented on the kitchen's
/// side and had no counterpart anywhere.
///
/// The delivery hand-off is what forced the issue: a notification that asks
/// "did your order arrive?" has to open something, and the answer has to be
/// two buttons the player can actually press.
class MyMealOrdersScreen extends ConsumerWidget {
  const MyMealOrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(myMealOrdersProvider);

    return Scaffold(
      backgroundColor: Hp.fill,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        title: Text(
          L.t('My orders', 'طلباتي'),
          style: TextStyle(
            fontSize: 18.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
            letterSpacing: -0.4,
          ),
        ),
      ),
      body: orders.when(
        loading: () => const SkeletonListPage(count: 4),
        error: (_, _) => _empty(
          Icons.error_outline_rounded,
          L.t('Could not load your orders', 'تعذّر تحميل طلباتك'),
        ),
        data: (list) {
          if (list.isEmpty) {
            return _empty(
              Icons.receipt_long_rounded,
              L.t('You have not ordered anything yet', 'ما طلبت شي لحد الآن'),
            );
          }
          return ListView.builder(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 6.h),
            itemCount: list.length,
            itemBuilder: (_, i) => _OrderCard(order: list[i]),
          );
        },
      ),
    );
  }

  Widget _empty(IconData icon, String text) => Center(
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 10.w),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 34.sp, color: Hp.muted),
          SizedBox(height: 2.h),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              color: Hp.muted,
            ),
          ),
        ],
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
