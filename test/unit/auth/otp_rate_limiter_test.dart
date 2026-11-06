// The SMS code limiter on the sign-in and phone-verification screens: five
// codes per number per ten minutes, then a friendly wait instead of
// Firebase's own "too-many-requests".

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/main.dart' as app_main;
import 'package:nexus/src/core/utils/otp_rate_limiter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    app_main.globalSharedPrefs = prefs;
  });

  setUp(() async => prefs.clear());

  const phone = '+962790000001';

  test('a number that never asked can ask', () {
    expect(OtpRateLimiter.canSend(phone), isTrue);
    expect(OtpRateLimiter.secondsUntilReset(phone), 0);
  });

  test('five codes are allowed, the sixth waits', () {
    for (var i = 0; i < OtpRateLimiter.maxSendsPerWindow; i++) {
      expect(OtpRateLimiter.canSend(phone), isTrue, reason: 'send ${i + 1}');
      OtpRateLimiter.recordSend(phone);
    }
    expect(OtpRateLimiter.canSend(phone), isFalse);
    final wait = OtpRateLimiter.secondsUntilReset(phone);
    expect(wait, greaterThan(0));
    expect(wait, lessThanOrEqualTo(OtpRateLimiter.windowDuration.inSeconds));
  });

  test('each number has its own limit', () {
    for (var i = 0; i < OtpRateLimiter.maxSendsPerWindow; i++) {
      OtpRateLimiter.recordSend(phone);
    }
    expect(OtpRateLimiter.canSend(phone), isFalse);
    expect(OtpRateLimiter.canSend('+962790000002'), isTrue);
  });

  test('the same number written with spaces or dashes shares one limit', () {
    for (var i = 0; i < OtpRateLimiter.maxSendsPerWindow; i++) {
      OtpRateLimiter.recordSend('+962 79-000-0001');
    }
    expect(OtpRateLimiter.canSend(phone), isFalse);
  });

  test('the window opens again once ten minutes have passed', () async {
    for (var i = 0; i < OtpRateLimiter.maxSendsPerWindow; i++) {
      OtpRateLimiter.recordSend(phone);
    }
    // Move the window's start back past its length.
    final key = 'otp_rate_${phone.replaceAll(RegExp(r'[^0-9+]'), '')}';
    final past = DateTime.now()
        .subtract(OtpRateLimiter.windowDuration + const Duration(seconds: 1))
        .millisecondsSinceEpoch;
    await prefs.setInt('${key}_start', past);

    expect(OtpRateLimiter.canSend(phone), isTrue);
    expect(OtpRateLimiter.secondsUntilReset(phone), 0);
    // The next code starts a fresh window at one.
    OtpRateLimiter.recordSend(phone);
    expect(prefs.getInt('${key}_count'), 1);
  });
}
