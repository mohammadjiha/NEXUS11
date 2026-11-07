part of '../ai_tracking_screen.dart';

// Read-only stream of the player's synced health metrics (HR / sleep).
final _healthMetricsProvider =
    StreamProvider.autoDispose<Map<String, dynamic>?>((ref) {
  return HealthSyncService.myMetricsStream();
});
