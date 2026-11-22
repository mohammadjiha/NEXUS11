/// An MFA resolver result belongs to one authentication attempt and account.
/// This is UI coordination, not a replacement for Firebase's MFA enforcement.
class LoginMfaProof {
  int _attempt = 0;
  String? _uid;

  int begin() {
    _uid = null;
    return ++_attempt;
  }

  void record(int attempt, String? verifiedUid, String? currentUid) {
    if (attempt == _attempt && verifiedUid != null && verifiedUid == currentUid) {
      _uid = verifiedUid;
    }
  }

  bool consume(String uid, String? currentUid) {
    final valid = _uid == uid && currentUid == uid;
    _uid = null;
    return valid;
  }
}
