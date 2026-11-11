import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/services/force_update_service.dart';

/// Mandatory update wall. Shown whenever the installed app version is below
/// the 'min_supported_version' remote-config value. Blocks the back button
/// and offers no way in — the only action is to open the store listing.
///
/// Layout: the navy header panel the home screen uses (rounded bottom, hero
/// shadow) carrying the logo and a rocket in a raised tile, then the title,
/// the reason, a "your data is safe" reassurance and the one indigo button.
class ForceUpdateScreen extends StatelessWidget {
  const ForceUpdateScreen({super.key});

  Future<void> _openStore(BuildContext context) async {
    final url = ForceUpdateGate.updateUrl.trim();
    if (url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        // White status-bar icons over the navy header.
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Hp.ground,
          body: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _Hero(),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsetsDirectional.fromSTEB(
                            6.w,
                            4.h,
                            6.w,
                            2.h + MediaQuery.paddingOf(context).bottom,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'force_update_title'.tr(context),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 21.sp,
                                  fontWeight: FontWeight.w800,
                                  color: Hp.ink,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              SizedBox(height: 1.2.h),
                              Text(
                                'force_update_desc'.tr(context),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w500,
                                  color: Hp.muted,
                                  height: 1.6,
                                ),
                              ),
                              SizedBox(height: 3.h),
                              _SafeDataNote(
                                text: 'force_update_data_safe'.tr(context),
                              ),
                              const Spacer(),
                              SizedBox(height: 3.h),
                              _UpdateButton(
                                label: 'force_update_button'.tr(context),
                                onTap: () => _openStore(context),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The navy header: logo, a rocket in a raised tile wrapped in soft rings,
/// and a "new version" pill.
class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    final ring = 46.w;
    return Container(
      padding: EdgeInsets.only(
        top: MediaQuery.paddingOf(context).top + 1.h,
        bottom: 4.h,
      ),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(8.w)),
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        children: [
          Image.asset(
            'assets/images/nexus_logo_white.png',
            width: 14.w,
            height: 14.w,
            errorBuilder: (c, e, s) => const SizedBox.shrink(),
          ),
          SizedBox(height: 1.h),
          SizedBox(
            width: ring,
            height: ring,
            child: Stack(
              alignment: Alignment.center,
              children: [
                _Ring(size: ring, alpha: 0.05),
                _Ring(size: ring * 0.76, alpha: 0.08),
                Container(
                  width: ring * 0.52,
                  height: ring * 0.52,
                  decoration: BoxDecoration(
                    color: Hp.heroRaised,
                    borderRadius: BorderRadius.circular(7.w),
                    border: Border.all(
                      color: Hp.onHeroAccent.withValues(alpha: 0.25),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Hp.orange.withValues(alpha: 0.35),
                        blurRadius: 30,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Center(
                    child: AppGlyph(
                      PhosphorIconsDuotone.rocketLaunch,
                      size: 12.w,
                      color: Hp.onHeroAccent,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 2.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.8.h),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(100),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppGlyph(
                  PhosphorIconsDuotone.sparkle,
                  size: 11.sp,
                  color: Hp.onHeroAccent,
                ),
                SizedBox(width: 1.5.w),
                Text(
                  'force_update_badge'.tr(context),
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring({required this.size, required this.alpha});

  final double size;
  final double alpha;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Hp.onHeroAccent.withValues(alpha: alpha),
    ),
  );
}

/// Reassurance that updating keeps the account's data — it all lives in
/// Firestore, not on the device.
class _SafeDataNote extends StatelessWidget {
  const _SafeDataNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(3.5.w),
      decoration: Hp.card,
      child: Row(
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: const BoxDecoration(
              color: Hp.goodBg,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: AppGlyph(
                PhosphorIconsDuotone.shieldCheck,
                size: 15.sp,
                color: Hp.goodText,
              ),
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
                color: Hp.inkSoft,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UpdateButton extends StatelessWidget {
  const _UpdateButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4.w),
        boxShadow: Hp.orangeShadow,
      ),
      child: SizedBox(
        width: double.infinity,
        height: 6.5.h,
        child: ElevatedButton(
          onPressed: onTap,
          style: ElevatedButton.styleFrom(
            backgroundColor: Hp.orange,
            foregroundColor: Hp.onOrange,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4.w),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppGlyph(
                PhosphorIconsDuotone.downloadSimple,
                size: 16.sp,
                color: Hp.onOrange,
              ),
              SizedBox(width: 2.w),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
