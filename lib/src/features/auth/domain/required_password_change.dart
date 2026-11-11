/// Tracks the two independent writes without retaining the new password.
/// A failed profile write can be retried without changing Auth again.
class RequiredPasswordChange {
  bool credentialSaved = false;
  bool completed = false;

  Future<void> save({
    required Future<void> Function() updateCredential,
    required Future<void> Function() clearTemporaryFlag,
  }) async {
    if (completed) return;
    if (!credentialSaved) {
      await updateCredential();
      credentialSaved = true;
    }
    await clearTemporaryFlag();
    completed = true;
  }
}
