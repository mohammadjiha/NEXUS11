import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/domain/required_password_change.dart';

void main() {
  test('failed credential update never clears the temporary flag', () async {
    final flow = RequiredPasswordChange();
    var cleared = false;
    await expectLater(
      flow.save(
        updateCredential: () async => throw StateError('offline'),
        clearTemporaryFlag: () async => cleared = true,
      ),
      throwsStateError,
    );
    expect(flow.credentialSaved, isFalse);
    expect(cleared, isFalse);
  });

  test(
    'partial save retries only the profile write; completion is idempotent',
    () async {
      final flow = RequiredPasswordChange();
      var passwordWrites = 0;
      var profileWrites = 0;
      Future<void> save() => flow.save(
        updateCredential: () async {
          passwordWrites++;
        },
        clearTemporaryFlag: () async {
          profileWrites++;
          if (profileWrites == 1) throw StateError('offline');
        },
      );
      await expectLater(save(), throwsStateError);
      expect(flow.credentialSaved, isTrue);
      expect(flow.completed, isFalse);
      await save();
      await save();
      expect(passwordWrites, 1);
      expect(profileWrites, 2);
      expect(flow.completed, isTrue);
    },
  );
}
