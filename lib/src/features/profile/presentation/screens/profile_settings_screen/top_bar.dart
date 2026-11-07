part of '../profile_settings_screen.dart';

extension _ProfileSettingsScreenTopBar on ProfileSettingsScreen {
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
                color: ProfileSettingsScreen._primary,
              ),
            ),
          ),
          Text(
            'settings_title'.tr(context),
            style: TextStyle(
              fontSize: 19.sp,
              fontWeight: FontWeight.w900,
              color: ProfileSettingsScreen._primary,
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
                        color: ProfileSettingsScreen._primary,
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
                        color: ProfileSettingsScreen._secondary,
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
            color: ProfileSettingsScreen._surface,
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
              color: ProfileSettingsScreen._surface,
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
                color: ProfileSettingsScreen._secondary,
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
                  color: valueColor ?? ProfileSettingsScreen._primary,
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
            valueColor: expired ? Hp.danger : ProfileSettingsScreen._primary,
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
}
