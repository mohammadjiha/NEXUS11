import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/utils/subscription_dates.dart';
import '../../../../core/widgets/logout_loader.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../widgets/account_block_layout.dart';

class AccountFrozenScreen extends ConsumerWidget {
  const AccountFrozenScreen({super.key});

  /// An ice blue light enough to read on the navy hero.
  static const _iceOnHero = Color(0xFF8DB4FF);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final freezeReason = user?.freezeReason?.trim() ?? '';
    // When it lifts by itself: frozenAt + freezeDays (null = until the gym
    // lifts it).
    final until = freezeEndsAt(user?.frozenAt, user?.freezeDays ?? 0);
    // Whole days left, counting today; at least 1 while this screen shows
    // (the router lets the player through the moment it ends).
    final daysLeft = until == null
        ? null
        : (until.difference(DateTime.now()).inHours / 24).ceil().clamp(1, 9999);

    return AccountBlockLayout(
      icon: Icons.ac_unit_rounded,
      accent: _iceOnHero,
      badge: L.t('Membership', 'الاشتراك'),
      title: L.t('Your membership is on hold', 'اشتراكك مجمّد'),
      message: freezeReason.isNotEmpty
          ? L.t('Reason: $freezeReason', 'السبب: $freezeReason')
          : L.t(
              'Your gym has put your membership on hold for a while.',
              'النادي جمّد اشتراكك لفترة.',
            ),
      heroExtra: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (daysLeft != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '$daysLeft',
                  style: NxType.numeral.copyWith(color: Colors.white),
                ),
                SizedBox(width: NxSpace.xs),
                Text(
                  daysLeft == 1
                      ? L.t('day left', 'يوم باقي')
                      : L.t('days left', 'أيام باقية'),
                  style: NxType.heading.copyWith(color: Ax.onHeroMuted),
                ),
              ],
            ),
            SizedBox(height: NxSpace.sm),
          ],
          AccountBlockChip(
            icon: Icons.event_available_rounded,
            text: until != null
                ? '${L.t('Back on ', 'بيرجع يشتغل ')}${accountBlockDate(until, isAr)}'
                : L.t('Until the gym lifts it', 'لحد ما النادي يفك التجميد'),
          ),
        ],
      ),
      steps: [
        AccountBlockStep(
          Icons.event_repeat_rounded,
          L.t(
            'The frozen days are added to the end of your membership — you lose none.',
            'أيام التجميد انضافت لآخر اشتراكك، فما بتخسر ولا يوم.',
          ),
        ),
        AccountBlockStep(
          Icons.lock_open_rounded,
          L.t(
            'It lifts by itself on the last day and the app opens straight away.',
            'التجميد بينفك لحاله بآخر يوم، والتطبيق بيفتح مباشرة.',
          ),
        ),
        AccountBlockStep(
          Icons.support_agent_rounded,
          L.t(
            'Want it lifted early? Contact the gym.',
            'بدك تفك التجميد بكير؟ تواصل مع إدارة النادي.',
          ),
        ),
      ],
      onSignOut: () => runSignOutWithLoader(
        context: context,
        message: 'logging_out'.tr(context),
        signOut: () => ref.read(authControllerProvider.notifier).signOut(),
      ),
    );
  }
}
