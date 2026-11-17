import 'dart:math';
import 'dart:ui' as ui show TextDirection;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/features/payment/commission_history_screen.dart';
import 'package:nexus/src/features/payment/commission_payment_dialog.dart';
import 'package:nexus/src/features/payment/commission_service.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/side_panel_scope.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../core/widgets/whatsapp_dues_button.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coach/data/coach_repository.dart';
import '../../../coach/presentation/screens/coach_player_detail_screen.dart'
    show RenewSubscriptionSheet;
import '../../../coach/presentation/screens/members_management_screen.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../profile/data/body_data.dart';
import '../../../profile/presentation/widgets/body_data_status.dart';
import '../../../user/data/user_repository.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';
import '../screens/archived_players_screen.dart';
import '../screens/import_players_screen.dart';

part 'admin_players/add_player_sheet.dart';
part 'admin_players/admin_payment_history_section.dart';
part 'admin_players/credentials_dialog.dart';
part 'admin_players/player_detail_sheet.dart';
part 'admin_players/update_subscription_sheet.dart';
part 'admin_players/player_detail_sheet/freeze_dialog.dart';
part 'admin_players/player_detail_sheet/reset_player_password.dart';
part 'admin_players/player_detail_sheet/player_detail_sheet.dart';
part 'admin_players_view/cap.dart';
part 'admin_players_view/performance_tab.dart';
part 'admin_players_view/assign_coach_dialog.dart';
part 'admin_players_view/admin_player_filter_provider.dart';
part 'admin_players/add_player_sheet/generate_password.dart';
part 'admin_players/add_player_sheet/coach_picker.dart';
part 'admin_players/add_player_sheet/add_player_sheet.dart';

class AdminPlayersView extends ConsumerStatefulWidget {
  const AdminPlayersView({super.key});

  @override
  ConsumerState<AdminPlayersView> createState() => _AdminPlayersViewState();
}

class _AdminPlayersViewState extends ConsumerState<AdminPlayersView> {
  bool _searchOpen = false;

  String _searchQuery = '';

  // ── Lists grow five at a time ────────────────────────────────────────────
  //
  // Every list here starts with five rows and adds five more as you scroll
  // near its end (or with «عرض 5 كمان» under it). The counts in titles and
  // chips still count everyone. A new filter or search starts again at five.
  static const _step = 5;

  final Map<String, int> _shown = {};

  final Map<String, int> _totals = {};

  String _pageKey = '';

  bool _growing = false;

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = user?.gymId ?? '';

    final playersAsync = ref.watch(adminPlayersProvider(gymId));
    final players = playersAsync.asData?.value ?? [];

    final filter = ref.watch(adminPlayerFilterProvider);
    final tabIndex = ref.watch(adminPlayerTabProvider);

    // A new filter, search or tab starts every list again at five.
    final pageKey = '$filter|$_searchQuery|$tabIndex';
    if (pageKey != _pageKey) {
      _pageKey = pageKey;
      _shown.clear();
    }

    var filtered = _applyFilter(players, filter);
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      filtered = filtered.where((p) {
        final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.toLowerCase();
        final email = p.email.toLowerCase();
        return name.contains(q) || email.contains(q);
      }).toList();
    }

    return ColoredBox(
      color: Hp.ground,
      child: Column(
        children: [
          _buildTopbar(context, ref, players.length, gymId),
          SizedBox(height: 1.2.h),
          if (_searchOpen) _buildSearchBar(),
          _buildFilterRow(ref, filter, players),
          _buildTabs(ref, tabIndex),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async =>
                  ref.invalidate(adminPlayersProvider(gymId)),
              color: Hp.orange,
              backgroundColor: Colors.white,
              child: _buildTabContent(context, ref, tabIndex, filtered, gymId),
            ),
          ),
        ],
      ),
    );
  }

  // ── Helpers ──────────────────────────────────────────────────────────────────

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}

/// Opens the phone app's player sheet (details, subscription, payments,
/// freeze, password…) for [player]. Public so the desktop admin program's
/// players table can open exactly the same sheet as the phone.
void showAdminPlayerDetailSheet(
  BuildContext context,
  WidgetRef ref,
  UserModel player,
  String gymId,
) {
  showModalBottomSheet<void>(
    useSafeArea: true,
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _PlayerDetailSheet(
      player: player,
      gymId: gymId,
      adminRepo: ref.read(adminRepositoryProvider),
      onRefresh: () => ref.invalidate(adminPlayersProvider(gymId)),
    ),
  );
}

/// The player sheet itself, for hosts that present it their own way (the
/// desktop admin program shows it in a side panel).
Widget adminPlayerDetailSheet(WidgetRef ref, UserModel player, String gymId) =>
    _PlayerDetailSheet(
      player: player,
      gymId: gymId,
      adminRepo: ref.read(adminRepositoryProvider),
      onRefresh: () => ref.invalidate(adminPlayersProvider(gymId)),
    );

/// The add-player form itself, for hosts that present it their own way.
Widget addPlayerSheetForGym({required String gymId, VoidCallback? onAdded}) =>
    _AddPlayerSheet(gymId: gymId, onAdded: onAdded ?? () {});
