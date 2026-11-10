import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../providers/meal_favorites_provider.dart';
import '../widgets/meal_cart.dart';
import '../widgets/vendor_avatar.dart';

part 'meal_detail_screen/chosen.dart';
part 'meal_detail_screen/note_field.dart';

/// Everything known about one listing, and who is cooking it.
///
/// WHY A SCREEN AND NOT A BIGGER CARD
/// ──────────────────────────────────
/// The market card carries four facts — name, price, calories, protein — and
/// that is deliberate: a list where every row is a paragraph is a list nobody
/// scans. But a person about to hand their home address to a company they
/// have never heard of needs more than four facts, and the model already
/// holds them: full macros, how many days and meals the price covers, the
/// ingredients, what a person allergic to nuts needs to know, and on the
/// kitchen's side a logo, a description, the areas it delivers to and a
/// phone number.
///
/// None of it was reachable before this screen. It was written, stored, and
/// shown to nobody.
///
/// WHY THE KITCHEN GETS ITS OWN BLOCK
/// ──────────────────────────────────
/// The order sheet already tells the player their name, phone and address
/// will reach the kitchen. That disclosure is worth little while the kitchen
/// is a name in grey text — "who are they" is the question it raises. So the
/// kitchen appears here as an identity: logo, description, delivery areas,
/// minimum order, and a number the player can call BEFORE ordering rather
/// than only after something goes wrong.
class MealDetailScreen extends ConsumerStatefulWidget {
  const MealDetailScreen({
    super.key,
    required this.product,
    required this.vendor,
    required this.targetCalories,
    required this.onOrder,
  });

  final VendorProduct product;
  final MealVendor vendor;

  /// The player's daily target, or 0 when no coach plan exists. Passed in
  /// rather than read here: the caller already watched it to sort the list,
  /// and a second listener would show a different number for a frame.
  final int targetCalories;

  /// Opening the order sheet is the caller's job — it lives with the market
  /// screen and carries its commission maths. This screen decides WHEN, and
  /// hands over WHAT: the extras the player ticked and the note they wrote,
  /// which are choices made here and nowhere else.
  final void Function(List<ProductOption> options, String note) onOrder;

  @override
  ConsumerState<MealDetailScreen> createState() => _MealDetailScreenState();
}

class _MealDetailScreenState extends ConsumerState<MealDetailScreen> {
  final _note = TextEditingController();

  final _picked = <String>{};

  VendorProduct get product => widget.product;

  MealVendor get vendor => widget.vendor;

  int get targetCalories => widget.targetCalories;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Hp.ground,
      body: CustomScrollView(
        slivers: [
          _appBar(context),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 14.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _titleAndPrice(),
                  SizedBox(height: 1.8.h),
                  _matchLine(),
                  SizedBox(height: 2.h),
                  _card(_macros()),
                  SizedBox(height: 1.6.h),
                  _card(_whatYouGet()),
                  if (product.description.trim().isNotEmpty ||
                      product.ingredients.trim().isNotEmpty) ...[
                    SizedBox(height: 1.6.h),
                    _card(_about()),
                  ],
                  if (product.allergens.isNotEmpty) ...[
                    SizedBox(height: 1.6.h),
                    _allergens(),
                  ],
                  if (product.options.isNotEmpty) ...[
                    SizedBox(height: 1.6.h),
                    _card(_options()),
                  ],
                  SizedBox(height: 1.6.h),
                  _card(_noteField()),
                  SizedBox(height: 1.6.h),
                  _card(_kitchen(context)),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _orderBar(context),
    );
  }

  /// Trims a trailing .0 — "4 JD" rather than "4.0 JD", and "4.5" kept.
  static String _money(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
