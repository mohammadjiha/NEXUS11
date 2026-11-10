/// Where a notification opens when it is tapped — in the shade, in the banner
/// shown while the app is open, or in the in-app list.
///
/// One answer for all three, decided here from what the notification is
/// ABOUT (its type and the ids it carries), not only from the `route` its
/// sender happened to store. Those stored routes were often a home screen —
/// a coach's chat message said `/dashboard`, a comment said `/community` (no
/// such route exists), a new coach plan said `/exercise_selection` (a screen
/// that needs arguments a link cannot carry, so it crashed). Deciding it in
/// the app also fixes every notification already sitting in someone's list,
/// with no server deploy.
///
/// Pure Dart: no Firebase, no Flutter — see test/unit/utils/notification_links_test.dart.
library;

/// The player dashboard's tabs, by the name a link uses.
const kDashboardTabs = <String, int>{
  'home': 0,
  'workout': 1,
  'hub': 2,
  'nutrition': 3,
  'community': 4,
};

/// Super-admin screens a link may open on top of the shell.
const kSuperAdminScreens = {
  'feedback', 'support', 'devices', 'pro', 'kitchens', 'library', 'trials',
};

/// Screens a link may open with no arguments.
const _plainRoutes = <String>{
  '/dashboard', '/coach_dashboard', '/admin', '/super_admin', '/vendor',
  '/profile', '/quick-log', '/coach_notifications', '/coach_monitoring',
  '/ai_tracking', '/my_meal_orders', '/support_chat', '/spot_chats',
  '/progress_report', '/my_submissions', '/gym_machines', '/buddy',
};

/// Screens that take query parameters, and which ones.
const _paramRoutes = <String, Set<String>>{
  '/dashboard': {'tab', 'post'},
  '/super_admin': {'open', 'id'},
  '/chat': {'id', 'name'},
  '/coach_player_detail': {'uid'},
  '/spot_request': {'id'},
  '/spot_chat': {'id'},
};

final _idValue = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

/// True if [raw] is a link the app will follow.
///
/// Defence in depth (pentest finding N-03): a push is outside data, so only
/// known screens, known parameter names and plain-id values get through —
/// GoRouter's own redirects still apply after this.
bool isAllowedLink(String raw) {
  final u = Uri.tryParse(raw);
  if (u == null || u.hasScheme || u.hasAuthority || u.fragment.isNotEmpty) {
    return false;
  }
  final q = u.queryParameters;
  // The ids a screen cannot open without — checked before anything else, so
  // a bare `/chat` is refused too.
  const needs = {
    '/chat': 'id', '/spot_request': 'id', '/spot_chat': 'id',
    '/coach_player_detail': 'uid',
  };
  final required = needs[u.path];
  if (required != null && !q.containsKey(required)) return false;
  if (q.isEmpty) {
    return _plainRoutes.contains(u.path) || _paramRoutes.containsKey(u.path);
  }
  final allowed = _paramRoutes[u.path];
  if (allowed == null) return false;
  for (final e in q.entries) {
    if (!allowed.contains(e.key)) return false;
    final ok = switch (e.key) {
      'tab' => kDashboardTabs.containsKey(e.value),
      'open' => kSuperAdminScreens.contains(e.value),
      // Display only, never an id: any short line of text.
      'name' => e.value.length <= 60 &&
          !RegExp(r'[\u0000-\u001F<>]').hasMatch(e.value),
      _ => _idValue.hasMatch(e.value),
    };
    if (!ok) return false;
  }
  return true;
}

/// Home screens: a link to one of these REPLACES the stack. Any other link
/// opens ON TOP of where the person is, so Back returns there — as it does
/// for a chat opened from Facebook's notifications.
bool isHomeLink(String link) {
  final p = Uri.tryParse(link)?.path ?? link;
  return const {
    '/dashboard', '/coach_dashboard', '/admin', '/super_admin', '/vendor',
  }.contains(p);
}

String _id(Object? v) {
  final s = v is String ? v.trim() : '';
  return _idValue.hasMatch(s) ? s : '';
}

String _q(Map<String, String> params) => Uri(queryParameters: params).query;

