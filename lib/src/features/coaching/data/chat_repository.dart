import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/shared_preferences_provider.dart';
import '../../profile/data/avatar_catalog.dart';
import '../../user/data/user_repository.dart' show firestoreProvider;
import '../models/chat_room_model.dart';
import '../models/message_model.dart';

final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return ChatRepository(ref.watch(firestoreProvider), prefs);
});

class ChatRepository {
  /// How many recent messages a chat listener keeps live.
  ///
  /// Deep enough that scrolling back feels natural in a coaching conversation,
  /// small enough that the listener's cost stops growing with chat age. Older
  /// messages still exist in Firestore — they're simply not streamed.
  static const int _messageWindow = 100;

  final FirebaseFirestore _firestore;
  final SharedPreferences _prefs;

  ChatRepository(this._firestore, this._prefs);

  String _getCacheKey(String chatId) => 'chat_messages_$chatId';

  List<String> _participantsFromChatId(String chatId) {
    final parts = chatId
        .split('_')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toSet()
        .toList();
    return parts.length >= 2 ? parts : const [];
  }

  Future<void> _ensureChatRoom(String chatId) async {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    final participants = _participantsFromChatId(chatId);
    if (currentUid == null || !participants.contains(currentUid)) return;

    await _firestore.collection('chats').doc(chatId).set({
      'id': chatId,
      'participants': participants,
    }, SetOptions(merge: true));
  }

  Future<void> sendMessage({
    required String chatId,
    required MessageModel message,
    required String receiverUid,
    required String senderName,
    required String receiverName,
  }) async {
    // Use a batch so the message and the chat-room metadata (including
    // lastMessageAt) are written atomically.  The security rule for
    // chats/{id}/messages checks lastMessageAt to enforce rate limiting
    // (max 1 message per second per room).  Without an atomic batch, a race
    // condition could allow rule bypass.
    final batch = _firestore.batch();

    // 1. New message document.
    final msgRef = _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .doc(message.id);
    batch.set(msgRef, message.toMap());

    // 2. Chat room metadata — lastMessageAt is the server-authoritative
    //    timestamp used by the rate-limiting security rule.
    final chatRef = _firestore.collection('chats').doc(chatId);
    batch.set(chatRef, {
      'id': chatId,
      'participants': [message.senderId, receiverUid],
      'lastMessage': message.text,
      'lastMessageTime': message.timestamp.toIso8601String(),
      // Server timestamp for rate-limit enforcement in Firestore rules.
      'lastMessageAt': FieldValue.serverTimestamp(),
      'participantNames': {
        message.senderId: senderName,
        receiverUid: receiverName,
      },
      'unreadCounts': {receiverUid: FieldValue.increment(1)},
    }, SetOptions(merge: true));

    // 3. Create a notification document to trigger push notifications
    final notifRef = _firestore
        .collection('users')
        .doc(receiverUid)
        .collection('notifications')
        .doc();
    batch.set(notifRef, {
      'title': 'New Message from $senderName',
      'body': message.text,
      'type': 'chat',
      'route': '/dashboard', // Or the appropriate route
      'chatId': chatId,
      'senderId': message.senderId,
      'senderName': senderName,
      'createdAt': FieldValue.serverTimestamp(),
      'read': false,
    });

    await batch.commit();

    // 3. Update local cache (best-effort, non-critical).
    final cacheKey = _getCacheKey(chatId);
    final cachedStr = _prefs.getString(cacheKey);
    final cachedList = cachedStr != null
        ? jsonDecode(cachedStr) as List<dynamic>
        : <dynamic>[];
    cachedList.add(message.toJson());
    await _prefs.setString(cacheKey, jsonEncode(cachedList));
  }

  /// Permanently deletes a whole conversation: every message doc, then the
  /// chat room doc, then the local cache. Messages are removed FIRST and the
  /// chat doc LAST, because the security rule that authorizes each message
  /// delete reads the parent chat doc's participants — deleting the parent
  /// first would orphan (and lock out) the remaining messages. Batched in
  /// chunks of 400 so even a long chat clears in one call.
  Future<void> deleteChat(String chatId) async {
    final messagesRef =
        _firestore.collection('chats').doc(chatId).collection('messages');

    // Delete messages in pages so we never load an unbounded list into memory.
    while (true) {
      final snap = await messagesRef.limit(400).get();
      if (snap.docs.isEmpty) break;
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
      if (snap.docs.length < 400) break;
    }

    // Chat room doc last.
    await _firestore.collection('chats').doc(chatId).delete();

    // Drop the local cache too so the thread doesn't briefly reappear.
    await _prefs.remove(_getCacheKey(chatId));
  }

