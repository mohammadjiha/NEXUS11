import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/services/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('unavailable notification settings are not reported as user denial', () async {
    // Firebase is intentionally not initialized: failure to read permission
    // must not instruct the user to fix a permission they may already granted.
    expect(await NotificationService.pushAllowed(), isTrue);
  });
}
