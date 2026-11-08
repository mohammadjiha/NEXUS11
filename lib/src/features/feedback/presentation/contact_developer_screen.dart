import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/pressable.dart';

/// "Contact the Developer" page — WhatsApp, call, email and website links.
class ContactDeveloperScreen extends StatelessWidget {
  const ContactDeveloperScreen({super.key});

  // ── Developer contact details ────────────────────────────────────────────
  static const String _phone = '+962796592789';
  static const String _phoneDigits = '962796592789'; // for wa.me / tel
  static const String _email = 'mohammadhindy2020@gmail.com';
  static const String _website = 'https://nexusjo.fit';

  Future<void> _launch(BuildContext context, Uri uri) async {
    try {
      final ok =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && context.mounted) {
        AppSnackbar.error(
            context, L.t('Could not open', 'تعذّر الفتح'));
      }
    } catch (caught) {
      logIgnoredError(caught, 'feedback.contact_developer_screen');
      if (context.mounted) {
        AppSnackbar.error(context, L.t('Could not open', 'تعذّر الفتح'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The navy header runs under the status bar: light icons.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: ListView(
          padding: EdgeInsets.only(bottom: 4.h),
          children: [
            // ── Header ─────────────────────────────────────────────────────
            // The same navy panel as the workout, hub and profile tabs, with
            // the promise and the brand mark on it.
            Container(
              decoration: BoxDecoration(
                color: Hp.hero,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(7.w),
                ),
                boxShadow: Hp.heroShadow,
              ),
              padding: EdgeInsets.fromLTRB(
                4.8.w,
                MediaQuery.paddingOf(context).top + 1.5.h,
                4.8.w,
                3.4.h,
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Pressable(
                        onTap: () => Navigator.pop(context),
                        child: Container(
                          width: 11.w,
                          height: 11.w,
                          decoration: const BoxDecoration(
                            color: Hp.heroRaised,
                            shape: BoxShape.circle,
                          ),
                          // Mirrors itself under RTL.
                          child: AppGlyph(
                            PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                            size: 16.sp,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      SizedBox(width: 3.w),
                      Expanded(
                        child: Text(
                          L.t('Contact the Developer', 'تواصل مع المطوّر'),
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18.sp,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 3.h),
                  Container(
                    width: 20.w,
                    height: 20.w,
                    decoration: BoxDecoration(
                      color: Hp.orange,
                      borderRadius: BorderRadius.circular(6.w),
                      boxShadow: [
                        BoxShadow(
                          color: Hp.orange.withValues(alpha: 0.4),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    // White on indigo is 6.3:1.
                    child: AppGlyph(
                      PhosphorIconsDuotone.headset,
                      color: Hp.onOrange,
                      size: 11.w,
                    ),
                  ),
                  SizedBox(height: 1.8.h),
                  Text(
                    L.t('We\'re here to help', 'نحن هنا لمساعدتك'),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20.sp,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  SizedBox(height: 0.6.h),
                  Text(
                    L.t('Questions, ideas or a problem? Reach out any time.',
                        'استفسار، فكرة، أو مشكلة؟ تواصل معنا بأي وقت.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Hp.onHeroMuted,
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w500,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 2.6.h),

            Padding(
              padding: EdgeInsets.symmetric(horizontal: 4.8.w),
              child: Column(
                children: [
                  _contactCard(
                    context,
                    isAr: isAr,
                    icon: PhosphorIconsDuotone.chatCircleDots,
                    // WhatsApp's own green, the deep shade that holds up as
                    // an icon on its light tint.
                    color: const Color(0xFF128C7E),
                    ground: const Color(0xFFE3F5EF),
                    label: L.t('WhatsApp', 'واتساب'),
                    value: _phone,
                    onTap: () => _launch(
                      context,
                      Uri.parse('https://wa.me/$_phoneDigits'),
                    ),
                  ),
                  _contactCard(
                    context,
                    isAr: isAr,
                    icon: PhosphorIconsDuotone.phone,
                    color: Hp.orangeText,
                    ground: Hp.orangeBg,
                    label: L.t('Call', 'اتصال'),
                    value: _phone,
                    onTap: () => _launch(context, Uri.parse('tel:$_phone')),
                  ),
                  _contactCard(
                    context,
                    isAr: isAr,
                    icon: PhosphorIconsDuotone.envelope,
                    color: Hp.blueText,
                    ground: Hp.blueBg,
                    label: L.t('Email', 'البريد الإلكتروني'),
                    value: _email,
                    onTap: () => _launch(
                      context,
                      Uri(scheme: 'mailto', path: _email),
                    ),
                  ),
                  _contactCard(
                    context,
                    isAr: isAr,
                    icon: PhosphorIconsDuotone.globe,
                    color: Hp.ink,
                    ground: Hp.fill,
                    label: L.t('Website', 'الموقع الإلكتروني'),
                    value: 'nexusjo.fit',
                    onTap: () => _launch(context, Uri.parse(_website)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _contactCard(
    BuildContext context, {
    required bool isAr,
    required DuoIcon icon,
    required Color color,
    required Color ground,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.6.h),
      // Pressable, not InkWell: the rest of the app answers a tap with a
      // scale dip, and a ripple here read as a different app's button.
      child: Pressable(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.9.h),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(5.w),
            boxShadow: Hp.cardShadow,
          ),
          child: Row(
            children: [
              Container(
                width: 12.w,
                height: 12.w,
                decoration: BoxDecoration(
                  color: ground,
                  borderRadius: BorderRadius.circular(3.8.w),
                ),
                child: AppGlyph(icon, color: color, size: 19.sp),
              ),
              SizedBox(width: 3.8.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: Hp.muted,
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    // Latin (a number, an address), typed left to right but
                    // kept against the label's edge in the Arabic layout.
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.ltr,
                      textAlign: isAr ? TextAlign.right : TextAlign.left,
                      style: TextStyle(
                        color: Hp.ink,
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              Container(
                width: 8.w,
                height: 8.w,
                decoration: const BoxDecoration(
                  color: Hp.fill,
                  shape: BoxShape.circle,
                ),
                // Mirrors itself under RTL, unlike arrow_forward_ios.
                child: AppGlyph(
                  PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                  color: Hp.inkSoft,
                  size: 16.sp,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
