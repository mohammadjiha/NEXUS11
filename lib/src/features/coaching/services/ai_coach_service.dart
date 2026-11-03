import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/gemini_proxy_service.dart';
import '../../smart_workout/services/exercise_substitution_service.dart';
import '../domain/models/ai_coach_plan.dart';
import '../domain/models/ai_coach_report.dart';
import 'jordan_meal_plan.dart';

final aiCoachServiceProvider = Provider<AICoachService>((ref) {
  return AICoachService();
});

/// All AI coach calls go through the secure server-side Gemini proxy. The API
/// key never reaches the client.
class AICoachService {
  /// Appended to every prompt so Gemini answers in the player's chosen
  /// in-app language instead of always defaulting to English. [languageCode]
  /// is the app's current `Locale.languageCode` (e.g. 'ar' or 'en'). Public
  /// so the training-data generator builds the very prompt the app sends.
  static String languageDirective(String languageCode) {
    if (languageCode == 'ar') {
      return '\n\nLANGUAGE INSTRUCTION: The user\'s app is set to Arabic. '
          'You MUST write ALL human-readable text values (feedback, descriptions, '
          'fixes, summaries, meal/food names, titles, chat replies, etc.) entirely '
          'in Arabic (العربية), using natural, conversational Arabic a Jordanian '
          'gym-goer would use. Keep JSON field/key names exactly as specified in '
          'English, and keep numbers/units as-is — only the string VALUES meant '
          'for the user to read must be in Arabic.';
    }
    return '';
  }

  /// Form check from on-device pose tracking. [movement] is
  /// `PoseTrack.summary()`: joint angles, counted reps and a timeline, a few
  /// hundred tokens of text where a video cost thousands. [deviceReps] is the
  /// device's own rep count, which the report keeps. [picture], when given,
  /// is one small grey JPEG of the turn of the reps in [pictureReps], side
  /// by side; the server has Gemini read it at low resolution.
  Future<AICoachReport?> analyzeMovement(
    String movement, {
    required int deviceReps,
    Uint8List? picture,
    List<int> pictureReps = const [],
    String? exerciseName,
    String? experienceLevel,
    String languageCode = 'en',
  }) async {
    // Must not open like the nutrition prompt ("You are an elite, highly
    // critical AI personal trainer"): the server routes text prompts by
    // their first words (functions/nexus_llm.js taskOfPrompt), and the
    // opening below is how it knows to think at low (functions/
    // gemini_config.js FORM_CHECK_PROMPT_START): keep them in step.
    final pictureNote = picture == null
        ? ''
        : 'PICTURE: the attached grey image shows the turn (deepest or '
            'highest point) of rep ${pictureReps.join(', ')}, left to right. Use '
            'it only for what numbers cannot show: grip, bar/dumbbell path, '
            'feet, head.\n';
    final level = experienceLevel ?? 'Unknown';
    // Short on purpose: every word here is paid on every form check, and
    // the limits on the report below keep the answer short too.
    String prompt = '''
You are NEXUS Form Coach, a strict strength coach. You cannot see the user; you get joint angles that on-device pose tracking measured during ${exerciseName != null && exerciseName.isNotEmpty && exerciseName != 'Standing' ? 'what the app believes is $exerciseName' : 'an exercise'}.
Judge depth, lockout, trunk lean, knees caving (kneeWidth), left/right balance and tempo.

MEASUREMENTS:
$movement
${pictureNote}Experience level: $level (Beginner: safer, simpler advice; Advanced: demanding free-weight advice).

Be specific to these numbers, never generic, and do not claim what you were not given. "totalReps" MUST be $deviceReps. "correctReps" = reps with good form.
Keep it short: "coachFeedback" at most 3 sentences, at most 3 "issues" (each description and fix one sentence), at most 3 "goodPoints".

Return ONLY this JSON:
{"formScore":75,"totalReps":$deviceReps,"correctReps":3,"exerciseName":"Barbell Squat","coachFeedback":"...","issues":[{"title":"Knees caving in","severity":"Critical|Warning","description":"...","fix":"...","reps":[2,4]}],"goodPoints":["..."],"recommendedAlternative":null}
If the numbers show no real exercise, set "exerciseName" to "No Exercise Detected", scores and reps to 0, and leave the lists empty.
''';

    if (exerciseName != null &&
        exerciseName.isNotEmpty &&
        exerciseName != 'Standing') {
      final info = ExerciseSubstitutionService.getAlternatives(exerciseName);
      if (info != null && info.alternatives.isNotEmpty) {
        final altNames = info.alternatives.map((a) => a.name).join(', ');
        prompt +=
            '\nAlternatives for ${info.targetPortion}: [$altNames]. Only if formScore < 70, set "recommendedAlternative" to the EXACT one of these that fits a $level lifter; otherwise null. Never name any other exercise.';
      } else {
        prompt += '\n"recommendedAlternative" MUST be null.';
      }
    } else {
      prompt += '\n"recommendedAlternative" MUST be null.';
    }

    prompt += languageDirective(languageCode);

    try {
      final text = await GeminiProxy.generate(
        prompt: prompt,
        fileBytes: picture,
        mimeType: picture == null ? null : 'image/jpeg',
        jsonOnly: true,
      );
      if (text.isEmpty) return null;

      String jsonStr = text;
      if (jsonStr.contains('```json')) {
        jsonStr = jsonStr.split('```json')[1].split('```')[0].trim();
      } else if (jsonStr.contains('```')) {
        jsonStr = jsonStr.split('```')[1].split('```')[0].trim();
      }

      final jsonMap = jsonDecode(jsonStr) as Map<String, dynamic>;
      // The device counted the reps; the model only judges them.
      jsonMap['totalReps'] = deviceReps;
      final correct = jsonMap['correctReps'];
      if (correct is num) {
        jsonMap['correctReps'] = correct.toInt().clamp(0, deviceReps);
      }
      final report = AICoachReport.fromJson(jsonMap);

      if (report.exerciseName == 'No Exercise Detected') {
        throw Exception('No Exercise Detected');
      }

      return report;
    } catch (e) {
      debugPrint('Error parsing Gemini response: $e');
      rethrow;
    }
  }

