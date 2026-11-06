import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../design/app_glyph.dart';
import '../design/nexus_athletic.dart';
import '../services/notification_service.dart';

/// "Notifications are off on this phone" — with the one button that fixes it.
///
/// Shown only when the phone has refused notifications. Without it a player
/// who once tapped "Don't Allow" had no way to know why a message from the
/// club or their coach appeared in the app but never on the lock screen; iOS
/// does not ask twice, so nothing ever told them.
///
/// Re-checks when the app comes back to the foreground, so it disappears by
/// itself after the player switches notifications on in settings.
class PushPermissionBanner extends StatefulWidget {
  const PushPermissionBanner({super.key, this.margin});
  final EdgeInsetsGeometry? margin;

  @override
  State<PushPermissionBanner> createState() => _PushPermissionBannerState();
}

class _PushPermissionBannerState extends State<PushPermissionBanner>
    with WidgetsBindingObserver {
  bool _off = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final allowed = await NotificationService.pushAllowed();
    if (mounted && _off == allowed) setState(() => _off = !allowed);
  }

  @override
  Widget build(BuildContext context) {
    if (!_off) return const SizedBox.shrink();
    return Container(
      margin: widget.margin ?? EdgeInsets.only(bottom: 1.5.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Ax.warnBg,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Row(
        children: [
          AppGlyph(PhosphorIconsDuotone.bellSlash, color: Ax.warn, size: 20.sp),
          SizedBox(width: 3.w),
          Expanded(
            child: Text(
              L.t(
                "Notifications are off on this phone — messages from your club and coach won't reach you outside the app.",
                'الإشعارات مقفلة على جوالك — رسائل النادي والمدرب ما رح توصلك وانت برا التطبيق.',
              ),
              style: TextStyle(fontSize: 12.5.sp, color: Ax.warn, height: 1.4),
            ),
          ),
          SizedBox(width: 2.w),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Ax.warn,
              padding: EdgeInsets.symmetric(horizontal: 3.5.w),
            ),
            onPressed: () async {
              await NotificationService.enablePush();
              await _check();
            },
            child: Text(
              L.t('Turn on', 'فعّلها'),
              style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}
