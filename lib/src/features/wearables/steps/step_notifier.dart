import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:nexus/core/localization/app_localizations.dart';

import 'step_core.dart';

/// Posts the walking notifications (half-way, goal, evening, sitting).
///
/// Uses its own channel so a player can mute walking nudges in the phone's
/// settings without losing coach messages.
class StepNotifier {
  const StepNotifier._();

  static const _channelId = 'nexus_steps';
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// [ownIsolate] is true inside the background service. There, nothing has
  /// initialised the plugin yet, so this does. In the app it must NOT:
  /// NotificationService already initialised it with the tap handler that
  /// routes notification taps, and initialising again would replace that
  /// handler for every notification in the app.
  static Future<void> init({required bool ownIsolate, String lang = 'ar'}) async {
    if (_ready) return;
    try {
      if (ownIsolate) {
        const android = AndroidInitializationSettings('@drawable/ic_stat_nexus');
        const ios = DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        );
        await _plugin.initialize(
          settings: const InitializationSettings(android: android, iOS: ios),
        );
      }
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(
            AndroidNotificationChannel(
              _channelId,
              lang == 'en' ? 'Walking alerts' : 'تنبيهات المشي',
              description: lang == 'en'
                  ? 'Halfway, goal reached, evening reminder, sitting too long'
                  : 'نص الطريق، وصلت هدفك، تذكير المسا، قاعد كتير',
              importance: Importance.high,
            ),
          );
      _ready = true;
    } catch (e) {
      debugPrint('StepNotifier: init failed: $e');
    }
  }

  static Future<void> show(StepAlert a) async {
    try {
      await _plugin.show(
        id: a.id,
        title: a.title,
        body: a.body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            L.t('Step alerts', 'تنبيهات المشي'),
            importance: Importance.high,
            priority: Priority.high,
            icon: '@drawable/ic_stat_nexus',
            styleInformation: BigTextStyleInformation(a.body),
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: false,
            presentSound: true,
          ),
        ),
        payload: '/dashboard',
      );
    } catch (e) {
      debugPrint('StepNotifier: show failed: $e');
    }
  }
}
