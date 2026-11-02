import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/widgets/logout_loader.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/presentation/controllers/auth_controller.dart';
import '../../user/presentation/widgets/account_block_layout.dart';

/// A trial that has run out. Not a second account and not a deletion: the
/// same account, with its data, waiting for NEXUS or a club to open it again.
///
/// The router shows this instead of /subscription_expired for a trial
/// account — there is no club subscription here to renew.
class TrialExpiredScreen extends ConsumerWidget {
  const TrialExpiredScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final end = user?.trial?.endsAt ?? user?.subscriptionEnd;
    final phone = (user?.phone ?? '').trim();

    return AccountBlockLayout(
      icon: PhosphorIconsDuotone.hourglassLow,
      accent: Ax.orange,
      badge: 'تجربة NEXUS',
      title: 'انتهت تجربتك',
      message: 'توقفت ميزات التجربة، لكن حسابك وبياناتك باقية كما هي.',
      showMembership: false,
      heroExtra: end == null
          ? null
          : AccountBlockChip(
              icon: PhosphorIconsDuotone.calendarX,
              text: 'انتهت ${accountBlockDate(end, isAr)}',
            ),
      steps: [
        const AccountBlockStep(
          PhosphorIconsDuotone.headset,
          'تواصل مع فريق NEXUS من الدعم المباشر فوق.',
        ),
        AccountBlockStep(
          PhosphorIconsDuotone.usersThree,
          phone.isEmpty
              ? 'إذا انضميت لنادٍ يستعمل NEXUS، النادي بيربط حسابك نفسه بعضويتك.'
              : 'إذا انضميت لنادٍ يستعمل NEXUS، أعطِهم رقمك \u2066$phone\u2069 ليربطوا حسابك نفسه بعضويتك.',
        ),
        const AccountBlockStep(
          PhosphorIconsDuotone.shieldCheck,
          'ما بننشئ لك حساب ثاني وما بينحذف حسابك.',
        ),
      ],
      onSignOut: () => runSignOutWithLoader(
        context: context,
        message: 'logging_out'.tr(context),
        signOut: () => ref.read(authControllerProvider.notifier).signOut(),
        onDone: () => context.go('/onboarding'),
      ),
    );
  }
}
