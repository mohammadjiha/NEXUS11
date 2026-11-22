import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/domain/login_mfa_proof.dart';

void main() {
  test('a restored MFA token alone cannot satisfy a new login', () {
    final proof = LoginMfaProof();
    proof.begin();
    expect(proof.consume('old-account', 'old-account'), isFalse);
  });

  test('a completed resolver can satisfy its own login only once', () {
    final proof = LoginMfaProof();
    final attempt = proof.begin();
    proof.record(attempt, 'a', 'a');
    expect(proof.consume('a', 'a'), isTrue);
    expect(proof.consume('a', 'a'), isFalse);
  });

  test('a second login on the same account needs a new resolver', () {
    final proof = LoginMfaProof();
    final first = proof.begin();
    proof.record(first, 'a', 'a');
    proof.begin();
    expect(proof.consume('a', 'a'), isFalse);
  });

  test('a late resolver from another attempt cannot satisfy the new login', () {
    final proof = LoginMfaProof();
    final first = proof.begin();
    proof.begin();
    proof.record(first, 'a', 'a');
    expect(proof.consume('a', 'a'), isFalse);
  });

  test('account switching cannot reuse another accounts proof', () {
    final proof = LoginMfaProof();
    final attempt = proof.begin();
    proof.record(attempt, 'a', 'a');
    expect(proof.consume('b', 'b'), isFalse);
    expect(proof.consume('a', 'a'), isFalse);
    proof.record(attempt, 'a', 'b');
    expect(proof.consume('b', 'b'), isFalse);
  });
}
