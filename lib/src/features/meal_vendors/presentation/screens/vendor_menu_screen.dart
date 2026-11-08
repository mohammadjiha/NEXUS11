import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_design.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../data/meal_vendor_repository.dart';
import '../../data/vendor_image_service.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../widgets/vendor_image_guide.dart';
import 'vendor_menu_ai_import_screen.dart';
import 'vendor_profit_screen.dart';

part 'vendor_menu_screen/vendor_product_editor.dart';
part 'vendor_menu_screen/vendor_product_editor/pick_photo.dart';
part 'vendor_menu_screen/vendor_product_editor/edit_option.dart';
part 'vendor_menu_screen/vendor_product_editor/vendor_menu_provider.dart';

/// The kitchen's menu — what it sells, and the numbers a player will judge it
/// on.
///
/// MACROS ARE REQUIRED, NOT OPTIONAL
/// ─────────────────────────────────
/// Anyone can list food. The only reason a player would order from inside a
/// gym app rather than any delivery app is that these listings carry the
/// figures their coach wrote a plan around — so a listing without calories is
/// worth less here than it would be anywhere else.
///
/// The editor therefore refuses to save one. Not a nudge, a refusal: a menu
/// where half the items have no numbers cannot be matched against a plan at
/// all, and the feature quietly stops being different from Talabat.
///
/// PER DAY, ALWAYS
/// ───────────────
/// Macros are stored per DAY, for a single meal and a yearly subscription
/// alike. A player compares them against one daily target, and a UI that has
/// to divide a monthly plan by thirty before it can rank anything will
/// eventually divide by the wrong number.
class VendorMenuScreen extends ConsumerWidget {
  const VendorMenuScreen({super.key, required this.vendorId});

  final String vendorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menu = ref.watch(vendorMenuProvider(vendorId));
    final hasItems = menu.asData?.value.isNotEmpty ?? false;

