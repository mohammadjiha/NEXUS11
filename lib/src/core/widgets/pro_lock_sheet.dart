import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/localization/app_localizations.dart';
import '../../features/auth/data/auth_repository.dart';
import '../../features/user/data/user_repository.dart';
import '../design/nexus_athletic.dart';
import '../providers/pro_features_provider.dart';
import 'app_snackbar.dart';
import 'pressable.dart';

/// What a player sees where a Pro feature would be.
///
/// Shown rather than hiding the feature, on purpose. A hidden feature is never
/// asked about; a locked one is. The two actions are the two ways the request
/// can reach the super admin, and they are not redundant: WhatsApp is instant
/// but depends on the player having it installed and on someone reading the
/// chat, while the in-app request lands in the panel as a row that stays there
/// until it is acted on.
class ProLockSheet extends ConsumerStatefulWidget {
  const ProLockSheet({super.key, required this.feature});

  final ProFeature feature;

  /// Opens the sheet. Returns when it closes.
  static Future<void> show(BuildContext context, ProFeature feature) {
    return showModalBottomSheet<void>(
      context: context,
      // The root navigator, so the sheet opens ABOVE the app's floating tab
      // bar. From a tab's own navigator (nutrition, workout) it opened
      // underneath it, and the bar covered the buttons.
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => ProLockSheet(feature: feature),
    );
  }

  @override
  ConsumerState<ProLockSheet> createState() => _ProLockSheetState();
}

/// Pushes [builder]'s screen only if the player has [feature]; otherwise opens
/// the lock sheet.
///
/// Every navigation into a Pro screen goes through here, so adding a fourth
/// entry point cannot accidentally ship an ungated one — which is exactly what
/// happened to ai_tracking_screen while ai_coach_live_screen was gated.
///
/// This is the convenience layer, NOT the security boundary: the screens gate
/// themselves too, because a push notification can route straight to
/// /ai_tracking without passing through any widget's onTap.
Future<void> pushIfPro(
  BuildContext context,
  WidgetRef ref,
  ProFeature feature,
  Widget Function() builder,
) async {
  if (!ref.read(proFeatureProvider(feature))) {
    await ProLockSheet.show(context, feature);
    return;
  }
  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => builder()),
  );
}

class _ProLockSheetState extends ConsumerState<ProLockSheet> {
  // Same number as contact_developer_screen.dart. Not re-typed from memory —
  // read from that file so there is one number in the product, not two that
  // can drift apart.
  static const _waDigits = '962796592789';

  static const _ink = Ax.ink;
  static const _ink2 = Ax.muted;
  static const _line = Ax.line;
  static const _orange = Ax.orange;

  bool _sending = false;
  bool _sent = false;

  bool get _isAr => L.isAr;

  Future<void> _openWhatsApp() async {
    final name = widget.feature.labelFor(_isAr);
    final msg = Uri.encodeComponent(
      _isAr
          ? 'مرحباً، بدي أفعّل ميزة «$name» على حسابي في نكسس.'
          : 'Hi, I would like to activate "$name" on my NEXUS account.',
    );
    final uri = Uri.parse('https://wa.me/$_waDigits?text=$msg');
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        AppSnackbar.error(
          context,
          L.t('Could not open WhatsApp', 'تعذّر فتح واتساب'),
        );
      }
    } catch (caught) {
      logIgnoredError(caught, 'core.pro_lock_sheet');
      if (mounted) {
        AppSnackbar.error(
          context,
          L.t('Could not open WhatsApp', 'تعذّر فتح واتساب'),
        );
      }
    }
  }

  Future<void> _sendRequest() async {
    final user = ref.read(currentUserModelProvider).asData?.value;
    if (user == null || _sending) return;
    setState(() => _sending = true);
    try {
      await requestProFeature(
        ref.read(userRepositoryProvider),
        uid: user.uid,
        feature: widget.feature,
        gymId: user.gymId,
        displayName: [user.firstName, user.lastName]
            .whereType<String>()
            .join(' ')
            .trim(),
      );
      if (!mounted) return;
      setState(() {
        _sending = false;
        _sent = true;
      });
      AppSnackbar.success(
        context,
        L.t('Request sent', 'تم إرسال الطلب'),
      );
    } catch (caught) {
      logIgnoredError(caught, 'core.pro_lock_sheet');
      if (!mounted) return;
      setState(() => _sending = false);
      AppSnackbar.error(
        context,
        L.t('Could not send the request', 'تعذّر إرسال الطلب'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(6.w, 2.h, 6.w, 4.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 12.w,
              height: 0.5.h,
              decoration: BoxDecoration(
                color: _line,
                borderRadius: BorderRadius.circular(2.w),
              ),
            ),
          ),
          SizedBox(height: 3.h),
          Row(
            children: [
              Container(
                width: 12.w,
                height: 12.w,
                decoration: BoxDecoration(
                  color: _orange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: Icon(Icons.lock_rounded, color: Ax.orangeText, size: 20.sp),
              ),
              SizedBox(width: 4.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.feature.labelFor(_isAr),
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      L.t('PRO feature', 'ميزة PRO'),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Ax.orangeText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 2.5.h),
          Text(
            L.t(
              'This feature is not active on your account yet. Get in touch and '
              'we will switch it on for you.',
              'هذه الميزة غير مفعّلة على حسابك بعد. تواصل معنا ونفعّلها لك.',
            ),
            style: TextStyle(fontSize: 13.sp, color: _ink2, height: 1.5),
          ),
          SizedBox(height: 3.h),
          Pressable(
            onTap: _openWhatsApp,
            // WhatsApp's deep green, not its bright #25D366: white on the
            // bright one measures 2:1 and the label all but disappeared.
            // The chat glyph says "WhatsApp" before the words do.
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(vertical: 1.8.h),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFF128C7E),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.chat_rounded, color: Colors.white, size: 16.sp),
                  SizedBox(width: 2.w),
                  Text(
                    L.t('Contact us on WhatsApp', 'تواصل معنا على واتساب'),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 1.2.h),
          Pressable(
            onTap: _sent ? null : _sendRequest,
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(vertical: 1.8.h),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: _line, width: 1.5),
              ),
              child: _sending
                  ? SizedBox(
                      width: 4.w,
                      height: 4.w,
                      child: const CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      _sent
                          ? L.t('Request sent ✓', 'تم إرسال الطلب ✓')
                          : L.t('Request activation', 'اطلب التفعيل'),
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                        color: _sent ? _ink2 : _ink,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
