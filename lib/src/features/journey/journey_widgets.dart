import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/nexus_athletic.dart';
import '../../core/widgets/app_icon.dart';
import '../../core/widgets/whatsapp_dues_button.dart';
import '../auth/data/auth_repository.dart';
import '../user/models/user_model.dart';
import 'journey_model.dart';

/// For the coach, on a player's page: the stage, why, and the next step.
///
/// Hidden until the first nightly run has produced a stage for this player.
class CoachJourneyCard extends ConsumerWidget {
  const CoachJourneyCard({super.key, required this.player});
  final UserModel player;

  static const _ink = Color(0xFF0B1B3F); // Ax.ink
  static const _muted = Color(0xFF5B6B8C); // Ax.muted
  static const _wa = Color(0xFF128C7E);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final j = ref.watch(playerJourneyProvider(player.uid)).asData?.value;
    if (j == null || j.stage == JourneyStage.unknown) {
      return const SizedBox.shrink();
    }
    final c = j.stage.color;
    final days = j.daysInStage;
    final owes = player.amountRemaining ?? 0;

    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: BorderDirectional(start: BorderSide(color: c, width: 3)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.5.h),
                decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(j.stage.icon, size: 13.sp, color: c),
                    SizedBox(width: 1.4.w),
                    Text(
                      j.stage.label,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: c,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              if (days != null && days > 0)
                Text(
                  L.t('for $days days', 'من $days يوم'),
                  style: TextStyle(fontSize: 12.5.sp, color: _muted),
                ),
              const Spacer(),
              Text(
                L.t('Journey', 'رحلة اللاعب'),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                  color: _muted,
                ),
              ),
            ],
          ),
          if (j.reasons.isNotEmpty) ...[
            SizedBox(height: 1.h),
            for (final r in j.reasons)
              Padding(
                padding: EdgeInsets.only(bottom: 0.4.h),
                child: Row(
                  children: [
                    Container(
                      width: 1.4.w,
                      height: 1.4.w,
                      decoration: const BoxDecoration(
                        color: _muted,
                        shape: BoxShape.circle,
                      ),
                    ),
                    SizedBox(width: 2.w),
                    Expanded(
                      child: Text(
                        r.text,
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          color: _ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (j.next != 'none') ...[
            SizedBox(height: 1.h),
            Container(
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          L.t('Suggested next step', 'الخطوة المقترحة'),
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w700,
                            color: _muted,
                          ),
                        ),
                        SizedBox(height: 0.3.h),
                        Text(
                          journeyNextStepText(j.next),
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w800,
                            color: _ink,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: 2.w),
                  GestureDetector(
                    onTap: () => openWhatsAppToPlayer(
                      context,
                      phone: player.phone,
                      playerName: player.firstName ?? '',
                      amountDue: owes > 0 ? owes : null,
                      customText: journeyWhatsAppText(j.next, player.firstName),
                    ),
                    child: Container(
                      width: 10.w,
                      height: 10.w,
                      decoration: const BoxDecoration(
                        color: _wa,
                        shape: BoxShape.circle,
                      ),
                      child: AppGlyph(PhosphorIconsDuotone.deviceMobile,
                          size: 15.sp, color: Colors.white),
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
}

/// A small pill with the stage, for lists.
class JourneyStagePill extends StatelessWidget {
  const JourneyStagePill({super.key, required this.stage});
  final JourneyStage stage;

  @override
  Widget build(BuildContext context) {
    final c = stage.color;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.3.h),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(stage.icon, size: 10.5.sp, color: c),
          SizedBox(width: 1.w),
          Text(
            stage.label,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w800,
              color: c,
            ),
          ),
        ],
      ),
    );
  }
}

/// For the player, on the home screen: one encouraging line that fits where
/// they are. Never names the stage — a player is not told they "lapsed".
class PlayerJourneyCard extends ConsumerWidget {
  const PlayerJourneyCard({super.key, this.onStart});

  /// Opens the workout tab.
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    if (user == null) return const SizedBox.shrink();
    final j = ref.watch(playerJourneyProvider(user.uid)).asData?.value;
    if (j == null) return const SizedBox.shrink();

    final msg = _message(j, user);
    if (msg == null) return const SizedBox.shrink();
    final (emoji, title, body, cta) = msg;

    return Container(
      margin: EdgeInsets.only(bottom: 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: Ax.card,
      child: Row(
        children: [
          // The welcome card gets its photoreal wave; other messages keep
          // their emoji badge.
          if (emoji == '👋')
            AppIcon(AppIcons.welcomeGym, size: 12.w)
          else
            AppGlyph.emoji(
              emoji,
              size: 6.w,
              badge: true,
              badgeSize: 12.w,
            ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                ),
                SizedBox(height: 0.3.h),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    color: Hp.muted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          if (cta && onStart != null) ...[
            SizedBox(width: 2.w),
            GestureDetector(
              onTap: onStart,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
                decoration: BoxDecoration(
                  color: Hp.blue,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  L.t('Start', 'ابدأ'),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// (emoji, title, body, show "Start")
  static (String, String, String, bool)? _message(
      MemberJourney j, UserModel user) {
    final now = DateTime.now();
    final today =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final trainedToday = user.lastWorkoutDate == today;
    final codes = j.reasons.map((r) => r.code).toSet();

    // Back after a gap — the stage is from last night, the session is today.
    if (trainedToday &&
        (j.stage == JourneyStage.lapsed || j.stage == JourneyStage.attention)) {
      return (
        '🔥',
        L.t('You\'re back!', 'رجعت!'),
        L.t('First session after a break. One more this week locks it in.',
            'أول تمرين بعد غياب. تمرين كمان هالأسبوع بيثبّتك.'),
        false,
      );
    }

    switch (j.stage) {
      case JourneyStage.newMember:
        if (codes.contains('new_not_started') && !trainedToday) {
          return (
            '👋',
            L.t('Welcome to the gym!', 'أهلاً فيك بالنادي!'),
            L.t('Your first step: one session this week. Your plan is ready.',
                'خطوتك الأولى: تمرين واحد هالأسبوع. خطتك جاهزة.'),
            true,
          );
        }
        final n = j.reasons
                .where((r) => r.code == 'new_started')
                .map((r) => r.n?.toInt() ?? 0)
                .firstOrNull ??
            0;
        if (n <= 0) return null;
        return (
          '💪',
          L.t('Strong start', 'بداية قوية'),
          L.t('$n sessions since you joined. Keep the rhythm.',
              '$n تمارين من يوم ما بلّشت. خلّيك على نفس الإيقاع.'),
          false,
        );
      case JourneyStage.regular:
        final weeks = (j.daysInStage ?? 0) ~/ 7;
        if (weeks < 1) return null;
        return (
          '🏅',
          L.t('Consistent for $weeks weeks', 'منتظم من $weeks أسابيع'),
          L.t('This is what progress is made of. Keep going.',
              'هيك بيصير التقدّم. كمّل.'),
          false,
        );
      case JourneyStage.attention:
        if (trainedToday) return null;
        if (codes.contains('pain')) {
          return (
            '🩹',
            L.t('Take care of that pain', 'انتبه على الألم'),
            L.t('Go lighter on the exercise that hurt, or swap it. '
                    'If it doesn\'t ease, talk to your coach.',
                'خفّف الوزن على التمرين اللي وجعك أو بدّله. '
                    'إذا ما خفّ، احكي مع مدربك.'),
            false,
          );
        }
        if (codes.contains('idle')) {
          return (
            '⚡',
            L.t('One session gets you back on track', 'تمرين واحد بيرجّعك عالخط'),
            L.t('Even 30 minutes today keeps your progress.',
                'حتى 30 دقيقة اليوم بتحافظ على تقدّمك.'),
            true,
          );
        }
        if (codes.contains('low_frequency')) {
          return (
            '📅',
            L.t('Two sessions a week make the difference',
                'تمرينين بالأسبوع بيفرقوا كثير'),
            L.t('Pick two days and set a reminder from the workout tab.',
                'اختار يومين وحط تذكير من صفحة التمرين.'),
            true,
          );
        }
        return null;
      case JourneyStage.lapsed:
        if (trainedToday || codes.contains('sub_expired')) return null;
        return (
          '👋',
          L.t('We miss you!', 'اشتقنالك!'),
          L.t('Start with a light session — 20 minutes is enough.',
              'ابدأ بتمرين خفيف — 20 دقيقة بتكفي.'),
          true,
        );
      case JourneyStage.frozen:
      case JourneyStage.unknown:
        return null;
    }
  }
}