  Future<void> markAsRead(String chatId, String myUid) async {
    try {
      await _ensureChatRoom(chatId);
      await _firestore.collection('chats').doc(chatId).set({
        'unreadCounts': {myUid: 0},
      }, SetOptions(merge: true));
    } on FirebaseException {
      // Opening an old chat should not crash the screen if rules reject the
      // read receipt. Sending/reading messages still reports its own errors.
    }
  }

  Stream<List<ChatRoomModel>> getActiveChatsStream(String myUid) {
    return _firestore
        .collection('chats')
        .where('participants', arrayContains: myUid)
        .orderBy('lastMessageTime', descending: true)
        // The 100 most recent conversations — the list never needs more on
        // one screen, and an old account no longer downloads every chat.
        .limit(100)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => ChatRoomModel.fromMap(doc.data()))
              .toList(),
        );
  }

  Stream<List<MessageModel>> getMessagesStream(String chatId) async* {
    try {
      await _ensureChatRoom(chatId);
    } on FirebaseException {
      // Let the Firestore listener below surface the real permission error
      // while still allowing cached messages to render first.
    }

    // 1. Emit cached messages immediately
    final cacheKey = _getCacheKey(chatId);
    final cachedStr = _prefs.getString(cacheKey);
    if (cachedStr != null) {
      try {
        final cachedList = jsonDecode(cachedStr) as List<dynamic>;
        final messages = cachedList
            .map((e) => MessageModel.fromJson(e as Map<String, dynamic>))
            .toList();
        messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));
        yield messages;
      } catch (caught) {
        logIgnoredError(caught, 'coaching.chat_repository');
        // Fallback if cache is corrupted
      }
    } else {
      yield [];
    }

    // 2. Listen to Firestore and update stream + cache
    //
    // Capped at the most recent [_messageWindow] messages. This listener was
    // unbounded: every single message in the conversation was downloaded,
    // re-parsed, and re-serialised into SharedPreferences on EVERY new
    // message. A months-old coach/player chat therefore got slower with each
    // reply, and every one of those reads is billed by Firestore.
    //
    // Note the descending order: Firestore's limit() keeps the FIRST n results,
    // so fetching ascending + limit would pin the chat to its oldest messages.
    // The list is reversed afterwards so the UI still receives them
    // oldest-first, exactly as before.
    yield* _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .limit(_messageWindow)
        .snapshots()
        .map((snapshot) {
          final messages = snapshot.docs
              .map((doc) => MessageModel.fromMap(doc.data()))
              .toList()
              .reversed
              .toList();

          // Update cache in the background
          final jsonList = messages.map((m) => m.toJson()).toList();
          _prefs.setString(cacheKey, jsonEncode(jsonList));

          return messages;
        });
  }

  /// The names stored on chat [chatId], by participant uid.
  Future<Map<String, String>> participantNames(String chatId) async {
    final d = await _firestore.collection('chats').doc(chatId).get();
    final names = d.data()?['participantNames'];
    if (names is! Map) return const {};
    return {for (final e in names.entries) '${e.key}': '${e.value}'};
  }
}

/// The other side of a chat's picture, as one avatar ref (see avatarRef):
/// an uploaded photo, else a chosen avatar, else '' (the screen draws the
/// initial).
///
/// publicProfiles first — a gym mate (a player, a buddy) is always readable
/// there. A coach has no public profile (it mirrors players only), so the
/// player falls back to the coach's own users doc, which the rules open to
/// the player whose assignedCoachUid it is. Either read may be denied; that
/// just means the initial.
final chatPeerPictureProvider = FutureProvider.autoDispose
    .family<String, String>((ref, uid) async {
      if (uid.isEmpty) return '';
      final db = FirebaseFirestore.instance;
      for (final col in const ['publicProfiles', 'users']) {
        try {
          final d = (await db.collection(col).doc(uid).get()).data();
          final pic = avatarRef(
            photoUrl: d?['photoUrl'] as String?,
            avatarId: d?['avatarId'] as String?,
          );
          if (pic.isNotEmpty) return pic;
        } on FirebaseException {
          // Not readable from here — try the next source.
        }
      }
      return '';
    });
