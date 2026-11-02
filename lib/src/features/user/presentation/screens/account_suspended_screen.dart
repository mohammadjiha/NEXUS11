import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/widgets/logout_loader.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../widgets/account_block_layout.dart';

class AccountSuspendedScreen extends ConsumerWidget {
  const AccountSuspendedScreen({super.key});

  /// A red light enough to read on the navy hero (the page's danger red is
  /// for white backgrounds and all but disappears on navy).
  static const _redOnHero = Color(0xFFFF8A80);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AccountBlockLayout(
      icon: PhosphorIconsDuotone.prohibit,
      accent: _redOnHero,
      badge: L.t('Account', 'الحساب'),
      title: L.t('Your account is paused', 'حسابك موقوف'),
      message: L.t(
        'The management has paused your account, so the app is unavailable for now.',
        'الإدارة أوقفت حسابك، فالتطبيق مش متاح إلك هلأ.',
      ),
      steps: [
        AccountBlockStep(
          PhosphorIconsDuotone.headset,
          L.t(
            'Contact the gym to find out why and get it back.',
            'تواصل مع إدارة النادي تعرف السبب وترجّع حسابك.',
          ),
        ),
        AccountBlockStep(
          PhosphorIconsDuotone.lockOpen,
          L.t(
            'Once it is reactivated the app opens by itself.',
            'أول ما يرجع يتفعّل، التطبيق بيفتح لحاله.',
          ),
        ),
        AccountBlockStep(
          PhosphorIconsDuotone.shieldCheck,
          L.t(
            'Your workouts and progress are kept.',
            'تمارينك وتقدّمك محفوظين.',
          ),
        ),
      ],
      onSignOut: () => runSignOutWithLoader(
        context: context,
        message: 'logging_out'.tr(context),
        signOut: () => ref.read(authControllerProvider.notifier).signOut(),
        onDone: () => context.go('/login'),
      ),
    );
  }
}
