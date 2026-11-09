import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../user/data/user_repository.dart' show firestoreProvider;
import '../../../user/models/user_model.dart';
import '../../domain/models/challenge_model.dart';
import '../../domain/models/comment_model.dart';
import '../../domain/models/post_model.dart';

final communityRepositoryProvider = Provider(
  (ref) => CommunityRepository(firestore: ref.watch(firestoreProvider)),
);

class CommunityRepository {
  CommunityRepository({FirebaseFirestore? firestore, FirebaseStorage? storage})
      : _firestore = firestore ?? FirebaseFirestore.instance,
        _storageOverride = storage;

  final FirebaseFirestore _firestore;
  final FirebaseStorage? _storageOverride;

  /// Read on first use, so a test that never uploads needs no Storage.
  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;

  /// The gym's feed, newest first, plus the caller's own private posts.
  ///
  /// TWO streams, merged — not one query. A single query cannot express
  /// "public, OR mine" without an `or` filter, and combining that with an
  /// orderBy and two equality filters needs its own composite index.
  ///
  /// The private half is a separate query on (gymId, userId, isPrivate), which
  /// returns only this user's own documents. So a private post is never sent
  /// to anyone else's phone — which is the whole point. Hiding it in the
  /// widget layer would leave the document on every device in the gym.
  ///
  /// [myUid] null (signed out mid-stream) simply yields the public half.
  Stream<List<Post>> getPostsStream(
    String gymId, {
    int limit = 30,
    String? myUid,
  }) {
    // isNotEqualTo would exclude documents where the field is ABSENT, which is
    // every post written before isPrivate existed. isEqualTo(false) has the
    // same problem, so the public query stays unfiltered and drops private
    // posts below, after they arrive.
    //
    // That is safe here and only here: these are the posts the rules already
    // allow this user to read. The rules are what stop someone else's private
    // post from ever reaching this stream.
    final public = _firestore
        .collection('communityPosts')
        .where('gymId', isEqualTo: gymId)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (s) => s.docs
              .map(Post.fromFirestore)
              .where((p) => !p.isPrivate)
              .toList(),
        );

    if (myUid == null) return public;

    final mine = _firestore
        .collection('communityPosts')
        .where('gymId', isEqualTo: gymId)
        .where('userId', isEqualTo: myUid)
        .where('isPrivate', isEqualTo: true)
        .limit(limit)
        .snapshots()
        .map((s) => s.docs.map(Post.fromFirestore).toList());

