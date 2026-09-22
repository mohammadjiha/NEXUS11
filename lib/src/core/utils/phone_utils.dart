/// The one place a phone number is turned into a number, and into the key
/// that finds an account by it.
///
/// WHY THIS FILE EXISTS
/// ────────────────────
/// There were eight hand-written copies of this, in four different wordings:
/// admin_repository, coach_repository, super_admin_service, admin_players_view,
/// members_management, profile_settings, forgot_phone and verify_phone_2fa.
/// They are bound by a silent contract — whoever WRITES accountRecovery/{key}
/// and whoever READS it must derive the identical key, or a player asking to
/// reset their password is told no account has that number.
///
/// Nothing enforced that contract. Reading the four versions found three ways
/// to derive a key nobody would look up; then counting the live collection
/// found that the one that actually mattered was a fourth, and none of the
/// three. Both halves are recorded here, because the gap between them is the
/// point.
///
/// WHAT READING THE CODE FOUND
///
///   • Arabic-Indic digits collapse to ONE shared key. Dart's \d means [0-9],
///     so ٠١٢٣ are not digits to it: "٠٧٩٦٥٩٢٧٨٩" came out as the key "962"
///     in all four versions, and every account entered that way would land on
///     accountRecovery/962, each overwriting the last.
///
///   • An empty phone produced "+962", key "962" — the same collision from
///     the other direction.
///
///   • super_admin_service stripped separators BEFORE testing for a leading
///     "00", so "00962796592789" became "+9620962796592789".
///
/// WHAT THE DATABASE ACTUALLY HELD
/// Of 304 recovery documents, ONE was keyed "962" and none were malformed by
/// the "00" bug — the three findings above are real but were nearly all
/// theory. 82 documents, more than a quarter of the collection, were keyed in
/// local format ("0796592789") because a caller had passed a RAW phone number
/// to the key function without normalising it first. The reader derives its
/// key from the E.164 number on the verified token, so it always looks up
/// "962796592789": those 82 records had never been read, not once, since the
/// day they were written.
///
/// So the rules below fold digits first and handle "00" before the branches —
/// and [phoneKey] normalises internally rather than trusting its caller to
/// have done it, because that is the mistake that was actually being made.
/// [recoveryKeyOrNull] refuses a key that cannot identify one account, so a
/// bad number costs that one account its recovery instead of taking everyone
/// else's.
library;

/// Arabic-Indic (٠-٩) and Extended Arabic-Indic/Persian (۰-۹) digits, mapped
/// to ASCII. Everything downstream — the regexes here, Firestore document
/// ids, E.164, libphonenumber — assumes 0-9.
String _foldDigits(String s) {
  final out = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      out.writeCharCode(0x30 + (r - 0x0660)); // ٠١٢٣٤٥٦٧٨٩
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      out.writeCharCode(0x30 + (r - 0x06F0)); // ۰۱۲۳۴۵۶۷۸۹
    } else {
      out.writeCharCode(r);
    }
  }
  return out.toString();
}

/// Separators and invisible characters that survive a copy-paste.
///
/// The RTL/LTR marks matter in this app specifically: a number copied out of
/// an Arabic WhatsApp chat arrives wrapped in U+200E/U+200F, which no version
/// of this function stripped, and which would end up inside a Firestore
/// document id.
/// Written as escapes, not as the characters themselves: all but the first
/// few are invisible, so literals here would be a regex nobody could read
/// or review.
final _separators =
    RegExp(r'[\s()\-\.\u00A0\u200B-\u200F\u202A-\u202E\u2066-\u2069]');

/// A phone number in E.164, or '' when [input] holds no number at all.
///
/// Jordan is assumed for a bare local number, which is what every call site
/// already assumed.
String normalizePhone(String input) {
  var v = _foldDigits(input).replaceAll(_separators, '').trim();
  if (v.isEmpty) return '';

  // Before the branches below, not after: "00962…" has to become "+962…"
  // while the leading zeros are still there to recognise.
  if (v.startsWith('00')) v = '+${v.substring(2)}';
  if (v.startsWith('+')) return v;
  if (v.startsWith('962')) return '+$v';
  if (v.startsWith('0')) return '+962${v.substring(1)}';
  return '+962$v';
}

/// The digits of [input], for use as an accountRecovery document id.
///
/// Normalises first, so callers may pass either a raw or an already-normalised
/// number — normalizePhone is idempotent on its own output.
String phoneKey(String input) =>
    normalizePhone(input).replaceAll(RegExp(r'[^0-9]'), '');

/// Whether [input] can identify one account.
///
/// A country code alone ("962"), a fragment, or nothing at all cannot: every
/// such value maps to the SAME document, so writing one there silently
/// overwrites whoever was in it. Full Jordanian mobile numbers are twelve
/// digits (962 + 9); eleven is allowed so a foreign number is not rejected
/// out of hand.
bool isUsablePhone(String input) {
  final k = phoneKey(input);
  return k.length >= 11 && k.length <= 15; // E.164 caps at 15
}

/// The accountRecovery key for [input], or null when [input] cannot identify
/// an account.
///
/// Prefer this over [phoneKey] at every WRITE site. A null means "do not
/// write a recovery record", which leaves that one account without phone
/// recovery — versus [phoneKey], which would hand back a shared id and take
/// recovery away from every other account that had already landed on it.
String? recoveryKeyOrNull(String input) =>
    isUsablePhone(input) ? phoneKey(input) : null;
