import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/logout_loader.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../widgets/account_block_layout.dart';

class SubscriptionExpiredScreen extends ConsumerWidget {
  const SubscriptionExpiredScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final end = user?.subscriptionEnd;
    final coach = user?.assignedCoachName?.trim() ?? '';

    return AccountBlockLayout(
      icon: Icons.timer_off_rounded,
      accent: Ax.orange,
      badge: L.t('Membership', 'الاشتراك'),
      title: L.t('Your membership has ended', 'اشتراكك انتهى'),
      message: L.t(
        'Renew it to get back to your workouts and your plan.',
        'جدّد اشتراكك عشان ترجع لتمارينك وخطتك.',
      ),
      heroExtra: end == null
          ? null
          : AccountBlockChip(
              icon: Icons.event_busy_rounded,
              text:
                  '${L.t('Ended ', 'انتهى ')}${accountBlockDate(end, isAr)}',
            ),
      steps: [
        AccountBlockStep(
          Icons.support_agent_rounded,
          coach.isNotEmpty
              ? L.t(
                  'Ask your coach $coach or the gym to renew it.',
                  'كلّم مدربك $coach أو إدارة النادي لتجديد الاشتراك.',
                )
              : L.t(
                  'Ask the gym to renew it.',
                  'كلّم إدارة النادي لتجديد الاشتراك.',
                ),
        ),
        AccountBlockStep(
          Icons.lock_open_rounded,
          L.t(
            'Once it is renewed the app opens by itself — no need to sign out.',
            'أول ما يتجدد، التطبيق بيفتح لحاله — ما في داعي تطلع من حسابك.',
          ),
        ),
        AccountBlockStep(
          Icons.verified_user_outlined,
          L.t(
            'Your workouts, measurements and progress are all kept.',
            'تمارينك وقياساتك وتقدّمك كلها محفوظة.',
          ),
        ),
      ],
      onSignOut: () => runSignOutWithLoader(
        context: context,
        message: 'logging_out'.tr(context),
        signOut: () => ref.read(authControllerProvider.notifier).signOut(),
        onDone: () => context.go('/onboarding_gym'),
      ),
    );
  }
}
