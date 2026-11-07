import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/services/maintenance_gate.dart';
import '../../../../core/widgets/logout_loader.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';

/// Shown to every signed-in account except the super admin while the
/// platform is in maintenance (config/app.maintenance). Leaves by itself the
/// moment the switch goes off — the router watches it live.
class MaintenanceScreen extends ConsumerWidget {
  const MaintenanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final msg = MaintenanceGate.message.trim().isNotEmpty
        ? MaintenanceGate.message.trim()
        : L.t("We're improving the app right now. Come back in a little while and everything will be ready.", 'عم نحسّن التطبيق هلأ. ارجع بعد شوي وكل شي رح يكون جاهز.');
    return Scaffold(
      backgroundColor: Hp.ground,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(6.w),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 28.w,
                height: 28.w,
                decoration: const BoxDecoration(
                  color: Color(0x15FF9500),
                  shape: BoxShape.circle,
                ),
                child: AppGlyph(PhosphorIconsDuotone.hammer,
                    size: 14.w, color: Hp.warn),
              ),
              SizedBox(height: 4.h),
              Text(
                L.t('Under maintenance', 'التطبيق بالصيانة'),
                style: TextStyle(
                  fontSize: 22.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.ink,
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 2.h),
              Text(
                msg,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w500,
                  color: Hp.muted,
                  height: 1.6,
                ),
              ),
              SizedBox(height: 6.h),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => runSignOutWithLoader(
                    context: context,
                    message: 'logging_out'.tr(context),
                    signOut: () =>
                        ref.read(authControllerProvider.notifier).signOut(),
                    onDone: () => context.go('/onboarding'),
                  ),
                  child: Text('logout'.tr(context)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
