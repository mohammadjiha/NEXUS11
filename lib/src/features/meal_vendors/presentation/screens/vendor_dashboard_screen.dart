import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_design.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../user/data/user_repository.dart';
import '../../data/meal_vendor_repository.dart';
import '../../data/vendor_image_service.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../widgets/vendor_avatar.dart';
import '../widgets/vendor_finance.dart';
import '../widgets/vendor_image_guide.dart';
import '../widgets/vendor_settings_sheet.dart';
import 'vendor_menu_screen.dart';
import 'vendor_offers_screen.dart';
import 'vendor_prep_screen.dart';
import 'vendor_setup_wizard.dart';

part 'vendor_dashboard_screen/pick_image.dart';
part 'vendor_dashboard_screen/order_card.dart';
part 'vendor_dashboard_screen/my_vendor_id_provider.dart';

/// What a meal kitchen sees when it opens NEXUS.
///
/// WHY THIS IS A SCREEN IN THE APP AND NOT A WEB PAGE
/// ──────────────────────────────────────────────────
/// A web page was the obvious build — no install, works on the kitchen's
/// laptop. It was rejected on request, and the request is defensible: orders
/// arrive while nobody is watching a browser tab. An account inside the app
/// gets push notifications on the phone in someone's apron, which is the only
/// way a lunch order placed at 11:40 gets cooked by 12:30.
///
/// WHAT THIS SCREEN DELIBERATELY CANNOT DO
/// ───────────────────────────────────────
/// It reads `mealOrders` filtered to this vendor and nothing else. It never
/// touches `users` or `gyms`, and the Firestore rules refuse it if it tries.
/// The order carries the four things a kitchen needs — name, phone, address,
/// note — copied into the document, so there is nothing to look up and no
/// door to leave ajar.
///
/// DESIGN SYSTEM PILOT
/// ───────────────────
/// The first screen built only from core/design (tokens + components). No
/// font size, radius, colour, shadow or duration is typed in this file; if
/// one is needed it goes into nexus_tokens.dart with a name. Handlers,
/// providers and order content are unchanged from the previous version.
class VendorDashboardScreen extends ConsumerStatefulWidget {
  const VendorDashboardScreen({super.key});

  @override
  ConsumerState<VendorDashboardScreen> createState() =>
      _VendorDashboardScreenState();
}

class _VendorDashboardScreenState extends ConsumerState<VendorDashboardScreen> {
  /// Which statuses the list is showing. Null = the ones that need a human —
  /// a kitchen opening this at 07:00 wants today's work, not an archive.
  _Filter? _filter;

  /// 0 = orders, 1 = menu, 2 = money.
  int _tab = 0;

  bool _logoUploading = false;

  bool _coverUploading = false;

  @override
  Widget build(BuildContext context) {
    final vid = ref.watch(_myVendorIdProvider);
    // A kitchen still in its activation journey (pending_setup,
    // pending_review, rejected) gets the setup wizard instead of the orders
    // board — whole screen, no bottom bar. Kitchens made before the flow have
    // status '' and go straight to the board, as before.
    final id = vid.asData?.value;
    final setup = (id == null || id.isEmpty)
        ? null
        : ref.watch(_vendorProvider(id)).asData?.value;
    if (setup != null &&
        const {'pending_setup', 'pending_review', 'rejected'}
            .contains(setup.status)) {
      return VendorSetupWizard(vendor: setup);
    }
    return Scaffold(
      backgroundColor: NxColor.ground,
      bottomNavigationBar: _bottomNav(),
      body: vid.when(
        loading: () =>
            const SafeArea(child: SkeletonListPage(count: 4)),
        error: (_, _) => SafeArea(
          child: _problem(
            L.t('Could not load your kitchen', 'تعذّر تحميل مطبخك'),
          ),
        ),
        data: (vendorId) {
          if (vendorId == null || vendorId.isEmpty) {
            // Reachable: an account carrying role `vendor` but no vendorId
            // yet, between the super admin creating it and linking it.
            return SafeArea(
              child: _problem(
                L.t(
                  'This account is not linked to a kitchen yet',
                  'هذا الحساب لسا مش مربوط بمطبخ',
                ),
              ),
            );
          }
          // White status-bar icons over the dark pass.
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light,
            child: Column(
              children: [
                _pass(vendorId),
                // Orders first and default. A kitchen opens this because
                // something needs cooking; the menu is edited once a week.
                Expanded(
                  child: AnimatedSwitcher(
                    duration: NxMotion.base,
                    child: switch (_tab) {
                      0 => KeyedSubtree(
                          key: const ValueKey('orders'),
                          child: _orders(vendorId),
                        ),
                      1 => KeyedSubtree(
                          key: const ValueKey('menu'),
                          child: VendorMenuScreen(vendorId: vendorId),
                        ),
                      _ => KeyedSubtree(
                          key: const ValueKey('finance'),
                          child: VendorFinanceView(vendorId: vendorId),
                        ),
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ── The pass ────────────────────────────────────────────────────────────
  //
  // In a restaurant the pass is the counter between the kitchen and the
  // floor, where tickets hang and the chef calls them. This panel is that:
  // who you are, whether players can see you, and three live numbers — big
  // and white on a warm orange gradient, read in a glance by someone whose
  // hands are busy.
  //
  // It replaces three white cards each carrying an orange icon in a pale
  // circle. Those said "new / active / done" three times over (icon, colour,
  // word) and made every number the same size as its label. Here the numbers
  // are the biggest type in the app and the labels are small. The chosen
  // filter lifts into a white card; a waiting order gets a butter-yellow
  // pulse — the one colour that still shows on orange.

  static String _d(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}

// ── Data ────────────────────────────────────────────────────────────────────