    return Scaffold(
      // The dashboard's grey shows through, so the tab reads as the same
      // screen and not a white page dropped into it.
      backgroundColor: Colors.transparent,
      // Only once there is something on the menu. On an empty one the
      // empty state carries the button itself — two "add" buttons on one
      // blank screen is one too many.
      floatingActionButton: hasItems
          ? NxFab(
              label: L.t('Add item', 'أضف صنف'),
              onTap: () => VendorProductEditor.show(context, vendorId: vendorId),
            )
          : null,
      body: menu.when(
        loading: () => const SkeletonListPage(count: 4),
        error: (_, _) => Center(
          child: NxEmptyState(
            icon: Icons.cloud_off_rounded,
            message: L.t('Could not load the menu', 'تعذّر تحميل القائمة'),
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: SingleChildScrollView(
                child: NxEmptyState(
                  accent: true,
                  icon: Icons.restaurant_menu_rounded,
                  title: L.t('Your menu is empty', 'قائمتك فاضية'),
                  message: L.t(
                    'Players cannot order until you add something',
                    'اللاعب ما بيقدر يطلب لحد ما تضيف شي',
                  ),
                  actionLabel: L.t('Add your first dish', 'أضف أول صنف'),
                  actionIcon: Icons.add_rounded,
                  onAction: () =>
                      VendorProductEditor.show(context, vendorId: vendorId),
                ),
              ),
            ).withImportLink(context, vendorId);
          }
          final live = items.where((p) => p.isActive).length;
          return ListView(
            padding: EdgeInsets.fromLTRB(
              NxSpace.gutter,
              NxSpace.lg,
              NxSpace.gutter,
              NxSpace.xxl * 3,
            ),
            children: [
              _tools(context),
              SizedBox(height: NxSpace.md),
              if (items.any((p) => p.isDraft || p.needsReview)) ...[
                NxNotice(
                  color: NxColor.brandInk,
                  icon: Icons.pending_actions_rounded,
                  text: L.t(
                    '${items.where((p) => p.isDraft || p.needsReview).length} dishes are hidden until you confirm their calories, macros and allergens — tap each one',
                    '${items.where((p) => p.isDraft || p.needsReview).length} صنف مخفي لحد ما تأكد سعراته وماكروزه وحساسيته — اضغط على كل واحد',
                  ),
                ),
                SizedBox(height: NxSpace.md),
              ],
              NxSectionHeader(L.t('Your menu', 'قائمتك'), count: items.length),
              if (live < items.length) ...[
                SizedBox(height: NxSpace.xxs),
                Text(
                  L.t(
                    '${items.length - live} hidden from players',
                    '${items.length - live} مخفي عن اللاعبين',
                  ),
                  style: NxType.caption,
                ),
              ],
              SizedBox(height: NxSpace.sm),
              for (final (i, p) in items.indexed)
                NxEnter(
                  key: ValueKey('dish-${p.id}'),
                  index: i,
                  child: _card(context, p),
                ),
            ],
          );
        },
      ),
    );
  }

  /// Import from a photo / PDF / WhatsApp, and the profit calculator.
  Widget _tools(BuildContext context) {
    Widget tool(IconData icon, String label, Widget screen) => Expanded(
      child: NxCard(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => screen),
        ),
        padding: EdgeInsets.symmetric(vertical: NxSpace.sm, horizontal: NxSpace.sm),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: NxIconSize.md, color: NxColor.brandInk),
            SizedBox(width: NxSpace.xs),
            Flexible(
              child: Text(label, style: NxType.body.copyWith(fontWeight: NxType.strong)),
            ),
          ],
        ),
      ),
    );
    return Row(
      children: [
        tool(
          Icons.document_scanner_rounded,
          L.t('Import menu', 'استورد منيو'),
          VendorMenuAiImportScreen(vendorId: vendorId),
        ),
        SizedBox(width: NxSpace.sm),
        tool(
          Icons.calculate_rounded,
          L.t('Profit per dish', 'ربح كل وجبة'),
          VendorProfitScreen(vendorId: vendorId),
        ),
      ],
    );
  }

  /// A dish as a player would meet it: picture first, then name and price,
  /// then the numbers a coach's plan is matched against.
  Widget _card(BuildContext context, VendorProduct p) {
    final photo = p.images.isNotEmpty ? p.images.first : '';
    final thumb = 22.w;
    return NxCard(
      margin: EdgeInsets.only(bottom: NxSpace.sm),
      padding: EdgeInsets.all(NxSpace.sm),
      onTap: () =>
          VendorProductEditor.show(context, vendorId: vendorId, existing: p),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A hidden dish is dimmed where the eye lands first — its picture.
          Opacity(
            opacity: p.isActive ? 1 : 0.4,
            child: ClipRRect(
              borderRadius: NxRadius.mdAll,
              child: SizedBox.square(
                dimension: thumb,
                child: photo.isEmpty
                    ? Container(
                        color: NxColor.inset,
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.restaurant_rounded,
                          size: NxIconSize.md,
                          color: NxColor.faint,
                        ),
                      )
                    : CachedNetworkImage(
                        imageUrl: photo,
                        fit: BoxFit.cover,
                        placeholder: (_, _) =>
                            const ColoredBox(color: NxColor.inset),
                        errorWidget: (_, _, _) =>
                            const ColoredBox(color: NxColor.inset),
                      ),
              ),
            ),
          ),
          SizedBox(width: NxSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        p.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: NxType.heading,
                      ),
                    ),
                    SizedBox(width: NxSpace.xs),
                    if (p.isDraft)
                      NxChip(L.t('Draft', 'مسودة'), color: NxColor.brandInk)
                    else if (p.needsReview)
                      NxChip(L.t('Confirm recipe', 'أكّد الوصفة'), color: NxColor.bad)
                    else if (!p.isActive)
                      NxChip(L.t('Hidden', 'مخفي'), color: NxColor.muted)
                    else if (p.soldOutOn(mealVendorDayKey(DateTime.now())))
                      NxChip(L.t('Sold out today', 'خلص اليوم'), color: NxColor.bad)
                    else
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: p.price.toStringAsFixed(0),
                              style: NxType.heading.copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            TextSpan(
                              text: ' ${L.t('JD', 'د.أ')}',
                              style: NxType.caption,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                SizedBox(height: NxSpace.xxs * 0.5),
                Text(
                  [
                    p.kind.labelFor(L.isAr),
                    if (!p.isActive)
                      '${p.price.toStringAsFixed(0)} ${L.t('JD', 'د.أ')}',
                    if (p.durationDays > 1)
                      '${p.pricePerDay.toStringAsFixed(1)}/${L.t('day', 'يوم')}',
                    if (p.dailyLimit > 0)
                      L.t('${p.dailyLimit}/day', '${p.dailyLimit} باليوم'),
                  ].join('  ·  '),
                  style: NxType.caption,
                ),
                SizedBox(height: NxSpace.sm),
                // The four numbers, quiet. They used to be four saturated
                // chips — the loudest thing on the card, louder than the
                // name. A dot of each macro's colour keeps them findable.
                Wrap(
                  spacing: NxSpace.sm,
                  runSpacing: NxSpace.xxs,
                  children: [
                    _macro('${p.calories}', L.t('kcal', 'سعرة'), NxColor.kcal),
                    _macro(
                      '${p.protein.toStringAsFixed(0)}g',
                      L.t('protein', 'بروتين'),
                      NxColor.protein,
                    ),
                    _macro(
                      '${p.carbs.toStringAsFixed(0)}g',
                      L.t('carbs', 'كارب'),
                      NxColor.carbs,
                    ),
                    _macro(
                      '${p.fat.toStringAsFixed(0)}g',
                      L.t('fat', 'دهون'),
                      NxColor.fat,
                    ),
                  ],
                ),
                if (p.allergens.isNotEmpty) ...[
                  SizedBox(height: NxSpace.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: NxIconSize.xs,
                        color: NxColor.bad,
                      ),
                      SizedBox(width: NxSpace.xxs),
                      Expanded(
                        child: Text(
                          p.allergens.join(L.t(', ', '، ')),
                          style: NxType.caption.copyWith(color: NxColor.bad),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _macro(String value, String label, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 1.6.w,
        height: 1.6.w,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      SizedBox(width: NxSpace.xxs),
      Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: value,
              style: NxType.caption.copyWith(
                fontWeight: NxType.strong,
                color: NxColor.ink,
              ),
            ),
            TextSpan(text: ' $label', style: NxType.caption),
          ],
        ),
      ),
    ],
  );
}

// ── Editor ──────────────────────────────────────────────────────────────────
