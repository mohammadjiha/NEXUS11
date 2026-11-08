import 'package:flutter/material.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/localization/app_localizations.dart';
import '../design/app_glyph.dart';
import '../utils/phone_utils.dart';
import 'app_snackbar.dart';

/// Opens WhatsApp on a chat with one player, with the message already typed.
///
/// WHY THIS AND NOT THE WHATSAPP BUSINESS API
/// ──────────────────────────────────────────
/// The API can send unprompted messages, which is the part that costs money,
/// needs Meta's approval, needs pre-approved templates, and can get a number
/// banned for sending what recipients report as spam.
///
/// This does none of that. It is a `wa.me` link: it opens the coach's own
/// WhatsApp, on the player's chat, with the text prefilled. A human still
/// presses send. No API, no account review, no per-message fee, no template
/// approval, and nothing to ban — every message comes from the coach's own
/// number the way it always did.
///
/// It also works on a player who has NEVER opened NEXUS, which is most of
/// them: WhatsApp is not our app, so no token, no install and no login is
/// needed for the message to arrive. For chasing dues that matters more than
/// anything a push notification can do.
///
/// The tradeoff is honest: this cannot be automated or scheduled. It is a
/// tool for a person doing collections, not a background job. The daily
/// reminder function is the automated half; this is the follow-up.
Future<void> openWhatsAppToPlayer(
  BuildContext context, {
  required String? phone,
  required String playerName,
  double? amountDue,
  String? gymName,
  /// A message of the caller's own, used instead of the dues/renewal text —
  /// e.g. the coach checking in on a member who stopped training.
  String? customText,
}) async {
  // normalizePhone yields E.164 (+962…). wa.me wants the digits WITHOUT the
  // plus — passing it through produces a link WhatsApp silently refuses to
  // resolve, which looks exactly like "the button does nothing".
  final e164 = normalizePhone(phone ?? '');
  if (!isUsablePhone(e164)) {
    AppSnackbar.error(
      context,
      L.t('No phone number saved for this member',
          'ما في رقم هاتف محفوظ لهذا العضو'),
    );
    return;
  }
  final digits = e164.replaceFirst('+', '');

  final name = playerName.trim();
  final who = name.isEmpty ? L.t('there', 'فيك') : name;
  final from = (gymName ?? '').trim();

  // Two messages, because chasing an amount and asking about a renewal are
  // different conversations and the wrong one reads as careless.
  final String text;
  if (customText != null && customText.trim().isNotEmpty) {
    text = customText;
  } else if (amountDue != null && amountDue > 0) {
    final amount = amountDue % 1 == 0
        ? amountDue.toInt().toString()
        : amountDue.toStringAsFixed(2);
    text = L.t(
      'Hi $who 👋\n'
          '${from.isEmpty ? '' : 'This is $from. '}'
          'A friendly reminder that $amount JD is still outstanding on your '
          'subscription. Let me know how you\'d like to settle it.',
      'مرحباً $who 👋\n'
          '${from.isEmpty ? '' : 'معك $from. '}'
          'تذكير ودّي إنه باقي عليك $amount دينار من الاشتراك. '
          'خبّرني كيف بتحب تسدّدها.',
    );
  } else {
    text = L.t(
      'Hi $who 👋\n'
          '${from.isEmpty ? '' : 'This is $from. '}'
          'Your subscription is coming up for renewal. Would you like me to '
          'send you the current prices?',
      'مرحباً $who 👋\n'
          '${from.isEmpty ? '' : 'معك $from. '}'
          'اشتراكك قرّب يخلص. بتحب أبعتلك الأسعار الحالية؟',
    );
  }

  // encodeComponent, not encodeFull: the message has newlines and Arabic, and
  // encodeFull leaves characters that break the query string.
  final uri = Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(text)}');

  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      AppSnackbar.error(
        context,
        L.t('Could not open WhatsApp', 'تعذّر فتح واتساب'),
      );
    }
  } catch (caught) {
    logIgnoredError(caught, 'core.whatsapp_dues_button');
    if (context.mounted) {
      AppSnackbar.error(
        context,
        L.t('Could not open WhatsApp', 'تعذّر فتح واتساب'),
      );
    }
  }
}

/// WhatsApp's own green. A brand mark, not a theme colour — recolouring it to
/// the app's orange would leave a button nobody recognises at a glance.
const _kWhatsAppGreen = Color(0xFF25D366);

/// Round WhatsApp button, sized to sit inside a member row.
class WhatsAppDuesButton extends StatelessWidget {
  const WhatsAppDuesButton({
    super.key,
    required this.phone,
    required this.playerName,
    this.amountDue,
    this.gymName,
    this.compact = false,
  });

  final String? phone;
  final String playerName;
  final double? amountDue;
  final String? gymName;

  /// Smaller, for dense list rows.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final side = compact ? 8.5.w : 10.w;
    return Semantics(
      button: true,
      label: L.t('Message on WhatsApp', 'راسله على واتساب'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openWhatsAppToPlayer(
          context,
          phone: phone,
          playerName: playerName,
          amountDue: amountDue,
          gymName: gymName,
        ),
        child: Container(
          width: side,
          height: side,
          decoration: BoxDecoration(
            color: _kWhatsAppGreen.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: AppGlyph(
            PhosphorIconsDuotone.chatCircleDots,
            size: compact ? 14.sp : 16.sp,
            color: _kWhatsAppGreen,
          ),
        ),
      ),
    );
  }
}
