import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../core/widgets/spinning_dumbbell.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';
import 'admin_checkin_view.dart';
import 'admin_subscription_plans_view.dart';
import '../../../machines/presentation/gym_machines_screen.dart';
import '../../../smart_workout/presentation/screens/gym_training_screen.dart';
import '../../../smart_workout/presentation/widgets/gym_missing_exercises_tile.dart';
import '../../../spotter/spotter_widgets.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';

part 'admin_more_view/coach_detail_sheet.dart';
part 'admin_more_view/assign_players_sheet.dart';
part 'admin_more_view/edit_coach_sheet.dart';
part 'admin_more_view/dumbbell_loader.dart';
part 'admin_more_view/invite_codes_sheet.dart';
part 'admin_more_view/invite_coach_sheet.dart';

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
              color: Hp.orange,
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
                  color: Hp.ink,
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
                color: Hp.orange.withValues(alpha: 0.15),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Hp.orange.withValues(alpha: 0.4),
                ),
              ),
              child: AppGlyph(
                PhosphorIconsDuotone.userPlus,
                color: Hp.orangeText,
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
          color: Hp.line,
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
              PhosphorIconsDuotone.gear,
              L.t('Gym Settings', 'إعدادات النادي'),
              L.t('Manage business details', 'إدارة بيانات النادي'),
              color: Hp.blue,
            ),
          ),
          Divider(color: Hp.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AdminSubscriptionPlansView(gymId: gymId),
              ),
            ),
            child: _buildSettingsRow(
              PhosphorIconsDuotone.identificationCard,
              L.t('Subscription Plans', 'خطط الاشتراك'),
              L.t(
                'Manage plan names, prices & durations',
                'إدارة أسماء الخطط والأسعار والمدد',
              ),
              color: Hp.orange,
            ),
          ),
          Divider(color: Hp.line, height: 3.h),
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
              PhosphorIconsDuotone.userCheck,
              L.t('Attendance / Check-in', 'الحضور / تسجيل الدخول'),
              L.t('Mark daily player attendance', 'تسجيل حضور اللاعبين اليومي'),
              color: Hp.good,
            ),
          ),
          Divider(color: Hp.line, height: 3.h),
          // Phone change requests go to NEXUS (the super admin decides) —
          // not to the gym any more, so there is no list here.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _showLanguageSheet(context, ref),
            child: _buildSettingsRow(
              PhosphorIconsDuotone.globe,
              ref.watch(localeProvider).languageCode == 'ar'
                  ? 'اللغة'
                  : 'Language',
              ref.watch(localeProvider).languageCode == 'ar'
                  ? 'العربية'
                  : 'English',
              color: const Color(0xFFAF7AFF),
            ),
          ),
          Divider(color: Hp.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => context.push('/contact_developer'),
            child: _buildSettingsRow(
              PhosphorIconsDuotone.headset,
              L.t('Contact the Developer', 'تواصل مع المطوّر'),
              L.t('Questions, ideas or a problem', 'استفسار، فكرة، أو مشكلة'),
              color: Hp.blue,
            ),
          ),
          Divider(color: Hp.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => launchUrl(Uri.parse('https://nexusjo.fit/privacy'),
                mode: LaunchMode.inAppBrowserView),
            child: _buildSettingsRow(
              PhosphorIconsDuotone.shieldWarning,
              L.t('Privacy Policy', 'سياسة الخصوصية'),
              L.t('How we handle your data', 'كيف نتعامل مع بياناتك'),
              color: Hp.good,
            ),
          ),
          Divider(color: Hp.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => launchUrl(Uri.parse('https://nexusjo.fit/terms'),
                mode: LaunchMode.inAppBrowserView),
            child: _buildSettingsRow(
              PhosphorIconsDuotone.fileText,
              L.t('Terms of Use', 'شروط الاستخدام'),
              L.t('Rules for using the app', 'قواعد استخدام التطبيق'),
              color: Hp.orange,
            ),
          ),
          Divider(color: Hp.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _signOutWithLoader(context, ref),
            child: SizedBox(
              width: double.infinity,
              child: Row(
                children: [
                  AppGlyph(
                    PhosphorIconsDuotone.signOut,
                    color: Hp.danger,
                    size: 20.sp,
                  ),
                  SizedBox(width: 3.w),
                  Text(
                    L.t('Sign Out', 'تسجيل الخروج'),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.danger,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Divider(color: Hp.line, height: 3.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _confirmDeleteAccount(context, ref),
            child: _buildSettingsRow(
              PhosphorIconsDuotone.trash,
              L.t('Delete Account', 'حذف الحساب'),
              L.t('Permanently delete your account', 'حذف حسابك وبياناتك نهائياً'),
              color: Hp.danger,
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
            leading: AppGlyph(
              selected
                  ? PhosphorIconsDuotone.radioButton
                  : PhosphorIconsDuotone.circle,
              color: selected ? Hp.orangeText : Hp.muted,
            ),
            title: Text(
              label,
              style: TextStyle(
                color: Hp.ink,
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
                  color: Hp.ink,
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
              color: Hp.danger,
              fontSize: 17.sp,
              fontWeight: FontWeight.w800),
        ),
        content: Text(
          L.t(
              'This permanently deletes your account and all your data. This cannot be undone.',
              'رح يُحذف حسابك وكل بياناتك نهائياً. لا يمكن التراجع عن هذا.'),
          style: TextStyle(color: Hp.inkSoft, fontSize: 14.sp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Cancel', 'إلغاء'),
                style: TextStyle(color: Hp.muted, fontSize: 15.sp)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('Delete', 'حذف'),
                style: TextStyle(
                    color: Hp.danger, fontSize: 15.sp)),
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
    DuoIcon icon,
    String title,
    String sub, {
    Color? color,
  }) {
    final c = color ?? Hp.ink;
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
          child: AppGlyph(icon, color: c, size: 18.sp),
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
                  color: Hp.ink,
                ),
              ),
              SizedBox(height: 0.4.h),
              Text(
                sub,
                style: TextStyle(
                  fontSize: 13.sp,
                  color: Hp.muted,
                ),
              ),
            ],
          ),
        ),
        AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true, color: Hp.muted, size: 18.sp),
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
                  color: Hp.muted,
                  letterSpacing: 0.5,
                ),
              ),
              coachesAsync.when(
                data: (coaches) => Text(
                  '${coaches.length} total',
                  style: TextStyle(
                    fontSize: 16.sp,
                    color: Hp.muted,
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
                      AppGlyph.emoji('👨‍💼', size: 36.sp),
                      SizedBox(height: 1.h),
                      Text(
                        L.t('No coaches yet', 'لا يوجد مدربون بعد'),
                        style: TextStyle(
                          color: Hp.muted,
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 0.5.h),
                      Text(
                        L.t('Tap + to invite a coach', 'اضغط + لدعوة مدرب'),
                        style: TextStyle(
                          color: Hp.muted,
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
              child: CircularProgressIndicator(color: Hp.danger),
            ),
          ),
          error: (e, _) => Center(
            child: Text(
              'Error: $e',
              style: const TextStyle(color: Hp.muted),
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
          border: Border.all(color: isActive ? Hp.line : Hp.orange.withValues(alpha: 0.5)),
          borderRadius: BorderRadius.circular(4.w),
          boxShadow: Hp.cardShadow,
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
                          ? Hp.good.withValues(alpha: 0.15)
                          : Hp.orange.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initials,
                      style: TextStyle(
                        fontSize: 24.sp,
                        fontWeight: FontWeight.w900,
                        color: isActive
                            ? Hp.goodText
                            : Hp.orangeText,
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
                            color: Hp.ink,
                          ),
                        ),
                        if (coach.email.isNotEmpty) ...[
                          SizedBox(height: 0.3.h),
                          Text(
                            coach.email,
                            style: TextStyle(
                              fontSize: 15.sp,
                              color: Hp.muted,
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
                          ? Hp.good.withValues(alpha: 0.15)
                          : Hp.orange.withValues(alpha: 0.15),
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
                            ? Hp.goodText
                            : Hp.orangeText,
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  AppGlyph(
                    PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                    color: Hp.muted,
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
                    color: Hp.line,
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
                    color: Hp.line,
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
                color: Hp.ink,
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
                color: Hp.muted,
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
