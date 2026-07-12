import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One user-submitted feedback / support request. Stored in the top-level
/// `feedback` collection so the Super Admin can see every gym's submissions in
/// one inbox.
class FeedbackEntry {
  final String id;
  final String uid;
  final String name;
  final String role; // 'player' | 'coach' | 'owner' | 'admin' | ...
  final String? gymId;

  /// 'bug' | 'idea' | 'support' | 'app_issue' | 'sponsor'
  final String category;
  final String message;
  final String appVersion;
  final String platform; // 'android' | 'ios' | 'other'

  /// 'new' | 'in_progress' | 'resolved'
  final String status;
  final DateTime? createdAt;

  const FeedbackEntry({
    required this.id,
    required this.uid,
    required this.name,
    required this.role,
    required this.gymId,
    required this.category,
    required this.message,
    required this.appVersion,
    required this.platform,
    required this.status,
    required this.createdAt,
  });

  factory FeedbackEntry.fromDoc(String id, Map<String, dynamic> d) =>
      FeedbackEntry(
        id: id,
        uid: d['uid'] as String? ?? '',
        name: d['name'] as String? ?? '',
        role: d['role'] as String? ?? '',
        gymId: d['gymId'] as String?,
        category: d['category'] as String? ?? 'support',
        message: d['message'] as String? ?? '',
        appVersion: d['appVersion'] as String? ?? '',
        platform: d['platform'] as String? ?? 'other',
        status: d['status'] as String? ?? 'new',
        createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
      );
}

class FeedbackRepository {
  final _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('feedback');

  Future<void> submit({
    required String name,
    required String role,
    String? gymId,
    required String category,
    required String message,
    required String appVersion,
    required String platform,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw Exception('not signed in');
    await _col.add({
      'uid': uid,
      'name': name,
      'role': role,
      'gymId': gymId,
      'category': category,
      'message': message,
      'appVersion': appVersion,
      'platform': platform,
      'status': 'new',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Super Admin inbox — every submission, newest first.
  Stream<List<FeedbackEntry>> allFeedbackStream() {
    return _col.orderBy('createdAt', descending: true).limit(300).snapshots().map(
        (snap) => snap.docs
            .map((d) => FeedbackEntry.fromDoc(d.id, d.data()))
            .toList());
  }

  Future<void> setStatus(String id, String status) {
    return _col.doc(id).set({'status': status}, SetOptions(merge: true));
  }

  Future<void> delete(String id) => _col.doc(id).delete();
}

final feedbackRepositoryProvider =
    Provider<FeedbackRepository>((_) => FeedbackRepository());

final allFeedbackProvider =
    StreamProvider.autoDispose<List<FeedbackEntry>>((ref) {
  return ref.read(feedbackRepositoryProvider).allFeedbackStream();
});
