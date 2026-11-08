import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/design/nexus_design.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/logout_loader.dart';
import '../../../auth/data/auth_repository.dart';
import '../../data/meal_vendor_repository.dart';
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
}) => showNxSheet<void>(
  context,
  (_) => _VendorSettingsSheet(vendor: vendor, onChangeCover: onChangeCover),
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    return NxSheet(
      title: L.t('Settings', 'الإعدادات'),
      grounded: true,
      children: [
        NxGroup([
          NxRow(
            icon: Icons.storefront_rounded,
            label: L.t('Kitchen details', 'بيانات المطبخ'),
            // Opened ON TOP of this sheet. Popping first would leave this
            // context deactivated, and a deactivated context cannot show
            // a sheet.
            onTap: () => showVendorProfileSheet(context, vendor),
          ),
          // Moved here from the dashboard header, where a picture set
          // once sat beside the name on a screen opened every day.
          NxRow(
            icon: Icons.add_photo_alternate_rounded,
            label: L.t('Cover picture', 'صورة الغلاف'),
            value: vendor.coverUrl.trim().isEmpty
                ? L.t('None', 'ما في')
                : L.t('Added', 'مضافة'),
            onTap: () {
              Navigator.pop(context);
              onChangeCover();
            },
          ),
          NxRow(
            icon: Icons.language_rounded,
            label: L.t('Language', 'اللغة'),
            value: isAr ? 'العربية' : 'English',
            onTap: () => ref
                .read(localeProvider.notifier)
                .setLocale(Locale(isAr ? 'en' : 'ar')),
          ),
        ]),

        // Same addresses as the player's profile settings.
        NxGroup([
          NxRow(
            icon: Icons.privacy_tip_rounded,
            label: L.t('Privacy policy', 'سياسة الخصوصية'),
            onTap: () => _open(context, 'https://nexusjo.fit/privacy'),
          ),
          NxRow(
            icon: Icons.description_rounded,
            label: L.t('Terms of use', 'شروط الاستخدام'),
            onTap: () => _open(context, 'https://nexusjo.fit/terms'),
          ),
        ]),

        NxGroup([
          NxRow(
            icon: Icons.logout_rounded,
            label: L.t('Sign out', 'تسجيل الخروج'),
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
          NxRow(
            icon: Icons.delete_forever_rounded,
            label: L.t('Delete account', 'حذف الحساب'),
            danger: true,
            onTap: () => _deleteAccount(context, ref),
          ),
        ]),
      ],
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
        backgroundColor: NxColor.surface,
        shape: RoundedRectangleBorder(borderRadius: NxRadius.lgAll),
        title: Text(
          L.t('Delete your kitchen?', 'حذف مطبخك نهائياً؟'),
          style: NxType.title.copyWith(color: NxColor.bad),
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
              style: NxType.body,
            ),
            SizedBox(height: NxSpace.sm),
            Text(vendor.name, style: NxType.heading),
            SizedBox(height: NxSpace.xs),
            NxTextField(controller: c),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: Text(L.t('Cancel', 'إلغاء'), style: NxType.body),
          ),
          TextButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(
              L.t('Delete', 'احذف'),
              style: NxType.body.copyWith(
                fontWeight: NxType.strong,
                color: NxColor.bad,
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
        L.t(
          'The name does not match — nothing was deleted',
          'الاسم مش مطابق — ما انحذف شي',
        ),
      );
      return;
    }

    // The deletion is NOT run inside runSignOutWithLoader: that helper
    // swallows every error, which is right for signing out and wrong here.
    // A failed deletion — no signal, say — would have closed the loader and
    // left the kitchen on its dashboard as if nothing had been asked, with no
    // word that its account still exists.
    final nav = Navigator.of(context, rootNavigator: true);
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    ));
    try {
      await ProviderScope.containerOf(context, listen: false)
          .read(mealVendorRepositoryProvider)
          .deleteVendor(vendor.id, typed);
    } on FirebaseFunctionsException catch (e) {
      nav.pop();
      if (context.mounted) {
        AppSnackbar.error(
          context,
          e.code == 'failed-precondition'
              ? L.t(
                  'The name does not match — nothing was deleted',
                  'الاسم مش مطابق — ما انحذف شي',
                )
              : L.t(
                  'Could not delete. Check your connection and try again.',
                  'تعذّر الحذف. تأكد من الإنترنت وجرّب مرة تانية.',
                ),
        );
      }
      return;
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.vendor_settings_sheet');
      nav.pop();
      if (context.mounted) {
        AppSnackbar.error(
          context,
          L.t(
            'Could not delete. Check your connection and try again.',
            'تعذّر الحذف. تأكد من الإنترنت وجرّب مرة تانية.',
          ),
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
    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && context.mounted) {
      AppSnackbar.error(context, L.t('Could not open', 'تعذّر الفتح'));
    }
  }
}
