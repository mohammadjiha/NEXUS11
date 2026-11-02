import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/services/store_review_service.dart';
import '../../auth/data/auth_repository.dart';
import '../data/feedback_repository.dart';
import '../../support/support_chat.dart';

/// App-wide feedback / support form. Reachable from the floating button on
/// every player, coach and admin screen. Submissions land in the top-level
/// `feedback` collection that the Super Admin reviews.
class FeedbackScreen extends ConsumerStatefulWidget {
  const FeedbackScreen({super.key});

  @override
  ConsumerState<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends ConsumerState<FeedbackScreen> {
  final _messageCtrl = TextEditingController();
  String _category = 'bug';
  bool _sending = false;

  // (key, icon) — labels come from localization via _catLabel.
  static const _categories = [
    ('bug', PhosphorIconsDuotone.bug),
    ('idea', PhosphorIconsDuotone.lightbulb),
    ('support', PhosphorIconsDuotone.headset),
    ('app_issue', PhosphorIconsDuotone.deviceMobileSlash),
    ('sponsor', PhosphorIconsDuotone.handshake),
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
        .where((p) => p != null && p.trim().isNotEmpty)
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
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The navy header runs under the status bar: light icons.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Ax.ground,
        body: SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: 4.h + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _header(context),
              Padding(
                padding: EdgeInsets.fromLTRB(4.8.w, 2.6.h, 4.8.w, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Live chat: for when a form is too slow ─────────────
                    GestureDetector(
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const SupportChatScreen())),
                      child: Container(
                        padding: EdgeInsets.all(4.w),
                        margin: EdgeInsets.only(bottom: 2.4.h),
                        decoration: BoxDecoration(
                          color: Ax.hero,
                          borderRadius: BorderRadius.circular(4.w),
                          boxShadow: Ax.heroShadow,
                        ),
                        child: Row(children: [
                          Container(
                            width: 11.w,
                            height: 11.w,
                            decoration: const BoxDecoration(
                                color: Ax.orange, shape: BoxShape.circle),
                            child: AppGlyph(PhosphorIconsDuotone.chats,
                                color: Colors.white, size: 17.sp),
                          ),
                          SizedBox(width: 3.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('محادثة مباشرة مع الدعم',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 15.sp,
                                        fontWeight: FontWeight.w900)),
                                Text('احكي معنا هلأ وخلّينا نحلّها سوا',
                                    style: TextStyle(
                                        color: Ax.onHeroMuted, fontSize: 13.sp)),
                              ],
                            ),
                          ),
                          AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true,
                              color: Colors.white, size: 20.sp),
                        ]),
                      ),
                    ),
                    // ── What is it about ───────────────────────────────────
                    _sectionLabel('fb_category'.tr(context)),
                    SizedBox(height: 1.2.h),
                    Wrap(
                      spacing: 2.w,
                      runSpacing: 1.h,
                      children: _categories.map((c) {
                        final selected = _category == c.$1;
                        return GestureDetector(
                          onTap: () => setState(() => _category = c.$1),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: EdgeInsets.symmetric(
                              horizontal: 3.6.w,
                              vertical: 1.2.h,
                            ),
                            decoration: BoxDecoration(
                              // Selected: the navy hero colour, like every
                              // chosen option in the player's app. The old
                              // coral-red read as an error state on a form
                              // whose first option is literally "problem".
                              color: selected ? Ax.ink : Colors.white,
                              borderRadius: BorderRadius.circular(99),
                              boxShadow: selected ? null : Ax.cardShadow,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppGlyph(
                                  c.$2,
                                  size: 16.sp,
                                  color: selected ? Ax.orange : Ax.orangeText,
                                ),
                                SizedBox(width: 1.6.w),
                                Text(
                                  _catLabel(context, c.$1),
                                  style: TextStyle(
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w800,
                                    color: selected ? Colors.white : Ax.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    SizedBox(height: 3.h),

                    // ── Message ───────────────────────────────────────────
                    _sectionLabel('fb_message'.tr(context)),
                    SizedBox(height: 1.2.h),
                    Container(
                      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0.4.h),
                      decoration: Ax.card,
                      child: TextField(
                        controller: _messageCtrl,
                        maxLines: 6,
                        maxLength: 3000,
                        cursorColor: Ax.orange,
                        style: TextStyle(
                          fontSize: 14.5.sp,
                          fontWeight: FontWeight.w500,
                          color: Ax.ink,
                          height: 1.5,
                        ),
                        decoration: InputDecoration(
                          hintText: 'fb_message_hint'.tr(context),
                          hintStyle: TextStyle(
                            fontSize: 13.5.sp,
                            color: Ax.faint,
                          ),
                          counterStyle: TextStyle(
                            fontSize: 11.5.sp,
                            fontWeight: FontWeight.w700,
                            color: Ax.muted,
                          ),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                        ),
                      ),
                    ),
                    SizedBox(height: 2.2.h),

                    // ── Send ──────────────────────────────────────────────
                    GestureDetector(
                      onTap: _sending ? null : _submit,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: double.infinity,
                        height: 7.h,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _sending ? Ax.fill : Ax.orange,
                          borderRadius: BorderRadius.circular(99),
                          boxShadow: _sending ? null : Ax.orangeShadow,
                        ),
                        child: _sending
                            ? SizedBox(
                                width: 5.w,
                                height: 5.w,
                                child: const CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                  color: Ax.ink,
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AppGlyph(
                                    PhosphorIconsDuotone.paperPlaneRight, matchTextDirection: true,
                                    size: 16.sp,
                                    color: Ax.onOrange,
                                  ),
                                  SizedBox(width: 2.2.w),
                                  Text(
                                    'fb_submit'.tr(context),
                                    style: TextStyle(
                                      fontSize: 16.sp,
                                      fontWeight: FontWeight.w900,
                                      // Navy: white on this orange is 2.8:1.
                                      color: Ax.onOrange,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                    SizedBox(height: 3.2.h),

                    // ── Rate the app ──────────────────────────────────────
                    // A card of its own, not a list row under a grey rule.
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: StoreReviewService.openStoreListing,
                      child: Container(
                        padding: EdgeInsets.all(4.w),
                        decoration: Ax.card,
                        child: Row(
                          children: [
                            Container(
                              width: 12.w,
                              height: 12.w,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF4D6),
                                borderRadius: BorderRadius.circular(3.8.w),
                              ),
                              child: AppGlyph(
                                PhosphorIconsDuotone.star,
                                size: 20.sp,
                                color: const Color(0xFFF5A524),
                              ),
                            ),
                            SizedBox(width: 3.8.w),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'fb_rate_app'.tr(context),
                                    style: TextStyle(
                                      fontSize: 15.sp,
                                      fontWeight: FontWeight.w900,
                                      color: Ax.ink,
                                    ),
                                  ),
                                  SizedBox(height: 0.2.h),
                                  Text(
                                    'fb_rate_app_desc'.tr(context),
                                    style: TextStyle(
                                      fontSize: 12.5.sp,
                                      fontWeight: FontWeight.w500,
                                      color: Ax.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              width: 8.w,
                              height: 8.w,
                              decoration: const BoxDecoration(
                                color: Ax.fill,
                                shape: BoxShape.circle,
                              ),
                              // Mirrors itself under RTL.
                              child: AppGlyph(
                                PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                                color: Ax.inkSoft,
                                size: 16.sp,
                              ),
                            ),
                          ],
                        ),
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

  /// The navy panel under the status bar, like the other player screens:
  /// back, title, and one line on what this page is for.
  Widget _header(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Ax.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(7.w)),
        boxShadow: Ax.heroShadow,
      ),
      padding: EdgeInsets.fromLTRB(
        4.8.w,
        MediaQuery.paddingOf(context).top + 1.5.h,
        4.8.w,
        2.8.h,
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              width: 11.w,
              height: 11.w,
              decoration: const BoxDecoration(
                color: Ax.heroRaised,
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'fb_title'.tr(context),
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 19.sp,
                  ),
                ),
                Text(
                  L.t(
                    'We read every message.',
                    'بنقرأ كل رسالة بتوصلنا.',
                  ),
                  style: TextStyle(
                    color: Ax.onHeroMuted,
                    fontWeight: FontWeight.w500,
                    fontSize: 12.5.sp,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 11.w,
            height: 11.w,
            decoration: BoxDecoration(
              color: Ax.orange,
              borderRadius: BorderRadius.circular(3.5.w),
            ),
            child: AppGlyph(
              PhosphorIconsDuotone.chats,
              size: 17.sp,
              color: Ax.onOrange,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 15.sp,
      fontWeight: FontWeight.w900,
      color: Ax.ink,
    ),
  );
}
