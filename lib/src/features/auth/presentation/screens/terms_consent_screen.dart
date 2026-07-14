import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/widgets/app_snackbar.dart';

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
  static const String _termsVersion = '1.0';

  static const _bg = Color(0xFFF5F5F7);
  static const _card = Colors.white;
  static const _ink = Color(0xFF1C1C1E);
  static const _ink2 = Color(0xFF6E6E73);
  static const _line = Color(0xFFE5E5EA);
  static const _blue = Color(0xFF007AFF);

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
    } catch (_) {}
    if (mounted) context.go('/onboarding');
  }

  @override
  Widget build(BuildContext context) {
    // Block the hardware back button — consent is required to proceed.
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: _bg,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(6.w, 4.h, 6.w, 2.h),
                  children: [
                    Center(
                      child: Container(
                        width: 20.w,
                        height: 20.w,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF007AFF), Color(0xFF0A84FF)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(6.w),
                        ),
                        child: Icon(Icons.verified_user_rounded,
                            color: Colors.white, size: 11.w),
                      ),
                    ),
                    SizedBox(height: 2.5.h),
                    Text(
                      L.t('Welcome to NEXUS', 'مرحباً بك في NEXUS'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: _ink,
                          fontSize: 20.sp,
                          fontWeight: FontWeight.w900),
                    ),
                    SizedBox(height: 1.h),
                    Text(
                      L.t(
                          'Before you continue, please review and accept the following. You only need to do this once.',
                          'قبل المتابعة، الرجاء الاطّلاع والموافقة على التالي. تحتاج تعملها مرة واحدة فقط.'),
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(color: _ink2, fontSize: 13.sp, height: 1.5),
                    ),
                    SizedBox(height: 3.h),
                    _linkRow(
                      icon: Icons.description_rounded,
                      color: const Color(0xFF5B3FBF),
                      label: L.t('Terms of Use', 'شروط الاستخدام'),
                      onTap: () => _openUrl('https://nexusjo.fit/terms'),
                    ),
                    _linkRow(
                      icon: Icons.privacy_tip_rounded,
                      color: const Color(0xFF34C759),
                      label: L.t('Privacy Policy', 'سياسة الخصوصية'),
                      onTap: () => _openUrl('https://nexusjo.fit/privacy'),
                    ),
                    _linkRow(
                      icon: Icons.copyright_rounded,
                      color: const Color(0xFFFF9500),
                      label: L.t('Copyright', 'حقوق النشر'),
                      onTap: () => _openUrl('https://nexusjo.fit'),
                    ),
                    SizedBox(height: 2.h),
                    // Agree checkbox
                    GestureDetector(
                      onTap: () => setState(() => _agreed = !_agreed),
                      behavior: HitTestBehavior.opaque,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 6.w,
                            height: 6.w,
                            margin: EdgeInsets.only(top: 0.4.h),
                            decoration: BoxDecoration(
                              color: _agreed ? _blue : _card,
                              borderRadius: BorderRadius.circular(1.5.w),
                              border: Border.all(
                                  color: _agreed ? _blue : _line, width: 1.5),
                            ),
                            child: _agreed
                                ? const Icon(Icons.check_rounded,
                                    color: Colors.white, size: 16)
                                : null,
                          ),
                          SizedBox(width: 3.w),
                          Expanded(
                            child: Text(
                              L.t(
                                  'I have read and agree to the Terms of Use, Privacy Policy and Copyright.',
                                  'قرأت وأوافق على شروط الاستخدام وسياسة الخصوصية وحقوق النشر.'),
                              style: TextStyle(
                                  color: _ink,
                                  fontSize: 13.sp,
                                  height: 1.5,
                                  fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // Actions
              Padding(
                padding: EdgeInsets.fromLTRB(6.w, 1.h, 6.w, 2.h),
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: (!_agreed || _saving) ? null : _accept,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _blue,
                          disabledBackgroundColor:
                              _blue.withValues(alpha: 0.4),
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: 1.9.h),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(3.w)),
                        ),
                        child: _saving
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                    color: Colors.white, strokeWidth: 2))
                            : Text(
                                L.t('Agree & Continue', 'موافق ومتابعة'),
                                style: TextStyle(
                                    fontSize: 15.sp,
                                    fontWeight: FontWeight.w800)),
                      ),
                    ),
                    SizedBox(height: 1.h),
                    TextButton(
                      onPressed: _saving ? null : _declineAndSignOut,
                      child: Text(
                        L.t('Decline and sign out', 'رفض وتسجيل الخروج'),
                        style: TextStyle(color: _ink2, fontSize: 13.sp),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _linkRow({
    required IconData icon,
    required Color color,
    required String label,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.5.h),
      child: Material(
        color: _card,
        borderRadius: BorderRadius.circular(3.w),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(3.w),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3.w),
              border: Border.all(color: _line),
            ),
            child: Row(
              children: [
                Container(
                  width: 10.w,
                  height: 10.w,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2.5.w),
                  ),
                  child: Icon(icon, color: color, size: 19.sp),
                ),
                SizedBox(width: 4.w),
                Expanded(
                  child: Text(label,
                      style: TextStyle(
                          color: _ink,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700)),
                ),
                Icon(Icons.open_in_new_rounded, color: _ink2, size: 16.sp),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
