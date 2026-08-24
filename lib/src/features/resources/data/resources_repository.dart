import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/resource_model.dart';

/// Reads the global Resources library.
///
/// One collection, no gym scoping: the super admin publishes, everyone signed
/// in reads. Writes are blocked in the Firestore rules, not here — a client
/// can always be modified, so this class simply has no write methods except
/// the like toggle, which the rules allow narrowly.
class ResourcesRepository {
  ResourcesRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('resources');

  /// Newest first.
  ///
  /// `isPublished` is filtered CLIENT-side, not in the query. Adding a second
  /// `where` beside `orderBy('createdAt')` would need a composite index, and a
  /// missing index fails the whole stream at runtime with a console link that
  /// only the developer ever sees. The library is small enough that dropping a
  /// few drafts locally costs nothing.
  ///
  /// The limit is deliberate: without one, a library that grows to a thousand
  /// articles downloads a thousand documents on every open.
  Stream<List<ResourceItem>> watchAll({int limit = 60}) {
    return _col
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (s) => s.docs
              .map(ResourceItem.fromDoc)
              .where((r) => r.isPublished)
              .toList(),
        )
        .handleError((Object e, StackTrace st) {
          // An unhandled stream error surfaces as an infinite spinner. Most of
          // this app's other listeners have no onError and fail silently; this
          // one at least says so in the log.
          debugPrint('resources: watchAll failed — $e');
        });
  }

  Stream<ResourceItem?> watchOne(String id) {
    return _col
        .doc(id)
        .snapshots()
        .map((d) => d.exists ? ResourceItem.fromDoc(d) : null)
        .handleError((Object e, StackTrace st) {
          debugPrint('resources: watchOne($id) failed — $e');
        });
  }

  /// Everything, drafts included — for the super admin's own list.
  ///
  /// Separate from [watchAll] rather than a flag on it, so a bug in a UI
  /// condition can never leak drafts into the player-facing tab.
  Stream<List<ResourceItem>> watchAllIncludingDrafts({int limit = 200}) {
    return _col
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((s) => s.docs.map(ResourceItem.fromDoc).toList())
        .handleError((Object e, StackTrace st) {
          debugPrint('resources: watchAllIncludingDrafts failed — $e');
        });
  }

  /// Creates or replaces a resource. Rules allow this to the super admin only.
  ///
  /// [id] null creates; passing an existing id edits in place, which is why
  /// this is `set` with merge rather than `add`.
  Future<String> save(ResourceItem item, {String? id}) async {
    final data = item.toMap();
    if (id == null) {
      final doc = await _col.add({
        ...data,
        // serverTimestamp, not the client clock: a device with a wrong date
        // would otherwise pin its article to the top (or bottom) forever.
        'createdAt': FieldValue.serverTimestamp(),
      });
      return doc.id;
    }
    // createdAt is NOT rewritten on edit — an article keeps its publish date.
    data.remove('createdAt');
    await _col.doc(id).set(data, SetOptions(merge: true));
    return id;
  }

  Future<void> delete(String id) => _col.doc(id).delete();

  /// Uploads a cover image and returns its download URL.
  ///
  /// Goes to `assets/`, which storage.rules already opens to super-admin
  /// writes and to public reads — exactly the shape a global library needs.
  /// A new path would have needed a new rules block.
  Future<String?> uploadCover(Uint8List bytes, String fileName) async {
    try {
      final ref = FirebaseStorage.instance
          .ref()
          .child('assets/resources/$fileName');
      final task = await ref.putData(
        bytes,
        SettableMetadata(contentType: 'image/jpeg'),
      );
      return await task.ref.getDownloadURL();
    } catch (e) {
      debugPrint('resources: uploadCover failed — $e');
      return null;
    }
  }

  /// Adds or removes the current user from `likedBy` and moves `likesCount`
  /// with it.
  ///
  /// Both fields change in ONE update, using FieldValue operators rather than a
  /// read-then-write. Two people liking at the same moment would otherwise both
  /// read the same count and write the same +1, losing a like.
  Future<void> toggleLike(String id, bool nowLiked) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      await _col.doc(id).update({
        'likedBy': nowLiked
            ? FieldValue.arrayUnion([uid])
            : FieldValue.arrayRemove([uid]),
        'likesCount': FieldValue.increment(nowLiked ? 1 : -1),
      });
    } catch (e) {
      debugPrint('resources: toggleLike($id) failed — $e');
    }
  }
}

final resourcesRepositoryProvider = Provider<ResourcesRepository>(
  (ref) => ResourcesRepository(FirebaseFirestore.instance),
);

/// The whole library, newest first.
///
/// keepAlive: the Resources tab is one of several inside the community screen,
/// and without it every switch away and back re-downloads the collection.
final resourcesProvider = StreamProvider<List<ResourceItem>>((ref) {
  ref.keepAlive();
  return ref.watch(resourcesRepositoryProvider).watchAll();
});

/// One resource, kept live so a like registers on the detail screen.
final resourceProvider = StreamProvider.family<ResourceItem?, String>((
  ref,
  id,
) {
  return ref.watch(resourcesRepositoryProvider).watchOne(id);
});

/// The category chip currently selected. `null` means "all".
class ResourceFilter extends Notifier<ResourceType?> {
  @override
  ResourceType? build() => null;

  void toggle(ResourceType type) =>
      state = state == type ? null : type;
}

final resourceFilterProvider =
    NotifierProvider<ResourceFilter, ResourceType?>(ResourceFilter.new);

/// The library after the category chip is applied.
final filteredResourcesProvider = Provider<List<ResourceItem>>((ref) {
  final all = ref.watch(resourcesProvider).asData?.value ?? const [];
  final filter = ref.watch(resourceFilterProvider);
  if (filter == null) return all;
  return all.where((r) => r.type == filter).toList();
});

/// The newest featured item, or null when nothing is flagged.
final featuredResourceProvider = Provider<ResourceItem?>((ref) {
  final all = ref.watch(resourcesProvider).asData?.value ?? const [];
  for (final r in all) {
    if (r.isFeatured) return r;
  }
  return null;
});

/// Every resource, drafts included — the super admin's management list.
final allResourcesAdminProvider = StreamProvider<List<ResourceItem>>((ref) {
  return ref.watch(resourcesRepositoryProvider).watchAllIncludingDrafts();
});
