import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/logout_loader.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../auth/data/auth_repository.dart';
import '../../domain/models/meal_vendor_models.dart';
import 'vendor_profile_sheet.dart';

/// Everything a kitchen account does that is not cooking.
///
/// Reuses the player's machinery rather than copying it: the same
/// localeProvider for language, the same policy URLs as profile settings, the
/// same runSignOutWithLoader + AuthRepository.signOut for signing out. Only
/// account deletion differs — see [_deleteAccount].
Future<void> showVendorSettingsSheet(
  BuildContext context,
  MealVendor vendor, {
  required VoidCallback onChangeCover,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          _VendorSettingsSheet(vendor: vendor, onChangeCover: onChangeCover),
    );

class _VendorSettingsSheet extends ConsumerWidget {
  const _VendorSettingsSheet({
    required this.vendor,
    required this.onChangeCover,
  });

  final MealVendor vendor;

  /// The dashboard's own picker. It owns the upload spinner and the write to
  /// the vendor document; this sheet only offers the door to it.
  final VoidCallback onChangeCover;

  /// Orange-700: the brand orange is 2.80:1 on white, under the 3:1 WCAG 2.2
  /// asks of icons that carry meaning.
  static const _iconOrange = Color(0xFFC2410C);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    return Container(
      padding: EdgeInsets.fromLTRB(5.w, 1.2.h, 5.w, 2.h),
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 0.6.h,
                decoration: BoxDecoration(
                  color: NexusPalette.line,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            SizedBox(height: 2.h),
            Text(
              L.t('Settings', 'الإعدادات'),
              style: TextStyle(
                fontSize: 20.sp,
                fontWeight: FontWeight.w800,
                color: NexusPalette.ink,
              ),
            ),
            SizedBox(height: 1.8.h),

            _group([
              _row(
                Icons.storefront_rounded,
                L.t('Kitchen details', 'بيانات المطبخ'),
                // Opened ON TOP of this sheet. Popping first would leave this
                // context deactivated, and a deactivated context cannot show
                // a sheet.
                onTap: () => showVendorProfileSheet(context, vendor),
              ),
              // Moved here from the dashboard header, where a picture set
              // once sat beside the name on a screen opened every day.
              _row(
                Icons.add_photo_alternate_rounded,
                L.t('Cover picture', 'صورة الغلاف'),
                value: vendor.coverUrl.trim().isEmpty
                    ? L.t('None', 'ما في')
                    : L.t('Added', 'مضافة'),
                onTap: () {
                  Navigator.pop(context);
                  onChangeCover();
                },
              ),
              _row(
                Icons.language_rounded,
                L.t('Language', 'اللغة'),
                value: isAr ? 'العربية' : 'English',
                onTap: () => ref
                    .read(localeProvider.notifier)
                    .setLocale(Locale(isAr ? 'en' : 'ar')),
              ),
            ]),
            SizedBox(height: 1.4.h),

            // Same addresses as the player's profile settings.
            _group([
              _row(
                Icons.privacy_tip_rounded,
                L.t('Privacy policy', 'سياسة الخصوصية'),
                onTap: () => _open(context, 'https://nexusjo.fit/privacy'),
              ),
              _row(
                Icons.description_rounded,
                L.t('Terms of use', 'شروط الاستخدام'),
                onTap: () => _open(context, 'https://nexusjo.fit/terms'),
              ),
            ]),
            SizedBox(height: 1.4.h),

            _group([
              _row(
                Icons.logout_rounded,
                L.t('Sign out', 'تسجيل الخروج'),
                danger: true,
                onTap: () {
                  // Read now, not inside the callback: `ref` belongs to this
                  // sheet, and the sheet is gone by the time sign-out runs.
                  // The sheet itself is not popped — the loader goes over
                  // it, and go('/onboarding') clears it with everything else.
                  final auth = ref.read(authRepositoryProvider);
                  runSignOutWithLoader(
                    context: context,
                    message: L.t('Signing out…', 'جارٍ تسجيل الخروج…'),
                    signOut: auth.signOut,
                    onDone: () => context.go('/onboarding'),
                  );
                },
              ),
              _row(
                Icons.delete_forever_rounded,
                L.t('Delete account', 'حذف الحساب'),
                danger: true,
                onTap: () => _deleteAccount(context, ref),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  /// Deletes the whole kitchen, not just the login.
  ///
  /// Goes through deleteMealVendor, which now accepts the kitchen deleting
  /// ITSELF. deleteMyAccount — the player's path — would remove the login and
  /// leave the kitchen live: still listed, still taking orders, with nobody
  /// behind it. The kitchen's past orders are kept, as they are for a super
  /// admin deletion — they are the players' receipts.
  ///
  /// Asks for the kitchen's name, like the super-admin panel does, and the
  /// function checks it again server-side.
  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final auth = ref.read(authRepositoryProvider);
    // Not disposed here on purpose: showDialog returns as soon as the dialog
    // is popped, while its closing animation is still drawing this field.
    // Disposing then trips "used after being disposed". It is a few bytes,
    // and it goes with the closure.
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4.w),
        ),
        title: Text(
          L.t('Delete your kitchen?', 'حذف مطبخك نهائياً؟'),
          style: TextStyle(
            fontSize: 17.sp,
            fontWeight: FontWeight.w800,
            color: NexusPalette.bad,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              L.t(
                'Your menu, pictures and login are deleted and cannot be '
                    'recovered. Past orders stay with the customers who made '
                    'them. Type your kitchen name to confirm:',
                'رح تنحذف قائمتك وصورك وحساب دخولك، وما في رجعة. الطلبات '
                    'القديمة بتضل عند الزبائن يلي طلبوها. اكتب اسم مطبخك للتأكيد:',
              ),
              style: TextStyle(
                fontSize: 14.sp,
                color: NexusPalette.ink,
                height: 1.5,
              ),
            ),
            SizedBox(height: 1.4.h),
            Text(
              vendor.name,
              style: TextStyle(
                fontSize: 15.5.sp,
                fontWeight: FontWeight.w800,
                color: NexusPalette.ink,
              ),
            ),
            SizedBox(height: 1.h),
            TextField(
              controller: c,
              style: TextStyle(fontSize: 14.sp),
              decoration: InputDecoration(
                filled: true,
                fillColor: NexusPalette.fill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.w),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: Text(
              L.t('Cancel', 'إلغاء'),
              style: TextStyle(fontSize: 14.sp, color: NexusPalette.ink),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(
              L.t('Delete', 'احذف'),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: NexusPalette.bad,
              ),
            ),
          ),
        ],
      ),
    );
    final typed = c.text.trim();
    if (ok != true || !context.mounted) return;

    if (typed != vendor.name.trim()) {
      AppSnackbar.error(
        context,
        L.t('The name does not match — nothing was deleted',
            'الاسم مش مطابق — ما انحذف شي'),
      );
      return;
    }

    // The deletion is NOT run inside runSignOutWithLoader: that helper
    // swallows every error, which is right for signing out and wrong here.
    // A failed deletion — no signal, say — would have closed the loader and
    // left the kitchen on its dashboard as if nothing had been asked, with no
    // word that its account still exists.
    final nav = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('deleteMealVendor')
          .call({'vendorId': vendor.id, 'confirmName': typed});
    } on FirebaseFunctionsException catch (e) {
      nav.pop();
      if (context.mounted) {
        AppSnackbar.error(
          context,
          e.code == 'failed-precondition'
              ? L.t('The name does not match — nothing was deleted',
                  'الاسم مش مطابق — ما انحذف شي')
              : L.t('Could not delete. Check your connection and try again.',
                  'تعذّر الحذف. تأكد من الإنترنت وجرّب مرة تانية.'),
        );
      }
      return;
    } catch (_) {
      nav.pop();
      if (context.mounted) {
        AppSnackbar.error(
          context,
          L.t('Could not delete. Check your connection and try again.',
              'تعذّر الحذف. تأكد من الإنترنت وجرّب مرة تانية.'),
        );
      }
      return;
    }
    nav.pop();

    // Deleted. The Auth account is already gone server-side; signing out
    // clears the local session so the router lets go of the dashboard.
    if (!context.mounted) return;
    await runSignOutWithLoader(
      context: context,
      message: L.t('Your kitchen was deleted', 'انحذف مطبخك'),
      signOut: auth.signOut,
      onDone: () => context.go('/onboarding'),
    );
  }

  static Future<void> _open(BuildContext context, String url) async {
    final ok = await launchUrl(Uri.parse(url),
        mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      AppSnackbar.error(context, L.t('Could not open', 'تعذّر الفتح'));
    }
  }

  Widget _group(List<Widget> rows) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4.w),
        ),
        child: Column(children: rows),
      );

  Widget _row(
    IconData icon,
    String label, {
    String? value,
    bool danger = false,
    required VoidCallback onTap,
  }) {
    final c = danger ? NexusPalette.bad : NexusPalette.ink;
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.7.h),
        child: Row(
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: (danger ? NexusPalette.bad : _iconOrange)
                    .withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(3.w),
              ),
              alignment: Alignment.center,
              child: Icon(icon,
                  size: 19.sp,
                  color: danger ? NexusPalette.bad : _iconOrange),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w700,
                  color: c,
                ),
              ),
            ),
            if (value != null)
              Text(
                value,
                style: TextStyle(fontSize: 14.sp, color: NexusPalette.muted),
              ),
            SizedBox(width: 1.5.w),
            Icon(Icons.chevron_right_rounded,
                size: 20.sp, color: NexusPalette.muted),
          ],
        ),
      ),
    );
  }
}
