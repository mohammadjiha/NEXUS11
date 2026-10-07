import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../player/providers/dashboard_providers.dart';
import '../../../profile/data/avatar_catalog.dart';

/// One line of "what now" on a block screen.
class AccountBlockStep {
  const AccountBlockStep(this.icon, this.text);

  final IconData icon;
  final String text;
}

/// The shared look of the three screens that stop a player at the door —
/// subscription ended, account paused, membership frozen — in the player's
/// own "clean athletic" style, so being locked out still feels like the same
/// app rather than a dark error page:
///
///  * the dashboard's white header (avatar, date, "Hello, name");
///  * ONE navy hero card saying what happened, in big type;
///  * a white card of what to do now;
///  * sign out as a quiet outlined button at the bottom.
///
/// Layout only. Which screen shows, when it lifts, and what signing out does
/// all stay with the router and each screen's own [onSignOut].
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
  });

  /// The status glyph on the hero, and its colour (light enough to read on
  /// navy).
  final IconData icon;
  final Color accent;

  /// The small pill on the hero naming what the status is about.
  final String badge;
  final String title;
  final String message;

  /// Anything the status adds under the message (dates, days left).
  final Widget? heroExtra;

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
                child: Icon(icon, color: accent, size: NxIconSize.md),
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
                    child: Icon(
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
              Icon(Icons.logout_rounded, color: Ax.inkSoft, size: NxIconSize.sm),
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

  final IconData icon;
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
          Icon(icon, color: Ax.onHeroMuted, size: NxIconSize.xs),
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
