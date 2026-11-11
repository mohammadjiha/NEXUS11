// Tests for the repositories the providers and services now go through:
// training records, coach plans, exercise exclusions, Spotter Signal,
// support chat, the router's session, the device lock, commission invoices,
// the progress mirror and the user repository's additions.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/data/session_repository.dart';
import 'package:nexus/src/features/device_lock/data/device_lock_repository.dart';
import 'package:nexus/src/features/payment/data/commission_repository.dart';
import 'package:nexus/src/features/progress_mirror/data/mirror_repository.dart';
import 'package:nexus/src/features/smart_workout/data/coach_plan_repository.dart';
import 'package:nexus/src/features/smart_workout/data/exercise_prefs_repository.dart';
import 'package:nexus/src/features/smart_workout/data/training_repository.dart';
import 'package:nexus/src/features/spotter/data/spotter_repository.dart';
import 'package:nexus/src/features/support/data/support_repository.dart';
import 'package:nexus/src/features/user/data/user_repository.dart';

void main() {
  late FakeFirebaseFirestore db;

  setUp(() => db = FakeFirebaseFirestore());

  // ── TrainingRepository ────────────────────────────────────────────────────

  group('TrainingRepository', () {
    late TrainingRepository repo;

    setUp(() => repo = TrainingRepository(db));

    test('appData: merge, read, update and delete', () async {
      await repo.mergeAppData('u1', 'settings', {'a': 1});
      await repo.mergeAppData('u1', 'settings', {'b': 2});
      expect(await repo.getAppData('u1', 'settings'), {'a': 1, 'b': 2});

      await repo.updateAppData('u1', 'settings', {'a': 3});
      expect((await repo.getAppData('u1', 'settings'))?['a'], 3);

      await repo.deleteAppData('u1', 'settings');
      expect(await repo.getAppData('u1', 'settings'), isNull);
    });

    test('clearGeneratedModifications drops gen_ and ql_ edits only',
        () async {
      await repo.setAppData('u1', 'modified_routines', {
        'routines': {
          'gen_1': {'id': 'gen_1'},
          'ql_2': {'id': 'ql_2'},
          'coach_3': {'id': 'coach_3'},
        },
      });

      await repo.clearGeneratedModifications('u1');

      final routines = (await repo.getAppData('u1', 'modified_routines'))?[
          'routines'] as Map;
      expect(routines.keys, ['coach_3']);
    });

    test('addWorkoutSession stamps the user and lists newest first',
        () async {
      await repo.addWorkoutSession('u1', {'timestampIso': '2026-01-01T10:00'});
      final id =
          await repo.addWorkoutSession('u1', {'timestampIso': '2026-02-01T10:00'});

      final sessions = await repo.getWorkoutHistory('u1');
      expect(sessions.first['id'], id);
      expect(sessions.first['userId'], 'u1');
      expect(sessions, hasLength(2));

      final user = await db.collection('users').doc('u1').get();
      expect(user.data()?['lastWorkoutLogAt'], isNotNull);
    });

    test('a session saved twice under its own id is one session, feedback kept',
        () async {
      final id = await repo.addWorkoutSession(
          'u1', {'timestampIso': '2026-02-01T10:00', 'completedSets': 2},
          id: 'sOWN');
      expect(id, 'sOWN');
      await repo.updateWorkoutSession('u1', 'sOWN', {'rating': 2});
      // Sent again (a retry, or the same draft finished twice).
      await repo.addWorkoutSession(
          'u1', {'timestampIso': '2026-02-01T10:00', 'completedSets': 2},
          id: 'sOWN');

      final sessions = await repo.getWorkoutHistory('u1');
      expect(sessions, hasLength(1));
      expect(sessions.single['rating'], 2);
    });

    test('getWorkoutHistoryBetween keeps the window, end exclusive', () async {
      for (final iso in ['2026-01-31', '2026-02-01', '2026-02-28', '2026-03-01']) {
        await repo.addWorkoutSession('u1', {'timestampIso': '${iso}T08:00'});
      }

      final feb =
          await repo.getWorkoutHistoryBetween('u1', '2026-02-01', '2026-03-01');

      expect(
        feb.map((m) => (m['timestampIso'] as String).substring(0, 10)),
        unorderedEquals(['2026-02-01', '2026-02-28']),
      );
    });

    test('personal records round trip and skip malformed entries', () async {
      await repo.savePersonalRecords('u1', {
        'Squat': {'weight': 120},
      });
      await db
          .collection('users')
          .doc('u1')
          .collection('exerciseHistory')
          .doc('personal_records')
          .set({'broken': 1}, SetOptions(merge: true));

      final records = await repo.getPersonalRecords('u1');
      expect(records.keys, ['Squat']);
      expect(records['Squat']?['weight'], 120);
    });

    test('user and gym records: read, ordered list, limit', () async {
      await repo.setUserRecord('u1', 'metrics', '2026-01-01', {'weight': 80});
      await repo.setUserRecord('u1', 'metrics', '2026-01-02', {'weight': 79});
      expect(await repo.getUserRecords('u1', 'metrics', limit: 1), hasLength(1));
      expect(
        await repo.getUserRecord('u1', 'metrics', '2026-01-02'),
        {'weight': 79},
      );
      expect(await repo.getUserRecord('u1', 'metrics', 'nope'), isNull);

      for (final day in ['2026-01-01', '2026-01-03', '2026-01-02']) {
        await repo.setGymRecord('g1', 'journeyDaily', day, {'day': day});
      }
      final days = await repo
          .watchGymRecords('g1', 'journeyDaily', orderBy: 'day', limit: 2)
          .first;
      expect(days.map((r) => r.id), ['2026-01-03', '2026-01-02']);
    });

    test('saveDailyNutrition merges the day and stamps the user', () async {
      await repo.saveDailyNutrition('u1', '2026-01-01', {'proteinTarget': 150});
      await repo.saveDailyNutrition('u1', '2026-01-01', {'proteinCurrent': 40});

      expect(
        await repo.watchDailyNutrition('u1', '2026-01-01').first,
        {'proteinTarget': 150, 'proteinCurrent': 40},
      );
      final user = await db.collection('users').doc('u1').get();
      expect(user.data()?['lastActivityLogAt'], isNotNull);
    });

    test('addExerciseMeta writes every entry; reviewedOnly filters', () async {
      await repo.addExerciseMeta({
        'a': {'status': 'reviewed'},
        'b': {'status': 'draft'},
      });

      expect(await repo.watchExerciseMeta().first, hasLength(2));
      expect(await repo.watchExerciseMeta(reviewedOnly: true).first,
          [{'status': 'reviewed'}]);
    });
  });

  // ── CoachPlanRepository ───────────────────────────────────────────────────

  group('CoachPlanRepository', () {
    late CoachPlanRepository repo;

    setUp(() => repo = CoachPlanRepository(db));

    test('watchPlanPrefs defaults to self when nothing is stored', () async {
      final prefs = await repo.watchPlanPrefs('p1').first;
      expect(prefs.source, 'self');
      expect(prefs.lockedByCoach, isFalse);
    });

    test('setPlanSource refuses to leave a locked coach plan', () async {
      await db
          .collection('users')
          .doc('p1')
          .collection('appData')
          .doc('plan_prefs')
          .set({'source': 'coach', 'lockedByCoach': true});

      expect(
        () => repo.setPlanSource(uid: 'p1', source: 'self'),
        throwsStateError,
      );
    });

    test('setPlanSource records the choice', () async {
      await repo.setPlanSource(uid: 'p1', source: 'coach');

      final prefs = await repo.watchPlanPrefs('p1').first;
      expect(prefs.source, 'coach');
      expect(prefs.chosen, isTrue);
    });

    test('templates: own by coach, shared by gym or everywhere', () async {
      final t = db.collection('coachWorkoutTemplates');
      await t.doc('mine').set({'name': 'Mine', 'gymId': 'g1', 'coachId': 'c1'});
      await t.doc('other').set({'name': 'Other', 'gymId': 'g1', 'coachId': 'c2'});
      await t.doc('gym').set({
        'name': 'Gym',
        'gymId': 'hq',
        'coachId': 'sa',
        'visibleToGyms': ['g1'],
      });
      await t.doc('all').set({
        'name': 'All',
        'gymId': 'hq',
        'coachId': 'sa',
        'visibleToGyms': ['*'],
      });
      await t.doc('elsewhere').set({
        'name': 'Elsewhere',
        'gymId': 'hq',
        'coachId': 'sa',
        'visibleToGyms': ['g2'],
      });

      final own = await repo.watchOwnTemplates(gymId: 'g1', coachId: 'c1').first;
      expect(own.map((t) => t.id), ['mine']);

      final shared = await repo.watchSharedTemplates('g1').first;
      expect(shared.map((t) => t.id), unorderedEquals(['gym', 'all']));
    });
  });

  // ── Exercise exclusions and gym votes ─────────────────────────────────────

  group('ExercisePrefsRepository', () {
    test('exclude then restore an exercise', () async {
      final repo = ExercisePrefsRepository(db);

      await repo.exclude('u1', 'Bench Press', reason: 'pain', region: 'shoulder');
      var prefs = await repo.watchPrefs('u1').first;
      expect(prefs.excluded.values.single.name, 'Bench Press');
      expect(prefs.excluded.values.single.reason, 'pain');

      await repo.restore('u1', 'Bench Press');
      prefs = await repo.watchPrefs('u1').first;
      expect(prefs.excluded, isEmpty);
    });

    test('avoidRegion sets a future date; clearRegion removes it', () async {
      final repo = ExercisePrefsRepository(db);

      await repo.avoidRegion('u1', 'knee', days: 3);
      var prefs = await repo.watchPrefs('u1').first;
      expect(prefs.avoidUntil['knee']!.isAfter(DateTime.now()), isTrue);

      await repo.clearRegion('u1', 'knee');
      prefs = await repo.watchPrefs('u1').first;
      expect(prefs.avoidUntil.containsKey('knee'), isFalse);
    });

    test('GymMissingRepository counts each voter once', () async {
      final repo = GymMissingRepository(db);

      await repo.vote('g1', 'u1', 'Leg Press');
      await repo.vote('g1', 'u1', 'Leg Press');
      await repo.vote('g1', 'u2', 'Leg Press');

      final missing = await repo.watchMissing('g1').first;
      expect(missing.single.data['voters'], ['u1', 'u2']);
    });
  });

  // ── SpotterRepository ─────────────────────────────────────────────────────

  group('SpotterRepository', () {
    late SpotterRepository repo;

    setUp(() => repo = SpotterRepository(
          db,
          auth: MockFirebaseAuth(
            signedIn: true,
            mockUser: MockUser(uid: 'u1'),
          ),
        ));

    test('currentUid comes from the session', () {
      expect(repo.currentUid, 'u1');
    });

    test('presence: set, watch, clear', () async {
      final until = DateTime(2030);
      await repo.setPresence('g1', 'u1', accepting: true, until: until);

      final presence = await repo.watchPresence('g1', 'u1').first;
      expect(presence?['accepting'], isTrue);
      expect((presence?['until'] as Timestamp).toDate(), until);

      await repo.clearPresence('g1', 'u1');
      expect(await repo.watchPresence('g1', 'u1').first, isNull);
    });

    test('requests: create, update, list by field', () async {
      final id = await repo.createRequest({'requesterUid': 'u1', 'status': 'open'});
      await repo.createRequest({'requesterUid': 'u2', 'status': 'open'});
      await repo.updateRequest(id, {'status': 'accepted', 'acceptedBy': 'u3'});

      final mine = await repo.watchRequestsBy('requesterUid', 'u1').first;
      expect(mine.single.id, id);
      expect(mine.single.data()['status'], 'accepted');

      final helped = await repo.watchRequestsBy('acceptedBy', 'u3').first;
      expect(helped, hasLength(1));
    });

    test('chat messages come back oldest first', () async {
      final id = await repo.createRequest({'requesterUid': 'u1'});
      await repo.addMessage(id, {'text': 'second', 'at': Timestamp(200, 0)});
      await repo.addMessage(id, {'text': 'first', 'at': Timestamp(100, 0)});

      final messages = await repo.watchMessages(id).first;
      expect(messages.map((m) => m['text']), ['first', 'second']);
    });

    test('recordVisit creates the visit, then reports a check-in', () async {
      const gap = Duration(hours: 3);
      expect(await repo.recordVisit('g1', 'u1', '2026-01-01', gap: gap), isFalse);

      final ref = db
          .collection('gyms')
          .doc('g1')
          .collection('visits')
          .doc('u1_2026-01-01');
      expect((await ref.get()).data()?['uid'], 'u1');

      expect(await repo.recordVisit('g1', 'u1', '2026-01-01', gap: gap), isFalse);

      await ref.update({'checkedIn': true});
      expect(await repo.recordVisit('g1', 'u1', '2026-01-01', gap: gap), isTrue);
    });

    test('setGymSpotGeo stores the location under spotGeo', () async {
      await repo.setGymSpotGeo('g1', lat: 31.9, lng: 35.9, radius: 80);

      final geo = (await repo.getGym('g1'))?['spotGeo'] as Map;
      expect(geo['lat'], 31.9);
      expect(geo['radius'], 80);
    });
  });

  // ── SupportRepository ─────────────────────────────────────────────────────

  group('SupportRepository', () {
    late SupportRepository repo;

    setUp(() => repo = SupportRepository(db));

    test('createTicket writes the ticket and its first message', () async {
      final id = await repo.createTicket(
        {'uid': 'u1', 'status': 'open', 'updatedAt': Timestamp(100, 0)},
        {'sender': 'user', 'text': 'hello', 'createdAt': Timestamp(100, 0)},
      );

      final ticket = await repo.watchTicket(id).first;
      expect(ticket?['id'], id);
      expect(ticket?['uid'], 'u1');

      final messages = await repo.watchMessages(id).first;
      expect(messages.single.data['text'], 'hello');
    });

    test('addMessage appends and updates the ticket', () async {
      final id = await repo.createTicket(
        {'uid': 'u1', 'unreadForAdmin': false},
        {'text': 'one', 'createdAt': Timestamp(1, 0)},
      );

      await repo.addMessage(
        id,
        {'text': 'two', 'createdAt': Timestamp(2, 0)},
        {'unreadForAdmin': true, 'lastMessage': 'two'},
      );

      final ticket = await repo.watchTicket(id).first;
      expect(ticket?['unreadForAdmin'], isTrue);
      expect(ticket?['lastMessage'], 'two');
      final messages = await repo.watchMessages(id).first;
      expect(messages.map((m) => m.data['text']), ['one', 'two']);
    });

    test('watchUserTickets shows only that user; watchTicket null when gone',
        () async {
      await repo.createTicket({'uid': 'u1'}, {'text': 'a'});
      await repo.createTicket({'uid': 'u2'}, {'text': 'b'});

      final mine = await repo.watchUserTickets('u1').first;
      expect(mine.single['uid'], 'u1');
      expect(await repo.watchTicket('missing').first, isNull);
    });

    test('watchAllTickets orders by latest activity', () async {
      await repo.createTicket({'uid': 'old', 'updatedAt': Timestamp(1, 0)}, {});
      await repo.createTicket({'uid': 'new', 'updatedAt': Timestamp(9, 0)}, {});

      final all = await repo.watchAllTickets().first;
      expect(all.map((t) => t['uid']), ['new', 'old']);
    });
  });

  // ── SessionRepository ─────────────────────────────────────────────────────

  group('SessionRepository', () {
    test('watches the user, the gym and config; stamps lastLogin', () async {
      final repo = SessionRepository(
        db: db,
        auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1')),
      );
      expect(repo.currentUser?.uid, 'u1');
      expect(await repo.watchUser('u1').first, isNull);

      await db.collection('users').doc('u1').set({'role': 'player'});
      await db.collection('gyms').doc('g1').set({'isActive': false});
      await db.collection('config').doc('app').set({'maintenance': true});

      expect(await repo.watchUser('u1').first, {'role': 'player'});
      expect(await repo.watchGym('g1').first, {'isActive': false});
      expect((await repo.watchConfig('app').first)?['maintenance'], isTrue);

      await repo.stampLastLogin('u1');
      final user = await db.collection('users').doc('u1').get();
      expect(user.data()?['lastLogin'], isNotNull);
    });

    test('signOut ends the session', () async {
      final repo = SessionRepository(
        db: db,
        auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1')),
      );
      await repo.signOut();
      expect(repo.currentUser, isNull);
    });
  });

  // ── DeviceLockRepository ──────────────────────────────────────────────────

  group('DeviceLockRepository', () {
    late DeviceLockRepository repo;

    setUp(() async {
      repo = DeviceLockRepository(db: db, auth: MockFirebaseAuth());
      final users = db.collection('users');
      await users.doc('a').set({'deviceChangeRequested': true, 'gymId': 'g1'});
      await users.doc('b').set({'deviceChangeRequested': true, 'gymId': 'g2'});
      await users.doc('c').set({'deviceChangeRequested': false, 'gymId': 'g1'});
    });

    test('watchRequests filters by gym, or shows every gym', () async {
      final g1 = await repo.watchRequests('g1').first;
      expect(g1.map((u) => u['uid']), ['a']);

      final all = await repo.watchRequests(null).first;
      expect(all.map((u) => u['uid']), unorderedEquals(['a', 'b']));
    });

    test('watchEvents is newest first; watchUser is empty when missing',
        () async {
      final events = db.collection('users').doc('a').collection('deviceEvents');
      await events.add({'type': 'bound', 'at': Timestamp(1, 0)});
      await events.add({'type': 'reset', 'at': Timestamp(5, 0)});

      final list = await repo.watchEvents('a').first;
      expect(list.map((e) => e['type']), ['reset', 'bound']);
      expect(await repo.watchUser('nobody').first, isEmpty);
      expect(repo.currentUid, isNull);
    });
  });

  // ── CommissionRepository ──────────────────────────────────────────────────

  group('CommissionRepository', () {
    late CommissionRepository repo;

    setUp(() => repo = CommissionRepository(
          db: db,
          auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'o1')),
        ));

    test('isCommissionEnabled: on unless the gym turned it off', () async {
      await db.collection('gyms').doc('trial').set({'commissionEnabled': false});
      await db.collection('gyms').doc('paying').set({'name': 'X'});

      expect(await repo.isCommissionEnabled('trial'), isFalse);
      expect(await repo.isCommissionEnabled('paying'), isTrue);
      expect(await repo.isCommissionEnabled('missing'), isTrue);
      expect(await repo.isCommissionEnabled(''), isTrue);
    });

    test('invoices: the owner\'s own and the platform-wide list', () async {
      final mine = db.collection('users').doc('o1').collection('commissionInvoices');
      await mine.doc('i1').set({'createdAt': Timestamp(1, 0)});
      await mine.doc('i2').set({'createdAt': Timestamp(2, 0)});
      await db.collection('commissionInvoices').doc('x').set({
        'createdAt': Timestamp(3, 0),
      });

      expect(repo.currentUid, 'o1');
      final own = await repo.watchUserInvoices('o1').first;
      expect(own.map((d) => d.id), ['i2', 'i1']);
      expect((await repo.watchAllInvoices().first).single.id, 'x');
    });
  });

  // ── MirrorRepository (Firestore side) ─────────────────────────────────────

  group('MirrorRepository', () {
    late MirrorRepository repo;

    setUp(() async {
      repo = MirrorRepository(db: db);
      final photos = db.collection('users').doc('u1').collection('progressPhotos');
      await photos.doc('p1').set({'sharedWithCoach': true});
      await photos.doc('p2').set({'sharedWithCoach': false});
    });

    test('watchPhotos: everything for the owner, shared only for a coach',
        () async {
      expect(await repo.watchPhotos('u1').first, hasLength(2));
      final shared = await repo.watchPhotos('u1', sharedOnly: true).first;
      expect(shared.map((p) => p.id), ['p1']);
    });

    test('setShare flips the switch and every photo', () async {
      await repo.setShare('u1', true, ['p1', 'p2']);

      expect(await repo.watchShare('u1').first, isTrue);
      final shared = await repo.watchPhotos('u1', sharedOnly: true).first;
      expect(shared, hasLength(2));
    });
  });

  // ── UserRepository additions ──────────────────────────────────────────────

  group('UserRepository', () {
    late UserRepository repo;

    setUp(() => repo = UserRepository(db));

    test('requestProFeature keeps one request per user and feature',
        () async {
      await repo.requestProFeature(uid: 'u1', feature: 'aiCoach', gymId: 'g1');
      await repo.requestProFeature(uid: 'u1', feature: 'aiCoach', gymId: 'g1');

      final requests = await db.collection('proRequests').get();
      expect(requests.docs.single.id, 'u1_aiCoach');
      expect(requests.docs.single.data()['status'], 'pending');
    });

    test('mergeUser creates or merges; getGymDoc and watchGymDoc', () async {
      await repo.mergeUser('u1', {'nudgesEnabled': false});
      await repo.mergeUser('u1', {'role': 'player'});
      expect(await repo.getUserDoc('u1'), {'nudgesEnabled': false, 'role': 'player'});

      expect(await repo.getGymDoc('g1'), isNull);
      await db.collection('gyms').doc('g1').set({'name': 'Iron'});
      expect(await repo.getGymDoc('g1'), {'name': 'Iron'});
      expect(await repo.watchGymDoc('g1').first, {'name': 'Iron'});
    });
  });
}