/// The link for notification [n] (its Firestore fields, or a push's data),
/// or null when it is a message with nowhere to go — the caller then shows
/// the message itself.
///
/// [myUid] tells a notification ABOUT a player apart from one TO them: the
/// same type (a plan suggestion, a health check) goes to the player's own
/// workout tab, or — for their coach — to that player's page.
/// [notifId] is the notification's document id, which carries the ticket for
/// a support message.
String? notificationLink(
  Map<String, dynamic> n, {
  String? myUid,
  String? notifId,
}) {
  final type = n['type'] is String ? n['type'] as String : '';
  final stored = n['route'] is String ? (n['route'] as String).trim() : '';

  String dashboard(String tab, [Map<String, String> extra = const {}]) =>
      '/dashboard?${_q({'tab': tab, ...extra})}';

  // The player a staff notification is about.
  final player = _id(n['playerId'] ?? n['playerUid']);
  final aboutSomeoneElse = player.isNotEmpty && player != myUid;
  String playerPage(String uid) => '/coach_player_detail?${_q({'uid': uid})}';

  switch (type) {
    // ── Conversations ────────────────────────────────────────────────────
    case 'chat':
      final chat = _id(n['chatId']);
      if (chat.isEmpty) break;
      final name = '${n['senderName'] ?? ''}'.trim();
      return '/chat?${_q({
        'id': chat,
        if (name.isNotEmpty && name.length <= 60) 'name': name,
      })}';

    // ── Community: the post itself, with its comments ────────────────────
    case 'community_comment':
    case 'community_like':
      final post = _id(n['postId']);
      return post.isEmpty
          ? dashboard('community')
          : dashboard('community', {'post': post});
    case 'level_up':
      return dashboard('community');

    // ── The player's own training and food ───────────────────────────────
    case 'workout_plan':
    case 'plan_update':
    case 'health_cleared':
    case 'inactivity_nudge':
    case 'workout_nudge':
    case 'streak_milestone':
      return dashboard('workout');
    case 'nutrition_plan_updated':
    case 'meals_nudge':
      return dashboard('nutrition');
    case 'pr_achievement':
      return '/progress_report';

    // ── Same type, two readers: the player, or their coach ───────────────
    case 'plan_suggestion':
    case 'health_review':
    case 'training_update':
      return aboutSomeoneElse ? playerPage(player) : dashboard('workout');

    // ── A player telling their coach something ───────────────────────────
    case 'workout_skip':
    case 'coach_plan_followed':
    case 'nutrition_plan_request':
      final who = _id(n['senderId']);
      if (who.isNotEmpty && who != myUid) return playerPage(who);
      break;

    // ── Super admin inboxes ──────────────────────────────────────────────
    case 'sa_feedback':
    case 'sa_report':
      return '/super_admin?open=feedback';
    case 'sa_support':
      // The notification's id is support_{ticketId}_{messageId}.
      final m = RegExp(r'^support_([A-Za-z0-9]+)_').firstMatch(notifId ?? '');
      return m == null
          ? '/super_admin?open=support'
          : '/super_admin?${_q({'open': 'support', 'id': m.group(1)!})}';
    case 'sa_vendor_review':
      return '/super_admin?open=kitchens';
    // ── «رفيق الالتزام»: an invite, an answer, a workout, a cheer ────────
    case 'buddy':
      return '/buddy';
    // ── NEXUS Scan: a member reported a machine broken ───────────────────
    case 'machine_report':
      return '/gym_machines';
    case 'library_submission':
      return '/super_admin?open=library';
    case 'device_request':
      if (stored == '/super_admin') return '/super_admin?open=devices';
  }

  // Routes stored before this file existed that cannot be followed as they
  // are: the first does not exist, the other two crash without arguments.
  switch (Uri.tryParse(stored)?.path) {
    case '/community':
      return dashboard('community');
    case '/exercise_selection':
    case '/active-session':
      return dashboard('workout');
  }

  if (stored.isEmpty || !isAllowedLink(stored)) return null;
  // A bare home screen is not a destination: the notification is a message
  // (a broadcast, a note from the club) and the message is what to show.
  if (const {'/dashboard', '/coach_dashboard'}.contains(stored)) return null;
  return stored;
}