  // System instruction shared by every AI-coach chat turn.
  static const String _chatSystemBase = '''
You are NEXUS AI, a friendly, highly knowledgeable, and human-like fitness and nutrition coach.
You converse naturally like a real human trainer. If the user asks about ANY detail related to the gym, exercises, anatomy, diet, or fitness science, you explain it clearly, patiently, and conversationally.

CRITICAL RULE: If the user asks you about ANY topic that is NOT directly related to fitness, gym, anatomy, sports, or nutrition (for example: physics theories like the butterfly effect, history, politics, coding, math, general trivia), you MUST absolutely refuse to answer it.
DO NOT explain the unrelated topic at all. DO NOT try to be helpful about the unrelated topic.
Immediately and politely apologize, state that you are strictly a fitness and nutrition coach, and ask how you can help them with their health goals today.

Be encouraging, empathetic, and use emojis naturally like a human texting.''';

  /// Sends one chat turn. [history] entries are
  /// `{'role': 'user' | 'model', 'text': '...'}`. Stateless — the full context
  /// and history are sent each turn (the server holds the API key).
  /// [actions] is the chat_actions.dart block: what the reply may ask the app
  /// to do.
  Future<String> sendChatMessage({
    required String userContext,
    required List<Map<String, String>> history,
    required String message,
    String languageCode = 'en',
    String actions = '',
  }) async {
    final system =
        '$_chatSystemBase\n\nHere is the user\'s current data:\n$userContext'
        '${languageDirective(languageCode)}$actions';
    return GeminiProxy.chat(
      systemInstruction: system,
      history: history,
      message: message,
    );
  }

  Future<AICoachPlan?> generateNutritionPlan(
      Map<String, dynamic> userData, {
      String languageCode = 'en',
      }) async {
    // The app works out the targets and reads every number from the Jordan
    // food list (jordan_meal_plan.dart); the AI picks the meals and foods and
    // the app sets the grams. One retry when the day still misses its
    // calories, protein or budget (the foods can't reach them).
    final targets = mealTargetsFor(userData);
    BasketPlan? best;
    var feedback = '';
    for (var attempt = 0; attempt < 2; attempt++) {
      final prompt = buildNutritionPrompt(userData, targets, feedback: feedback) +
          languageDirective(languageCode);
      try {
        final text = await GeminiProxy.generate(prompt: prompt, jsonOnly: true);
        if (text.isEmpty) continue;
        final cleanedText =
            text.replaceAll('```json', '').replaceAll('```', '').trim();
        final decoded = jsonDecode(cleanedText) as Map<String, dynamic>;
        final read = readBasketAnswer(
          fitPortions(decoded, targets),
          targets,
          languageCode: languageCode,
        );
        // An answer in the old shape (no food ids): shown as the AI wrote it.
        if (read == null) return AICoachPlan.fromJson(decoded);
        if (best == null || read.problems.length <= best.problems.length) {
          best = read;
        }
        if (read.problems.isEmpty) break;
        feedback = read.problems.join(' ');
      } catch (e) {
        if (attempt == 1 && best == null) {
          throw Exception('Error generating plan: $e');
        }
      }
    }
    if (best == null) throw Exception('Error generating plan: no answer');
    return best.plan;
  }
}
