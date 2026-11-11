import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/domain/first_login_gate.dart';

void main() {
  test(
    'new player verifies phone, changes password, then leaves login gates',
    () {
      expect(
        firstLoginGate(otpPending: true, temporaryPassword: true),
        '/phone_2fa',
      );
      expect(
        firstLoginGate(otpPending: false, temporaryPassword: true),
        '/change_password',
      );
      expect(
        firstLoginGate(otpPending: false, temporaryPassword: false),
        isNull,
      );
    },
  );
  test('returning player and interrupted OTP cannot reach password change', () {
    expect(
      firstLoginGate(otpPending: true, temporaryPassword: false),
      '/phone_2fa',
    );
    expect(
      firstLoginGate(otpPending: true, temporaryPassword: true),
      '/phone_2fa',
    );
  });
}
