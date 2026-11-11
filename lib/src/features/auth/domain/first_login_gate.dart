/// Application navigation policy. Firebase MFA remains the server boundary.
String? firstLoginGate({
  required bool otpPending,
  required bool temporaryPassword,
}) {
  if (otpPending) return '/phone_2fa';
  if (temporaryPassword) return '/change_password';
  return null;
}
