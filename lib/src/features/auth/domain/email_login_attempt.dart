/// One email-link sign-in confirmation that this device asked for.
///
/// Firebase validates and consumes the real one-use code (`oobCode`). These
/// fields only tie the link that comes back to THIS sign-in on THIS device:
/// the same account, the same Firebase session (`authTime`), a random nonce
/// carried in the link's continue URL, and a ten-minute window. A link from
/// an earlier sign-in, another device or another account never matches.
class EmailLoginAttempt {
  const EmailLoginAttempt({
    required this.uid,
    required this.email,
    required this.authTime,
    required this.nonce,
    required this.createdAt,
  });

  /// How long a sent link may be used, measured from when it was requested.
  static const lifetime = Duration(minutes: 10);

  final String uid;
  final String email;
  final String nonce;

  /// Milliseconds since epoch of the Firebase session's sign-in.
  final int authTime;

  /// Milliseconds since epoch of when the link was requested.
  final int createdAt;

  static final _nonceShape = RegExp(r'^[a-f0-9]{64}$');

  bool matches({
    required String uid,
    required String email,
    required int authTime,
    required int now,
  }) =>
      this.uid == uid &&
      this.email == email &&
      this.authTime == authTime &&
      now >= createdAt &&
      now - createdAt < lifetime.inMilliseconds;

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'email': email,
    'authTime': authTime,
    'nonce': nonce,
    'createdAt': createdAt,
  };

  /// Null for anything malformed: a damaged record is never proof.
  static EmailLoginAttempt? fromJson(Map<String, dynamic> value) {
    final uid = value['uid'];
    final email = value['email'];
    final authTime = value['authTime'];
    final nonce = value['nonce'];
    final createdAt = value['createdAt'];
    if (uid is! String ||
        email is! String ||
        authTime is! int ||
        createdAt is! int ||
        nonce is! String ||
        !_nonceShape.hasMatch(nonce)) {
      return null;
    }
    return EmailLoginAttempt(
      uid: uid,
      email: email,
      authTime: authTime,
      nonce: nonce,
      createdAt: createdAt,
    );
  }
}

/// The path of the continue URL that marks a sign-in confirmation link.
const emailLoginContinuePath = '/login_email';

/// Finds the Firebase `verifyEmail` action inside an incoming link.
///
/// Firebase wraps the action in a Hosting link (`/__/auth/links?link=…`), so
/// up to three levels of `link` / `deep_link_id` are unwrapped. Only the
/// project's own Hosting domains are accepted, and only a `verifyEmail`
/// action: a password-reset or email-change link is never treated as a
/// sign-in confirmation. The account's email is never read from the URL.
Uri? emailLoginAction(Uri uri, String projectId) {
  final hosts = {'$projectId.firebaseapp.com', '$projectId.web.app'};
  var current = uri;
  for (var depth = 0; depth < 3; depth++) {
    if (current.scheme != 'https' || !hosts.contains(current.host)) {
      return null;
    }
    final params = current.queryParameters;
    if (params['mode'] == 'verifyEmail' &&
        (params['oobCode']?.isNotEmpty ?? false)) {
      return current;
    }
    final nested = params['link'] ?? params['deep_link_id'];
    if (nested == null) return null;
    final parsed = Uri.tryParse(nested);
    if (parsed == null) return null;
    current = parsed;
  }
  return null;
}

/// Whether [action] was sent for [attempt]: its continue URL must be this
/// project's sign-in confirmation path carrying the attempt's nonce.
bool emailActionMatchesAttempt(
  Uri action,
  EmailLoginAttempt attempt,
  String projectId,
) {
  final state = Uri.tryParse(action.queryParameters['continueUrl'] ?? '');
  return state != null &&
      state.scheme == 'https' &&
      state.host == '$projectId.firebaseapp.com' &&
      state.path == emailLoginContinuePath &&
      state.queryParameters['attempt'] == attempt.nonce;
}
