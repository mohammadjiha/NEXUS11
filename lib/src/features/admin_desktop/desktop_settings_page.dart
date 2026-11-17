import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/localization/app_localizations.dart';
import '../../../core/providers/locale_provider.dart';
import '../../core/design/home_palette.dart';
import '../admin/data/admin_repository.dart';
import '../admin/presentation/screens/admin_dashboard_screen.dart'
    show adminBottomNavProvider;
import '../admin/presentation/views/admin_checkin_view.dart';
import '../admin/presentation/views/admin_more_view.dart'
    show adminCoachDetailSheet, adminGymSettingsSheet, adminInviteCoachSheet;
import '../admin/presentation/views/admin_subscription_plans_view.dart';
import '../auth/data/auth_repository.dart';
import '../coach_attendance/admin_coach_attendance_screen.dart';
import '../feedback/presentation/contact_developer_screen.dart';
import '../machines/presentation/gym_machines_screen.dart';
import '../smart_workout/presentation/screens/gym_training_screen.dart';
import '../smart_workout/presentation/widgets/gym_missing_exercises_tile.dart'
    show gymMissingExercisesSheet;
import '../spotter/gym_location_picker_screen.dart';
import '../user/models/user_model.dart';
import 'desktop_panel.dart';
import 'desktop_widgets.dart';

/// «النادي والإعدادات» on the desktop — what the phone keeps under «More»:
/// the club's settings as a grid of cards, the coaches as a table, and the
/// account. Everything opens in a side panel next to the page.
class DesktopSettingsPage extends ConsumerWidget {
  const DesktopSettingsPage({super.key, required this.user});

  final UserModel user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gymId = user.gymId ?? '';
    final gym = ref.watch(gymInfoProvider(gymId)).asData?.value ?? const {};
    final gymName = (gym['name'] ?? gym['gymName'] ?? '').toString();

    void panel(Widget child, {String? title, double width = 760}) =>
        showDesktopPanel(context, child: child, title: title, width: width);

    final tiles = <_Action>[
      _Action(
        Icons.storefront_outlined,
        Hp.blueText,
        Hp.blueBg,
        L.t('Club details', 'بيانات النادي'),
        L.t('Name, city, phone, address', 'الاسم، المدينة، الرقم، العنوان'),
        () => panel(
          Consumer(builder: (_, ref, _) => adminGymSettingsSheet(ref, gymId)),
          title: L.t('Club details', 'بيانات النادي'),
          width: kDesktopPanelWidth,
        ),
      ),
      _Action(
        Icons.badge_outlined,
        Hp.orangeText,
        Hp.orangeBg,
        L.t('Subscription plans', 'خطط الاشتراك'),
        L.t('Plan names, prices and lengths', 'أسماء الخطط والأسعار والمدد'),
        () => panel(AdminSubscriptionPlansView(gymId: gymId)),
      ),
      _Action(
        Icons.how_to_reg_outlined,
        Hp.goodText,
        Hp.goodBg,
        L.t('Attendance', 'الحضور'),
        L.t('Mark players in for the day', 'تسجيل حضور اللاعبين اليومي'),
        () => panel(AdminCheckinView(gymId: gymId, adminUid: user.uid)),
      ),
      _Action(
        Icons.schedule_outlined,
        Hp.warn,
        Hp.warnBg,
        L.t('Coach hours', 'دوام الكوتشات'),
        L.t('Shifts, check-in and check-out', 'الشفتات والدخول والخروج'),
        () => panel(AdminCoachAttendanceScreen(gymId: gymId)),
      ),
      _Action(
        Icons.location_on_outlined,
        Hp.danger,
        Hp.dangerBg,
        L.t('Club location', 'موقع النادي'),
        L.t('Where the club is on the map', 'مكان النادي على الخريطة'),
        () => panel(GymLocationPickerScreen(gymId: gymId), width: 900),
      ),
      _Action(
        Icons.fitness_center,
        Hp.ink,
        Hp.fill,
        L.t('Club machines', 'أجهزة النادي'),
        L.t('Machines and their QR codes', 'الأجهزة وأكواد QR تبعتها'),
        () => panel(const GymMachinesScreen()),
      ),
      _Action(
        Icons.sports_gymnastics,
        Hp.blueText,
        Hp.blueBg,
        L.t('Club training', 'تمارين النادي'),
        L.t('Equipment and alternatives', 'المعدات والبدائل لكل تمرين'),
        () => panel(const GymTrainingScreen()),
      ),
      _Action(
        Icons.report_gmailerrorred_outlined,
        Hp.orangeText,
        Hp.orangeBg,
        L.t('Missing exercises', 'تمارين ناقصة'),
        L.t('What members could not find', 'تمارين اللاعبين ما لقوها بالنادي'),
        () => panel(
          gymMissingExercisesSheet(gymId),
          title: L.t('Missing exercises', 'تمارين ناقصة'),
          width: kDesktopPanelWidth,
        ),
      ),
    ];

    return DesktopPage(
      title: L.t('Club & settings', 'النادي والإعدادات'),
      subtitle: gymName.isEmpty ? null : gymName,
      children: [
        _sectionTitle(L.t('Club', 'النادي')),
        StatGrid(children: [for (final t in tiles) _ActionCard(t)]),
        const SizedBox(height: 28),
        _CoachesCard(gymId: gymId),
        const SizedBox(height: 28),
        _sectionTitle(L.t('Account', 'الحساب')),
        _AccountCard(onContact: () => panel(const ContactDeveloperScreen())),
      ],
    );
  }

  Widget _sectionTitle(String s) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      s,
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w800,
        color: Hp.ink,
      ),
    ),
  );
}

