part of '../profile_settings_screen.dart';

extension _ProfileSettingsScreenOpenUrl on ProfileSettingsScreen {
  /// Opens a legal page (privacy / terms) inside the app. On iOS this uses
  /// SFSafariViewController (in-app browser) which satisfies App Store review.
  Future<void> _openUrl(BuildContext context, String url) async {
    try {
      final ok = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.inAppBrowserView,
      );
      if (!ok && context.mounted) {
        AppSnackbar.error(context, L.t('Could not open', 'تعذّر الفتح'));
      }
    } catch (_) {
      if (context.mounted) {
        AppSnackbar.error(context, L.t('Could not open', 'تعذّر الفتح'));
      }
    }
  }
}
