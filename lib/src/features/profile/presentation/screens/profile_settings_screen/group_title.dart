part of '../profile_settings_screen.dart';

extension _ProfileSettingsScreenGroupTitle on ProfileSettingsScreen {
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
          color: ProfileSettingsScreen._primary,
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
            color: ProfileSettingsScreen._surface,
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
                  // White hairline on the card fill. It used to be `ProfileSettingsScreen._bg` —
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
    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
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
      await setAiTrainingShare(ref.read(trainingRepositoryProvider), uid, share);
    } catch (caught) {
      logIgnoredError(caught, 'profile.group_title');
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
                          ? ProfileSettingsScreen._primary
                          : ProfileSettingsScreen._secondary,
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
                        color: interactive ? ProfileSettingsScreen._secondary : ProfileSettingsScreen._primary,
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
    await showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
          decoration: const BoxDecoration(
            color: ProfileSettingsScreen._surface,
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
                  color: ProfileSettingsScreen._primary,
                ),
              ),
              SizedBox(height: 1.h),
              Text(
                'daily_reminder_desc'.tr(context),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.sp, color: ProfileSettingsScreen._secondary),
              ),
              SizedBox(height: 2.5.h),
              ListTile(
                leading: const AppGlyph(PhosphorIconsDuotone.clock, color: ProfileSettingsScreen._primary),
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
                const Divider(color: ProfileSettingsScreen._bg),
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
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 5.h),
          decoration: BoxDecoration(
            color: ProfileSettingsScreen._surface,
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
                  color: ProfileSettingsScreen._primary,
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
              const Divider(color: ProfileSettingsScreen._bg),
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
            color: ProfileSettingsScreen._secondary,
          ),
        ),
        SizedBox(height: 0.8.h),
        DropdownButtonFormField<String>(
          initialValue: value,
          isExpanded: true,
          icon: AppGlyph(
            PhosphorIconsDuotone.caretDown,
            color: ProfileSettingsScreen._secondary,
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
            color: ProfileSettingsScreen._primary,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: ProfileSettingsScreen._bg,
            // enabled AND focused, both spelled out. `border` alone is the
            // fallback: without these two the theme's own focusedBorder draws
            // a coloured underline the moment the field is touched.
            border: ProfileSettingsScreen._fieldBorder(),
            enabledBorder: ProfileSettingsScreen._fieldBorder(),
            focusedBorder: ProfileSettingsScreen._fieldBorder(focused: true),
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
                color: ProfileSettingsScreen._secondary,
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
                color: ProfileSettingsScreen._primary,
              ),
              decoration: InputDecoration(
                filled: true,
                fillColor: ProfileSettingsScreen._bg,
                border: ProfileSettingsScreen._fieldBorder(),
                enabledBorder: ProfileSettingsScreen._fieldBorder(),
                // The orange ring on focus is the only thing that says which
                // field the keyboard is typing into — the old version had no
                // focus state at all.
                focusedBorder: ProfileSettingsScreen._fieldBorder(focused: true),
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
                        child: AppGlyph(prefixIcon, color: ProfileSettingsScreen._secondary, size: 17.sp),
                      ),
                prefixIconConstraints: const BoxConstraints(),
                suffixIcon: suffixIcon == null
                    ? null
                    : AppGlyph(suffixIcon, color: ProfileSettingsScreen._secondary, size: 17.sp),
              ),
            ),
          ],
        );
      },
    );
  }

  String _displayChoice(BuildContext context, String? value) {
    final normalized = _normalizedChoice(value, [
      ...ProfileSettingsScreen._goalOptions.keys,
      ...ProfileSettingsScreen._experienceOptions.keys,
      ...ProfileSettingsScreen._genderOptions.keys,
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
}
