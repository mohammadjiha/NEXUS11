import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../user/data/user_repository.dart' show firestoreProvider;

final supportRepositoryProvider = Provider<SupportRepository>(
  (ref) => SupportRepository(ref.watch(firestoreProvider)),
);

/// A support ticket's fields with its id under 'id'.
typedef SupportTicketDoc = Map<String, dynamic>;

/// supportTickets/{id} and their messages. Returns plain maps; support_chat
/// builds the models and the message wording.
///
/// SupportApi's static helpers have no WidgetRef; they use [instance].
class SupportRepository {
  SupportRepository(this._db);

  final FirebaseFirestore _db;

  static SupportRepository? _instance;

  /// The repository for code without a WidgetRef; replaceable in tests.
  static SupportRepository get instance =>
      _instance ??= SupportRepository(FirebaseFirestore.instance);
  static set instance(SupportRepository repo) => _instance = repo;

  CollectionReference<Map<String, dynamic>> get _tickets =>
      _db.collection('supportTickets');

  static List<SupportTicketDoc> _withIds(QuerySnapshot<Map<String, dynamic>> s) =>
      [for (final d in s.docs) {...d.data(), 'id': d.id}];

  /// [uid]'s own tickets, live, in no particular order.
  Stream<List<SupportTicketDoc>> watchUserTickets(String uid) =>
      _tickets.where('uid', isEqualTo: uid).snapshots().map(_withIds);

  /// Every ticket, most recent activity first, at most [limit].
  Stream<List<SupportTicketDoc>> watchAllTickets({int limit = 300}) => _tickets
      .orderBy('updatedAt', descending: true)
      .limit(limit)
      .snapshots()
      .map(_withIds);

  /// One ticket, live: null when it does not exist.
  Stream<SupportTicketDoc?> watchTicket(String id) => _tickets
      .doc(id)
      .snapshots()
      .map((d) => d.exists ? {...?d.data(), 'id': d.id} : null);

  /// A ticket's last [limit] messages, oldest first.
  Stream<List<({String id, Map<String, dynamic> data})>> watchMessages(
    String ticketId, {
    int limit = 300,
  }) =>
      _tickets
          .doc(ticketId)
          .collection('messages')
          .orderBy('createdAt')
          .limitToLast(limit)
          .snapshots()
          .map((s) => [for (final d in s.docs) (id: d.id, data: d.data())]);

  /// Creates a ticket with [fields] and its first [message]. Returns its id.
  Future<String> createTicket(
    Map<String, dynamic> fields,
    Map<String, dynamic> message,
  ) async {
    final ref = _tickets.doc();
    await ref.set(fields);
    await ref.collection('messages').add(message);
    return ref.id;
  }

  /// Adds [message] to ticket [ticketId], then applies [ticketFields] to it.
  Future<void> addMessage(
    String ticketId,
    Map<String, dynamic> message,
    Map<String, dynamic> ticketFields,
  ) async {
    final ref = _tickets.doc(ticketId);
    await ref.collection('messages').add(message);
    await ref.update(ticketFields);
  }

  Future<void> updateTicket(String ticketId, Map<String, dynamic> fields) =>
      _tickets.doc(ticketId).update(fields);
}
