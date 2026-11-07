part of '../coach_player_detail_screen.dart';

extension _CoachPlayerDetailScreenStateScheduleSessionFlow on _CoachPlayerDetailScreenState {
  // ─── Schedule Session (ring + notification reminder on the player's own
  // device) ─────────────────────────────────────────────────────────────────
  Future<void> _scheduleSessionFlow(UserModel player) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
    );
    if (time == null || !mounted) return;

    final sessionAt = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );

    final noteCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text(
          'schedule_session_title'.tr(context),
          style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'schedule_session_desc'.tr(context),
              style: TextStyle(fontSize: 13.sp, color: Hp.muted),
            ),
            SizedBox(height: 1.5.h),
            Text(
              DateFormat('EEE, MMM d · h:mm a').format(sessionAt),
              style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 1.5.h),
            TextField(
              controller: noteCtrl,
              decoration: InputDecoration(
                hintText: 'schedule_session_note_hint'.tr(context),
                hintStyle: const TextStyle(fontSize: 13),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('go_back'.tr(context)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'schedule_session_confirm'.tr(context),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final coachUid = ref.read(currentUserModelProvider).value?.uid;
      await FirebaseFirestore.instance
          .collection('users')
          .doc(player.uid)
          .collection('appData')
          .doc('coach_session')
          .set({
            'sessionAt': Timestamp.fromDate(sessionAt),
            'note': noteCtrl.text.trim(),
            'setByCoachUid': coachUid,
            'updatedAt': FieldValue.serverTimestamp(),
          });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'session_scheduled_success'.trP(context, {
              'date': DateFormat('EEE, MMM d · h:mm a').format(sessionAt),
            }),
          ),
          backgroundColor: Hp.good,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('session_scheduled_error'.tr(context)),
          backgroundColor: Hp.danger,
        ),
      );
    }
  }

  Widget _buildQaItem(
    DuoIcon icon,
    String title,
    VoidCallback onTap, {
    Color color = Hp.ink,
    Color bg = Hp.fill,
  }) {
    return Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: NxSpace.xs, horizontal: NxSpace.xxs),
        child: Column(
          children: [
            Container(
              width: 12.w,
              height: 12.w,
              decoration: BoxDecoration(color: bg, borderRadius: NxRadius.mdAll),
              child: AppGlyph(icon, color: color, size: NxIconSize.md),
            ),
            SizedBox(height: NxSpace.xxs),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: Hp.ink),
            ),
          ],
        ),
      ),
    );
  }

  void _showRenewSheet(UserModel player) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => RenewSubscriptionSheet(player: player),
    );
  }

  void _showEditSubSheet(UserModel player) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) =>
          RenewSubscriptionSheet(player: player, isEditMode: true),
    );
  }

  Widget _buildPersonalInfoCard(UserModel player, BuildContext context) {
    return _buildCard(
      title: 'personal_info'.tr(context),
      icon: '👤',
      iconBg: Hp.blueBg,
      iconColor: Hp.blueText,
      children: [
        _buildInfoRow('full_name'.tr(context), _displayName(player)),
        _buildDivider(),
        _buildInfoRow(
          'date_of_birth'.tr(context),
          _formatAgeAndDob(player.dateOfBirth, context),
        ),
        _buildDivider(),
        _buildInfoRow('gender'.tr(context), player.gender ?? 'male'),
        _buildDivider(),
        _buildInfoRow(
          'phone'.tr(context),
          player.phone ?? '0780805230',
          valueColor: Hp.blueText,
        ),
        _buildDivider(),
        _buildInfoRow(
          'email'.tr(context),
          player.email,
          valueColor: Hp.blueText,
        ),
        _buildDivider(),
        _buildInfoRow(
          'gym'.tr(context),
          player.gymId ?? 'Iron Peak Gym',
        ),
        _buildDivider(),
        _buildInfoRow(
          'coach'.tr(context),
          player.assignedCoachName ?? 'qutaiba',
        ),
        _buildDivider(),
        _buildInfoRow(
          'training_mode'.tr(context),
          player.trainingMode ?? 'gym_only',
        ),
      ],
    );
  }

  String _formatAgeAndDob(DateTime? date, BuildContext context) {
    if (date == null) return 'Dec 31, 2006 (20 ${'years_short'.tr(context)})';
    int age = DateTime.now().year - date.year;
    return '${DateFormat('MMM d, yyyy').format(date)} ($age ${'years_short'.tr(context)})';
  }

  Widget _buildAccountInfoCard(UserModel player, BuildContext context) {
    return _buildCard(
      title: 'account'.tr(context),
      icon: '🔐',
      iconBg: const Color(0xFFF3E8FF),
      iconColor: Colors.purple,
      children: [
        _buildInfoRow(
          'username'.tr(context),
          '@${player.firstName ?? 'غالب'}',
          valueColor: Hp.blueText,
        ),
        _buildDivider(),
        _buildInfoRow('login_email'.tr(context), player.email),
        _buildDivider(),
        // The plaintext temp password now lives in the isolated
        // users/{uid}/credentials/current subcollection (see
        // firestore.rules), not on the bulk-loaded UserModel, so it's
        // fetched on demand instead of read off `player` directly.
        FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          future: FirebaseFirestore.instance
              .collection('users')
              .doc(player.uid)
              .collection('credentials')
              .doc('current')
              .get(),
          builder: (context, snap) {
            final pw = snap.data?.data()?['password'] as String?;
            return _buildInfoRow(
              'password'.tr(context),
              (pw != null && pw.isNotEmpty) ? pw : '........',
            );
          },
        ),
        _buildDivider(),
        _buildInfoRow(
          'account_status'.tr(context),
          player.isSubscriptionExpired
              ? 'coach_expired'.tr(context)
              : (player.isActive
                    ? 'active'.tr(context)
                    : 'suspended'.tr(context)),
          valueColor: player.isSubscriptionExpired || !player.isActive
              ? Colors.red
              : Colors.green,
        ),
        _buildDivider(),
        _buildInfoRow(
          'last_login'.tr(context),
          _formatLastLogin(player.lastLogin),
        ),
        _buildDivider(),
        _buildInfoRow(
          'device'.tr(context),
          (player.deviceInfo == null || player.deviceInfo!.isEmpty)
              ? '—'
              : player.deviceInfo!,
        ),
        _buildDivider(),
        _buildInfoRow(
          'app_version'.tr(context),
          (player.appVersion == null || player.appVersion!.isEmpty)
              ? '—'
              : 'NEXUS v${player.appVersion}',
        ),
        _buildDivider(),
        _buildResetPasswordRow(context, player),
      ],
    );
  }

  // Was previously a purely decorative row with no onTap handler at all —
  // looked like a working "reset password" action but did nothing when
  // tapped. Wired up to actually call updatePlayerPassword, mirroring the
  // admin panel's auto-generate reset flow (admin_players_view.dart's
  // _resetPlayerPassword): generates a fresh password, marks it temporary
  // (player must set their own on next login), shows it to the coach so
  // they can share it, and refreshes the coach's player list so the
  // password field above reflects it immediately.
  Future<void> _resetPlayerPassword(
    BuildContext context,
    UserModel player,
  ) async {
    if (_resettingPassword) return;
    _rebuild(() => _resettingPassword = true);

    // Cryptographically secure random. The previous version derived all
    // characters deterministically from a single microsecond timestamp, so
    // anyone who knew roughly when the reset happened (~1M candidates per
    // second) could reconstruct the whole password. Random.secure() draws
    // from the platform CSPRNG — no timestamp correlation, each character
    // independently unpredictable.
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
    final rnd = Random.secure();
    final newPw = List.generate(
      10,
      (_) => chars[rnd.nextInt(chars.length)],
    ).join();

    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('updatePlayerPassword')
          .call({
            'targetUid': player.uid,
            'newPassword': newPw,
            'temporary': true,
          });
      final authEmail =
          (result.data as Map?)?['authEmail'] as String? ?? player.email;
      // Auto-copy the new password so the coach can paste it straight to the
      // player, then show a PERSISTENT dialog with copy buttons (the old
      // SnackBar disappeared after 8s and couldn't be copied).
      await Clipboard.setData(ClipboardData(text: newPw));
      if (context.mounted) {
        await _showResetCredsDialog(context, newPw, authEmail);
      }
      ref.invalidate(coachMembersProvider);
    } on FirebaseFunctionsException catch (e) {
      // Named causes, not the exception.
      //
      // This used to interpolate the error object straight into the message,
      // so a coach whose player had no Auth account got a red box holding a
      // Dart stack trace — package paths, <asynchronous suspension>, the lot.
      // Nothing in it said what was wrong or what to do, and the part that
      // mattered (the cause) was the one part it did not contain.
      final msg = switch (e.code) {
        // The Firestore document outlived its Auth account — see
        // _authUpdateError in functions/index.js. Not something a coach can
        // fix from the app, so the message says who can.
        'data-loss' =>
          L.t("This player's account is missing from sign-in, so I can't set a password for it. The admin team has to fix it — contact support.", 'حساب هذا اللاعب مفقود من نظام تسجيل الدخول، فما بقدر أعيّن له كلمة مرور. '
              'لازم يتصلّح من الإدارة — تواصل مع الدعم.'),
        'permission-denied' => L.t("This player's account is disabled.", 'حساب هذا اللاعب معطّل.'),
        'already-exists' => L.t('This email is already used by another account.', 'البريد الإلكتروني مستخدم بحساب آخر.'),
        'invalid-argument' => L.t('Password rejected — it needs at least 6 characters.', 'كلمة المرور مرفوضة — لازم ٦ محارف على الأقل.'),
        'unauthenticated' || 'not-found' =>
          L.t("You don't have access to this player, or their account doesn't exist.", 'ما عندك صلاحية على هذا اللاعب، أو حسابه غير موجود.'),
        _ => L.t("The reset didn't go through. Try again, and if it keeps happening contact support.", 'ما زبطت إعادة التعيين. جرّب كمان مرة، وإذا تكررت تواصل مع الدعم.'),
      };
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg, style: TextStyle(fontSize: 14.sp)),
            backgroundColor: Hp.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) _rebuild(() => _resettingPassword = false);
    }
  }

  /// Shows the freshly reset credentials with easy copy actions so the coach
  /// can hand them to the player. The password is already on the clipboard.
  Future<void> _showResetCredsDialog(
    BuildContext context,
    String newPw,
    String authEmail,
  ) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isAr ? 'تم إعادة تعيين كلمة المرور' : 'Password reset',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isAr
                  ? 'تم نسخ كلمة المرور تلقائياً — أعطها للاعب.'
                  : 'Password copied automatically — share it with the player.',
              style:
                  TextStyle(fontSize: 13.sp, color: Hp.muted),
            ),
            SizedBox(height: 1.5.h),
            _credRow(isAr ? 'الإيميل' : 'Email', authEmail),
            SizedBox(height: 1.h),
            _credRow(isAr ? 'كلمة المرور' : 'Password', newPw),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              final label = isAr ? 'الإيميل' : 'Email';
              final pwLabel = isAr ? 'كلمة المرور' : 'Password';
              await Clipboard.setData(
                ClipboardData(text: '$label: $authEmail\n$pwLabel: $newPw'),
              );
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text(isAr ? 'تم نسخ البيانات' : 'Copied')),
                );
              }
            },
            icon: const AppGlyph(PhosphorIconsDuotone.copy, size: 18),
            label: Text(isAr ? 'نسخ الكل' : 'Copy all'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(isAr ? 'تم' : 'Done'),
          ),
        ],
      ),
    );
  }

  Widget _credRow(String label, String value) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(2.w),
      ),
      child: Row(
        children: [
          Text(
            '$label: ',
            style: TextStyle(fontSize: 13.sp, color: Hp.muted),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: Hp.ink,
              ),
            ),
          ),
          GestureDetector(
            onTap: () => Clipboard.setData(ClipboardData(text: value)),
            child: AppGlyph(PhosphorIconsDuotone.copy,
                size: 16.sp, color: Hp.blueText),
          ),
        ],
      ),
    );
  }

  Widget _buildResetPasswordRow(BuildContext context, UserModel player) {
    return InkWell(
      onTap: _resettingPassword
          ? null
          : () => _resetPlayerPassword(context, player),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 1.5.h),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                AppGlyph.emoji('🔑', size: 16.sp),
                SizedBox(width: 2.w),
                Text(
                  'coach_reset_password'.tr(context),
                  style: TextStyle(
                    fontSize: 14.sp,
                    color: Hp.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            _resettingPassword
                ? SizedBox(
                    width: 14.sp,
                    height: 14.sp,
                    child: const CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    'coach_send_email'.tr(context),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.blueText,
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _buildDivider() {
    return const Divider(color: Hp.line, height: 1, thickness: 1);
  }

  Widget _buildTrainingTab(UserModel player, BuildContext context) {
    // Suggestions from the player's own sessions first — they are about the
    // plan below, and waiting on the coach's decision.
    return Column(
      children: [
        // Health check (and the clear that lets the automatic plan run) and
        // the latest weekly check-in — before suggestions, as they can stop
        // the plan altogether.
        PlayerHealthPanel(playerId: player.uid),
        PlanSuggestionsPanel(playerId: player.uid, coachView: true),
        _CoachPlanTab(player: player),
      ],
    );
  }
}
