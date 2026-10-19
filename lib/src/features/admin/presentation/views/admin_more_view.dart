import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../core/widgets/spinning_dumbbell.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';
import '../../../device_lock/device_requests_screen.dart';
import 'admin_checkin_view.dart';
import 'admin_subscription_plans_view.dart';
import '../../../machines/presentation/gym_machines_screen.dart';
import '../../../smart_workout/presentation/screens/gym_training_screen.dart';
import '../../../smart_workout/presentation/widgets/gym_missing_exercises_tile.dart';
import '../../../spotter/spotter_widgets.dart';
import '../../../../core/design/nexus_athletic.dart';

// ─── Admin More / Coaches View ────────────────────────────────────────────────

class AdminMoreView extends ConsumerWidget {
  const AdminMoreView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = user?.gymId ?? '';
    final adminUid = user?.uid ?? '';

    final coachesAsync = ref.watch(adminCoachesProvider(gymId));
    final playersAsync = ref.watch(adminPlayersProvider(gymId));
    final allPlayers = playersAsync.asData?.value ?? [];

    return SafeArea(
      child: Column(
        children: [
          _buildTopbar(context, ref, gymId),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(adminCoachesProvider(gymId));
                ref.invalidate(adminPlayersProvider(gymId));
              },
              color: Ax.orange,
              backgroundColor: Colors.white,
              child: ListView(
                padding: EdgeInsets.only(bottom: 12.h),
                children: [
                  _buildSettingsCard(context, ref, gymId, adminUid),
                  if (gymId.isNotEmpty)
                    Container(
                      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4.w),
                      ),
                      child: GymLocationTile(gymId: gymId),
                    ),
                  // Exercises members reported as not on the gym floor.
                  if (gymId.isNotEmpty)
                    Container(
                      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4.w),
                      ),
                      child: GymMissingExercisesTile(gymId: gymId),
                    ),
                  // The gym's equipment, and alternatives per exercise.
                  if (gymId.isNotEmpty)
                    Container(
                      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4.w),
                      ),
                      child: const GymTrainingTile(),
                    ),
                  // NEXUS Scan: the gym's actual machines and their QR codes.
                  if (gymId.isNotEmpty)
                    Container(
                      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4.w),
                      ),
                      child: const GymMachinesTile(),
                    ),
                  SizedBox(height: 1.h),
                  _buildCoachesSection(
                    context,
                    ref,
                    coachesAsync,
                    allPlayers,
                    gymId,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Top bar ───────────────────────────────────────────────────────────────

  Widget _buildTopbar(BuildContext context, WidgetRef ref, String gymId) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                L.t('Coaches & Settings', 'المدربون والإعدادات'),
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: Ax.ink,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
          GestureDetector(
            onTap: () => _showInviteCoachSheet(context, ref, gymId),
            child: Container(
              width: 9.w,
              height: 9.w,
              decoration: BoxDecoration(
                color: Ax.orange.withValues(alpha: 0.15),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Ax.orange.withValues(alpha: 0.4),
                ),
              ),
              child: Icon(
                Icons.person_add_rounded,
                color: Ax.orangeText,
                size: 14.sp,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Settings card ─────────────────────────────────────────────────────────

  Widget _buildSettingsCard(
    BuildContext context,
    WidgetRef ref,
    String gymId,
    String adminUid,
  ) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: Ax.line,
          width: 0.5,
        ),
        borderRadius: BorderRadius.circular(4.5.w),
      ),
      child: Column(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _showGymSettingsSheet(context, ref, gymId),
            child: _buildSettingsRow(
              Icons.settings_rounded,
              L.t('Gym Settings', 'إعدادات النادي'),
              L.t('Manage business details', 'إدارة بيانات النادي'),
              color: Ax.blue,
            ),
          ),
          Divider(color: Ax.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AdminSubscriptionPlansView(gymId: gymId),
              ),
            ),
            child: _buildSettingsRow(
              Icons.card_membership_rounded,
              L.t('Subscription Plans', 'خطط الاشتراك'),
              L.t(
                'Manage plan names, prices & durations',
                'إدارة أسماء الخطط والأسعار والمدد',
              ),
              color: Ax.orange,
            ),
          ),
          Divider(color: Ax.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    AdminCheckinView(gymId: gymId, adminUid: adminUid),
              ),
            ),
            child: _buildSettingsRow(
              Icons.how_to_reg_rounded,
              L.t('Attendance / Check-in', 'الحضور / تسجيل الدخول'),
              L.t('Mark daily player attendance', 'تسجيل حضور اللاعبين اليومي'),
              color: Ax.good,
            ),
          ),
          Divider(color: Ax.line, height: 3.h),
          // Players asking to use their account on a new phone.
          if (gymId.isNotEmpty) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => DeviceRequestsScreen(gymId: gymId),
                ),
              ),
              child: _buildSettingsRow(
                Icons.phonelink_lock_rounded,
                L.t('Phone change requests', 'طلبات تغيير الجهاز'),
                () {
                  final n = ref.watch(deviceRequestCountProvider(gymId));
                  return n == 0
                      ? L.t('Players asking to use a new phone',
                          'لاعبين بدّهم يستعملوا حسابهم على جهاز جديد')
                      : L.t('$n waiting', '$n بانتظار قرارك');
                }(),
                color: Ax.warn,
              ),
            ),
            Divider(color: Ax.line, height: 3.h),
          ],
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _showLanguageSheet(context, ref),
            child: _buildSettingsRow(
              Icons.language_rounded,
              ref.watch(localeProvider).languageCode == 'ar'
                  ? 'اللغة'
                  : 'Language',
              ref.watch(localeProvider).languageCode == 'ar'
                  ? 'العربية'
                  : 'English',
              color: const Color(0xFFAF7AFF),
            ),
          ),
          Divider(color: Ax.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => context.push('/contact_developer'),
            child: _buildSettingsRow(
              Icons.support_agent_rounded,
              L.t('Contact the Developer', 'تواصل مع المطوّر'),
              L.t('Questions, ideas or a problem', 'استفسار، فكرة، أو مشكلة'),
              color: Ax.blue,
            ),
          ),
          Divider(color: Ax.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => launchUrl(Uri.parse('https://nexusjo.fit/privacy'),
                mode: LaunchMode.inAppBrowserView),
            child: _buildSettingsRow(
              Icons.privacy_tip_rounded,
              L.t('Privacy Policy', 'سياسة الخصوصية'),
              L.t('How we handle your data', 'كيف نتعامل مع بياناتك'),
              color: Ax.good,
            ),
          ),
          Divider(color: Ax.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => launchUrl(Uri.parse('https://nexusjo.fit/terms'),
                mode: LaunchMode.inAppBrowserView),
            child: _buildSettingsRow(
              Icons.description_rounded,
              L.t('Terms of Use', 'شروط الاستخدام'),
              L.t('Rules for using the app', 'قواعد استخدام التطبيق'),
              color: const Color(0xFF5B3FBF),
            ),
          ),
          Divider(color: Ax.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _signOutWithLoader(context, ref),
            child: SizedBox(
              width: double.infinity,
              child: Row(
                children: [
                  Icon(
                    Icons.logout_rounded,
                    color: Ax.danger,
                    size: 20.sp,
                  ),
                  SizedBox(width: 3.w),
                  Text(
                    L.t('Sign Out', 'تسجيل الخروج'),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.danger,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Divider(color: Ax.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _confirmDeleteAccount(context, ref),
            child: _buildSettingsRow(
              Icons.delete_forever_rounded,
              L.t('Delete Account', 'حذف الحساب'),
              L.t('Permanently delete your account', 'حذف حسابك وبياناتك نهائياً'),
              color: Ax.danger,
            ),
          ),
        ],
      ),
    );
  }

  void _showLanguageSheet(BuildContext context, WidgetRef ref) {
    final current = ref.read(localeProvider).languageCode;
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (sheetContext) {
        Widget option(String code, String label) {
          final selected = current == code;
          return ListTile(
            onTap: () {
              Navigator.pop(sheetContext);
              ref.read(localeProvider.notifier).setLocale(Locale(code));
            },
            leading: Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: selected ? Ax.orangeText : Ax.muted,
            ),
            title: Text(
              label,
              style: TextStyle(
                color: Ax.ink,
                fontSize: 14.sp,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          );
        }

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 2.h),
              Text(
                current == 'ar' ? 'اختر اللغة' : 'Choose Language',
                style: TextStyle(
                  color: Ax.ink,
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(height: 1.h),
              option('en', 'English'),
              option('ar', 'العربية'),
              SizedBox(height: 2.h),
            ],
          ),
        );
      },
    );
  }

  Future<void> _signOutWithLoader(BuildContext context, WidgetRef ref) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      builder: (_) => const _DumbbellLoader(),
    );
    await ref.read(authRepositoryProvider).signOut();
    if (context.mounted) context.go('/login');
  }

  /// Permanently delete the signed-in account (App Store requirement). Uses the
  /// deleteMyAccount Cloud Function which removes all Firestore data + the Auth
  /// account, then the router bounces to /login.
  Future<void> _confirmDeleteAccount(
      BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          L.t('Delete Account?', 'حذف الحساب؟'),
          style: TextStyle(
              color: Ax.danger,
              fontSize: 17.sp,
              fontWeight: FontWeight.w800),
        ),
        content: Text(
          L.t(
              'This permanently deletes your account and all your data. This cannot be undone.',
              'رح يُحذف حسابك وكل بياناتك نهائياً. لا يمكن التراجع عن هذا.'),
          style: TextStyle(color: Ax.inkSoft, fontSize: 14.sp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Cancel', 'إلغاء'),
                style: TextStyle(color: Ax.muted, fontSize: 15.sp)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('Delete', 'حذف'),
                style: TextStyle(
                    color: Ax.danger, fontSize: 15.sp)),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      builder: (_) => const _DumbbellLoader(),
    );
    try {
      await ref.read(authRepositoryProvider).deleteMyAccount();
      if (context.mounted) context.go('/login');
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop(); // remove loader
        AppSnackbar.error(
            context, '${L.t('Error', 'خطأ')}: ${e.toString()}');
      }
    }
  }

  Widget _buildSettingsRow(
    IconData icon,
    String title,
    String sub, {
    Color? color,
  }) {
    final c = color ?? Ax.ink;
    return Row(
      children: [
        Container(
          width: 12.w,
          height: 12.w,
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(2.w),
          ),
          alignment: Alignment.center,
          child: Icon(icon, color: c, size: 18.sp),
        ),
        SizedBox(width: 3.5.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w800,
                  color: Ax.ink,
                ),
              ),
              SizedBox(height: 0.4.h),
              Text(
                sub,
                style: TextStyle(
                  fontSize: 13.sp,
                  color: Ax.muted,
                ),
              ),
            ],
          ),
        ),
        Icon(Icons.chevron_right_rounded, color: Ax.muted, size: 18.sp),
      ],
    );
  }

  // ── Coaches section ───────────────────────────────────────────────────────

  Widget _buildCoachesSection(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<UserModel>> coachesAsync,
    List<UserModel> allPlayers,
    String gymId,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(4.5.w, 1.h, 4.5.w, 1.h),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                L.t('ACTIVE COACHES', 'المدربون النشطون'),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  color: Ax.muted,
                  letterSpacing: 0.5,
                ),
              ),
              coachesAsync.when(
                data: (coaches) => Text(
                  '${coaches.length} total',
                  style: TextStyle(
                    fontSize: 16.sp,
                    color: Ax.muted,
                  ),
                ),
                loading: () => const SizedBox(),
                error: (_, _) => const SizedBox(),
              ),
            ],
          ),
        ),
        coachesAsync.when(
          data: (coaches) {
            if (coaches.isEmpty) {
              return Padding(
                padding: EdgeInsets.symmetric(horizontal: 4.5.w, vertical: 4.h),
                child: Center(
                  child: Column(
                    children: [
                      Text('👨‍💼', style: TextStyle(fontSize: 36.sp)),
                      SizedBox(height: 1.h),
                      Text(
                        L.t('No coaches yet', 'لا يوجد مدربون بعد'),
                        style: TextStyle(
                          color: Ax.muted,
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 0.5.h),
                      Text(
                        L.t('Tap + to invite a coach', 'اضغط + لدعوة مدرب'),
                        style: TextStyle(
                          color: Ax.muted,
                          fontSize: 12.sp,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: coaches
                  .map(
                    (c) => _buildCoachCard(context, ref, c, allPlayers, gymId),
                  )
                  .toList(),
            );
          },
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(color: Ax.danger),
            ),
          ),
          error: (e, _) => Center(
            child: Text(
              'Error: $e',
              style: const TextStyle(color: Ax.muted),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCoachCard(
    BuildContext context,
    WidgetRef ref,
    UserModel coach,
    List<UserModel> allPlayers,
    String gymId,
  ) {
    // Skip ghost/empty docs
    if (coach.uid.isEmpty) return const SizedBox.shrink();

    final assigned = allPlayers
        .where((p) => p.assignedCoachUid == coach.uid)
        .toList();
    final name = '${coach.firstName ?? ''} ${coach.lastName ?? ''}'.trim();
    final displayName = name.isNotEmpty
        ? name
        : coach.email.isNotEmpty
        ? coach.email.split('@').first
        : L.t('Coach', 'مدرب');
    final initials = displayName.isNotEmpty
        ? displayName[0].toUpperCase()
        : 'C';
    final isActive = coach.isActive;

    return GestureDetector(
      onTap: () => _showCoachDetailSheet(
        context,
        ref,
        coach,
        assigned,
        allPlayers,
        gymId,
      ),
      child: Container(
        margin: EdgeInsets.only(left: 4.w, right: 4.w, bottom: 1.5.h),
        // One colour all round. A rounded border whose sides differ in
        // colour is something Flutter refuses to paint — the card came out
        // blank. Active / suspended is the dot on the avatar instead.
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: isActive ? Ax.line : Ax.orange.withValues(alpha: 0.5)),
          borderRadius: BorderRadius.circular(4.w),
          boxShadow: Ax.cardShadow,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header row
            Padding(
              padding: EdgeInsets.all(3.5.w),
              child: Row(
                children: [
                  Container(
                    width: 16.w,
                    height: 16.w,
                    decoration: BoxDecoration(
                      color: isActive
                          ? Ax.good.withValues(alpha: 0.15)
                          : Ax.orange.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initials,
                      style: TextStyle(
                        fontSize: 24.sp,
                        fontWeight: FontWeight.w900,
                        color: isActive
                            ? Ax.goodText
                            : Ax.orangeText,
                      ),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: TextStyle(
                            fontSize: 19.sp,
                            fontWeight: FontWeight.w800,
                            color: Ax.ink,
                          ),
                        ),
                        if (coach.email.isNotEmpty) ...[
                          SizedBox(height: 0.3.h),
                          Text(
                            coach.email,
                            style: TextStyle(
                              fontSize: 15.sp,
                              color: Ax.muted,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 2.5.w,
                      vertical: 0.6.h,
                    ),
                    decoration: BoxDecoration(
                      color: isActive
                          ? Ax.good.withValues(alpha: 0.15)
                          : Ax.orange.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: Text(
                      isActive
                          ? L.t('Active', 'نشط')
                          : L.t('Suspended', 'موقوف'),
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w800,
                        color: isActive
                            ? Ax.goodText
                            : Ax.orangeText,
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: Ax.muted,
                    size: 20.sp,
                  ),
                ],
              ),
            ),
            // Stats row
            Container(
              padding: EdgeInsets.symmetric(vertical: 1.8.h),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: Ax.line,
                    width: 0.5,
                  ),
                ),
              ),
              child: Row(
                children: [
                  _buildCoachStat(
                    '${assigned.length}',
                    L.t('PLAYERS', 'اللاعبون'),
                  ),
                  _buildCoachStat(
                    assigned.isEmpty
                        ? '—'
                        : '${assigned.fold(0.0, (sum, p) => sum + (p.amountRemaining ?? 0)).toStringAsFixed(0)} JD',
                    L.t('PENDING', 'المستحقات'),
                  ),
                  _buildCoachStat(
                    coach.phone?.trim().isNotEmpty ?? false
                        ? coach.phone!
                        : '—',
                    L.t('PHONE', 'الهاتف'),
                    isLast: true,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCoachStat(String val, String lbl, {bool isLast = false}) {
    return Expanded(
      child: Container(
        decoration: isLast
            ? null
            : BoxDecoration(
                border: Border(
                  right: BorderSide(
                    color: Ax.line,
                    width: 0.5,
                  ),
                ),
              ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              val,
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: Ax.ink,
                height: 1,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            SizedBox(height: 0.5.h),
            Text(
              lbl,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w600,
                color: Ax.muted,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Coach detail sheet ────────────────────────────────────────────────────

  void _showCoachDetailSheet(
    BuildContext context,
    WidgetRef ref,
    UserModel coach,
    List<UserModel> assignedPlayers,
    List<UserModel> allPlayers,
    String gymId,
  ) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CoachDetailSheet(
        coach: coach,
        assignedPlayers: assignedPlayers,
        allPlayers: allPlayers,
        gymId: gymId,
        adminRepo: ref.read(adminRepositoryProvider),
        onRefresh: () {
          ref.invalidate(adminCoachesProvider(gymId));
          ref.invalidate(adminPlayersProvider(gymId));
        },
      ),
    );
  }

  // ── Gym Settings sheet ────────────────────────────────────────────────────

  void _showGymSettingsSheet(
    BuildContext context,
    WidgetRef ref,
    String gymId,
  ) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _GymSettingsSheet(
        gymId: gymId,
        adminRepo: ref.read(adminRepositoryProvider),
      ),
    );
  }

  // ── Invite Codes sheet ────────────────────────────────────────────────────

  void _showInviteCodesSheet(
    BuildContext context,
    WidgetRef ref,
    String gymId,
    String adminUid,
  ) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _InviteCodesSheet(
        gymId: gymId,
        adminUid: adminUid,
        adminRepo: ref.read(adminRepositoryProvider),
      ),
    );
  }

  // ── Invite coach sheet ────────────────────────────────────────────────────

  void _showInviteCoachSheet(
    BuildContext context,
    WidgetRef ref,
    String gymId,
  ) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _InviteCoachSheet(
        gymId: gymId,
        onInvited: () => ref.invalidate(adminCoachesProvider(gymId)),
      ),
    );
  }
}

// ─── Coach Detail Sheet ───────────────────────────────────────────────────────

class _CoachDetailSheet extends ConsumerStatefulWidget {
  final UserModel coach;
  final List<UserModel> assignedPlayers;
  final List<UserModel> allPlayers;
  final String gymId;
  final AdminRepository adminRepo;
  final VoidCallback onRefresh;

  const _CoachDetailSheet({
    required this.coach,
    required this.assignedPlayers,
    required this.allPlayers,
    required this.gymId,
    required this.adminRepo,
    required this.onRefresh,
  });

  @override
  ConsumerState<_CoachDetailSheet> createState() => _CoachDetailSheetState();
}

class _CoachDetailSheetState extends ConsumerState<_CoachDetailSheet> {
  bool _loading = false;
  int _tab = 0; // 0=info, 1=players

  String get _name =>
      '${widget.coach.firstName ?? ''} ${widget.coach.lastName ?? ''}'.trim();

  // ── Suspend / Reactivate ──────────────────────────────────────────────────

  Future<void> _toggleStatus() async {
    final newIsActive = !widget.coach.isActive;
    setState(() => _loading = true);
    try {
      await widget.adminRepo.updatePlayerStatus(
        gymId: widget.gymId,
        uid: widget.coach.uid,
        isActive: newIsActive,
      );
      widget.onRefresh();
      if (mounted) Navigator.pop(context);
      _snack(
        newIsActive
            ? L.t('Coach reactivated ✅', 'تم إعادة تفعيل المدرب ✅')
            : L.t('Coach suspended 🔴', 'تم إيقاف المدرب 🔴'),
      );
    } catch (e) {
      _snack('Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Demote to player ──────────────────────────────────────────────────────

  Future<void> _demoteToPlayer() async {
    final confirm = await _confirm(
      L.t('Demote to Player?', 'تحويل إلى لاعب؟'),
      L.t(
        '$_name will lose coach access and become a regular player.',
        'سيفقد $_name صلاحيات المدرب ويصبح لاعبًا عاديًا.',
      ),
    );
    if (!confirm) return;
    setState(() => _loading = true);
    try {
      await widget.adminRepo.updateMemberRole(
        gymId: widget.gymId,
        uid: widget.coach.uid,
        role: 'player',
      );
      widget.onRefresh();
      if (mounted) Navigator.pop(context);
      _snack(L.t('Demoted to player', 'تم التحويل إلى لاعب'));
    } catch (e) {
      _snack('Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Assign player ─────────────────────────────────────────────────────────

  /// Pick several players at once (or all of them) and give them to this
  /// coach in one go. Was a list where one tap assigned one player and
  /// closed — forty players meant opening it forty times.
  ///
  /// Each pick goes through the same assignCoachToPlayer call as before,
  /// one after the other; a player who belongs to another coach says so,
  /// so moving them is a choice, not an accident.
  Future<void> _showAssignPlayer() async {
    final candidates = widget.allPlayers
        .where((p) => p.assignedCoachUid != widget.coach.uid)
        .toList();

    if (candidates.isEmpty) {
      _snack(
        L.t(
          'All players are already assigned to this coach',
          'كل اللاعبين معيّنون لهذا المدرب مسبقًا',
        ),
      );
      return;
    }

    final picked = await showModalBottomSheet<List<UserModel>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AssignPlayersSheet(coachName: _name, players: candidates),
    );
    if (picked == null || picked.isEmpty) return;

    setState(() => _loading = true);
    var done = 0;
    try {
      for (final p in picked) {
        await widget.adminRepo.assignCoachToPlayer(
          playerUid: p.uid,
          coachUid: widget.coach.uid,
          coachName: _name,
          gymId: widget.gymId,
        );
        done++;
      }
      widget.onRefresh();
      _snack(L.t('$done players assigned ✅', 'تم تعيين $done لاعب ✅'));
    } catch (e) {
      widget.onRefresh();
      _snack(L.t('Assigned $done of ${picked.length}. Error: $e',
          'انعيّن $done من ${picked.length}. خطأ: $e'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Remove player ─────────────────────────────────────────────────────────

  Future<void> _removePlayer(UserModel player) async {
    final pName = '${player.firstName ?? ''} ${player.lastName ?? ''}'.trim();
    final confirm = await _confirm(
      L.t('Remove Player?', 'إزالة اللاعب؟'),
      L.t(
        '$pName will be unassigned from this coach.',
        'سيتم إلغاء تعيين $pName من هذا المدرب.',
      ),
    );
    if (!confirm) return;
    setState(() => _loading = true);
    try {
      await widget.adminRepo.removeCoachFromPlayer(
        playerUid: player.uid,
        gymId: widget.gymId,
      );
      widget.onRefresh();
      _snack(L.t('Player removed from coach', 'تمت إزالة اللاعب من المدرب'));
    } catch (e) {
      _snack('Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Edit coach info ───────────────────────────────────────────────────────

  void _showEditCoach() {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EditCoachSheet(
        coach: widget.coach,
        gymId: widget.gymId,
        adminRepo: widget.adminRepo,
        onSaved: () {
          widget.onRefresh();
          if (mounted) Navigator.pop(context);
        },
      ),
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  Future<bool> _confirm(String title, String body) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          title,
          style: TextStyle(
            color: Ax.ink,
            fontSize: 17.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          body,
          style: TextStyle(color: Ax.inkSoft, fontSize: 14.sp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              L.t('Cancel', 'إلغاء'),
              style: TextStyle(color: Ax.muted, fontSize: 15.sp),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              L.t('Confirm', 'تأكيد'),
              style: const TextStyle(color: Ax.orangeText)
                  .copyWith(fontSize: 15.sp),
            ),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  void _snack(String msg) {
    if (!mounted) return;
    AppSnackbar.auto(context, msg);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: EdgeInsets.fromLTRB(
        5.w,
        2.h,
        5.w,
        MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            2.h,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 12.w,
              height: 4,
              margin: EdgeInsets.only(bottom: 2.h),
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),

          _buildHeader(),
          SizedBox(height: 2.h),
          _buildTabBar(),
          SizedBox(height: 2.h),

          Flexible(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: Ax.orangeText),
                  )
                : _tab == 0
                ? _buildInfoTab()
                : _buildPlayersTab(),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        Container(
          width: 18.w,
          height: 18.w,
          decoration: const BoxDecoration(
            color: Ax.fill,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            _name.isNotEmpty ? _name[0].toUpperCase() : '?',
            style: TextStyle(
              fontSize: 28.sp,
              fontWeight: FontWeight.w800,
              color: Ax.ink,
            ),
          ),
        ),
        SizedBox(width: 3.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _name.isEmpty ? widget.coach.email : _name,
                style: TextStyle(
                  color: Ax.ink,
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(height: 0.4.h),
              Text(
                widget.coach.email,
                style: TextStyle(color: Ax.muted, fontSize: 14.sp),
              ),
            ],
          ),
        ),
        GestureDetector(
          onTap: _showEditCoach,
          child: Container(
            padding: EdgeInsets.all(2.w),
            decoration: BoxDecoration(
              color: Ax.fill,
              borderRadius: BorderRadius.circular(2.w),
            ),
            child: Icon(Icons.edit_rounded, color: Ax.inkSoft, size: 16.sp),
          ),
        ),
        SizedBox(width: 2.w),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
          decoration: BoxDecoration(
            color: widget.coach.isActive
                ? Colors.green.withValues(alpha: 0.15)
                : Colors.red.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(2.w),
          ),
          child: Text(
            widget.coach.isActive
                ? L.t('Active', 'نشط')
                : L.t('Suspended', 'موقوف'),
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
              color: widget.coach.isActive
                  ? Colors.greenAccent
                  : Colors.redAccent,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTabBar() {
    return Container(
      decoration: BoxDecoration(
        color: Ax.fill,
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Row(
        children: [
          _tabBtn(0, L.t('Info & Actions', 'معلومات وإجراءات')),
          _tabBtn(
            1,
            L.t(
              'Players (${widget.assignedPlayers.length})',
              'اللاعبون (${widget.assignedPlayers.length})',
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabBtn(int index, String label) {
    final sel = _tab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _tab = index),
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.4.h),
          decoration: BoxDecoration(
            color: sel
                ? Ax.line
                : Colors.transparent,
            borderRadius: BorderRadius.circular(3.w),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: sel ? Ax.ink : Ax.muted,
            ),
          ),
        ),
      ),
    );
  }

  // ── Info tab ──────────────────────────────────────────────────────────────

  Widget _buildInfoTab() {
    return SingleChildScrollView(
      child: Column(
        children: [
          _infoRow(
            L.t('Phone', 'الهاتف'),
            widget.coach.phone?.trim().isNotEmpty ?? false
                ? widget.coach.phone!
                : '—',
          ),
          _infoRow(L.t('Gym ID', 'معرّف النادي'), widget.gymId),
          _infoRow(
            L.t('Players Assigned', 'اللاعبون المعيّنون'),
            '${widget.assignedPlayers.length}',
          ),
          _infoRow(
            L.t('Pending Collection', 'مستحقات غير محصّلة'),
            '${widget.assignedPlayers.fold(0.0, (s, p) => s + (p.amountRemaining ?? 0)).toStringAsFixed(0)} JD',
          ),

          SizedBox(height: 3.h),
          Divider(color: Ax.line),
          SizedBox(height: 2.h),

          Row(
            children: [
              Expanded(
                child: _actionBtn(
                  icon: Icons.person_add_alt_1_rounded,
                  label: L.t('Assign Player', 'تعيين لاعب'),
                  color: Ax.blue,
                  onTap: _showAssignPlayer,
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: _actionBtn(
                  icon: widget.coach.isActive
                      ? Icons.block_rounded
                      : Icons.check_circle_rounded,
                  label: widget.coach.isActive
                      ? L.t('Suspend', 'إيقاف')
                      : L.t('Reactivate', 'إعادة تفعيل'),
                  color: widget.coach.isActive
                      ? Ax.danger
                      : Ax.good,
                  onTap: _toggleStatus,
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),
          SizedBox(
            width: double.infinity,
            height: 5.5.h,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: Colors.orange.withValues(alpha: 0.4)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(3.w),
                ),
              ),
              onPressed: _demoteToPlayer,
              icon: Icon(
                Icons.swap_horiz_rounded,
                color: Colors.orange,
                size: 16.sp,
              ),
              label: Text(
                L.t('Demote to Player', 'تحويل إلى لاعب'),
                style: TextStyle(
                  color: Colors.orange,
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 1.2.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Ax.muted,
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: Ax.ink,
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 2.h),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 18.sp),
            SizedBox(height: 0.6.h),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Players tab ───────────────────────────────────────────────────────────

  Widget _buildPlayersTab() {
    if (widget.assignedPlayers.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('🏋️', style: TextStyle(fontSize: 36.sp)),
            SizedBox(height: 1.h),
            Text(
              L.t('No players assigned', 'لا يوجد لاعبون معيّنون'),
              style: TextStyle(
                color: Ax.muted,
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              L.t(
                'Tap "Assign Player" in the Info tab',
                'اضغط "تعيين لاعب" من تبويب المعلومات',
              ),
              style: TextStyle(color: Ax.muted, fontSize: 12.sp),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      itemCount: widget.assignedPlayers.length,
      itemBuilder: (_, i) {
        final p = widget.assignedPlayers[i];
        final pName = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
        final isExpired = p.subscriptionEnd?.isBefore(DateTime.now()) ?? false;

        return Container(
          margin: EdgeInsets.only(bottom: 1.2.h),
          padding: EdgeInsets.all(3.w),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(3.w),
            border: Border.all(
              color: Ax.line,
              width: 0.5,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 12.w,
                height: 12.w,
                decoration: BoxDecoration(
                  color: Ax.fill,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  pName.isNotEmpty ? pName[0].toUpperCase() : '?',
                  style: TextStyle(
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.ink,
                  ),
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pName.isEmpty ? p.email : pName,
                      style: TextStyle(
                        color: Ax.ink,
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      isExpired
                          ? '🔴 Expired'
                          : (p.isActive ? '🟢 Active' : '🔴 Suspended'),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: Ax.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${(p.amountRemaining ?? 0).toStringAsFixed(0)} JD',
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w700,
                      color: (p.amountRemaining ?? 0) > 0
                          ? Ax.orangeText
                          : Ax.goodText,
                    ),
                  ),
                  Text(
                    'remaining',
                    style: TextStyle(
                      fontSize: 12.sp,
                      color: Ax.muted,
                    ),
                  ),
                ],
              ),
              SizedBox(width: 2.w),
              GestureDetector(
                onTap: () => _removePlayer(p),
                child: Container(
                  padding: EdgeInsets.all(2.w),
                  decoration: BoxDecoration(
                    color: Ax.danger.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  child: Icon(
                    Icons.link_off_rounded,
                    color: Ax.orangeText,
                    size: 16.sp,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ─── Edit Coach Sheet ─────────────────────────────────────────────────────────

/// Multi-select: search, «بدون كوتش» filter, select all, then one button.
class _AssignPlayersSheet extends StatefulWidget {
  const _AssignPlayersSheet({required this.coachName, required this.players});
  final String coachName;
  final List<UserModel> players;

  @override
  State<_AssignPlayersSheet> createState() => _AssignPlayersSheetState();
}

class _AssignPlayersSheetState extends State<_AssignPlayersSheet> {
  final Set<String> _picked = {};
  String _q = '';
  bool _noCoachOnly = false;

  String _name(UserModel p) {
    final n = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    return n.isEmpty ? p.email : n;
  }

  List<UserModel> get _shown {
    final q = _q.trim().toLowerCase();
    return widget.players.where((p) {
      if (_noCoachOnly && (p.assignedCoachUid ?? '').isNotEmpty) return false;
      if (q.isEmpty) return true;
      return _name(p).toLowerCase().contains(q) || (p.phone ?? '').contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final allShownPicked = shown.isNotEmpty && shown.every((p) => _picked.contains(p.uid));
    final picked = widget.players.where((p) => _picked.contains(p.uid)).toList();

    Widget chip(String label, bool sel, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.9.h),
            decoration: BoxDecoration(
              color: sel ? Ax.ink : Colors.white,
              borderRadius: BorderRadius.circular(99),
              border: sel ? null : Border.all(color: Ax.line),
            ),
            child: Text(label,
                style: TextStyle(
                    fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: sel ? Colors.white : Ax.inkSoft)),
          ),
        );

    return Container(
      height: 88.h,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      child: Column(
        children: [
          SizedBox(height: 1.2.h),
          Container(width: 12.w, height: 4, decoration: BoxDecoration(color: Ax.line, borderRadius: BorderRadius.circular(9))),
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 1.6.h, 4.w, 1.h),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(L.t('Assign players to ${widget.coachName}', 'تعيين لاعبين لـ ${widget.coachName}'),
                          style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
                      Text(L.t('Tick as many as you want', 'علّم على قد ما بدك'),
                          style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: Ax.ink),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w),
            child: TextField(
              onChanged: (v) => setState(() => _q = v),
              style: TextStyle(color: Ax.ink, fontSize: 14.sp),
              decoration: InputDecoration(
                hintText: L.t('Search by name or phone…', 'ابحث بالاسم أو الرقم…'),
                hintStyle: TextStyle(color: Ax.muted, fontSize: 13.sp),
                prefixIcon: const Icon(Icons.search_rounded, color: Ax.muted),
                filled: true,
                fillColor: Ax.fill,
                contentPadding: EdgeInsets.symmetric(vertical: 1.2.h),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(3.w), borderSide: BorderSide.none),
              ),
            ),
          ),
          SizedBox(height: 1.2.h),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w),
            child: Row(
              children: [
                chip(L.t('Everyone', 'الكل'), !_noCoachOnly, () => setState(() => _noCoachOnly = false)),
                SizedBox(width: 2.w),
                chip(L.t('No coach', 'بدون كوتش'), _noCoachOnly, () => setState(() => _noCoachOnly = true)),
                const Spacer(),
                // Select / clear everything currently in the list.
                TextButton.icon(
                  onPressed: shown.isEmpty
                      ? null
                      : () => setState(() {
                            if (allShownPicked) {
                              _picked.removeAll(shown.map((p) => p.uid));
                            } else {
                              _picked.addAll(shown.map((p) => p.uid));
                            }
                          }),
                  icon: Icon(allShownPicked ? Icons.remove_done_rounded : Icons.done_all_rounded,
                      color: Ax.blueText, size: 17.sp),
                  label: Text(
                    allShownPicked ? L.t('Clear all', 'إلغاء الكل') : L.t('Select all (${shown.length})', 'تحديد الكل (${shown.length})'),
                    style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800, color: Ax.blueText),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: Ax.line),
          Expanded(
            child: shown.isEmpty
                ? Center(child: Text(L.t('No players match', 'ما في لاعبين بهالبحث'), style: TextStyle(color: Ax.muted, fontSize: 13.sp)))
                : ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final p = shown[i];
                      final on = _picked.contains(p.uid);
                      final otherCoach = (p.assignedCoachUid ?? '').isNotEmpty;
                      return CheckboxListTile(
                        value: on,
                        onChanged: (_) => setState(() => on ? _picked.remove(p.uid) : _picked.add(p.uid)),
                        activeColor: Ax.orange,
                        checkColor: Ax.ink,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(_name(p),
                            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: Ax.ink)),
                        subtitle: Text(
                          otherCoach
                              ? L.t('Now with ${p.assignedCoachName ?? 'another coach'} — will move',
                                  'حالياً عند ${p.assignedCoachName ?? 'مدرب ثاني'} — رح ينتقل')
                              : (p.subscriptionPlan ?? L.t('No coach', 'بدون كوتش')),
                          style: TextStyle(fontSize: 12.5.sp, color: otherCoach ? Ax.orangeText : Ax.muted),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 1.h),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: picked.isEmpty ? null : () => Navigator.pop(context, picked),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Ax.orange,
                    disabledBackgroundColor: Ax.fill,
                    elevation: 0,
                    padding: EdgeInsets.symmetric(vertical: 1.8.h),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3.5.w)),
                  ),
                  child: Text(
                    picked.isEmpty
                        ? L.t('Pick players', 'اختار لاعبين')
                        : L.t('Assign ${picked.length} players', 'تعيين ${picked.length} لاعب'),
                    style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: picked.isEmpty ? Ax.muted : Ax.ink),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EditCoachSheet extends StatefulWidget {
  final UserModel coach;
  final String gymId;
  final AdminRepository adminRepo;
  final VoidCallback onSaved;

  const _EditCoachSheet({
    required this.coach,
    required this.gymId,
    required this.adminRepo,
    required this.onSaved,
  });

  @override
  State<_EditCoachSheet> createState() => _EditCoachSheetState();
}

class _EditCoachSheetState extends State<_EditCoachSheet> {
  late final TextEditingController _firstCtrl;
  late final TextEditingController _lastCtrl;
  late final TextEditingController _phoneCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _firstCtrl = TextEditingController(text: widget.coach.firstName ?? '');
    _lastCtrl = TextEditingController(text: widget.coach.lastName ?? '');
    _phoneCtrl = TextEditingController(text: widget.coach.phone ?? '');
  }

  @override
  void dispose() {
    _firstCtrl.dispose();
    _lastCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_firstCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(L.t('First name is required', 'الاسم الأول مطلوب')),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.adminRepo.updateCoachInfo(
        gymId: widget.gymId,
        coachUid: widget.coach.uid,
        firstName: _firstCtrl.text.trim(),
        lastName: _lastCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
      );
      widget.onSaved();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.t('Coach updated ✅', 'تم تحديث المدرب ✅'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      padding: EdgeInsets.fromLTRB(
        5.w,
        2.h,
        5.w,
        MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            2.h,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 4,
                margin: EdgeInsets.only(bottom: 2.h),
                decoration: BoxDecoration(
                  color: Ax.fill,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            Text(
              L.t('Edit Coach', 'تعديل المدرب'),
              style: TextStyle(
                color: Ax.ink,
                fontSize: 19.sp,
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              widget.coach.email,
              style: TextStyle(color: Ax.muted, fontSize: 13.sp),
            ),
            SizedBox(height: 3.h),

            Row(
              children: [
                Expanded(
                  child: _field(_firstCtrl, L.t('First Name', 'الاسم الأول')),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: _field(_lastCtrl, L.t('Last Name', 'اسم العائلة')),
                ),
              ],
            ),
            SizedBox(height: 2.h),
            _field(
              _phoneCtrl,
              L.t('Phone', 'الهاتف'),
              keyboardType: TextInputType.phone,
            ),

            SizedBox(height: 4.h),
            SizedBox(
              width: double.infinity,
              height: 6.h,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Ax.orange,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                ),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const CircularProgressIndicator(color: Ax.ink)
                    : Text(
                        L.t('Save', 'حفظ'),
                        style: TextStyle(
                          color: Ax.ink,
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label, {
    TextInputType keyboardType = TextInputType.text,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      style: TextStyle(color: Ax.ink, fontSize: 15.sp),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Ax.muted, fontSize: 13.sp),
        filled: true,
        fillColor: Ax.fill,
        contentPadding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(2.5.w),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

// ─── Dumbbell Loader ─────────────────────────────────────────────────────────

class _DumbbellLoader extends StatelessWidget {
  const _DumbbellLoader();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SpinningDumbbell(size: 48, boxSize: 64),
          SizedBox(height: 16),
          Text(
            'جار تسجيل الخروج...',
            style: TextStyle(
              color: Ax.inkSoft,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Gym Settings Sheet ───────────────────────────────────────────────────────

class _GymSettingsSheet extends StatefulWidget {
  final String gymId;
  final AdminRepository adminRepo;
  const _GymSettingsSheet({required this.gymId, required this.adminRepo});

  @override
  State<_GymSettingsSheet> createState() => _GymSettingsSheetState();
}

class _GymSettingsSheetState extends State<_GymSettingsSheet> {
  final _nameCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String _gymCode = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.adminRepo.getGymSettings(widget.gymId);
      _nameCtrl.text = data['gymName'] as String? ?? '';
      _cityCtrl.text = data['gymCity'] as String? ?? '';
      _phoneCtrl.text = data['phone'] as String? ?? '';
      _addressCtrl.text = data['address'] as String? ?? '';
      _gymCode = data['gymCode'] as String? ?? '';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _cityCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_nameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(L.t('Gym name is required', 'اسم النادي مطلوب')),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.adminRepo.updateGymSettings(
        gymId: widget.gymId,
        gymName: _nameCtrl.text,
        gymCity: _cityCtrl.text,
        phone: _phoneCtrl.text,
        address: _addressCtrl.text,
      );
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              L.t('Gym settings saved ✅', 'تم حفظ إعدادات النادي ✅'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      padding: EdgeInsets.fromLTRB(
        5.w,
        2.h,
        5.w,
        MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            2.h,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Ax.orangeText),
            )
          : SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 12.w,
                      height: 4,
                      margin: EdgeInsets.only(bottom: 2.h),
                      decoration: BoxDecoration(
                        color: Ax.fill,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(2.w),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF5BA8FF,
                          ).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(2.w),
                        ),
                        child: Icon(
                          Icons.settings_rounded,
                          color: Ax.blueText,
                          size: 16.sp,
                        ),
                      ),
                      SizedBox(width: 3.w),
                      Text(
                        L.t('Gym Settings', 'إعدادات النادي'),
                        style: TextStyle(
                          color: Ax.ink,
                          fontSize: 18.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  if (_gymCode.isNotEmpty) ...[
                    SizedBox(height: 1.5.h),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 3.w,
                        vertical: 1.h,
                      ),
                      decoration: BoxDecoration(
                        color: Ax.fill,
                        borderRadius: BorderRadius.circular(2.w),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.qr_code_rounded,
                            color: Ax.muted,
                            size: 14.sp,
                          ),
                          SizedBox(width: 2.w),
                          Text(
                            L.t('Gym Code: ', 'رمز النادي: '),
                            style: TextStyle(
                              color: Ax.muted,
                              fontSize: 12.sp,
                            ),
                          ),
                          Text(
                            _gymCode,
                            style: TextStyle(
                              color: Ax.ink,
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  SizedBox(height: 3.h),
                  _field(_nameCtrl, L.t('Gym Name *', 'اسم النادي *')),
                  SizedBox(height: 2.h),
                  _field(_cityCtrl, L.t('City', 'المدينة')),
                  SizedBox(height: 2.h),
                  _field(
                    _phoneCtrl,
                    L.t('Phone', 'الهاتف'),
                    keyboardType: TextInputType.phone,
                  ),
                  SizedBox(height: 2.h),
                  _field(_addressCtrl, L.t('Address', 'العنوان')),
                  SizedBox(height: 4.h),
                  SizedBox(
                    width: double.infinity,
                    height: 6.h,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Ax.blue,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                      ),
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const CircularProgressIndicator(color: Ax.ink)
                          : Text(
                              L.t('Save Changes', 'حفظ التغييرات'),
                              style: TextStyle(
                                color: Ax.ink,
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label, {
    TextInputType keyboardType = TextInputType.text,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      style: TextStyle(color: Ax.ink, fontSize: 14.sp),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Ax.muted, fontSize: 12.sp),
        filled: true,
        fillColor: Ax.fill,
        contentPadding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(2.5.w),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

// ─── Invite Codes Sheet ───────────────────────────────────────────────────────

class _InviteCodesSheet extends StatefulWidget {
  final String gymId;
  final String adminUid;
  final AdminRepository adminRepo;

  const _InviteCodesSheet({
    required this.gymId,
    required this.adminUid,
    required this.adminRepo,
  });

  @override
  State<_InviteCodesSheet> createState() => _InviteCodesSheetState();
}

class _InviteCodesSheetState extends State<_InviteCodesSheet> {
  final _emailCtrl = TextEditingController();
  String _role = 'player';
  bool _adding = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _addInvite() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            L.t('Enter a valid email', 'أدخل بريدًا إلكترونيًا صحيحًا'),
          ),
        ),
      );
      return;
    }
    setState(() => _adding = true);
    try {
      await widget.adminRepo.inviteMember(
        gymId: widget.gymId,
        email: email,
        role: _role,
        addedByUid: widget.adminUid,
      );
      _emailCtrl.clear();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$email invited as $_role ✅')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _revoke(String email) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          L.t('Revoke Invite?', 'إلغاء الدعوة؟'),
          style: TextStyle(
            color: Ax.ink,
            fontSize: 14.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          L.t(
            '$email will no longer be able to join this gym.',
            'لن يتمكن $email من الانضمام إلى هذا النادي بعد الآن.',
          ),
          style: TextStyle(color: Ax.inkSoft, fontSize: 12.5.sp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              L.t('Cancel', 'إلغاء'),
              style: const TextStyle(color: Ax.muted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              L.t('Revoke', 'إلغاء الدعوة'),
              style: const TextStyle(color: Ax.orangeText),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.adminRepo.removeInvite(gymId: widget.gymId, email: email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.t('Invite revoked', 'تم إلغاء الدعوة'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: EdgeInsets.fromLTRB(
        5.w,
        2.h,
        5.w,
        MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            2.h,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Drag handle ──
          Center(
            child: Container(
              width: 12.w,
              height: 4,
              margin: EdgeInsets.only(bottom: 2.h),
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          // ── Header ──
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(2.w),
                decoration: BoxDecoration(
                  color: Color(0xFF6D28D9).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(2.w),
                ),
                child: Icon(
                  Icons.group_add_rounded,
                  color: Color(0xFF6D28D9),
                  size: 16.sp,
                ),
              ),
              SizedBox(width: 3.w),
              Text(
                L.t('Invite Codes', 'رموز الدعوة'),
                style: TextStyle(
                  color: Ax.ink,
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),

          // ── Add invite form ──
          Container(
            padding: EdgeInsets.all(3.w),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(3.w),
              border: Border.all(
                color: Ax.line,
                width: 0.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  L.t('ADD INVITE', 'إضافة دعوة'),
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.muted,
                    letterSpacing: 0.5,
                  ),
                ),
                SizedBox(height: 1.5.h),
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  style: TextStyle(color: Ax.ink, fontSize: 12.5.sp),
                  decoration: InputDecoration(
                    hintText: L.t('Email address', 'البريد الإلكتروني'),
                    hintStyle: TextStyle(
                      color: Ax.faint,
                      fontSize: 12.5.sp,
                    ),
                    filled: true,
                    fillColor: Ax.fill,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 3.w,
                      vertical: 1.2.h,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(2.w),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                SizedBox(height: 1.h),
                Row(
                  children: [
                    _roleChip('player', L.t('Player', 'لاعب')),
                    SizedBox(width: 2.w),
                    _roleChip('coach', L.t('Coach', 'مدرب')),
                    const Spacer(),
                    SizedBox(
                      height: 4.5.h,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFF6D28D9),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(2.w),
                          ),
                          padding: EdgeInsets.symmetric(horizontal: 4.w),
                        ),
                        onPressed: _adding ? null : _addInvite,
                        child: _adding
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Ax.ink,
                                ),
                              )
                            : Text(
                                L.t('Invite', 'دعوة'),
                                style: TextStyle(
                                  color: Ax.ink,
                                  fontSize: 12.5.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(height: 2.h),

          // ── Invite list header ──
          Text(
            L.t('EXISTING INVITES', 'الدعوات الحالية'),
            style: TextStyle(
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w700,
              color: Ax.muted,
              letterSpacing: 0.5,
            ),
          ),
          SizedBox(height: 1.h),

          // ── Stream of existing invites ──
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: widget.adminRepo.getMemberEmailsStream(widget.gymId),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const SkeletonListPage(count: 6);
                }
                final invites = snap.data ?? [];
                if (invites.isEmpty) {
                  return Center(
                    child: Text(
                      L.t('No invites yet', 'لا توجد دعوات بعد'),
                      style: TextStyle(color: Ax.muted, fontSize: 12.5.sp),
                    ),
                  );
                }
                return ListView.builder(
                  itemCount: invites.length,
                  itemBuilder: (_, i) {
                    final inv = invites[i];
                    final email = inv['email'] as String? ?? '';
                    final role = inv['role'] as String? ?? 'player';
                    final isCoach = role == 'coach';
                    final roleColor = isCoach
                        ? Ax.blue
                        : Ax.good;

                    return Container(
                      margin: EdgeInsets.only(bottom: 1.h),
                      padding: EdgeInsets.symmetric(
                        horizontal: 3.w,
                        vertical: 1.2.h,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(2.5.w),
                        border: Border.all(
                          color: Ax.line,
                          width: 0.5,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2.w,
                              vertical: 0.3.h,
                            ),
                            decoration: BoxDecoration(
                              color: roleColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(1.5.w),
                            ),
                            child: Text(
                              role.toUpperCase(),
                              style: TextStyle(
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w800,
                                color: roleColor,
                              ),
                            ),
                          ),
                          SizedBox(width: 2.5.w),
                          Expanded(
                            child: Text(
                              email,
                              style: TextStyle(
                                color: Ax.ink,
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          GestureDetector(
                            onTap: () => _revoke(email),
                            child: Container(
                              padding: EdgeInsets.all(1.5.w),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFFFF3B30,
                                ).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(1.5.w),
                              ),
                              child: Icon(
                                Icons.close_rounded,
                                color: Ax.orangeText,
                                size: 12.sp,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SizedBox(height: 2.h),
        ],
      ),
    );
  }

  Widget _roleChip(String value, String label) {
    final sel = _role == value;
    return GestureDetector(
      onTap: () => setState(() => _role = value),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
        decoration: BoxDecoration(
          color: sel
              ? Color(0xFF6D28D9).withValues(alpha: 0.2)
              : Ax.fill,
          borderRadius: BorderRadius.circular(2.w),
          border: Border.all(
            color: sel
                ? Color(0xFF6D28D9).withValues(alpha: 0.5)
                : Ax.line,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w700,
            color: sel ? Color(0xFF6D28D9) : Ax.muted,
          ),
        ),
      ),
    );
  }
}

// ─── Add Coach Sheet — creates full account + opens SMS ──────────────────────

class _InviteCoachSheet extends StatefulWidget {
  final String gymId;
  final VoidCallback onInvited;

  const _InviteCoachSheet({required this.gymId, required this.onInvited});

  @override
  State<_InviteCoachSheet> createState() => _InviteCoachSheetState();
}

class _InviteCoachSheetState extends State<_InviteCoachSheet> {
  final _firstCtrl = TextEditingController();
  final _lastCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _saving = false;
  bool _showPassword = false;

  @override
  void initState() {
    super.initState();
    _passwordCtrl.text = _generatePassword();
  }

  String _generatePassword() {
    const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    const lower = 'abcdefghjkmnpqrstuvwxyz';
    const digits = '23456789';
    const special = '@#!%&*';
    final rng = Random.secure();
    final chars = [
      upper[rng.nextInt(upper.length)],
      upper[rng.nextInt(upper.length)],
      lower[rng.nextInt(lower.length)],
      lower[rng.nextInt(lower.length)],
      lower[rng.nextInt(lower.length)],
      lower[rng.nextInt(lower.length)],
      digits[rng.nextInt(digits.length)],
      digits[rng.nextInt(digits.length)],
      special[rng.nextInt(special.length)],
    ]..shuffle(rng);
    return chars.join();
  }

  @override
  void dispose() {
    _firstCtrl.dispose();
    _lastCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _save(AdminRepository repo, String addedByUid) async {
    final first = _firstCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (first.isEmpty) {
      _snack(L.t('First name is required', 'الاسم الأول مطلوب'));
      return;
    }
    if (email.isEmpty || !email.contains('@')) {
      _snack(L.t('Enter a valid email', 'أدخل بريدًا إلكترونيًا صحيحًا'));
      return;
    }
    if (phone.isEmpty) {
      _snack(
        L.t(
          'Phone number is required to send SMS',
          'رقم الهاتف مطلوب لإرسال الرسالة النصية',
        ),
      );
      return;
    }
    if (password.length < 6) {
      _snack(
        L.t(
          'Password must be at least 6 characters',
          'كلمة المرور يجب أن تكون 6 أحرف على الأقل',
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await repo.addCoach(
        gymId: widget.gymId,
        email: email,
        password: password,
        firstName: first,
        lastName: _lastCtrl.text.trim(),
        phone: phone,
        addedByUid: addedByUid,
      );

      widget.onInvited();

      if (mounted) Navigator.pop(context);

      // Open native SMS app with credentials pre-filled
      final coachName = '$first ${_lastCtrl.text.trim()}'.trim();
      final smsBody = Uri.encodeComponent(
        'مرحباً $coachName 👋\n'
        'تم إضافتك كمدرب في تطبيق NEXUS.\n'
        'بيانات الدخول:\n'
        'الإيميل: $email\n'
        'كلمة المرور: $password\n'
        'حمّل التطبيق وسجّل دخولك مباشرة.',
      );

      // Clean phone — strip spaces/dashes for the SMS URL
      final cleanPhone = phone.replaceAll(RegExp(r'[\s\-()]'), '');
      final smsUri = Uri.parse('sms:$cleanPhone?body=$smsBody');

      if (await canLaunchUrl(smsUri)) {
        await launchUrl(smsUri);
      } else {
        // Fallback: just show snackbar with credentials
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                L.t(
                  'Coach account created ✅\nEmail: $email',
                  'تم إنشاء حساب المدرب ✅\nالبريد: $email',
                ),
              ),
              duration: const Duration(seconds: 6),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) _snack('Error: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    AppSnackbar.auto(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (ctx, ref, _) {
        final adminUid = ref.watch(authStateProvider).asData?.value?.uid ?? '';
        final repo = ref.read(adminRepositoryProvider);

        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.88,
          ),
          padding: EdgeInsets.fromLTRB(
            5.w,
            2.h,
            5.w,
            MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            2.h,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 12.w,
                    height: 4,
                    margin: EdgeInsets.only(bottom: 2.h),
                    decoration: BoxDecoration(
                      color: Ax.fill,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                Text(
                  L.t('Add Coach', 'إضافة مدرب'),
                  style: TextStyle(
                    color: Ax.ink,
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  L.t(
                    'Creates a full account immediately — credentials sent by SMS.',
                    'ينشئ حسابًا كاملًا فورًا — تُرسل بيانات الدخول عبر رسالة نصية.',
                  ),
                  style: TextStyle(color: Ax.muted, fontSize: 13.sp),
                ),
                SizedBox(height: 3.h),

                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _firstCtrl,
                        L.t('First Name *', 'الاسم الأول *'),
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: _field(_lastCtrl, L.t('Last Name', 'اسم العائلة')),
                    ),
                  ],
                ),
                SizedBox(height: 2.h),
                _field(
                  _emailCtrl,
                  L.t('Email *', 'البريد الإلكتروني *'),
                  keyboardType: TextInputType.emailAddress,
                ),
                SizedBox(height: 2.h),
                _field(
                  _phoneCtrl,
                  L.t('Phone * (for SMS)', 'الهاتف * (للرسالة النصية)'),
                  keyboardType: TextInputType.phone,
                ),
                SizedBox(height: 2.h),

                // Password with show/hide toggle
                TextField(
                  controller: _passwordCtrl,
                  obscureText: !_showPassword,
                  style: TextStyle(color: Ax.ink, fontSize: 14.sp),
                  decoration: InputDecoration(
                    labelText: L.t('Temporary Password *', 'كلمة مرور مؤقتة *'),
                    labelStyle: TextStyle(
                      color: Ax.muted,
                      fontSize: 12.sp,
                    ),
                    filled: true,
                    fillColor: Ax.fill,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 3.w,
                      vertical: 1.5.h,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(2.5.w),
                      borderSide: BorderSide.none,
                    ),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(
                            _showPassword
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded,
                            color: Ax.muted,
                            size: 18,
                          ),
                          onPressed: () =>
                              setState(() => _showPassword = !_showPassword),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.refresh_rounded,
                            color: Ax.orangeText,
                            size: 18,
                          ),
                          tooltip: L.t(
                            'Generate new password',
                            'توليد كلمة مرور جديدة',
                          ),
                          onPressed: () => setState(
                            () => _passwordCtrl.text = _generatePassword(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: 0.8.h),
                Text(
                  L.t(
                    'Auto-generated — tap 🔄 to regenerate. SMS will open with credentials pre-filled.',
                    'مولّدة تلقائيًا — اضغط 🔄 لإعادة التوليد. ستفتح رسالة نصية ببيانات الدخول جاهزة.',
                  ),
                  style: TextStyle(color: Ax.muted, fontSize: 12.5.sp),
                ),

                SizedBox(height: 3.h),
                SizedBox(
                  width: double.infinity,
                  height: 6.h,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Ax.orange,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3.w),
                      ),
                    ),
                    onPressed: _saving ? null : () => _save(repo, adminUid),
                    child: _saving
                        ? const CircularProgressIndicator(color: Ax.ink)
                        : Text(
                            L.t(
                              'Create Account & Send SMS',
                              'إنشاء الحساب وإرسال SMS',
                            ),
                            style: TextStyle(
                              color: Ax.ink,
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label, {
    TextInputType keyboardType = TextInputType.text,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      style: TextStyle(color: Ax.ink, fontSize: 14.sp),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Ax.muted, fontSize: 12.sp),
        filled: true,
        fillColor: Ax.fill,
        contentPadding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(2.5.w),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
