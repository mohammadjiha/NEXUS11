import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/debounce.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../machines/presentation/sa_machine_types_screen.dart';
import '../../../payment/super_admin_invoices_screen.dart';
import '../oversight/sa_ai_usage_screen.dart';
import '../oversight/sa_app_settings_screen.dart';
import '../oversight/sa_audit_log_screen.dart';
import '../oversight/sa_chats_screen.dart';
import '../oversight/sa_community_screen.dart';
import '../oversight/sa_finance_screen.dart';
import '../oversight/sa_home_insights.dart';
import '../oversight/sa_shop_orders_screen.dart';
import '../screens/create_gym_screen.dart';
import '../screens/shop_products_screen.dart';
import '../screens/super_admin_consents_screen.dart';
import '../screens/super_admin_dashboard_screen.dart';
import '../screens/super_admin_device_requests_screen.dart';
import '../screens/super_admin_feedback_screen.dart';
import '../screens/super_admin_sent_messages_screen.dart';
import 'sa_add_player.dart';
import 'sa_content_screens.dart';
import 'sa_exercise_review_screen.dart';
import 'sa_gym_screen.dart';
import 'sa_kitchen_review_screen.dart';
import 'sa_kitchen_screen.dart';
import 'sa_library_submissions_screen.dart';
import 'sa_pro_requests_screen.dart';
import 'sa_support_screens.dart';
import 'sa_trial_requests_screen.dart';
import 'sa_trophy_recompute_sheet.dart';
import 'sa_ui.dart';
import 'sa_user_screen.dart';

part 'super_admin_shell/nav_bar.dart';
part 'super_admin_shell/kitchens_tab.dart';

/// The Super Admin's home inside the app — the same reach as the web panel,
/// in the player's look. Five tabs: home, gyms, people, kitchens, more.
class SuperAdminShell extends ConsumerStatefulWidget {
  const SuperAdminShell({super.key, this.linkOpen, this.linkId});

  /// From a tapped notification (`/super_admin?open=…&id=…`, see
  /// notification_links.dart): the inbox to open on top of the shell, and
  /// for support, which conversation.
  final String? linkOpen;
  final String? linkId;

  @override
  ConsumerState<SuperAdminShell> createState() => _SuperAdminShellState();
}

class _SuperAdminShellState extends ConsumerState<SuperAdminShell> {
  int _tab = 0;
  final _visited = <int>{0};

  void _go(int i) => setState(() {
    _tab = i;
    _visited.add(i);
  });

  @override
  void initState() {
    super.initState();
    _followLink();
  }

  @override
  void didUpdateWidget(covariant SuperAdminShell old) {
    super.didUpdateWidget(old);
    if (widget.linkOpen != old.linkOpen || widget.linkId != old.linkId) {
      _followLink();
    }
  }

  /// Opens the inbox a notification is about — the new suggestion, the
  /// support message, the device request — instead of leaving the super
  /// admin on the home tab to find it.
  void _followLink() {
    final id = (widget.linkId ?? '').trim();
    final Widget? page = switch (widget.linkOpen) {
      'feedback' => const SuperAdminFeedbackScreen(),
      'support' => id.isEmpty
          ? const SaSupportInboxScreen()
          : SaSupportChatScreen(ticketId: id),
      'devices' => const SuperAdminDeviceRequestsScreen(),
      'pro' => const SaProRequestsScreen(),
      'trials' => const SaTrialRequestsScreen(),
      'kitchens' => const SaKitchenReviewListScreen(),
      'library' => const SaLibrarySubmissionsScreen(),
      _ => null,
    };
    if (page == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Plain URL again, so the same kind of notification opens next time.
      GoRouter.of(context).go('/super_admin');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _push(context, page);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      _HomeTab(onGo: _go),
      const _GymsTab(),
      const _PeopleTab(),
      const _KitchensTab(),
      const _MoreTab(),
    ];
    return Scaffold(
      backgroundColor: Ax.ground,
      body: IndexedStack(
        index: _tab,
        children: [
          for (var i = 0; i < pages.length; i++)
            _visited.contains(i) ? pages[i] : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: _NavBar(index: _tab, onTap: _go),
    );
  }
}
