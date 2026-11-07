import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../data/terms_version.dart';

/// One-time legal consent gate shown to EVERY authenticated user before they
/// can use the app (App Store / Play requirement). The user reviews the Terms,
/// Privacy Policy and Copyright, ticks "I have read and agree", then continues.
///
/// On accept we record WHO agreed and WHEN on their Firestore user doc
/// (`termsAccepted`, `termsAcceptedAt`, `termsVersion`) so the super admin can
/// see the consent log.
class TermsConsentScreen extends StatefulWidget {
  const TermsConsentScreen({super.key});

  @override
  State<TermsConsentScreen> createState() => _TermsConsentScreenState();
}

class _TermsConsentScreenState extends State<TermsConsentScreen> {
  static const String _termsVersion = kTermsVersion;

  bool _agreed = false;
  bool _saving = false;

  Future<void> _openUrl(String url) async {
    try {
      final ok = await launchUrl(Uri.parse(url),
          mode: LaunchMode.inAppBrowserView);
      if (!ok && mounted) {
        AppSnackbar.error(context, L.t('Could not open', 'تعذّر الفتح'));
      }
    } catch (_) {
      if (mounted) {
        AppSnackbar.error(context, L.t('Could not open', 'تعذّر الفتح'));
      }
    }
  }

  Future<void> _accept() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'termsAccepted': true,
        'termsAcceptedAt': FieldValue.serverTimestamp(),
        'termsVersion': _termsVersion,
      }, SetOptions(merge: true));

      // Let the router through immediately (before the snapshot catches up).
      completeTermsConsent();
      if (mounted) context.go(homeRouteForCurrentRole());
    } catch (e) {
      if (mounted) {
        AppSnackbar.error(
            context, '${L.t('Error', 'خطأ')}: ${e.toString()}');
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _declineAndSignOut() async {
    // If they won't agree, they can't use the app — sign them out.
    try {
      await FirebaseAuth.instance.signOut();
    } catch (e, s) {
      reportSilentError(e, s, 'terms_consent_screen.declineAndSignOut');
    }
    if (mounted) context.go('/onboarding');
  }

  @override
  Widget build(BuildContext context) {
    // Block the hardware back button — consent is required to proceed.
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: Column(
          children: [
            // ── Pinned navy header ────────────────────────────────────────
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Hp.hero,
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(7.w)),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(6.w, 3.h, 6.w, 3.4.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 15.w,
                        height: 15.w,
                        decoration: BoxDecoration(
                          color: Hp.orange,
                          borderRadius: BorderRadius.circular(4.5.w),
                          boxShadow: Hp.orangeShadow,
                        ),
                        child: AppGlyph(PhosphorIconsDuotone.shieldCheck,
                            color: Colors.white, size: 8.w),
                      ),
                      SizedBox(height: 2.2.h),
                      Text(
                        L.t('Welcome to NEXUS', 'مرحباً بك في NEXUS'),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 24.sp,
                          fontWeight: FontWeight.w900,
                          height: 1.2,
                        ),
                      ),
                      SizedBox(height: 1.h),
                      Text(
                        L.t(
                            'Before you continue, please review and accept the following. You only need to do this once.',
                            'قبل المتابعة، الرجاء الاطّلاع والموافقة على التالي. تحتاج تعملها مرة واحدة فقط.'),
                        style: TextStyle(
                          color: Hp.onHeroMuted,
                          fontSize: 14.5.sp,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // ── Documents + consent ───────────────────────────────────────
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(5.w, 2.6.h, 5.w, 2.h),
                children: [
                  Padding(
                    padding: EdgeInsets.only(bottom: 1.2.h, right: 1.w, left: 1.w),
                    child: Text(
                      L.t('Read before agreeing', 'اقرأ قبل الموافقة'),
                      style: TextStyle(
                        color: Hp.inkSoft,
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    decoration: Hp.card,
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        _linkRow(
                          icon: PhosphorIconsDuotone.fileText,
                          label: L.t('Terms of Use', 'شروط الاستخدام'),
                          hint: L.t('How NEXUS may be used', 'قواعد استخدام التطبيق'),
                          onTap: () => _openUrl('https://nexusjo.fit/terms'),
                        ),
                        const Divider(height: 1, color: Hp.line, indent: 16, endIndent: 16),
                        _linkRow(
                          icon: PhosphorIconsDuotone.shieldWarning,
                          label: L.t('Privacy Policy', 'سياسة الخصوصية'),
                          hint: L.t('What we keep and why', 'شو منحفظ من بياناتك وليش'),
                          onTap: () => _openUrl('https://nexusjo.fit/privacy'),
                        ),
                        const Divider(height: 1, color: Hp.line, indent: 16, endIndent: 16),
                        _linkRow(
                          icon: PhosphorIconsDuotone.copyright,
                          label: L.t('Copyright', 'حقوق النشر'),
                          hint: L.t('Content ownership', 'ملكية المحتوى'),
                          onTap: () => _openUrl('https://nexusjo.fit'),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 2.2.h),

                  // Agree checkbox — the whole card is the tap target.
                  GestureDetector(
                    onTap: () => setState(() => _agreed = !_agreed),
                    behavior: HitTestBehavior.opaque,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: EdgeInsets.all(4.w),
                      decoration: BoxDecoration(
                        color: _agreed ? Hp.orangeBg : Hp.surface,
                        borderRadius: BorderRadius.circular(4.w),
                        border: Border.all(
                          color: _agreed ? Hp.orange : Hp.line,
                          width: _agreed ? 1.6 : 1,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 7.w,
                            height: 7.w,
                            decoration: BoxDecoration(
                              color: _agreed ? Hp.orange : Hp.surface,
                              borderRadius: BorderRadius.circular(2.w),
                              border: Border.all(
                                  color: _agreed ? Hp.orange : Hp.faint, width: 1.8),
                            ),
                            child: _agreed
                                ? AppGlyph(PhosphorIconsDuotone.check,
                                    color: Colors.white, size: 5.w)
                                : null,
                          ),
                          SizedBox(width: 3.w),
                          Expanded(
                            child: Text(
                              L.t(
                                  'I have read and agree to the Terms of Use, Privacy Policy and Copyright.',
                                  'قرأت وأوافق على شروط الاستخدام وسياسة الخصوصية وحقوق النشر.'),
                              style: TextStyle(
                                color: Hp.ink,
                                fontSize: 14.5.sp,
                                height: 1.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ── Actions ───────────────────────────────────────────────────
            SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 1.5.h),
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 6.8.h,
                      child: ElevatedButton(
                        onPressed: (!_agreed || _saving) ? null : _accept,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Hp.orange,
                          disabledBackgroundColor: Hp.fill,
                          foregroundColor: Colors.white,
                          disabledForegroundColor: Hp.faint,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4.w)),
                        ),
                        child: _saving
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                    color: Colors.white, strokeWidth: 2.5))
                            : Text(
                                L.t('Agree & Continue', 'موافق ومتابعة'),
                                style: TextStyle(
                                    fontSize: 16.5.sp,
                                    fontWeight: FontWeight.w900)),
                      ),
                    ),
                    SizedBox(height: 0.6.h),
                    TextButton(
                      onPressed: _saving ? null : _declineAndSignOut,
                      child: Text(
                        L.t('Decline and sign out', 'رفض وتسجيل الخروج'),
                        style: TextStyle(
                          color: Hp.muted,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _linkRow({
    required DuoIcon icon,
    required String label,
    required String hint,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.8.h),
          child: Row(
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(
                  color: Hp.orangeBg,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: AppGlyph(icon, color: Hp.orangeText, size: 6.w),
              ),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: TextStyle(
                            color: Hp.ink,
                            fontSize: 15.5.sp,
                            fontWeight: FontWeight.w800)),
                    SizedBox(height: 0.2.h),
                    Text(hint,
                        style: TextStyle(color: Hp.muted, fontSize: 13.sp)),
                  ],
                ),
              ),
              AppGlyph(PhosphorIconsDuotone.arrowSquareOut, color: Hp.muted, size: 5.w),
            ],
          ),
        ),
      ),
    );
  }
}
