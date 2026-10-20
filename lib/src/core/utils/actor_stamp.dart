import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// "Who made this change", for the super admin's audit log.
///
/// Spread into every staff write on a users/{uid} or gyms/{gymId} document.
/// The audit trigger (functions/admin_audit.js) reads it: a write that moved
/// `lastEditedAt` was made by `lastEditedBy`. firestore.rules' actorStampOk()
/// only accepts the signed-in person's own uid here.
///
/// Never on a write the person makes to their own document: neither field is
/// in selfEditableFields(), so that write would be refused.
Map<String, Object> actorStamp() {
  // No app means no one is signed in (unit tests run on a fake Firestore).
  if (Firebase.apps.isEmpty) return const {};
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return const {};
  return {
    'lastEditedBy': uid,
    'lastEditedAt': FieldValue.serverTimestamp(),
  };
}