class _Action {
  const _Action(this.icon, this.fg, this.bg, this.title, this.sub, this.onTap);
  final IconData icon;
  final Color fg;
  final Color bg;
  final String title;
  final String sub;
  final VoidCallback onTap;
}

class _ActionCard extends StatelessWidget {
  const _ActionCard(this.a);
  final _Action a;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Hp.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: a.onTap,
        child: Container(
          height: 92,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Hp.line),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: a.bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(a.icon, color: a.fg, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      a.sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: Hp.muted),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Hp.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The club's coaches: how many players each one has and what those players
/// still owe. A row opens the coach (info, players, edit) in a side panel.
class _CoachesCard extends ConsumerWidget {
  const _CoachesCard({required this.gymId});
  final String gymId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coachesAsync = ref.watch(adminCoachesProvider(gymId));
    final players =
        ref.watch(adminPlayersProvider(gymId)).asData?.value ??
        const <UserModel>[];

    return DesktopCard(
      title: L.t('Coaches', 'الكوتشات'),
      trailing: FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: Hp.ink),
        onPressed: () => showDesktopPanel(
          context,
          title: L.t('Invite a coach', 'دعوة كوتش'),
          child: Consumer(
            builder: (_, ref, _) => adminInviteCoachSheet(ref, gymId),
          ),
        ),
        icon: const Icon(Icons.person_add_alt_1, size: 18),
        label: Text(L.t('Invite coach', 'دعوة كوتش')),
      ),
      child: coachesAsync.when(
        loading: () => const LoadingBox(),
        error: (e, _) => ErrorBox(e),
        data: (coaches) {
          final rows = [...coaches]
            ..sort((a, b) => playerName(a).compareTo(playerName(b)));
          return DesktopTable(
            columns: [
              (L.t('Coach', 'الكوتش'), 4),
              (L.t('Phone', 'الهاتف'), 3),
              (L.t('Players', 'اللاعبين'), 2),
              (L.t('Players owe', 'ذمم لاعبينه'), 2),
              (L.t('Status', 'الحالة'), 2),
            ],
            emptyText: L.t(
              'No coaches yet. Invite one.',
              'ما في كوتشات لسا. ابعت دعوة.',
            ),
            rows: [
              for (final c in rows)
                () {
                  final mine = players.where(
                    (p) => p.assignedCoachUid == c.uid,
                  );
                  final owed = mine.fold<double>(
                    0,
                    (a, p) =>
                        a +
                        ((p.amountRemaining ?? 0) > 0 ? p.amountRemaining! : 0),
                  );
                  return [
                    cellText(playerName(c), bold: true),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: cellText(c.phone ?? '—'),
                    ),
                    cellText('${mine.length}'),
                    cellText(
                      owed > 0 ? money(owed) : '—',
                      color: owed > 0 ? Hp.danger : Hp.muted,
                    ),
                    StatusChip(
                      c.isActive ? PlayerStatus.active : PlayerStatus.suspended,
                    ),
                  ];
                }(),
            ],
            onRowTap: (i) => showDesktopPanel(
              context,
              title: playerName(rows[i]),
              child: Consumer(
                builder: (_, ref, _) => adminCoachDetailSheet(
                  ref,
                  rows[i],
                  ref.read(adminPlayersProvider(gymId)).asData?.value ??
                      const [],
                  gymId,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AccountCard extends ConsumerWidget {
  const _AccountCard({required this.onContact});
  final VoidCallback onContact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider).languageCode;

    Widget row(
      IconData icon,
      String title,
      VoidCallback? onTap, {
      Widget? trailing,
      Color color = Hp.ink,
    }) => InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
            trailing ??
                (onTap == null
                    ? const SizedBox.shrink()
                    : const Icon(Icons.chevron_right, color: Hp.muted)),
          ],
        ),
      ),
    );

    return DesktopCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Column(
        children: [
          row(
            Icons.translate,
            L.t('Language', 'اللغة'),
            null,
            trailing: SegmentedButton<String>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                selectedBackgroundColor: Hp.ink,
                selectedForegroundColor: Colors.white,
              ),
              segments: const [
                ButtonSegment(value: 'ar', label: Text('العربية')),
                ButtonSegment(value: 'en', label: Text('English')),
              ],
              selected: {lang},
              onSelectionChanged: (s) =>
                  ref.read(localeProvider.notifier).setLocale(Locale(s.first)),
            ),
          ),
          const Divider(height: 1, color: Hp.line),
          row(
            Icons.support_agent,
            L.t('Contact the developer', 'تواصل مع المطوّر'),
            onContact,
          ),
          const Divider(height: 1, color: Hp.line),
          row(
            Icons.privacy_tip_outlined,
            L.t('Privacy policy', 'سياسة الخصوصية'),
            () => launchUrl(Uri.parse('https://nexusjo.fit/privacy')),
            trailing: const Icon(Icons.open_in_new, color: Hp.muted, size: 18),
          ),
          const Divider(height: 1, color: Hp.line),
          row(
            Icons.description_outlined,
            L.t('Terms of use', 'شروط الاستخدام'),
            () => launchUrl(Uri.parse('https://nexusjo.fit/terms')),
            trailing: const Icon(Icons.open_in_new, color: Hp.muted, size: 18),
          ),
          const Divider(height: 1, color: Hp.line),
          row(
            Icons.logout,
            L.t('Sign out', 'تسجيل خروج'),
            () => _signOut(ref),
            color: Hp.danger,
            trailing: const SizedBox.shrink(),
          ),
        ],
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
