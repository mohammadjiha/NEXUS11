import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../../core/providers/locale_provider.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import '../admin/presentation/screens/admin_dashboard_screen.dart'
    show adminBottomNavProvider;
import '../auth/data/auth_repository.dart';
import '../user/models/user_model.dart';
import 'admin_desktop_app.dart' show kAdminDesktopMaxWidth;
import 'desktop_finance_page.dart';
import 'desktop_notifications_page.dart';
import 'desktop_overview_page.dart';
import 'desktop_players_page.dart';
import 'desktop_settings_page.dart';

/// The desktop layout of the club admin: a fixed sidebar instead of the
/// phone's floating bottom bar, and pages built for a wide window — tables,
/// stat tiles and side panels instead of the phone's lists and bottom
/// sheets.
///
/// Sections switch through [adminBottomNavProvider], the same provider the
/// phone's bottom bar uses, so anything that jumps to a section (a stat tile,
/// a card in a phone view) moves the sidebar's selection too.
class AdminDesktopShell extends ConsumerWidget {
  const AdminDesktopShell({super.key, required this.user});

  final UserModel user;

  static const double sidebarWidth = 248;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(adminBottomNavProvider);
    final lang = ref.watch(localeProvider).languageCode;

    return Scaffold(
      backgroundColor: Hp.ground,
      body: Row(
        children: [
          SizedBox(
            width: sidebarWidth,
            child: _Sidebar(user: user, selected: index),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final height = constraints.maxHeight;
                return Stack(
                  children: [
                    // Sizer has to be measured somewhere before any phone
                    // widget builds, because they size themselves with it.
                    // Side panels measure their own frame; this invisible
                    // box covers anything else.
                    Offstage(
                      child: SizedBox(
                        width: kAdminDesktopMaxWidth,
                        height: height,
                        child: Sizer(
                          builder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                    IndexedStack(
                      key: ValueKey(lang),
                      index: index,
                      sizing: StackFit.expand,
                      children: [
                        DesktopOverviewPage(user: user),
                        DesktopPlayersPage(user: user),
                        DesktopFinancePage(user: user),
                        DesktopNotificationsPage(user: user),
                        DesktopSettingsPage(user: user),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _NavEntry {
  const _NavEntry(this.icon, this.en, this.ar);
  final DuoIcon icon;
  final String en;
  final String ar;
}

const _entries = [
  _NavEntry(PhosphorIconsDuotone.chartPieSlice, 'Overview', 'الملخص'),
  _NavEntry(PhosphorIconsDuotone.users, 'Players', 'اللاعبين'),
  _NavEntry(PhosphorIconsDuotone.wallet, 'Finance', 'المالية'),
  _NavEntry(PhosphorIconsDuotone.bell, 'Notifications', 'الإشعارات'),
  _NavEntry(
    PhosphorIconsDuotone.storefront,
    'Club & settings',
    'النادي والإعدادات',
  ),
];

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.user, required this.selected});

  final UserModel user;
  final int selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = L.isAr;
    final name = (user.firstName ?? '').trim();
    return ColoredBox(
      color: Hp.ink,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Image.asset(
                    'assets/images/nexus_logo_circle_white.png',
                    width: 40,
                    height: 40,
                    errorBuilder: (_, _, _) => const SizedBox(width: 40),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'NEXUS',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1,
                          ),
                        ),
                        Text(
                          L.t('Club Admin', 'إدارة النادي'),
                          style: const TextStyle(
                            color: Hp.onHeroMuted,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 32),
              for (var i = 0; i < _entries.length; i++)
                _NavItem(
                  icon: _entries[i].icon,
                  label: L.t(_entries[i].en, _entries[i].ar),
                  selected: i == selected,
                  onTap: () =>
                      ref.read(adminBottomNavProvider.notifier).setIndex(i),
                ),
              const Spacer(),
              if (name.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              _SideButton(
                icon: Icons.translate,
                label: isAr ? 'English' : 'العربية',
                onTap: () => ref
                    .read(localeProvider.notifier)
                    .setLocale(Locale(isAr ? 'en' : 'ar')),
              ),
              _SideButton(
                icon: Icons.logout,
                label: L.t('Sign out', 'تسجيل خروج'),
                onTap: () => _signOut(ref),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _signOut(WidgetRef ref) async {
    final repo = ref.read(authRepositoryProvider);
    try {
      await repo.signOut();
    } catch (_) {
      // The phone-only clean-up in signOut() can fail on Windows; the
      // Firebase session must end regardless.
      await repo.endSession();
    }
    ref.read(adminBottomNavProvider.notifier).setIndex(0);
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final DuoIcon icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Hp.ink : Colors.white;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          hoverColor: Colors.white.withValues(alpha: 0.08),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                AppGlyph(icon, color: color, size: 22, filled: selected),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SideButton extends StatelessWidget {
  const _SideButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, color: Hp.onHeroMuted, size: 20),
            const SizedBox(width: 12),
            Text(
              label,
              style: const TextStyle(color: Hp.onHeroMuted, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}