    return _merge(public, mine, limit);
  }

  /// Interleaves two post streams into one, newest first.
  ///
  /// Emits on every tick of either side, using the latest value of the other —
  /// so a new private post appears immediately instead of waiting for the
  /// public feed to change.
  Stream<List<Post>> _merge(
    Stream<List<Post>> a,
    Stream<List<Post>> b,
    int limit,
  ) {
    final controller = StreamController<List<Post>>();
    List<Post> latestA = const [];
    List<Post> latestB = const [];
    var seenA = false;
    var seenB = false;

    void emit() {
      // Waits for both sides once, so the feed doesn't visibly re-sort a
      // moment after opening.
      if (!seenA || !seenB) return;
      // Pinned first, then newest first inside each group.
      //
      // Sorted here rather than in the query: Firestore would need
      // orderBy(isPinned).orderBy(createdAt) plus the gymId equality, which is
      // a composite index — and one that silently fails until it's deployed.
      // The page is capped at `limit` rows, so sorting in Dart costs nothing.
      final all = [...latestA, ...latestB]
        ..sort((x, y) {
          if (x.isPinned != y.isPinned) return x.isPinned ? -1 : 1;
          return y.createdAt.compareTo(x.createdAt);
        });
      controller.add(all.take(limit).toList());
    }

    final subA = a.listen(
      (v) {
        latestA = v;
        seenA = true;
        emit();
      },
      onError: controller.addError,
    );
    final subB = b.listen(
      (v) {
        latestB = v;
        seenB = true;
        emit();
      },
      // A private-feed failure must NOT kill the public feed. The most likely
      // cause is a missing composite index, and losing the whole community
      // tab over it would be a poor trade.
      onError: (Object e, StackTrace st) {
        debugPrint('community: private feed failed — $e');
        seenB = true;
        emit();
      },
    );

    controller.onCancel = () async {
      await subA.cancel();
      await subB.cancel();
      await controller.close();
    };
    return controller.stream;
  }

  /// Casts or changes this user's vote on a poll.
  ///
  /// One field update with dot-notation, so two people voting at the same
  /// moment write different keys and neither overwrites the other. Writing the
  /// whole `pollVotes` map back would lose one of them.
  Future<void> votePoll({
    required String postId,
    required String uid,
    required int optionIndex,
  }) async {
    await _firestore.collection('communityPosts').doc(postId).update({
      'pollVotes.$uid': optionIndex,
    });
  }

  Future<void> createPost(Post post, {File? imageFile}) async {
    try {
      String? imageUrl;

      if (imageFile != null) {
        final ref = _storage.ref().child(
          'gyms/${post.gymId}/community_posts/${post.id}.jpg',
        );
        // contentType + a long cacheControl: the file name is the post id
        // and never changes, so a phone that has the photo can keep it
        // instead of asking Storage again on every scroll past the post.
        await ref.putFile(
          imageFile,
          SettableMetadata(
            contentType: 'image/jpeg',
            cacheControl: 'public, max-age=31536000, immutable',
          ),
        );
        imageUrl = await ref.getDownloadURL();
      }

      final postToSave = post.copyWith(imageUrl: imageUrl);

      // Use a batch to atomically write the post and update the user's
      // lastPostAt timestamp.  The Firestore security rule for communityPosts
      // checks users/{uid}.lastPostAt to enforce a 60-second cooldown between
      // posts (prevents spam flooding the gym feed).
      final batch = _firestore.batch();

      batch.set(
        _firestore.collection('communityPosts').doc(post.id),
        postToSave.toFirestore(),
      );

      // Stamp the author's lastPostAt so the rule can verify the cooldown.
      batch.update(
        _firestore.collection('users').doc(post.userId),
        {'lastPostAt': FieldValue.serverTimestamp()},
      );

      await batch.commit();
    } catch (e) {
      throw Exception('Failed to create post: $e');
    }
  }

  Future<void> updatePostContent(String postId, String content) async {
    await _firestore.collection('communityPosts').doc(postId).update({
      'content': content,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Deletes a post (owner-only, enforced by security rules). Best-effort
  /// deletes the loaded comments too so orphans don't linger.
  Future<void> deletePost(String postId) async {
    final postRef = _firestore.collection('communityPosts').doc(postId);
    try {
      // One batched commit per 450 comments instead of one awaited round
      // trip per comment — deleting a busy post used to take seconds.
      final comments = await postRef.collection('comments').get();
      final docs = comments.docs;
      for (var i = 0; i < docs.length; i += 450) {
        final batch = _firestore.batch();
        for (final c in docs.skip(i).take(450)) {
          batch.delete(c.reference);
        }
        await batch.commit();
      }
    } catch (e, st) {
      reportSilentError(e, st, 'community.deletePost.comments');
    }
    await postRef.delete();
  }

  /// Edits a comment's text (owner-only, enforced by security rules).
  Future<void> updateCommentContent(
    String postId,
    String commentId,
    String content,
  ) async {
    await _firestore
        .collection('communityPosts')
        .doc(postId)
        .collection('comments')
        .doc(commentId)
        .update({
      'content': content,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Deletes a comment and decrements the post's commentsCount (owner-only).
  Future<void> deleteComment(String postId, String commentId) async {
    final postRef = _firestore.collection('communityPosts').doc(postId);
    final commentRef = postRef.collection('comments').doc(commentId);
    // A batch, not a transaction: transactions skip the local cache and wait
    // for the server, so the comment stayed on screen until the round trip
    // finished. A batch is applied to the cache at once (same reason as
    // toggleLike below) and increment() is still atomic on the server.
    final batch = _firestore.batch()
      ..delete(commentRef)
      ..update(postRef, {'commentsCount': FieldValue.increment(-1)});
    await batch.commit();
  }

  /// Likes / unlikes a post — and reflects it in the UI on the next frame.
  ///
  /// This used to run inside runTransaction(). That was the reason a like took
  /// ~3 seconds to appear: **Firestore transactions bypass the local cache
  /// entirely.** They must round-trip to the server (read → write → confirm)
  /// before anything changes locally, so the snapshot listener feeding the feed
  /// had nothing new to emit until the network answered.
  ///
  /// A plain update() is applied to the local cache *synchronously*, which
  /// makes the listener re-emit immediately ("latency compensation") — the
  /// heart fills instantly and the write finishes in the background. If the
  /// device is offline the write is queued and replayed on reconnect.
  ///
  /// It is also no less safe: arrayUnion/arrayRemove/increment are resolved
  /// atomically on the server, so two people liking at the same moment can't
  /// overwrite each other — which is the only thing the transaction was
  /// protecting against.
  ///
  /// [isCurrentlyLiked] is the state the caller is showing. Passing it avoids
  /// the extra read, and because the local cache flips the instant this method
  /// is called, a rapid double-tap reads the already-updated value and cleanly
  /// undoes itself instead of double-counting.
  Future<void> toggleLike(
    String postId,
    String userId, {
    required bool isCurrentlyLiked,
  }) {
    final docRef = _firestore.collection('communityPosts').doc(postId);

    return docRef.update({
      'likedBy': isCurrentlyLiked
          ? FieldValue.arrayRemove([userId])
          : FieldValue.arrayUnion([userId]),
      'likesCount': FieldValue.increment(isCurrentlyLiked ? -1 : 1),
    });
  }

  /// Paginated comments: fetches the newest [limit] comments (server-side
  /// sort + limit). Increasing [limit] as the user scrolls loads older ones,
  /// so a post with hundreds of comments never loads them all at once.
  Stream<List<Comment>> getCommentsStream(String postId, {int limit = 15}) {
    return _firestore
        .collection('communityPosts')
        .doc(postId)
        .collection('comments')
        .orderBy('createdAt', descending: true) // newest first
        .limit(limit)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => Comment.fromFirestore(doc))
            .toList());
  }

  Future<void> addComment(String postId, Comment comment) async {
    final postRef = _firestore.collection('communityPosts').doc(postId);
    final commentRef = postRef.collection('comments').doc(comment.id);

    // A batch instead of a transaction so the new comment shows up the
    // moment it is sent (the cache applies it immediately) rather than after
    // a server round trip. If the post is gone the update fails and the
    // whole batch is rejected, same as the old early return.
    final batch = _firestore.batch()
      ..set(commentRef, comment.toFirestore())
      ..update(postRef, {'commentsCount': FieldValue.increment(1)});
    await batch.commit();
  }

  /// Files a moderation report about user-generated content (App Store
  /// Guideline 1.2). Writes an immutable doc to `contentReports` that gym
  /// staff / super-admin can triage. [targetType] is 'post' | 'comment' |
  /// 'message' | 'user'.
  Future<void> reportContent({
    required String reporterId,
    required String gymId,
    required String targetType,
    required String targetId,
    String? postId,
    required String reportedUserId,
    String? reportedUserName,
    String? contentSnapshot,
    String reason = '',
  }) async {
    await _firestore.collection('contentReports').add({
      'reporterId': reporterId,
      'gymId': gymId,
      'targetType': targetType,
      'targetId': targetId,
      'postId': ?postId,
      'reportedUserId': reportedUserId,
      'reportedUserName': ?reportedUserName,
      if (contentSnapshot != null)
        'contentSnapshot': contentSnapshot.length > 500
            ? contentSnapshot.substring(0, 500)
            : contentSnapshot,
      'reason': reason,
      'status': 'open',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Adds [blockedUid] to the current user's block list — their posts and
  /// comments are then hidden from this user's feed (client-side filter).
  Future<void> blockUser(String myUid, String blockedUid) async {
    await _firestore.collection('users').doc(myUid).update({
      'blockedUsers': FieldValue.arrayUnion([blockedUid]),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Removes [blockedUid] from the current user's block list.
  Future<void> unblockUser(String myUid, String blockedUid) async {
    await _firestore.collection('users').doc(myUid).update({
      'blockedUsers': FieldValue.arrayRemove([blockedUid]),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<List<Challenge>> getChallengesStream(String gymId, {int limit = 50}) {
    // Server-side order + limit (index challenges: gymId, createdAt DESC)
    // instead of downloading every challenge the gym ever ran.
    return _firestore
        .collection('challenges')
        .where('gymId', isEqualTo: gymId)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snapshot) {
          final challenges = snapshot.docs
              .map((doc) => Challenge.fromFirestore(doc))
              .toList();
          challenges.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return challenges;
        });
  }

  Future<void> createChallenge(Challenge challenge) async {
    await _firestore
        .collection('challenges')
        .doc(challenge.id)
        .set(challenge.toFirestore());
  }

  /// Both leaderboards read publicProfiles, never users.
  ///
  /// WHY NOT users
  /// ─────────────
  /// Firestore has no field-level security: a document is readable or it is
  /// not. Reading users/{uid} to show a name and a score meant also handing
  /// over phone, email, weight, subscription and balance — which is exactly
  /// what was happening, through a catch-all rule at the bottom of
  /// firestore.rules. Closing that emptied both boards, correctly: they had
  /// never been permitted, only unenforced.
  ///
  /// publicProfiles carries the six fields a gym member may see of another
  /// and nothing else, mirrored from users by the syncPublicProfile Cloud
  /// Function. Nothing sensitive is in the document, so nothing sensitive can
  /// leak from it.
  ///
  /// The function already excludes deleted members and non-players, so the
  /// filters those used to carry here are gone — a rank is now decided by
  /// what is in the collection, not by what each caller remembers to strip.
  Stream<List<UserModel>> _boardStream(
    String gymId, {
    required int limit,
    required String orderField,
    required int Function(UserModel a, UserModel b) order,
  }) {
    // Ordered and limited on the server (indexes publicProfiles: gymId +
    // trophies/strengthPoints DESC) so a board reads its top [limit] rows
    // instead of the whole gym. syncPublicProfile always writes both fields
    // as numbers, so nobody drops out of the ordered query. The client sort
    // below still breaks ties.
    return _firestore
        .collection('publicProfiles')
        .where('gymId', isEqualTo: gymId)
        .orderBy(orderField, descending: true)
        .limit(limit)
        .snapshots()
        .map((snapshot) {
          final users = snapshot.docs.map((doc) {
            final d = doc.data();
            // Mapped into UserModel so every widget that draws a row keeps
            // working unchanged. The fields it does not find stay at their
            // defaults — which is the guarantee, not a shortcoming: there is
            // no phone or email in this document to find.
            // Split back into firstName/lastName, not just `name`.
            //
            // publicProfiles stores one joined string, because a display name
            // is what a leaderboard shows. But _displayName — and every other
            // place in the app that renders a person — builds from firstName
            // and lastName, falls back to the email, and only then to
            // "Player". With neither name part nor an email in the document
            // (there is no email in it, deliberately), every row read
            // "Player".
            //
            // Splitting on the first space is not a claim about anyone's
            // name; it is the exact inverse of the join that produced the
            // string, so it reconstructs what was there.
            final full = (d['name'] as String? ?? '').trim();
            final cut = full.indexOf(' ');
            return UserModel.fromMap({
              'uid': doc.id,
              'role': 'player',
              'name': full,
              'firstName': cut < 0 ? full : full.substring(0, cut),
              'lastName': cut < 0 ? '' : full.substring(cut + 1).trim(),
              'photoUrl': d['photoUrl'] ?? '',
              'avatarId': d['avatarId'] ?? '',
              'gymId': d['gymId'] ?? '',
              'trophies': d['trophies'] ?? 0,
              'strengthPoints': d['strengthPoints'] ?? 0,
              'maxWeight': d['maxWeight'] ?? 0,
            });
          }).toList();
          users.sort(order);
          return users.take(limit).toList();
        });
  }

  Stream<List<UserModel>> getLeaderboardStream(String gymId, {int limit = 50}) {
    return _boardStream(
      gymId,
      limit: limit,
      orderField: 'trophies',
      order: (a, b) {
        final cmp = b.trophies.compareTo(a.trophies);
        return cmp != 0 ? cmp : _displayName(a).compareTo(_displayName(b));
      },
    );
  }

  /// Strength leaderboard — sorted by strengthPoints (PR-based).
  Stream<List<UserModel>> getStrengthLeaderboardStream(
    String gymId, {
    int limit = 50,
  }) {
    return _boardStream(
      gymId,
      limit: limit,
      orderField: 'strengthPoints',
      order: (a, b) {
        // strengthPoints first; fall back to total trophies
        final cmp = b.strengthPoints.compareTo(a.strengthPoints);
        return cmp != 0 ? cmp : b.trophies.compareTo(a.trophies);
      },
    );
  }


  String _displayName(UserModel user) {
    final name = [
      user.firstName,
      user.lastName,
    ].where((part) => part != null && part.trim().isNotEmpty).join(' ');

    return name.trim().isNotEmpty ? name.trim().toLowerCase() : user.email;
  }

  /// One post's document, for opening it from a notification.
  Future<DocumentSnapshot<Map<String, dynamic>>> getPost(String postId) =>
      _firestore.collection('communityPosts').doc(postId).get();

  /// A player's public profile, live: null when there is none.
  Stream<Map<String, dynamic>?> watchPublicProfile(String uid) => _firestore
      .collection('publicProfiles')
      .doc(uid)
      .snapshots()
      .map((d) => d.exists ? d.data() : null);
}

final postsStreamProvider = StreamProvider.family
    .autoDispose<List<Post>, String>((ref, gymId) {
      final repo = ref.watch(communityRepositoryProvider);
      // The uid is passed so the feed can include this user's own private
      // posts. Read from FirebaseAuth directly rather than watched: the
      // provider is already keyed by gym, and watching auth here would tear
      // the whole feed down and rebuild it on every token refresh.
      final myUid = FirebaseAuth.instance.currentUser?.uid;
      return repo.getPostsStream(gymId, myUid: myUid);
    });

// NOT autoDispose — BottomSheet lifecycle can cause the stream to be cancelled
// before Firestore returns the first snapshot if autoDispose is on.
// Keyed by (postId, limit): bumping the limit re-subscribes with more rows
// (pagination-on-scroll) while staying real-time.
typedef CommentsQuery = ({String postId, int limit});

final commentsStreamProvider =
    StreamProvider.family<List<Comment>, CommentsQuery>((ref, q) {
      final repo = ref.watch(communityRepositoryProvider);
      return repo.getCommentsStream(q.postId, limit: q.limit);
    });

final challengesStreamProvider = StreamProvider.family
    .autoDispose<List<Challenge>, String>((ref, gymId) {
      final repo = ref.watch(communityRepositoryProvider);
      return repo.getChallengesStream(gymId);
    });

final leaderboardStreamProvider = StreamProvider.family
    .autoDispose<List<UserModel>, String>((ref, gymId) {
      final repo = ref.watch(communityRepositoryProvider);
      return repo.getLeaderboardStream(gymId);
    });

final strengthLeaderboardStreamProvider = StreamProvider.family
    .autoDispose<List<UserModel>, String>((ref, gymId) {
      final repo = ref.watch(communityRepositoryProvider);
      return repo.getStrengthLeaderboardStream(gymId);
    });
