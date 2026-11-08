import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../player/providers/dashboard_providers.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../support/support_chat.dart';

/// One line of "what now" on a block screen.
class AccountBlockStep {
  const AccountBlockStep(this.icon, this.text);

  final DuoIcon icon;
  final String text;
}

/// The shared look of the three screens that stop a player at the door —
/// subscription ended, account paused, membership frozen — in the player's
/// own "clean athletic" style, so being locked out still feels like the same
/// app rather than a dark error page:
///
///  * the dashboard's white header (avatar, date, "Hello, name");
///  * ONE navy hero card saying what happened, in big type;
///  * the two people who can lift it — coach chat and live support;
///  * a white card of what to do now;
///  * sign out as a quiet outlined button at the bottom.
///
/// Which screen shows, when it lifts, and what signing out does all stay
/// with the router and each screen's own [onSignOut].
class AccountBlockLayout extends ConsumerWidget {
  const AccountBlockLayout({
    super.key,
    required this.icon,
    required this.accent,
    required this.badge,
    required this.title,
    required this.message,
    required this.steps,
    required this.onSignOut,
    this.heroExtra,
    this.actions,
    this.showMembership = true,
  });

  /// The status glyph on the hero, and its colour (light enough to read on
  /// navy).
  final DuoIcon icon;
  final Color accent;

  /// The small pill on the hero naming what the status is about.
  final String badge;
  final String title;
  final String message;

  /// Anything the status adds under the message (dates, days left).
  final Widget? heroExtra;

  /// What the player can do about it right here, under the hero (the device
  /// screen's "move my account here" / "ask the gym").
  final Widget? actions;

  /// The membership / dues card — off where it has nothing to do with it.
  final bool showMembership;

