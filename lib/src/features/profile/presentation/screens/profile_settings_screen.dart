import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/logout_loader.dart';
import '../../../../core/widgets/spinning_dumbbell.dart';
import '../../../app_tour/tour_practice.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../smart_workout/presentation/widgets/excluded_exercises_sheet.dart';
import '../../../smart_workout/providers/exercise_prefs_provider.dart';
import '../../data/avatar_catalog.dart';
import '../../data/body_data.dart';
import '../../providers/ai_training_share_provider.dart';
import '../../providers/auto_reminders_provider.dart';
import '../../providers/body_metrics_provider.dart';
import '../../providers/daily_reminder_provider.dart';
import '../../providers/profile_provider.dart';

class ProfileSettingsScreen extends ConsumerWidget {
  const ProfileSettingsScreen({super.key});

  // Inverted from what it was.
  //
  // The page used to be #F5F5F7 with WHITE cards; the redesign is a white page
  // with #F5F5F7 cards. Every card on this screen reads `_surface` and every
  // field reads `_bg`, so swapping the two constants flips the whole screen at
  // once instead of touching forty call sites.
  // The page is the player palette's ice ground and every card is white
  // with the shared soft shadow — the same layering as the other player
  // screens. Fields keep the inset fill.
  static const _bg = Hp.fill;
  static const _surface = Colors.white;
  static const _primary = Hp.ink;
  static const _secondary = Hp.muted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: Hp.ground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildTopBar(context),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    _buildMiniProfile(context, ref),
                    _buildSettingsList(context, ref),
                    SizedBox(height: 4.h),
                    Text(
                      'NEXUS v$kAppVersion',
                      style: TextStyle(
                        fontSize: 12.sp,
                        color: Hp.faint,
                      ),
                    ),
                    SizedBox(height: 6.h),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.8.w, vertical: 1.5.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => context.pop(),
            child: Container(
              width: 11.w,
              height: 11.w,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: Hp.cardShadow,
              ),
              alignment: Alignment.center,
              child: AppGlyph(
                // Carries matchTextDirection and flips in Arabic. The old
                // arrow_back_ios_new_rounded does NOT.
                PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                size: 15.sp,
                color: _primary,
              ),
            ),
          ),
          Text(
            'settings_title'.tr(context),
            style: TextStyle(
              fontSize: 19.sp,
              fontWeight: FontWeight.w900,
              color: _primary,
              letterSpacing: -0.5,
            ),
          ),
          // Balances the back button so the title stays optically centred.
          SizedBox(width: 11.w),
        ],
      ),
    );
  }

  Widget _buildMiniProfile(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(profileUserProvider);

    return userAsync.when(
      loading: () => _profileShell(
        child: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, stackTrace) =>
          _profileShell(child: Text('could_not_load_profile'.tr(context))),
      data: (profile) {
        return _profileShell(
          child: Row(
            children: [
              // UserAvatar, not a hand-rolled circle.
              //
              // The old one built its own Container and read ONLY photoUrl, so
              // a user who picked one of the bundled avatars still saw their
              // initials here — the picture was saved, this screen just had no
              // idea the field existed. UserAvatar is the shared widget that
              // already knows the precedence (uploaded photo > chosen avatar >
              // initials) and is what every other screen draws.
              //
              // Display only: changing the picture lives in ONE place now, the
              // profile screen's avatar, which opens a picker offering both an
              // upload and the bundled set.
              UserAvatar(
                size: 16.w,
                photoUrl: profile['photoUrl'] as String?,
                avatarId: profile['avatarId'] as String?,
                initials: (profile['initials'] as String?) ?? '',
              ),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile['name'] as String,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18.sp,
                        fontWeight: FontWeight.w900,
                        color: _primary,
                        letterSpacing: -0.4,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      // Isolated: a Latin handle in an Arabic line had its
                      // "@" pushed to the wrong end.
                      '\u2066${profile['handle']}\u2069 · ${profile['gym']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w600,
                        color: _secondary,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _showEditProfileSheet(context, ref),
                child: Container(
                  width: 10.w,
                  height: 10.w,
                  decoration: const BoxDecoration(
                    color: Hp.orangeBg,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: AppGlyph(
                    PhosphorIconsDuotone.pencilSimple,
                    color: Hp.orangeText,
                    size: 15.sp,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _profileShell({required Widget child}) {
    return Builder(
      builder: (context) {
        return Container(
          margin: EdgeInsets.symmetric(horizontal: 4.8.w, vertical: 1.h),
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(5.w),
            boxShadow: Hp.cardShadow,
          ),
          child: child,
        );
      },
    );
  }

  Widget _buildSettingsList(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileUserProvider).asData?.value;
    final userModel = ref.watch(currentUserModelProvider).asData?.value;
    final metrics = ref.watch(bodyMetricsProvider).value ?? const BodyMetrics();

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.8.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Subscription details — moved here from the Profile screen.
          _buildGroupTitle('sub_card_title'.tr(context)),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.5.w, vertical: 2.h),
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(5.w),
              boxShadow: Hp.cardShadow,
            ),
            child: _buildSubscriptionDetails(context, ref),
          ),
          _buildGroupTitle('account'.tr(context)),
          _buildSettingsGroup([
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.user,
              bg: Hp.fill,
              iconColor: Hp.orange,
              label: 'edit_profile'.tr(context),
              onTap: () => _showEditProfileSheet(context, ref),
            ),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.storefront,
              bg: Hp.fill,
              iconColor: Hp.orange,
              label: 'my_gym'.tr(context),
              val:
                  profile?['gym'] as String? ??
                  userModel?.gymId ??
                  'none'.tr(context),
            ),
          ]),
          _buildGroupTitle('profile_data'.tr(context)),
          _buildSettingsGroup([
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.cake,
              bg: Hp.fill,
              iconColor: Hp.orange,
              label: 'age'.tr(context),
              val: metrics.age <= 0
                  ? 'required'.tr(context)
                  : '${metrics.age} ${'years_short'.tr(context)}',
            ),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.flag,
              bg: Hp.fill,
              iconColor: Hp.orange,
              label: 'goal'.tr(context),
              val: canonicalBodyGoal(metrics.goal).isEmpty
                  ? 'required'.tr(context)
                  : bodyGoalLabel(metrics.goal),
            ),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.barbell,
              bg: Hp.fill,
              iconColor: Hp.goodText,
              label: 'experience_level'.tr(context),
              val: bodyLevelLabel(metrics.experienceLevel),
            ),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.genderIntersex,
              bg: Hp.fill,
              iconColor: Hp.orange,
              label: 'gender'.tr(context),
              val: _displayChoice(context, metrics.gender),
            ),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.deviceMobile,
              bg: Hp.fill,
              iconColor: Hp.orange,
              label: 'phone'.tr(context),
              val: userModel?.phone ?? 'not_set'.tr(context),
            ),
            // Food allergies — copied onto every meal order, so the kitchen is
            // told without the player re-typing it each time (and forgetting
            // the once it matters). The meal market warns before ordering a
            // dish that mentions one.
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.forkKnife,
              bg: Hp.fill,
              iconColor: Hp.danger,
              label: L.t('Food allergies', 'الحساسية من الأكل'),
              val: (userModel?.allergies ?? '').trim().isEmpty
                  ? L.t('None', 'ما في')
                  : userModel!.allergies.trim(),
              onTap: () => _AllergiesSheet.show(context, userModel?.allergies ?? ''),
            ),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.identificationCard,
              bg: Hp.fill,
              iconColor: Hp.orange,
              label: 'role'.tr(context),
              val: userModel?.role?.tr(context) ?? 'not_set'.tr(context),
            ),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.shieldCheck,
              bg: Hp.fill,
              iconColor: Hp.goodText,
              label: 'email_verified'.tr(context),
              val: userModel?.emailVerified ?? false
                  ? 'yes'.tr(context)
                  : 'no'.tr(context),
            ),
          ]),
          _buildGroupTitle('app_settings'.tr(context)),
          _buildSettingsGroup([
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.globe,
              bg: Hp.fill,
              iconColor: Hp.orange,
              label: 'settings_language'.tr(context),
              val: ref.watch(localeProvider).languageCode == 'ar'
                  ? 'settings_arabic'.tr(context)
                  : 'settings_english'.tr(context),
              onTap: () {
                _showLanguageSheet(context, ref);
              },
            ),
            // Training weights in kg or lb — shown and typed in this unit,
            // always saved in kg. The same switch sits on the workout screen.
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.barbell,
              bg: Hp.fill,
              iconColor: Hp.orange,
              label: L.t('Training weight unit', 'وحدة أوزان التمارين'),
              trailing: const WeightUnitToggle(),
            ),
            // Exercises that left the app's plan (pain, not at the gym) and
            // sore areas being rested — each can be brought back here.
            Builder(builder: (context) {
              final prefs = ref.watch(exercisePrefsProvider).asData?.value;
              final n = (prefs?.excluded.length ?? 0) +
                  (prefs?.activeRegions(DateTime.now()).length ?? 0);
              return _buildSettingsRow(
                icon: PhosphorIconsDuotone.prohibit,
                bg: Hp.fill,
                iconColor: Hp.orange,
                label: L.t('Taken out of my plan', 'تمارين شلتها من خطتي'),
                val: n == 0 ? L.t('None', 'ولا إشي') : '$n',
                onTap: () => ExcludedExercisesSheet.show(context),
              );
            }),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.heart,
              bg: Hp.fill,
              iconColor: Hp.faint,
              label: 'favorites'.tr(context),
              onTap: () {
                context.push('/favorites');
              },
            ),
            Builder(builder: (context) {
              final reminder = ref.watch(dailyReminderProvider);
              return _buildSettingsRow(
                icon: PhosphorIconsDuotone.bellRinging,
                bg: Hp.fill,
                iconColor: Hp.orange,
                label: 'daily_reminder'.tr(context),
                val: reminder != null
                    ? 'daily_reminder_set_at'
                        .trP(context, {'time': reminder.format(context)})
                    : 'daily_reminder_off'.tr(context),
                onTap: () => _showDailyReminderSheet(context, ref),
              );
            }),
            // Master switch for the reminders the app schedules on the
            // player's behalf (meal times from a plan, training days without a
            // chosen hour). Reminders the player sets by hand — the row above,
            // a meal time they picked — are unaffected and always fire.
            Consumer(builder: (context, ref, _) {
              final enabled = ref.watch(autoRemindersEnabledProvider);
              return _buildSettingsRow(
                icon: PhosphorIconsDuotone.alarm,
                bg: Hp.fill,
                iconColor: Hp.goodText,
                label: L.t('Automatic reminders', 'التذكيرات التلقائية'),
                val: enabled
                    ? L.t('On', 'مفعّلة')
                    : L.t('Off', 'متوقفة'),
                onTap: () => ref
                    .read(autoRemindersEnabledProvider.notifier)
                    .toggle(),
              );
            }),
            // The player's opt-in to letting NEXUS keep the AI's answers to
            // them as training data for its own model (training_log.js on
            // the server keeps nothing without it). Off until turned on.
            Consumer(builder: (context, ref, _) {
              final share =
                  ref.watch(aiTrainingShareProvider).value ?? false;
              return _buildSettingsRow(
                icon: PhosphorIconsDuotone.sparkle,
                bg: Hp.fill,
                iconColor: Hp.orange,
                label: L.t('Help improve NEXUS AI', 'ساعد بتحسين ذكاء NEXUS'),
                val: share ? L.t('On', 'مفعّل') : L.t('Off', 'متوقف'),
                onTap: () => _toggleAiTrainingShare(context, ref, !share),
              );
            }),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.compass,
              bg: Hp.fill,
              iconColor: Hp.orange,
              label: L.t('NEXUS tour', 'جولة NEXUS'),
              onTap: () => startTour(context, ref),
            ),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.headset,
              bg: Hp.fill,
              iconColor: Hp.orange,
              label: L.t('Contact the Developer', 'تواصل مع المطوّر'),
              onTap: () => context.push('/contact_developer'),
            ),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.chats,
              bg: Hp.fill,
              iconColor: Hp.blueText,
              label: L.t('Live support chat', 'محادثة مباشرة مع الدعم'),
              onTap: () => context.push('/support_chat'),
            ),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.chatCenteredText,
              bg: Hp.fill,
              iconColor: Hp.danger,
              label: L.t('Feedback & Support', 'الملاحظات والدعم'),
              onTap: () => context.push('/feedback'),
            ),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.plus,
              bg: Hp.fill,
              iconColor: Hp.goodText,
              label: L.t('Suggest an exercise or food', 'اقترح تمرين أو طعام'),
              onTap: () => context.push('/my_submissions'),
            ),
          ]),
          SizedBox(height: 1.h),
          // ── Legal (required by App Store / Google Play) ──────────────────
          _buildSettingsGroup([
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.shieldWarning,
              bg: Hp.fill,
              iconColor: Hp.goodText,
              label: L.t('Privacy Policy', 'سياسة الخصوصية'),
              onTap: () => _openUrl(context, 'https://nexusjo.fit/privacy'),
            ),
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.fileText,
              bg: Hp.fill,
              iconColor: Hp.orange,
              label: L.t('Terms of Use', 'شروط الاستخدام'),
              onTap: () => _openUrl(context, 'https://nexusjo.fit/terms'),
            ),
          ]),
          SizedBox(height: 1.h),
          _buildSettingsGroup([
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.signOut,
              bg: Hp.fill,
              iconColor: Hp.danger,
              label: 'logout'.tr(context),
              isDanger: true,
              onTap: () => runSignOutWithLoader(
                context: context,
                message: 'logging_out'.tr(context),
                signOut: () => ref.read(authRepositoryProvider).signOut(),
                onDone: () => context.go('/onboarding'),
              ),
            ),
          ]),
          SizedBox(height: 1.h),
          _buildSettingsGroup([
            _buildSettingsRow(
              icon: PhosphorIconsDuotone.trash,
              bg: Hp.fill,
              iconColor: Hp.danger,
              label: 'delete_account'.tr(context),
              isDanger: true,
              onTap: () async {
                // Required by Google Play / App Store: users must be able to
                // delete their own account from inside the app.
                final confirmed = await showDialog<bool>(
                  context: context,
                  barrierColor: Colors.black.withValues(alpha: 0.7),
                  builder: (dctx) => AlertDialog(
                    backgroundColor: Hp.ink,
                    title: Text(
                      'delete_account'.tr(context),
                      style: const TextStyle(
                        color: Hp.danger,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    content: Text(
                      'delete_account_warning'.tr(context),
                      style: const TextStyle(color: Colors.white70),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dctx, false),
                        child: Text(
                          'cancel'.tr(context),
                          style: const TextStyle(color: Colors.white54),
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(dctx, true),
                        child: Text(
                          'delete_account_confirm'.tr(context),
                          style: const TextStyle(
                            color: Hp.danger,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
                if (confirmed != true || !context.mounted) return;

                unawaited(showDialog(
                  context: context,
                  barrierDismissible: false,
                  barrierColor: Colors.black.withValues(alpha: 0.7),
                  builder: (_) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SpinningDumbbell(size: 48, boxSize: 64),
                        const SizedBox(height: 16),
                        Text(
                          'deleting_account'.tr(context),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ),
                  ),
                ));

                try {
                  await ref.read(authRepositoryProvider).deleteMyAccount();
                  if (context.mounted) {
                    Navigator.of(context, rootNavigator: true).pop();
                    context.go('/onboarding');
                  }
                } catch (e) {
                  if (context.mounted) {
                    Navigator.of(context, rootNavigator: true).pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('delete_account_error'.tr(context)),
                      ),
                    );
                  }
                }
              },
            ),
          ]),
        ],
      ),
    );
  }

  /// Subscription details — reads the live user document. Same content that
  /// used to live on the Profile screen.
  Widget _buildSubscriptionDetails(BuildContext context, WidgetRef ref) {
    final userModel = ref.watch(currentUserModelProvider).asData?.value;
    final plan = userModel?.subscriptionPlan?.trim();
    final start = userModel?.subscriptionStart;
    final end = userModel?.subscriptionEnd;
    final paid = userModel?.amountPaid ?? 0.0;
    final remaining = userModel?.amountRemaining ?? 0.0;
    final hasSub = end != null;
    final now = DateTime.now();
    final daysLeft = end == null
        ? null
        : (end.isBefore(now) ? -1 : end.difference(now).inDays);
    final expired = daysLeft != null && daysLeft < 0;
    final dateFmt = DateFormat('yyyy/MM/dd');

    // Three states, three of the shared tokens — not three ad-hoc hexes. The
    // expired case used #E53935 while the rest of this screen said #FF3B30
    // for the same idea.
    final Color statusColor;
    final DuoIcon statusIcon;
    final String statusText;
    if (!hasSub) {
      statusColor = Hp.muted;
      statusIcon = PhosphorIconsDuotone.minusCircle;
      statusText = 'sub_card_none'.tr(context);
    } else if (expired) {
      statusColor = Hp.danger;
      statusIcon = PhosphorIconsDuotone.warningCircle;
      statusText = 'sub_card_expired'.tr(context);
    } else {
      statusColor = Hp.goodText;
      statusIcon = PhosphorIconsDuotone.checkCircle;
      statusText = 'sub_card_active'.tr(context);
    }

    Widget infoRow(String labelKey, String value, {Color? valueColor}) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 0.7.h),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              labelKey.tr(context),
              style: TextStyle(
                fontSize: 13.sp,
                color: _secondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(width: 3.w),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 14.sp,
                  color: valueColor ?? _primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.6.h),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppGlyph(statusIcon, size: 13.sp, color: statusColor),
                SizedBox(width: 1.4.w),
                Text(
                  statusText,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w900,
                    color: statusColor,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (hasSub) ...[
          SizedBox(height: 1.5.h),
          if (plan != null && plan.isNotEmpty) infoRow('sub_card_plan', plan),
          if (start != null) infoRow('sub_card_start', dateFmt.format(start)),
          infoRow('sub_card_end', dateFmt.format(end)),
          infoRow(
            'sub_card_days_left',
            '${expired ? 0 : (daysLeft ?? 0)} ${'days'.tr(context)}',
            valueColor: expired ? Hp.danger : _primary,
          ),
          // White hairline, not #ECECEC — which is nearly the card's own
          // colour now that the page and cards are inverted.
          Divider(height: 2.5.h, thickness: 1, color: Hp.line),
          // Isolated LTR: "JD 13" read backwards in an Arabic row.
          infoRow('sub_card_paid', '\u2066${paid.toStringAsFixed(0)} JD\u2069',
              valueColor: Hp.goodText),
          infoRow('sub_card_remaining', '\u2066${remaining.toStringAsFixed(0)} JD\u2069',
              valueColor:
                  remaining > 0 ? Hp.danger : Hp.goodText),
        ],
      ],
    );
  }

  Widget _buildGroupTitle(String title) {
    return Padding(
      padding: EdgeInsets.fromLTRB(1.w, 3.h, 1.w, 1.4.h),
      child: Text(
        title,
        // A heading at the same 17.sp the rest of the redesign uses, not a
        // 13.sp grey caption. The old size made every group label read as a
        // footnote for the card ABOVE it rather than a title for the one
        // below.
        style: TextStyle(
          fontSize: 17.sp,
          fontWeight: FontWeight.w900,
          color: _primary,
          letterSpacing: -0.4,
        ),
      ),
    );
  }

  Widget _buildSettingsGroup(List<Widget> children) {
    return Builder(
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(5.w),
            boxShadow: Hp.cardShadow,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: children.asMap().entries.map((entry) {
              final isLast = entry.key == children.length - 1;
              return Column(
                children: [
                  entry.value,
                  // White hairline on the card fill. It used to be `_bg` —
                  // which, since the page/card inversion, is the SAME colour
                  // as the card, so the dividers had silently disappeared.
                  if (!isLast)
                    Padding(
                      padding: EdgeInsetsDirectional.only(start: 16.w),
                      child: Container(height: 1, color: Hp.line),
                    ),
                ],
              );
            }).toList(),
          ),
        );
      },
    );
  }

  /// Turning it on first says what is kept and what is not; turning it off
  /// is one tap.
  Future<void> _toggleAiTrainingShare(
    BuildContext context,
    WidgetRef ref,
    bool share,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    if (share) {
      final ok = await showDialog<bool>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.7),
        builder: (dctx) => AlertDialog(
          backgroundColor: Hp.ink,
          title: Text(
            L.t('Help improve NEXUS AI', 'ساعد بتحسين ذكاء NEXUS'),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            L.t(
              'NEXUS will keep the AI\'s answers to you (workout and meal '
                  'plans, AI tracking and coach chat), with what the app sent '
                  'for them, to teach its own AI. Names are removed and your '
                  'account is never stored with them. Photos are never kept. '
                  'You can turn this off any time.',
              'رح يحتفظ NEXUS بأجوبة الذكاء إلك (خطط التمرين والأكل، التتبع '
                  'الذكي وشات المدرب) مع اللي بعته التطبيق، عشان يعلّم ذكاءه '
                  'الخاص. الأسامي بتنشال وحسابك ما بينحفظ معها، والصور ما '
                  'بتنحفظ أبداً. بتقدر توقفها بأي وقت.',
            ),
            style: const TextStyle(color: Colors.white70),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dctx, false),
              child: Text(
                'cancel'.tr(context),
                style: const TextStyle(color: Colors.white54),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dctx, true),
              child: Text(
                L.t('Turn on', 'شغّلها'),
                style: const TextStyle(
                  color: Hp.orange,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await setAiTrainingShare(uid, share);
    } catch (_) {
      if (context.mounted) {
        AppSnackbar.error(
          context,
          L.t('Could not save, try again', 'ما زبط الحفظ، جرّب كمان مرة'),
        );
      }
    }
  }

  Widget _buildSettingsRow({
    required DuoIcon icon,
    required Color bg,
    required Color iconColor,
    required String label,
    String? val,
    bool isDanger = false,
    VoidCallback? onTap,
    Widget? trailing,
  }) {
    // Does pressing this row DO anything?
    //
    // This is the one distinction the list has to make and, until now, the
    // only thing carrying it was a 12sp arrow in #D1D1D6 — a colour four
    // steps off the background it sat on. Everything else about a read-only
    // row was identical to a button: same white tile, same orange glyph, same
    // heavy ink label. A fact was dressed as a command.
    //
    // A row with a switch has no onTap but is still interactive, so it counts.
    final interactive = onTap != null || trailing != null;

    return Builder(
      builder: (context) {
        return InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4.w),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.7.h),
            child: Row(
              children: [
                // One white tile, one orange glyph — not a different tint per
                // row.
                //
                // The old set had blue, green, orange, purple and more, none
                // of which meant anything: they were decoration on a list
                // where every row does the same KIND of thing. The hub keeps
                // its nine colours because there they distinguish nine tools;
                // here they only added noise.
                //
                // `bg` and `iconColor` stay in the signature so the forty
                // call sites don't all have to change in one commit.
                //
                // The TILE is the affordance. A raised white square reads as
                // something to press; a bare glyph on the group's own fill
                // reads as a label. Read-only rows keep the glyph and lose the
                // tile, and the 10.w box stays either way so every label in
                // the group still starts on the same line.
                SizedBox(
                  width: 10.w,
                  height: 10.w,
                  child: interactive
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                            color: isDanger ? Hp.dangerBg : Hp.orangeBg,
                            borderRadius: BorderRadius.circular(3.w),
                          ),
                          child: Center(
                            child: AppGlyph(
                              icon,
                              color: isDanger
                                  ? Hp.danger
                                  : Hp.orangeText,
                              size: 16.sp,
                            ),
                          ),
                        )
                      : Center(
                          child: AppGlyph(
                            icon,
                            color: Hp.faint,
                            size: 16.sp,
                          ),
                        ),
                ),
                SizedBox(width: 3.5.w),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5.sp,
                      // On an action row the LABEL is the point — it names
                      // what will happen. On an info row the label is only the
                      // question and the value is the answer, so it steps back
                      // and lets the value below carry the weight.
                      fontWeight: interactive
                          ? FontWeight.w800
                          : FontWeight.w600,
                      color: isDanger
                          ? Hp.danger
                          : interactive
                          ? _primary
                          : _secondary,
                      height: 1.3,
                    ),
                  ),
                ),
                if (val != null) ...[
                  SizedBox(width: 2.w),
                  Flexible(
                    child: Text(
                      val,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: interactive ? 13.sp : 14.sp,
                        // The inverse of the label. "Gamma" or "26 years" is
                        // the actual content of an info row; "Upload" on an
                        // action row is only a hint about what the tap does.
                        fontWeight: interactive
                            ? FontWeight.w600
                            : FontWeight.w800,
                        color: interactive ? _secondary : _primary,
                      ),
                    ),
                  ),
                ],
                if (trailing != null)
                  trailing
                else if (onTap != null && !isDanger) ...[
                  SizedBox(width: 2.w),
                  AppGlyph(
                    // chevron_right_rounded does NOT carry
                    // matchTextDirection — it pointed right in Arabic, into
                    // the row instead of out of it.
                    PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                    // Was Hp.line, which is the hairline colour —
                    // it read as a scratch, not as a direction.
                    color: Hp.muted,
                    size: 13.sp,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showDailyReminderSheet(BuildContext context, WidgetRef ref) async {
    final current = ref.read(dailyReminderProvider);
    await showModalBottomSheet(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
          decoration: const BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 12.w,
                  height: 0.6.h,
                  decoration: BoxDecoration(
                    color: Hp.line,
                    borderRadius: BorderRadius.circular(1.w),
                  ),
                ),
              ),
              SizedBox(height: 3.h),
              Text(
                'daily_reminder'.tr(context),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  color: _primary,
                ),
              ),
              SizedBox(height: 1.h),
              Text(
                'daily_reminder_desc'.tr(context),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.sp, color: _secondary),
              ),
              SizedBox(height: 2.5.h),
              ListTile(
                leading: const AppGlyph(PhosphorIconsDuotone.clock, color: _primary),
                title: Text(
                  'daily_reminder_choose_time'.tr(context),
                  style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w700),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: current ?? const TimeOfDay(hour: 9, minute: 0),
                  );
                  if (picked == null) return;
                  await ref.read(dailyReminderProvider.notifier).setReminder(picked);
                  if (context.mounted) {
                    _showSnack(
                      context,
                      'daily_reminder_set_at'
                          .trP(context, {'time': picked.format(context)}),
                    );
                  }
                },
              ),
              if (current != null) ...[
                const Divider(color: _bg),
                ListTile(
                  leading: const AppGlyph(PhosphorIconsDuotone.bellSlash, color: Hp.danger),
                  title: Text(
                    'daily_reminder_turn_off'.tr(context),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.danger,
                    ),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await ref.read(dailyReminderProvider.notifier).setReminder(null);
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  void _showLanguageSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 5.h),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 12.w,
                  height: 0.6.h,
                  decoration: BoxDecoration(
                    color: Hp.line,
                    borderRadius: BorderRadius.circular(1.w),
                  ),
                ),
              ),
              SizedBox(height: 3.h),
              Text(
                'settings_language'.tr(context),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  color: _primary,
                ),
              ),
              SizedBox(height: 3.h),
              ListTile(
                title: Text(
                  'settings_english'.tr(context),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                trailing: ref.watch(localeProvider).languageCode == 'en'
                    ? const AppGlyph(PhosphorIconsDuotone.check, color: Hp.goodText)
                    : null,
                onTap: () {
                  ref
                      .read(localeProvider.notifier)
                      .setLocale(const Locale('en'));
                  Navigator.pop(ctx);
                },
              ),
              const Divider(color: _bg),
              ListTile(
                title: Text(
                  'settings_arabic'.tr(context),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                trailing: ref.watch(localeProvider).languageCode == 'ar'
                    ? const AppGlyph(PhosphorIconsDuotone.check, color: Hp.goodText)
                    : null,
                onTap: () {
                  ref
                      .read(localeProvider.notifier)
                      .setLocale(const Locale('ar'));
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _showEditProfileSheet(BuildContext context, WidgetRef ref) {
    final userModel = ref.read(currentUserModelProvider).asData?.value;
    final currentMetrics = ref.read(bodyMetricsProvider).value ?? const BodyMetrics();
    final firstNameCtrl = TextEditingController(
      text: userModel?.firstName ?? '',
    );
    final lastNameCtrl = TextEditingController(text: userModel?.lastName ?? '');
    final originalPhone = userModel?.phone ?? '';
    final phoneCtrl = TextEditingController(text: originalPhone);
    final otpCtrl = TextEditingController();
    final weightCtrl = TextEditingController(
      text: _metricText(currentMetrics.weight),
    );
    final heightCtrl = TextEditingController(
      text: _metricText(currentMetrics.height),
    );
    final bodyFatCtrl = TextEditingController(
      text: _metricText(currentMetrics.bodyFat),
    );
    final muscleCtrl = TextEditingController(
      text: _metricText(currentMetrics.muscleMass),
    );
    final birthDateCtrl = TextEditingController(
      text: currentMetrics.dateOfBirth,
    );
    final ageCtrl = TextEditingController(
      text: currentMetrics.age <= 0 ? '' : currentMetrics.age.toString(),
    );
    // The one goal list (body_data.dart) — whatever an older screen saved
    // ('muscle_gain', 'maintain', 'get_fit'…) lands on one of the five.
    final g0 = canonicalBodyGoal(currentMetrics.goal);
    String? selectedGoal = g0.isEmpty ? null : g0;
    String? selectedExperienceLevel = _normalizedChoice(
      currentMetrics.experienceLevel,
      _experienceOptions.keys,
    );
    String? selectedGender = _normalizedChoice(
      currentMetrics.gender,
      _genderOptions.keys,
    );
    String error = '';
    String? verificationId;
    String? otpError;
    bool otpSent = false;
    bool phoneVerified = true;
    bool sendingOtp = false;
    bool saving = false;
    bool verifyingOtp = false;

    bool phoneChanged() =>
        phoneKey(normalizePhone(phoneCtrl.text)) !=
        phoneKey(normalizePhone(originalPhone));

    Future<void> sendOtp(StateSetter setState) async {
      final normalizedPhone = normalizePhone(phoneCtrl.text);
      if (!_isValidPhoneFormat(normalizedPhone)) {
        setState(() => otpError = 'phone_invalid_format'.tr(context));
        return;
      }
      setState(() {
        sendingOtp = true;
        otpError = null;
      });
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: normalizedPhone,
        verificationCompleted: (credential) async {
          await FirebaseAuth.instance.currentUser?.updatePhoneNumber(
            credential,
          );
          setState(() {
            phoneVerified = true;
            sendingOtp = false;
            otpError = null;
          });
        },
        verificationFailed: (e) {
          setState(() {
            sendingOtp = false;
            otpError = e.message ?? 'auth_unexpected_error'.tr(context);
          });
        },
        codeSent: (id, _) {
          setState(() {
            verificationId = id;
            otpSent = true;
            sendingOtp = false;
          });
        },
        codeAutoRetrievalTimeout: (id) => verificationId = id,
      );
    }

    Future<void> verifyOtp(StateSetter setState) async {
      final id = verificationId;
      if (id == null || otpCtrl.text.trim().isEmpty) {
        setState(() => otpError = 'auth_required'.tr(context));
        return;
      }
      setState(() {
        verifyingOtp = true;
        otpError = null;
      });
      try {
        final credential = PhoneAuthProvider.credential(
          verificationId: id,
          smsCode: otpCtrl.text.trim(),
        );
        await FirebaseAuth.instance.currentUser?.updatePhoneNumber(credential);
        setState(() {
          verifyingOtp = false;
          phoneVerified = true;
        });
      } on FirebaseAuthException catch (e) {
        setState(() {
          verifyingOtp = false;
          otpError = e.message ?? 'auth_unexpected_error'.tr(context);
        });
      }
    }

    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            return Container(
              height: 88.h,
              padding: EdgeInsets.fromLTRB(
                5.w,
                2.h,
                5.w,
                MediaQuery.of(ctx).viewInsets.bottom +
                    MediaQuery.of(ctx).viewPadding.bottom +
                    2.h,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 12.w,
                      height: 0.6.h,
                      decoration: BoxDecoration(
                        color: Hp.line,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  SizedBox(height: 2.h),
                  // The avatar sits at the top of the form, the way the
                  // reference does — so the thing you're editing is visible
                  // while you edit it, instead of only on the screen behind.
                  Center(child: _sheetAvatar(context, ref)),
                  SizedBox(height: 1.5.h),
                  Center(
                    child: Text(
                      'edit_profile'.tr(context),
                      style: TextStyle(
                        fontSize: 21.sp,
                        fontWeight: FontWeight.w900,
                        color: _primary,
                        letterSpacing: -0.6,
                      ),
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Center(
                    child: Text(
                      'required_body_data_desc'.tr(context),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w600,
                        color: _secondary,
                        height: 1.5,
                      ),
                    ),
                  ),
                  SizedBox(height: 2.5.h),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          _buildTextInput(
                            'first_name'.tr(context),
                            firstNameCtrl,
                            prefixIcon: PhosphorIconsDuotone.user,
                          ),
                          SizedBox(height: 1.5.h),
                          _buildTextInput(
                            'last_name'.tr(context),
                            lastNameCtrl,
                            prefixIcon: PhosphorIconsDuotone.identificationCard,
                          ),
                          SizedBox(height: 1.5.h),
                          _buildTextInput(
                            'phone'.tr(context),
                            phoneCtrl,
                            prefixIcon: PhosphorIconsDuotone.phone,
                            keyboardType: TextInputType.phone,
                            onChanged: (_) => setState(() {
                              phoneVerified = !phoneChanged();
                              otpSent = false;
                              verificationId = null;
                              otpError = null;
                            }),
                          ),
                          if (phoneChanged() && !phoneVerified) ...[
                            SizedBox(height: 1.h),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: sendingOtp
                                        ? null
                                        : () => sendOtp(setState),
                                    icon: sendingOtp
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const AppGlyph(PhosphorIconsDuotone.chatCircleText),
                                    label: Text('send_otp'.tr(context)),
                                  ),
                                ),
                              ],
                            ),
                            if (otpSent) ...[
                              SizedBox(height: 1.h),
                              Row(
                                children: [
                                  Expanded(
                                    child: _buildTextInput(
                                      'otp_code'.tr(context),
                                      otpCtrl,
                                      keyboardType: TextInputType.number,
                                    ),
                                  ),
                                  SizedBox(width: 2.w),
                                  ElevatedButton(
                                    onPressed: verifyingOtp
                                        ? null
                                        : () => verifyOtp(setState),
                                    child: verifyingOtp
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Text('verify'.tr(context)),
                                  ),
                                ],
                              ),
                            ],
                            if (otpError != null) ...[
                              SizedBox(height: 0.8.h),
                              Text(
                                otpError!,
                                style: TextStyle(
                                  color: Hp.danger,
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ],
                          SizedBox(height: 2.h),
                          Row(
                            children: [
                              Expanded(
                                child: _buildTextInput(
                                  'weight_kg_req'.tr(context),
                                  weightCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildTextInput(
                                  'height_cm_req'.tr(context),
                                  heightCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 1.5.h),
                          Row(
                            children: [
                              Expanded(
                                child: _buildTextInput(
                                  'body_fat_pct_req'.tr(context),
                                  bodyFatCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildTextInput(
                                  'muscle_kg_req'.tr(context),
                                  muscleCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 1.5.h),
                          _buildTextInput(
                            'age_req'.tr(context),
                            ageCtrl,
                            keyboardType: TextInputType.number,
                          ),
                          SizedBox(height: 1.5.h),
                          _buildTextInput(
                            'birth_date_req'.tr(context),
                            birthDateCtrl,
                            readOnly: true,
                            suffixIcon: PhosphorIconsDuotone.calendar,
                            onTap: () async {
                              final existing = DateTime.tryParse(
                                birthDateCtrl.text,
                              );
                              final selected = await showDatePicker(
                                context: ctx,
                                initialDate:
                                    existing ??
                                    DateTime(DateTime.now().year - 25),
                                firstDate: DateTime(1940),
                                lastDate: DateTime.now(),
                              );
                              if (selected == null) return;
                              final value = _dateText(selected);
                              setState(() {
                                birthDateCtrl.text = value;
                                ageCtrl.text = _ageFromDate(
                                  selected,
                                ).toString();
                              });
                            },
                          ),
                          SizedBox(height: 1.5.h),
                          _buildDropdownInput(
                            context: context,
                            label: 'goal_req'.tr(context),
                            value: selectedGoal,
                            options: _goalOptions,
                            labelOf: bodyGoalLabel,
                            onChanged: (value) =>
                                setState(() => selectedGoal = value),
                          ),
                          SizedBox(height: 1.5.h),
                          _buildDropdownInput(
                            context: context,
                            label: 'experience_level_req'.tr(context),
                            value: selectedExperienceLevel,
                            options: _experienceOptions,
                            onChanged: (value) =>
                                setState(() => selectedExperienceLevel = value),
                          ),
                          SizedBox(height: 1.5.h),
                          _buildDropdownInput(
                            context: context,
                            label: 'gender_req'.tr(context),
                            value: selectedGender,
                            options: _genderOptions,
                            onChanged: (value) =>
                                setState(() => selectedGender = value),
                          ),
                          if (error.isNotEmpty) ...[
                            SizedBox(height: 1.5.h),
                            Text(
                              error,
                              style: TextStyle(
                                color: Hp.danger,
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                          SizedBox(height: 2.h),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      // Disabled while a save is in flight so the request can't
                      // be fired twice by an impatient double-tap.
                      onPressed: saving
                          ? null
                          : () async {
                        final weight = double.tryParse(weightCtrl.text.trim());
                        final height = double.tryParse(heightCtrl.text.trim());
                        final bodyFat = double.tryParse(
                          bodyFatCtrl.text.trim(),
                        );
                        final muscleMass = double.tryParse(
                          muscleCtrl.text.trim(),
                        );
                        final age = int.tryParse(ageCtrl.text.trim());
                        final dateOfBirth = birthDateCtrl.text.trim();
                        final goal = selectedGoal;
                        final experienceLevel = selectedExperienceLevel;
                        final gender = selectedGender;

                        if (weight == null ||
                            weight <= 0 ||
                            height == null ||
                            height <= 0 ||
                            // Body fat and muscle mass are optional: most
                            // members don't know them, and requiring them
                            // meant the sheet could not be saved at all.
                            age == null ||
                            age <= 0 ||
                            DateTime.tryParse(dateOfBirth) == null ||
                            goal == null ||
                            experienceLevel == null ||
                            gender == null) {
                          setState(() {
                            error = 'fill_required_profile_fields'.tr(context);
                          });
                          return;
                        }
                        if (phoneChanged() && !phoneVerified) {
                          setState(() {
                            error = 'phone_verification_required'.tr(context);
                          });
                          return;
                        }

                        // Show the loading state and clear any prior error.
                        setState(() {
                          saving = true;
                          error = '';
                        });

                        try {
                          await ref
                              .read(authRepositoryProvider)
                              .updateCurrentUserProfile(
                                AuthProfileInput(
                                  firstName: firstNameCtrl.text.trim(),
                                  lastName: lastNameCtrl.text.trim(),
                                  phone: normalizePhone(phoneCtrl.text),
                                ),
                              );
                          await ref
                              .read(bodyMetricsProvider.notifier)
                              .updateProfileMetrics(
                                weight: weight,
                                height: height,
                                bodyFat: bodyFat ?? currentMetrics.bodyFat,
                                muscleMass:
                                    muscleMass ?? currentMetrics.muscleMass,
                                age: age,
                                dateOfBirth: dateOfBirth,
                                goal: goal,
                                gender: gender,
                                experienceLevel: experienceLevel,
                              );
                          // Saving the sheet is confirming the numbers.
                          final me = FirebaseAuth.instance.currentUser?.uid;
                          if (me != null) {
                            try {
                              await markBodyDataConfirmed(me);
                            } catch (e, st) {
                              reportSilentError(e, st, 'profile.confirmBodyData');
                            }
                          }
                          // NOTE: do NOT invalidate bodyMetricsProvider here.
                          // updateProfileMetrics already pushed the new values
                          // into the notifier's state; invalidating discards
                          // that fresh state and rebuilds the provider from its
                          // local cache / Firestore stream, which could flash
                          // (or stick on) the OLD values — that's why edited
                          // weight/height appeared "unchanged". currentUser and
                          // profileUser are live streams and refresh on their
                          // own, so no manual invalidation is needed.
                          if (ctx.mounted) ctx.pop();
                          if (context.mounted) {
                            _showSnack(context, 'profile_saved'.tr(context));
                          }
                        } catch (e) {
                          // Keep the sheet open, drop the spinner, and surface
                          // the failure so the coach/player can retry.
                          setState(() {
                            saving = false;
                            error = 'profile_save_failed'.tr(context);
                          });
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Hp.orange,
                        disabledBackgroundColor:
                            Hp.orange.withValues(alpha: 0.35),
                        padding: EdgeInsets.symmetric(vertical: 2.h),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99),
                        ),
                        elevation: 0,
                      ),
                      child: saving
                          ? SizedBox(
                              height: 2.6.h,
                              width: 2.6.h,
                              child: const CircularProgressIndicator(
                                strokeWidth: 2.4,
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(Hp.onOrange),
                              ),
                            )
                          : Text(
                              'save_changes'.tr(context),
                              style: TextStyle(
                                fontSize: 16.sp,
                                fontWeight: FontWeight.w900,
                                color: Hp.onOrange,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// The avatar at the top of the edit sheet. Display only.
  ///
  /// This sheet edits NAME and PHONE. The orange pencil badge that used to sit
  /// on the avatar opened the photo uploader instead — a third route to the
  /// same thing, inside a sheet that is not about the picture at all.
  Widget _sheetAvatar(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileUserProvider).asData?.value;
    return UserAvatar(
      size: 20.w,
      photoUrl: profile?['photoUrl'] as String?,
      avatarId: profile?['avatarId'] as String?,
      initials: (profile?['initials'] as String?) ?? '',
    );
  }

  /// The one border every field on this screen uses.
  ///
  /// Borderless at rest so the field reads as a filled block like every other
  /// card; an orange ring on focus.
  static OutlineInputBorder _fieldBorder({bool focused = false}) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(4.w),
      borderSide: focused
          ? const BorderSide(color: Hp.orange, width: 1.6)
          : BorderSide.none,
    );
  }

  Widget _buildDropdownInput({
    required BuildContext context,
    required String label,
    required String? value,
    required Map<String, String> options,
    required ValueChanged<String?> onChanged,
    String Function(String key)? labelOf,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w800,
            color: _secondary,
          ),
        ),
        SizedBox(height: 0.8.h),
        DropdownButtonFormField<String>(
          initialValue: value,
          isExpanded: true,
          icon: AppGlyph(
            PhosphorIconsDuotone.caretDown,
            color: _secondary,
            size: 18.sp,
          ),
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(4.w),
          items: options.entries
              .map(
                (entry) => DropdownMenuItem(
                  value: entry.key,
                  child: Text(labelOf?.call(entry.key) ?? entry.key.tr(context)),
                ),
              )
              .toList(),
          onChanged: onChanged,
          style: TextStyle(
            fontSize: 14.5.sp,
            fontWeight: FontWeight.w700,
            color: _primary,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: _bg,
            // enabled AND focused, both spelled out. `border` alone is the
            // fallback: without these two the theme's own focusedBorder draws
            // a coloured underline the moment the field is touched.
            border: _fieldBorder(),
            enabledBorder: _fieldBorder(),
            focusedBorder: _fieldBorder(focused: true),
            contentPadding: EdgeInsets.symmetric(
              horizontal: 4.w,
              vertical: 1.6.h,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTextInput(
    String label,
    TextEditingController controller, {
    TextInputType? keyboardType,
    bool readOnly = false,
    VoidCallback? onTap,
    DuoIcon? suffixIcon,
    DuoIcon? prefixIcon,
    ValueChanged<String>? onChanged,
  }) {
    return Builder(
      builder: (context) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w800,
                color: _secondary,
              ),
            ),
            SizedBox(height: 0.8.h),
            TextField(
              controller: controller,
              keyboardType: keyboardType,
              readOnly: readOnly,
              onTap: onTap,
              onChanged: onChanged,
              // Orange caret and selection. The default is the theme's
              // primary, which is still the old dark ink.
              cursorColor: Hp.orange,
              style: TextStyle(
                fontSize: 14.5.sp,
                fontWeight: FontWeight.w700,
                color: _primary,
              ),
              decoration: InputDecoration(
                filled: true,
                fillColor: _bg,
                border: _fieldBorder(),
                enabledBorder: _fieldBorder(),
                // The orange ring on focus is the only thing that says which
                // field the keyboard is typing into — the old version had no
                // focus state at all.
                focusedBorder: _fieldBorder(focused: true),
                contentPadding: EdgeInsetsDirectional.only(
                  start: prefixIcon == null ? 4.w : 0,
                  end: 4.w,
                  top: 1.8.h,
                  bottom: 1.8.h,
                ),
                // A leading glyph per field, as in the reference. Purely a
                // landmark — it makes a long column of identical grey boxes
                // scannable without reading every label.
                prefixIcon: prefixIcon == null
                    ? null
                    : Padding(
                        padding: EdgeInsetsDirectional.only(
                          start: 4.w,
                          end: 2.5.w,
                        ),
                        child: AppGlyph(prefixIcon, color: _secondary, size: 17.sp),
                      ),
                prefixIconConstraints: const BoxConstraints(),
                suffixIcon: suffixIcon == null
                    ? null
                    : AppGlyph(suffixIcon, color: _secondary, size: 17.sp),
              ),
            ),
          ],
        );
      },
    );
  }

  /// The five goals (body_data.dart kBodyGoals) — the same list the coach,
  /// the admin and the training profile offer.
  static final Map<String, String> _goalOptions = {
    for (final g in kBodyGoals) g: g,
  };

  static const Map<String, String> _experienceOptions = {
    'beginner': 'Beginner',
    'intermediate': 'Intermediate',
    'advanced': 'Advanced',
  };

  static const Map<String, String> _genderOptions = {
    'male': 'Male',
    'female': 'Female',
    'other': 'Other',
  };

  String _displayChoice(BuildContext context, String? value) {
    final normalized = _normalizedChoice(value, [
      ..._goalOptions.keys,
      ..._experienceOptions.keys,
      ..._genderOptions.keys,
    ]);
    if (normalized == null) return 'required'.tr(context);
    return normalized.tr(context);
  }

  String _formatNumber(double value) {
    return value.truncateToDouble() == value
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
  }

  String _metricText(double value) => value <= 0 ? '' : _formatNumber(value);

  String _dateText(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  int _ageFromDate(DateTime date) {
    final now = DateTime.now();
    var age = now.year - date.year;
    final birthdayPassed =
        now.month > date.month ||
        (now.month == date.month && now.day >= date.day);
    if (!birthdayPassed) age -= 1;
    return age;
  }

  String? _normalizedChoice(String? value, Iterable<String> allowedValues) {
    if (value == null || value.trim().isEmpty) return null;
    final normalized = value
        .trim()
        .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]}_${m[2]}')
        .replaceAll('-', '_')
        .replaceAll(' ', '_')
        .toLowerCase();
    if (allowedValues.contains(normalized)) return normalized;
    return null;
  }



  bool _isValidPhoneFormat(String raw) {
    final normalized = normalizePhone(raw);
    return RegExp(r'^\+9627[789]\d{7}$').hasMatch(normalized);
  }

  void _showSnack(BuildContext context, String message) {
    AppSnackbar.auto(context, message);
  }

  /// Opens a legal page (privacy / terms) inside the app. On iOS this uses
  /// SFSafariViewController (in-app browser) which satisfies App Store review.
  Future<void> _openUrl(BuildContext context, String url) async {
    try {
      final ok = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.inAppBrowserView,
      );
      if (!ok && context.mounted) {
        AppSnackbar.error(context, L.t('Could not open', 'تعذّر الفتح'));
      }
    } catch (_) {
      if (context.mounted) {
        AppSnackbar.error(context, L.t('Could not open', 'تعذّر الفتح'));
      }
    }
  }
}

/// Edits users/{uid}.allergies — free text, the player's own words ("فستق،
/// جلوتين"). Self-editable in firestore.rules; nobody else writes it.
class _AllergiesSheet extends StatefulWidget {
  const _AllergiesSheet({required this.initial});

  final String initial;

  static Future<void> show(BuildContext context, String current) =>
      showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _AllergiesSheet(initial: current),
      );

  @override
  State<_AllergiesSheet> createState() => _AllergiesSheetState();
}

class _AllergiesSheetState extends State<_AllergiesSheet> {
  late final _ctrl = TextEditingController(text: widget.initial);
  bool _saving = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).update({
        'allergies': _ctrl.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      Navigator.of(context).pop();
      AppSnackbar.success(context, L.t('Saved', 'انحفظ'));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, L.t('Could not save', 'تعذّر الحفظ'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                L.t('Food allergies', 'الحساسية من الأكل'),
                style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w900, color: Hp.ink),
              ),
              SizedBox(height: 0.8.h),
              Text(
                L.t(
                  'Sent with every meal order so the kitchen knows. Separate with commas.',
                  'بتنبعت مع كل طلب أكل ليعرف المطبخ. افصل بينها بفاصلة.',
                ),
                style: TextStyle(fontSize: 13.5.sp, color: Hp.muted, height: 1.5),
              ),
              SizedBox(height: 1.6.h),
              TextField(
                controller: _ctrl,
                maxLines: 2,
                maxLength: 200,
                autofocus: true,
                style: TextStyle(fontSize: 15.sp, color: Hp.ink),
                decoration: InputDecoration(
                  hintText: L.t('e.g. peanuts, gluten, shrimp', 'مثلاً: فستق، جلوتين، جمبري'),
                  hintStyle: TextStyle(fontSize: 14.sp, color: Hp.muted),
                  filled: true,
                  fillColor: Hp.fill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(3.w),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              SizedBox(height: 1.4.h),
              SizedBox(
                width: double.infinity,
                height: 6.5.h,
                child: ElevatedButton(
                  onPressed: _saving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
                    foregroundColor: Hp.onOrange,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.4, color: Hp.onOrange),
                        )
                      : Text(
                          L.t('Save', 'حفظ'),
                          style: TextStyle(fontSize: 15.5.sp, fontWeight: FontWeight.w900),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
