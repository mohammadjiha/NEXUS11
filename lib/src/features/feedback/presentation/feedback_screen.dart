import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/services/store_review_service.dart';
import '../../auth/data/auth_repository.dart';
import '../data/feedback_repository.dart';

/// App-wide feedback / support form. Reachable from the floating button on
/// every player, coach and admin screen. Submissions land in the top-level
/// `feedback` collection that the Super Admin reviews.
class FeedbackScreen extends ConsumerStatefulWidget {
  const FeedbackScreen({super.key});

  @override
  ConsumerState<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends ConsumerState<FeedbackScreen> {
  static const _bg = Color(0xFFF5F5F7);
  static const _ink = Color(0xFF1C1C1E);
  static const _gray = Color(0xFF8E8E93);
  static const _accent = Color(0xFFFA4D5E);

  final _messageCtrl = TextEditingController();
  String _category = 'bug';
  bool _sending = false;

  // (key, icon) — labels come from localization via _catLabel.
  static const _categories = [
    ('bug', Icons.bug_report_rounded),
    ('idea', Icons.lightbulb_outline_rounded),
    ('support', Icons.support_agent_rounded),
    ('app_issue', Icons.phonelink_erase_rounded),
    ('sponsor', Icons.handshake_rounded),
  ];

  String _catLabel(BuildContext context, String key) {
    switch (key) {
      case 'bug':
        return 'fb_cat_bug'.tr(context);
      case 'idea':
        return 'fb_cat_idea'.tr(context);
      case 'support':
        return 'fb_cat_support'.tr(context);
      case 'app_issue':
        return 'fb_cat_app_issue'.tr(context);
      case 'sponsor':
        return 'fb_cat_sponsor'.tr(context);
      default:
        return key;
    }
  }

  @override
  void dispose() {
    _messageCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final msg = _messageCtrl.text.trim();
    if (msg.isEmpty || _sending) return;
    setState(() => _sending = true);

    final user = ref.read(currentUserModelProvider).asData?.value;
    final name = [user?.firstName, user?.lastName]
        .where((p) => p != null && p!.trim().isNotEmpty)
        .map((p) => p!.trim())
        .join(' ');

    String version = '';
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version}+${info.buildNumber}';
    } catch (_) {}

    String platform = 'other';
    try {
      if (Platform.isAndroid) {
        platform = 'android';
      } else if (Platform.isIOS) {
        platform = 'ios';
      }
    } catch (_) {}

    try {
      await ref.read(feedbackRepositoryProvider).submit(
            name: name.isEmpty ? (user?.email ?? 'user') : name,
            role: user?.role ?? 'player',
            gymId: user?.gymId,
            category: _category,
            message: msg,
            appVersion: version,
            platform: platform,
          );
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('fb_sent'.tr(context))),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${'error_prefix'.tr(context)}$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        iconTheme: const IconThemeData(color: _ink),
        title: Text(
          'fb_title'.tr(context),
          style: TextStyle(
              color: _ink, fontWeight: FontWeight.w800, fontSize: 18.sp),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(5.w),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'fb_category'.tr(context),
                style: TextStyle(
                    fontSize: 13.sp, fontWeight: FontWeight.w800, color: _gray),
              ),
              SizedBox(height: 1.5.h),
              Wrap(
                spacing: 2.w,
                runSpacing: 1.h,
                children: _categories.map((c) {
                  final selected = _category == c.$1;
                  return GestureDetector(
                    onTap: () => setState(() => _category = c.$1),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                          horizontal: 3.5.w, vertical: 1.h),
                      decoration: BoxDecoration(
                        color: selected ? _accent : Colors.white,
                        borderRadius: BorderRadius.circular(3.w),
                        border: Border.all(
                          color: selected
                              ? _accent
                              : const Color(0xFFE5E5EA),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(c.$2,
                              size: 16.sp,
                              color: selected ? Colors.white : _accent),
                          SizedBox(width: 1.5.w),
                          Text(
                            _catLabel(context, c.$1),
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w700,
                              color: selected ? Colors.white : _ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
              SizedBox(height: 3.h),
              Text(
                'fb_message'.tr(context),
                style: TextStyle(
                    fontSize: 13.sp, fontWeight: FontWeight.w800, color: _gray),
              ),
              SizedBox(height: 1.5.h),
              TextField(
                controller: _messageCtrl,
                maxLines: 6,
                maxLength: 3000,
                style: TextStyle(fontSize: 14.sp, color: _ink),
                decoration: InputDecoration(
                  hintText: 'fb_message_hint'.tr(context),
                  hintStyle: TextStyle(fontSize: 13.sp, color: _gray),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(3.w),
                    borderSide: const BorderSide(color: Color(0xFFE5E5EA)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(3.w),
                    borderSide: const BorderSide(color: Color(0xFFE5E5EA)),
                  ),
                ),
              ),
              SizedBox(height: 1.h),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _sending ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: EdgeInsets.symmetric(vertical: 1.7.h),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3.w)),
                  ),
                  child: _sending
                      ? SizedBox(
                          width: 5.w,
                          height: 5.w,
                          child: const CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          'fb_submit'.tr(context),
                          style: TextStyle(
                              fontSize: 15.sp, fontWeight: FontWeight.w800),
                        ),
                ),
              ),
              SizedBox(height: 3.h),
              const Divider(),
              SizedBox(height: 1.h),
              // Explicit "rate the app on the store" action.
              ListTile(
                onTap: StoreReviewService.openStoreListing,
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFD60A).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(2.5.w),
                  ),
                  child: const Icon(Icons.star_rounded,
                      color: Color(0xFFFFB300)),
                ),
                title: Text(
                  'fb_rate_app'.tr(context),
                  style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: _ink),
                ),
                subtitle: Text(
                  'fb_rate_app_desc'.tr(context),
                  style: TextStyle(fontSize: 12.sp, color: _gray),
                ),
                trailing:
                    const Icon(Icons.chevron_right_rounded, color: _gray),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