  final List<AccountBlockStep> steps;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // White header under the status bar: dark clock and battery.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Ax.ground,
        body: Column(
          children: [
            _header(context, ref),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  NxSpace.gutter,
                  NxSpace.xl,
                  NxSpace.gutter,
                  NxSpace.lg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _hero(),
                    if (actions != null) ...[
                      SizedBox(height: NxSpace.lg),
                      actions!,
                    ],
                    if (showMembership) ..._membership(context, ref),
                    SizedBox(height: NxSpace.xl),
                    Text(L.t('Get in touch', 'تواصل'), style: Ax.heading),
                    SizedBox(height: NxSpace.sm),
                    _contact(context, ref),
                    SizedBox(height: NxSpace.xl),
                    Text(
                      L.t('What now?', 'شو بتعمل هلأ؟'),
                      style: Ax.heading,
                    ),
                    SizedBox(height: NxSpace.sm),
                    _stepsCard(),
                  ],
                ),
              ),
            ),
            _signOutBar(context),
          ],
        ),
      ),
    );
  }

  // ── Header — the dashboard's, without its buttons ─────────────────────────
  Widget _header(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final firstName = ref.watch(currentUserFirstNameProvider);
    final initials = ref.watch(currentUserInitialsProvider);
    final photoRef = avatarRef(photoUrl: me?.photoUrl, avatarId: me?.avatarId);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final greeting = firstName != null
        ? '${L.t('Hello, ', 'مرحباً، ')}$firstName'
        : L.t('Hello', 'مرحباً');

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        NxSpace.gutter,
        MediaQuery.paddingOf(context).top + NxSpace.sm,
        NxSpace.gutter,
        NxSpace.lg,
      ),
      decoration: BoxDecoration(
        color: Ax.surface,
        borderRadius: BorderRadiusDirectional.only(
          bottomStart: Radius.circular(NxRadius.sheet),
          bottomEnd: Radius.circular(NxRadius.sheet),
        ),
        boxShadow: Ax.cardShadow,
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(2),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Ax.line,
            ),
            child: ClipOval(
              child: SizedBox(
                width: 13.w,
                height: 13.w,
                child: UserAvatar(
                  size: 13.w,
                  shape: BoxShape.rectangle,
                  imageRef: photoRef,
                  initials: initials,
                ),
              ),
            ),
          ),
          SizedBox(width: NxSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  dashboardDateLabel(DateTime.now(), isAr),
                  style: Ax.caption.copyWith(fontWeight: NxType.emphasis),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(greeting, style: Ax.display),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Hero — what happened ──────────────────────────────────────────────────
  Widget _hero() {
    return Container(
      padding: EdgeInsets.all(NxSpace.lg),
      decoration: BoxDecoration(
        color: Ax.hero,
        borderRadius: NxRadius.lgAll,
        boxShadow: Ax.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 13.w,
                height: 13.w,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: NxRadius.mdAll,
                ),
                child: AppGlyph(icon, color: accent, size: NxIconSize.md),
              ),
              const Spacer(),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: NxSpace.sm,
                  vertical: NxSpace.xxs + 1,
                ),
                decoration: BoxDecoration(
                  color: Ax.heroRaised,
                  borderRadius: NxRadius.pillAll,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 2.w,
                      height: 2.w,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    SizedBox(width: NxSpace.xs),
                    Text(
                      badge,
                      style: NxType.caption.copyWith(
                        color: Colors.white,
                        fontWeight: NxType.strong,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: NxSpace.lg),
          Text(title, style: NxType.display.copyWith(color: Colors.white)),
          SizedBox(height: NxSpace.xs),
          Text(
            message,
            style: NxType.body.copyWith(color: Ax.onHeroMuted, height: 1.6),
          ),
          if (heroExtra != null) ...[
            SizedBox(height: NxSpace.lg),
            heroExtra!,
          ],
        ],
      ),
    );
  }

  // ── Your membership — and what is still owed ──────────────────────────────
  //
  // The same fields the dashboard notice and Settings › Subscription read
  // (plan, start, end, amountPaid, amountRemaining on the user document) —
  // display only. What is owed leads, in the warning tint, because it is
  // usually the first thing standing between the player and a renewal.
  // Nothing on record at all → no section.
  List<Widget> _membership(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    if (me == null) return const [];
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final plan = me.subscriptionPlan?.trim() ?? '';
    final start = me.subscriptionStart;
    final end = me.subscriptionEnd;
    final paid = me.amountPaid ?? 0;
    final owes = me.amountRemaining ?? 0;

    final rows = <(String, String, Color?)>[
      if (plan.isNotEmpty) (L.t('Plan', 'الباقة'), plan, null),
      if (start != null) (L.t('Start', 'البداية'), accountBlockDate(start, isAr), null),
      if (end != null) (L.t('End', 'النهاية'), accountBlockDate(end, isAr), null),
      if (paid > 0 || owes > 0) (L.t('Paid', 'المدفوع'), _money(paid, isAr), null),
      if (paid > 0 || owes > 0)
        (
          L.t('Remaining', 'المتبقي'),
          _money(owes, isAr),
          owes > 0 ? Ax.warn : Ax.goodText,
        ),
    ];
    if (rows.isEmpty && owes <= 0) return const [];

    return [
      SizedBox(height: NxSpace.xl),
      Text(L.t('Your membership', 'اشتراكك'), style: Ax.heading),
      SizedBox(height: NxSpace.sm),
      Container(
        decoration: Ax.card,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (owes > 0)
              Container(
                padding: EdgeInsets.all(NxSpace.md),
                color: Ax.warnBg,
                child: Row(
                  children: [
                    Container(
                      width: 10.w,
                      height: 10.w,
                      decoration: BoxDecoration(
                        color: Ax.warn.withValues(alpha: 0.12),
                        borderRadius: NxRadius.mdAll,
                      ),
                      child: AppGlyph(
                        PhosphorIconsDuotone.money,
                        color: Ax.warn,
                        size: NxIconSize.sm,
                      ),
                    ),
                    SizedBox(width: NxSpace.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            L.t('Outstanding balance', 'عليك مستحقات'),
                            style: Ax.body.copyWith(
                              color: Ax.warn,
                              fontWeight: NxType.strong,
                            ),
                          ),
                          SizedBox(height: NxSpace.xxs),
                          Text(
                            L.t(
                              'Pay it at the reception or to your coach.',
                              'بتدفعها عند الاستقبال أو لمدربك.',
                            ),
                            style: Ax.caption.copyWith(color: Ax.warn),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: NxSpace.sm),
                    // The amount, big — the one number on this card.
                    Text(
                      _money(owes, isAr),
                      style: NxType.title.copyWith(color: Ax.warn),
                    ),
                  ],
                ),
              ),
            if (rows.isNotEmpty)
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: NxSpace.md,
                  vertical: NxSpace.xs,
                ),
                child: Column(
                  children: [
                    for (int i = 0; i < rows.length; i++) ...[
                      if (i > 0)
                        const Divider(height: 1, thickness: 1, color: Ax.line),
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: NxSpace.sm),
                        child: Row(
                          children: [
                            Text(rows[i].$1, style: Ax.caption),
                            SizedBox(width: NxSpace.sm),
                            Expanded(
                              child: Text(
                                rows[i].$2,
                                textAlign: TextAlign.end,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Ax.body.copyWith(
                                  fontWeight: NxType.strong,
                                  color: rows[i].$3 ?? Ax.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    ];
  }

  /// "25 د.أ" / "25.50 JD": whole amounts without decimals, others with two
  /// (the values come from additions, so a raw double could print noise).
  static String _money(double v, bool isAr) {
    final n = v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2);
    return isAr ? '$n د.أ' : '$n JD';
  }

  // ── Get in touch ──────────────────────────────────────────────────────────
  //
  // The two people who can actually lift the lock, one tap away: the
  // player's coach (chat) and NEXUS live support. Both open the same screens
  // the dashboard opens. They are PUSHED rather than routed: the router keeps
  // a blocked player on this screen for every route, and a pushed page sits
  // on top of it without asking the router. Both conversations are allowed
  // for a blocked account server-side too — chats and supportTickets are not
  // behind accountUsable() in firestore.rules — so they work here.
  Widget _contact(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final coachUid = me?.assignedCoachUid?.trim() ?? '';
    final playerUid = me?.uid.trim() ?? '';
    final hasCoach = coachUid.isNotEmpty && playerUid.isNotEmpty;
    final coachName = me?.assignedCoachName?.trim() ?? '';

    void openCoach() => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => HumanCoachChatScreen(
              chatId: '${playerUid}_$coachUid',
              participantName:
                  coachName.isNotEmpty ? coachName : 'coach_label'.tr(context),
            ),
          ),
        );

    void openSupport() => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const SupportChatScreen()),
        );

    final support = _contactTile(
      icon: PhosphorIconsDuotone.headset,
      title: L.t('Live support', 'الدعم المباشر'),
      subtitle: L.t('The NEXUS team', 'فريق نكسس'),
      onTap: openSupport,
      primary: !hasCoach,
    );
    if (!hasCoach) return support;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _contactTile(
              icon: PhosphorIconsDuotone.chatCircle,
              title: L.t('Message your coach', 'راسل مدربك'),
              subtitle:
                  coachName.isNotEmpty ? coachName : L.t('Chat', 'محادثة'),
              onTap: openCoach,
              primary: true,
            ),
          ),
          SizedBox(width: NxSpace.sm),
          Expanded(child: support),
        ],
      ),
    );
  }

  /// One contact option. The primary one is NEXUS orange with navy text
  /// (white on this orange measures 2.8:1); the other a white card.
  Widget _contactTile({
    required DuoIcon icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    required bool primary,
  }) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(NxSpace.md),
        decoration: primary
            ? BoxDecoration(
                color: Ax.orange,
                borderRadius: NxRadius.lgAll,
                boxShadow: Ax.orangeShadow,
              )
            : Ax.card,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: primary
                    ? Ax.ink.withValues(alpha: 0.10)
                    : Ax.orangeBg,
                borderRadius: NxRadius.mdAll,
              ),
              child: AppGlyph(
                icon,
                color: primary ? Ax.ink : Ax.orangeText,
                size: NxIconSize.sm,
              ),
            ),
            SizedBox(height: NxSpace.sm),
            Text(
              title,
              style: Ax.body.copyWith(fontWeight: NxType.strong),
            ),
            SizedBox(height: NxSpace.xxs),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Ax.caption.copyWith(
                color: primary ? Ax.inkSoft : Ax.muted,
                fontWeight: NxType.emphasis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── What now ──────────────────────────────────────────────────────────────
  Widget _stepsCard() {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: NxSpace.md,
        vertical: NxSpace.xs,
      ),
      decoration: Ax.card,
      child: Column(
        children: [
          for (int i = 0; i < steps.length; i++) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, color: Ax.line),
            Padding(
              padding: EdgeInsets.symmetric(vertical: NxSpace.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 10.w,
                    height: 10.w,
                    decoration: BoxDecoration(
                      color: Ax.fill,
                      borderRadius: NxRadius.mdAll,
                    ),
                    child: AppGlyph(
                      steps[i].icon,
                      color: Ax.inkSoft,
                      size: NxIconSize.sm,
                    ),
                  ),
                  SizedBox(width: NxSpace.sm),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: NxSpace.xxs),
                      child: Text(steps[i].text, style: Ax.body),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── Sign out ──────────────────────────────────────────────────────────────
  Widget _signOutBar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        NxSpace.gutter,
        NxSpace.xs,
        NxSpace.gutter,
        MediaQuery.paddingOf(context).bottom + NxSpace.md,
      ),
      child: Pressable(
        onTap: onSignOut,
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(vertical: NxSpace.md),
          decoration: BoxDecoration(
            color: Ax.surface,
            borderRadius: NxRadius.pillAll,
            border: Border.all(color: Ax.line, width: 1.5),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppGlyph(PhosphorIconsDuotone.signOut, color: Ax.inkSoft, size: NxIconSize.sm),
              SizedBox(width: NxSpace.xs),
              Text(
                'logout'.tr(context),
                style: Ax.body.copyWith(fontWeight: NxType.strong),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "12 October 2026" / "12 أكتوبر 2026" — month names spelled out by hand,
/// like the dashboard's date label, so the digits stay Western in Arabic too.
String accountBlockDate(DateTime d, bool isAr) {
  const ar = [
    'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
    'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
  ];
  const en = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  return '${d.day} ${(isAr ? ar : en)[d.month - 1]} ${d.year}';
}

/// A small date chip for the hero ("انتهى ١٢ أكتوبر").
class AccountBlockChip extends StatelessWidget {
  const AccountBlockChip({super.key, required this.icon, required this.text});

  final DuoIcon icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: NxSpace.sm,
        vertical: NxSpace.xs,
      ),
      decoration: BoxDecoration(
        color: Ax.heroRaised,
        borderRadius: NxRadius.mdAll,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppGlyph(icon, color: Ax.onHeroMuted, size: NxIconSize.xs),
          SizedBox(width: NxSpace.xs),
          Flexible(
            child: Text(
              text,
              style: NxType.caption.copyWith(
                color: Colors.white,
                fontWeight: NxType.emphasis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
