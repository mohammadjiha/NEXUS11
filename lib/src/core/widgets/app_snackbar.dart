import 'package:flutter/material.dart';

/// The kind of message — drives the accent color and icon.
enum SnackType { success, error, warning, info }

/// A single, app-wide unified snackbar. Every transient message (success,
/// error, warning, "copied", etc.) should go through here so they all look
/// identical everywhere: an elegant dark floating card with a colored icon
/// per type and white text.
///
/// Usage:
///   AppSnackbar.success(context, 'تم الحفظ');
///   AppSnackbar.error(context, 'حدث خطأ');
///   AppSnackbar.show(context, 'رسالة', type: SnackType.info);
class AppSnackbar {
  static const _bg = Color(0xFF1C1C1E); // elegant dark

  static (Color, IconData) _style(SnackType type) {
    switch (type) {
      case SnackType.success:
        return (const Color(0xFF34C759), Icons.check_circle_rounded);
      case SnackType.error:
        return (const Color(0xFFFF3B30), Icons.error_rounded);
      case SnackType.warning:
        return (const Color(0xFFFF9500), Icons.warning_amber_rounded);
      case SnackType.info:
        return (const Color(0xFF0A84FF), Icons.info_rounded);
    }
  }

  /// Show a unified snackbar. Clears any currently-visible one first so
  /// messages never stack on top of each other.
  static void show(
    BuildContext context,
    String message, {
    SnackType type = SnackType.info,
    Duration duration = const Duration(seconds: 3),
  }) {
    final (accent, icon) = _style(type);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: _bg,
        elevation: 8,
        duration: duration,
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        content: Row(
          children: [
            Icon(icon, color: accent, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Picks the type automatically from the message wording (Arabic + English).
  /// Lets existing generic helpers gain the right colored icon without having
  /// to pass a type at every call site.
  static void auto(BuildContext context, String message) {
    show(context, message, type: guessType(message));
  }

  static SnackType guessType(String message) {
    const errorHints = [
      'error', 'خطأ', 'فشل', 'failed', 'invalid', 'غير صحيح', 'تعذّر',
      'تعذر', 'لم ', 'لا يمكن', "can't", 'cannot', 'مطلوب', 'required', '⚠',
    ];
    const successHints = [
      '✅', 'تم', 'نجح', 'success', 'saved', 'حُفظ', 'حفظ', 'sent', 'أُرسل',
      'أرسل', 'added', 'أضيف', 'updated', 'removed', 'deleted', 'حُذف',
    ];
    final lower = message.toLowerCase();
    for (final h in errorHints) {
      if (message.contains(h) || lower.contains(h)) return SnackType.error;
    }
    for (final h in successHints) {
      if (message.contains(h) || lower.contains(h)) return SnackType.success;
    }
    return SnackType.info;
  }

  static void success(BuildContext context, String message) =>
      show(context, message, type: SnackType.success);

  static void error(BuildContext context, String message) =>
      show(context, message, type: SnackType.error);

  static void warning(BuildContext context, String message) =>
      show(context, message, type: SnackType.warning);

  static void info(BuildContext context, String message) =>
      show(context, message, type: SnackType.info);
}
