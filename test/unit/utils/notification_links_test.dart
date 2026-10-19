import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/services/notification_links.dart';

void main() {
  const me = 'playerUid1';

  String? link(Map<String, dynamic> n, {String? notifId}) =>
      notificationLink(n, myUid: me, notifId: notifId);

  group('notificationLink', () {
    test('a chat message opens that conversation, not home', () {
      final l = link({
        'type': 'chat',
        'route': '/dashboard',
        'chatId': 'coachUid9_playerUid1',
        'senderName': 'كابتن أحمد',
      });
      expect(l, startsWith('/chat?'));
      final u = Uri.parse(l!);
      expect(u.queryParameters['id'], 'coachUid9_playerUid1');
      expect(u.queryParameters['name'], 'كابتن أحمد');
      expect(isAllowedLink(l), isTrue);
      expect(isHomeLink(l), isFalse);
    });

    test('a comment or like opens the post itself', () {
      final l = link({'type': 'community_comment', 'route': '/community', 'postId': 'p123'});
      expect(l, '/dashboard?tab=community&post=p123');
      expect(isAllowedLink(l!), isTrue);
      expect(link({'type': 'community_like', 'postId': 'p9'}), '/dashboard?tab=community&post=p9');
    });

    test('routes that do not exist or crash are replaced', () {
      expect(link({'type': 'level_up', 'route': '/community'}), '/dashboard?tab=community');
      expect(link({'type': 'workout_plan', 'route': '/exercise_selection'}), '/dashboard?tab=workout');
      expect(link({'type': 'x', 'route': '/active-session'}), '/dashboard?tab=workout');
      expect(isAllowedLink('/exercise_selection'), isFalse);
      expect(isAllowedLink('/active-session'), isFalse);
      expect(isAllowedLink('/community'), isFalse);
    });

    test('the same type goes to the player, or to the coach for that player', () {
      // To the player themselves.
      expect(link({'type': 'plan_suggestion', 'route': '/dashboard', 'playerId': me}),
          '/dashboard?tab=workout');
      // To their coach: that player's page.
      expect(link({'type': 'plan_suggestion', 'route': '/coach_dashboard', 'playerId': 'p77'}),
          '/coach_player_detail?uid=p77');
      expect(link({'type': 'health_review', 'playerUid': 'p77'}), '/coach_player_detail?uid=p77');
      expect(link({'type': 'workout_skip', 'route': '/coach_monitoring', 'senderId': 'p5'}),
          '/coach_player_detail?uid=p5');
      expect(link({'type': 'nutrition_plan_request', 'senderId': 'p5'}),
          '/coach_player_detail?uid=p5');
    });

    test('nudges open their tab', () {
      expect(link({'type': 'meals_nudge', 'route': '/dashboard'}), '/dashboard?tab=nutrition');
      expect(link({'type': 'workout_nudge', 'route': '/dashboard'}), '/dashboard?tab=workout');
    });

    test('super admin notifications open the right inbox', () {
      expect(link({'type': 'library_submission', 'route': '/super_admin'}), '/super_admin?open=library');
      expect(link({'type': 'sa_feedback'}), '/super_admin?open=feedback');
      expect(link({'type': 'sa_support'}, notifId: 'support_T1abc_M9'),
          '/super_admin?open=support&id=T1abc');
      expect(link({'type': 'device_request', 'route': '/super_admin'}), '/super_admin?open=devices');
      // The gym owner's copy of the same request keeps its own screen.
      expect(link({'type': 'device_request', 'route': '/admin'}), '/admin');
    });

    test('a stored route that is already precise is kept', () {
      expect(link({'type': 'spot_message', 'route': '/spot_chat?id=abc'}), '/spot_chat?id=abc');
      expect(link({'type': 'progress_note', 'route': '/progress_report'}), '/progress_report');
      expect(link({'type': 'library_review', 'route': '/my_submissions'}), '/my_submissions');
      expect(link({'type': 'machine_report'}), '/gym_machines');
      expect(link({'type': 'buddy'}), '/buddy');
      expect(link({'type': 'meal_ready', 'route': '/my_meal_orders'}), '/my_meal_orders');
    });

    test('a plain message has no destination — it is shown instead', () {
      expect(link({'type': 'broadcast', 'route': '/dashboard'}), isNull);
      expect(link({'type': 'super_admin'}), isNull);
      expect(link({'type': 'subscription_reminder', 'route': '/dashboard'}), isNull);
    });
  });

  group('isAllowedLink refuses what a forged push could carry', () {
    test('unknown screens, schemes, hosts and parameters', () {
      for (final bad in [
        'https://evil.com/dashboard',
        '//evil.com/x',
        '/admin_secret',
        '/dashboard?tab=../../x',
        '/dashboard?evil=1',
        '/chat',
        '/chat?id=a/b',
        '/coach_player_detail',
        '/super_admin?open=deleteEverything',
        '/spot_chat?id=a b',
        '/chat?id=x_y&name=<script>',
      ]) {
        expect(isAllowedLink(bad), isFalse, reason: bad);
      }
    });

    test('forged ids never reach a link', () {
      expect(link({'type': 'chat', 'chatId': '../users'}), isNull);
      expect(link({'type': 'community_comment', 'postId': 'a/b'}), '/dashboard?tab=community');
    });
  });
}
