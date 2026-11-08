import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../core/services/gemini_proxy_service.dart';

/// What the coach tip on the plan setup's days step is written from: the
/// same head lines the model saw for every chat it was trained on.
typedef CoachTipInput = ({
  String goal, // normalized: fat_loss | muscle_gain | recomp | strength | …
  String level, // beginner | intermediate | advanced
  String gender,
  int age,
  int weightKg,
  int heightCm,
  bool arabic,
});

/// The «المدرب الذكي» line on «كم يوم تتمرن في الأسبوع؟», written by NEXUS's
/// own fine-tuned model (never Gemini). null when the model is off, slow or
/// says something unusable: the screen then keeps its built-in sentence.
///
/// Not autoDispose: one call per profile per app run, so going back and
/// forth through the wizard doesn't ask again.
final coachDaysTipProvider =
    FutureProvider.family<String?, CoachTipInput>((ref, input) async {
  try {
    final reply = await GeminiProxy.chat(
      systemInstruction: CoachTipService.systemFor(input),
      message: CoachTipService.question(input.arabic),
      ownModelOnly: true,
    );
    return CoachTipService.clean(reply, arabic: input.arabic);
  } catch (caught) {
    logIgnoredError(caught, 'smart_workout.coach_tip_service');
    return null;
  }
});

class CoachTipService {
  CoachTipService._();

  // Word for word what the model was trained on (ai-training/build_dataset.py
  // CHAT_SYSTEM, AR_DIRECTIVE, user_context): a small model answers best
  // with the exact prompt it learnt.
  static const _system = '''You are NEXUS AI, a friendly, highly knowledgeable, and human-like fitness and nutrition coach.
You converse naturally like a real human trainer. If the user asks about ANY detail related to the gym, exercises, anatomy, diet, or fitness science, you explain it clearly, patiently, and conversationally.

CRITICAL RULE: If the user asks you about ANY topic that is NOT directly related to fitness, gym, anatomy, sports, or nutrition (for example: physics theories like the butterfly effect, history, politics, coding, math, general trivia), you MUST absolutely refuse to answer it.
DO NOT explain the unrelated topic at all. DO NOT try to be helpful about the unrelated topic.
Immediately and politely apologize, state that you are strictly a fitness and nutrition coach, and ask how you can help them with their health goals today.

Be encouraging, empathetic, and use emojis naturally like a human texting.''';

  static const _arDirective = '\n\nIMPORTANT LANGUAGE RULE: The user\'s app '
      'language is Arabic. You MUST write ALL human-readable text values '
      '(feedback, descriptions, fixes, summaries, meal/food names, titles, '
      'chat replies, etc.) entirely in Arabic (العربية), using natural, '
      'conversational Arabic a Jordanian gym-goer would use. Keep JSON '
      'field/key names exactly as specified in English, and keep '
      'numbers/units as-is — only the string VALUES meant for the user to '
      'read must be in Arabic.';

  static String systemFor(CoachTipInput i) {
    final level = switch (i.level) {
      'advanced' => 'Advanced',
      'intermediate' => 'Intermediate',
      _ => 'Beginner',
    };
    final female = i.gender.trim().toLowerCase().startsWith('f') ||
        i.gender.contains('أنث');
    final gender = i.arabic ? (female ? 'أنثى' : 'ذكر') : (female ? 'female' : 'male');
    final lines = [
      '- Gender: $gender',
      if (i.age > 0) '- Age: ${i.age}',
      if (i.weightKg > 0) '- Weight: ${i.weightKg} kg',
      if (i.heightCm > 0) '- Height: ${i.heightCm} cm',
      '- Goal: ${i.goal.isEmpty ? 'recomp' : i.goal}',
      '- Level: $level',
    ];
    return '$_system\n\nHere is the user\'s current data:\n${lines.join('\n')}'
        '${i.arabic ? _arDirective : ''}';
  }

  static String question(bool arabic) => arabic
      ? 'كم يوم بالأسبوع الأفضل أتمرن عشان هدفي ومستواي؟ جاوبني بجملتين قصار بس.'
      : 'How many days a week should I train for my goal and level? '
          'Answer in two short sentences only.';

  /// The reply as one or two short sentences for the card, or null when it
  /// isn't usable (empty, wrong language, no number of days).
  static String? clean(String reply, {required bool arabic}) {
    var t = reply
        .replaceAll(RegExp(r'[*_#`>]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (t.isEmpty) return null;
    if (arabic && !RegExp(r'[؀-ۿ]').hasMatch(t)) return null;
    // A days tip names a number of days; a refusal or a ramble doesn't.
    if (!RegExp(r'[0-9٠-٩]|يوم|أيام|ايام|\bdays?\b', caseSensitive: false)
        .hasMatch(t)) {
      return null;
    }
    const max = 170;
    if (t.length > max) {
      // Cut at the last sentence end that fits, else at a word.
      final head = t.substring(0, max);
      final end = head.lastIndexOf(RegExp(r'[.!؟?،]\s'));
      if (end >= 40) {
        t = head.substring(0, end + 1);
      } else {
        final sp = head.lastIndexOf(' ');
        t = '${head.substring(0, sp > 0 ? sp : max)}…';
      }
    }
    return t;
  }
}
