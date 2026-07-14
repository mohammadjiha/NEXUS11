import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/widgets/app_snackbar.dart';

/// "Contact the Developer" page — WhatsApp, call, email and website links.
class ContactDeveloperScreen extends StatelessWidget {
  const ContactDeveloperScreen({super.key});

  // ── Developer contact details ────────────────────────────────────────────
  static const String _phone = '+962796592789';
  static const String _phoneDigits = '962796592789'; // for wa.me / tel
  static const String _email = 'mohammadhindy2020@gmail.com';
  static const String _website = 'https://nexusjo.fit';

  // Light palette (matches AppTheme.lightTheme).
  static const _bg = Color(0xFFF5F5F7);
  static const _card = Colors.white;
  static const _ink = Color(0xFF1C1C1E);
  static const _ink2 = Color(0xFF6E6E73);
  static const _line = Color(0xFFE5E5EA);

  Future<void> _launch(BuildContext context, Uri uri) async {
    try {
      final ok =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && context.mounted) {
        AppSnackbar.error(
            context, L.t('Could not open', 'تعذّر الفتح'));
      }
    } catch (_) {
      if (context.mounted) {
        AppSnackbar.error(context, L.t('Could not open', 'تعذّر الفتح'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: _ink),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          L.t('Contact the Developer', 'تواصل مع المطوّر'),
          style: TextStyle(
              color: _ink, fontSize: 18.sp, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
        children: [
          // Header
          Center(
            child: Column(
              children: [
                Container(
                  width: 22.w,
                  height: 22.w,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF007AFF), Color(0xFF0A84FF)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(6.w),
                  ),
                  child: Icon(Icons.support_agent_rounded,
                      color: Colors.white, size: 12.w),
                ),
                SizedBox(height: 1.5.h),
                Text(
                  L.t('We\'re here to help', 'نحن هنا لمساعدتك'),
                  style: TextStyle(
                      color: _ink,
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  L.t('Questions, ideas or a problem? Reach out any time.',
                      'استفسار، فكرة، أو مشكلة؟ تواصل معنا بأي وقت.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _ink2, fontSize: 13.sp, height: 1.4),
                ),
              ],
            ),
          ),
          SizedBox(height: 3.h),

          _contactCard(
            context,
            icon: Icons.chat_rounded,
            color: const Color(0xFF25D366),
            label: L.t('WhatsApp', 'واتساب'),
            value: _phone,
            onTap: () => _launch(
              context,
              Uri.parse('https://wa.me/$_phoneDigits'),
            ),
          ),
          _contactCard(
            context,
            icon: Icons.phone_rounded,
            color: const Color(0xFF007AFF),
            label: L.t('Call', 'اتصال'),
            value: _phone,
            onTap: () => _launch(context, Uri.parse('tel:$_phone')),
          ),
          _contactCard(
            context,
            icon: Icons.email_rounded,
            color: const Color(0xFFFF3B30),
            label: L.t('Email', 'البريد الإلكتروني'),
            value: _email,
            onTap: () => _launch(
              context,
              Uri(scheme: 'mailto', path: _email),
            ),
          ),
          _contactCard(
            context,
            icon: Icons.language_rounded,
            color: const Color(0xFF1C1C1E),
            label: L.t('Website', 'الموقع الإلكتروني'),
            value: 'nexusjo.fit',
            onTap: () => _launch(context, Uri.parse(_website)),
          ),
        ],
      ),
    );
  }

  Widget _contactCard(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.5.h),
      child: Material(
        color: _card,
        borderRadius: BorderRadius.circular(4.w),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4.w),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4.w),
              border: Border.all(color: _line),
            ),
            child: Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  child: Icon(icon, color: color, size: 20.sp),
                ),
                SizedBox(width: 4.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: TextStyle(
                              color: _ink2,
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w600)),
                      SizedBox(height: 0.3.h),
                      Text(value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                              color: _ink,
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
                Icon(Icons.arrow_forward_ios_rounded,
                    color: _ink2, size: 14.sp),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
