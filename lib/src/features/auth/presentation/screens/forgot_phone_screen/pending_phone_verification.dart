part of '../forgot_phone_screen.dart';

enum _Step { phone, otp, newPassword }

/// REDESIGN NOTE — restyled only. Every branch of _sendOtp / _verifyOtp /
/// _resetPassword, the rate limiter, the device-id rebind, the error mappers
/// and the AppBar's three-way back logic are byte-for-byte unchanged. What
/// moved: the black button and black focus ring became #F97316, the fields
/// picked up the pill/rounded look of the login screen, and the three steps
/// now show a progress bar — which only reads the existing `_step`.

/// The phone verification in flight, held OUTSIDE any widget.
///
/// WHY THIS IS NOT STATE ON THE SCREEN
/// ───────────────────────────────────
/// On iOS, Firebase phone auth opens a reCAPTCHA page in a browser and hands
/// control back through a URL. GoRouter does not match that URL, the error
/// route replaces this screen, and the State object — with `_verificationId`
/// and `_step` inside it — is disposed. When the router bounces back, a FRESH
/// screen is built at step one.
///
/// So the SMS arrives and the app is asking for the phone number again, with
/// nowhere to type the code. From the outside the app looks like it broke at
/// the exact moment somebody asked for help getting back in.
///
/// Keeping it here means the round-trip cannot erase it, whatever the router
/// does with the callback URL and whatever shape that URL takes next year.
class PendingPhoneVerification {
  PendingPhoneVerification._();

  static String? verificationId;
  static int? resendToken;
  static String phone = '';

  /// When the browser hop could still hand control back.
  ///
  /// WHY A DEADLINE AND NOT A BOOLEAN
  /// ────────────────────────────────
  /// This exists so app_router can tell a returning reCAPTCHA callback from a
  /// genuinely bad route. As a plain bool it was raised before
  /// `verifyPhoneNumber` and lowered again inside `codeSent` — and that is one
  /// step too early. The iOS order is: the player solves reCAPTCHA in the
  /// browser → Firebase accepts the token → the SMS request goes out →
  /// `codeSent` fires → and only THEN does the browser close and hand the URL
  /// back to the app. The flag was already false by the time the thing it was
  /// meant to identify arrived, so the callback fell through to the router's
  /// recovery screen — the "جارٍ إعادة توجيهك…" spinner.
  ///
  /// A deadline cannot be lowered too early by a callback firing out of the
  /// order someone assumed. Two minutes is longer than any hop and short
  /// enough that a genuinely broken route a minute later still gets the
  /// recovery screen it deserves.
  static DateTime? _hopDeadline;

  /// True while a browser hand-back is still plausible.
  static bool get inFlight =>
      _hopDeadline != null && DateTime.now().isBefore(_hopDeadline!);

  /// Call immediately before anything that may open the browser.
  static void expectHop() =>
      _hopDeadline = DateTime.now().add(const Duration(minutes: 2));

  static bool get hasCode =>
      (verificationId ?? '').isNotEmpty;

  static void clear() {
    verificationId = null;
    resendToken = null;
    phone = '';
    _hopDeadline = null;
  }
}

/// Three orange segments, one per _Step. Purely a readout of `_step`.
class _StepBar extends StatelessWidget {
  const _StepBar({required this.current, required this.total});

  final int current;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(total, (i) {
        final done = i < current;
        return Expanded(
          child: Container(
            height: 0.5.h,
            margin: EdgeInsetsDirectional.only(end: i == total - 1 ? 0 : 1.5.w),
            decoration: BoxDecoration(
              color: done ? Hp.orange : Hp.line,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        );
      }),
    );
  }
}
