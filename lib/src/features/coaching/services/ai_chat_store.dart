import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the AI coach conversation on the phone, so leaving the chat and
/// coming back shows it as it was, without asking the server again.
///
/// One conversation per signed-in player (keyed by uid), the last [maxKept]
/// messages, plus the coach tone they picked. «محادثة جديدة» clears it.
class AiChatStore {
  AiChatStore._();

  static const maxKept = 80;

  /// True while a message is with the coach. A player who leaves and comes
  /// back before the reply sees the coach still typing, and the reply
  /// appears when it lands (written down here first by the closed screen).
  static final replyPending = ValueNotifier<bool>(false);
  static String _key(String uid) => 'ai_coach_chat_v1_$uid';
  static String _toneKey(String uid) => 'ai_coach_tone_v1_$uid';

  /// The keys of a message that can be written down. A swap card holds a
  /// whole routine in memory and is only good for the moment it was offered,
  /// so it isn't kept: the reply's text is.
  static const _kept = {
    'type', 'text', 'time', 'day', 'chips', 'exercise', 'score', 'newPlan',
    'note',
  };

  static Future<List<Map<String, dynamic>>> load(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(uid));
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [
        for (final m in list)
          if (m is Map)
            {
              for (final e in m.entries)
                if (_kept.contains(e.key))
                  e.key as String: e.key == 'chips' && e.value is List
                      ? (e.value as List).map((c) => '$c').toList()
                      : e.value,
            },
      ];
    } catch (caught) {
      logIgnoredError(caught, 'coaching.ai_chat_store');
      return const [];
    }
  }

  static Future<void> save(String uid, List<Map<String, dynamic>> messages) async {
    try {
      final kept = [
        for (final m in messages)
          {
            for (final e in m.entries)
              if (_kept.contains(e.key) && e.value != null) e.key: e.value,
          },
      ];
      final tail = kept.length > maxKept
          ? kept.sublist(kept.length - maxKept)
          : kept;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(uid), jsonEncode(tail));
    } catch (caught) {
      logIgnoredError(caught, 'coaching.ai_chat_store');
      // A chat that can't be written down still works; it just won't be
      // there next time.
    }
  }

  static Future<void> clear(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(uid));
    } catch (e) {
      logIgnoredError(e, 'ai_chat_store.clear');
    }
  }

  static Future<String?> loadTone(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_toneKey(uid));
    } catch (caught) {
      logIgnoredError(caught, 'coaching.ai_chat_store');
      return null;
    }
  }

  static Future<void> saveTone(String uid, String tone) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_toneKey(uid), tone);
    } catch (e) {
      logIgnoredError(e, 'ai_chat_store.saveTone');
    }
  }
}
