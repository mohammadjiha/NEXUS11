import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/gemini_proxy_service.dart';
import '../../smart_workout/services/exercise_substitution_service.dart';
import '../domain/models/ai_coach_plan.dart';
import '../domain/models/ai_coach_report.dart';

final aiCoachServiceProvider = Provider<AICoachService>((ref) {
  return AICoachService();
});

/// All AI coach calls go through the secure server-side Gemini proxy. The API
/// key never reaches the client.
class AICoachService {
  /// Appended to every prompt so Gemini answers in the player's chosen
  /// in-app language instead of always defaulting to English. [languageCode]
  /// is the app's current `Locale.languageCode` (e.g. 'ar' or 'en').
  static String _languageDirective(String languageCode) {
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

  Future<AICoachReport?> analyzeVideo(
    Uint8List videoBytes,
    String mimeType, {
    String? exerciseName,
    String? experienceLevel,
    String languageCode = 'en',
  }) async {
    String prompt = '''
  You are an elite, highly critical AI personal trainer. Analyze the attached video (or image) of the user performing an exercise.
  Wait, the user's experience level is: ${experienceLevel ?? 'Unknown'}. Keep this in mind when providing feedback and recommending alternatives.
  If they are a Beginner, recommend simpler, safer variations (e.g. machines or bodyweight).
  If they are Advanced, recommend challenging free-weight alternatives.

  You MUST provide a 100% realistic, dynamic, and brutally honest biomechanical analysis based ONLY on what you actually see in the video. Do NOT use generic or static feedback.
  Count the total number of repetitions you see ("totalReps") and how many of those were performed with perfect form ("correctReps").

  Provide a JSON report following EXACTLY this structure:
  {
    "formScore": 85,
    "totalReps": 8,
    "correctReps": 6,
    "exerciseName": "Barbell Squat",
    "coachFeedback": "Detailed, specific paragraph about their biomechanics in this exact video.",
    "issues": [
      {
        "title": "Knees caving in",
        "severity": "Critical",
        "description": "Your knees are buckling inwards on the way up during reps 2 and 4.",
        "fix": "Push your knees out actively against an imaginary band.",
        "reps": [2, 4]
      }
    ],
  "goodPoints": [
    "Depth was excellent on the first 3 reps",
    "Bar path was perfectly vertical"
  ],
  "recommendedAlternative": "Optional: Only include if formScore < 70. Must be EXACTLY one of the provided database alternatives."
}

  IMPORTANT: ALWAYS return a valid JSON in the exact format above. Do not return any error messages outside of the JSON.
  If you cannot clearly see an exercise being performed (for example, if the user is just sitting, talking, or the camera is pointing at nothing), DO NOT invent an exercise. Instead:
  - Set "exerciseName" to "No Exercise Detected"
  - Set "formScore" to 0
  - Set "totalReps" to 0
  - Set "correctReps" to 0
  - Set "coachFeedback" to "I couldn't detect any exercise in the video. Please record yourself performing a clear movement so I can analyze it."
  - Leave "issues" and "goodPoints" empty.
  ''';

    if (exerciseName != null &&
        exerciseName.isNotEmpty &&
        exerciseName != 'Standing') {
      final info = ExerciseSubstitutionService.getAlternatives(exerciseName);
      if (info != null && info.alternatives.isNotEmpty) {
        final altNames = info.alternatives.map((a) => a.name).join(', ');
        prompt +=
            '\n\nAvailable alternative exercises in our database for ${info.targetPortion}: [$altNames]. If the user\'s formScore is less than 70, you MUST select one of these EXACT alternatives that best fits their experience level ($experienceLevel) and include it in the "recommendedAlternative" field. DO NOT invent or suggest any other exercise outside this list.';
      } else {
        prompt +=
            '\n\nWe do not have specific alternatives for $exerciseName. You MUST set "recommendedAlternative" to null. DO NOT invent or suggest ANY alternative exercise.';
      }
    } else {
      prompt +=
          '\n\nYou MUST set "recommendedAlternative" to null. DO NOT invent or suggest ANY alternative exercise.';
    }

    prompt += _languageDirective(languageCode);

    try {
      final text = await GeminiProxy.generate(
        prompt: prompt,
        fileBytes: videoBytes,
        mimeType: mimeType,
        jsonOnly: true,
      );
      if (text.isEmpty) return null;

      String jsonStr = text;
      if (jsonStr.contains('```json')) {
        jsonStr = jsonStr.split('```json')[1].split('```')[0].trim();
      } else if (jsonStr.contains('```')) {
        jsonStr = jsonStr.split('```')[1].split('```')[0].trim();
      }

      final jsonMap = jsonDecode(jsonStr);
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
        '${_languageDirective(languageCode)}$actions';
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
    final String prompt = '''  You are an elite, highly critical AI personal trainer and nutritionist. Create a personalized daily nutrition and workout plan based on the following detailed user data:
  User Data:
  Age: ${userData['age']} years
  Gender: ${userData['gender']}
  Weight: ${userData['weight']} kg
  Height: ${userData['height']} cm
  Body Fat: ${userData['bodyFat']}%
  Muscle Mass: ${userData['muscleMass']} kg
  Fat Free Mass: ${userData['fatFreeMass']} kg
  Body Water: ${userData['bodyWater']} L
  BMR: ${userData['bmr']} kcal
  Metabolic Age: ${userData['metabolicAge']} years
  Goal: ${userData['goal']}
  Fitness Level: ${userData['fitnessLevel']}
  Training Mode: ${userData['trainingMode']}

  CRITICAL INSTRUCTION: You MUST generate a FULL DAY of eating. This means you must provide at least 4 to 6 meals (e.g., Breakfast, Snack, Lunch, Pre-Workout, Post-Workout, Dinner). DO NOT just provide one meal. Each meal must have a specific time (e.g., "08:00 AM", "01:30 PM", "08:00 PM"). Vary the exact combinations and amounts each time so the plan doesn't feel repetitive, while staying strictly within the FOOD SELECTION rule below.
  FOOD SELECTION (STRICT — DO NOT BREAK THIS RULE): Every single food item MUST be something an ordinary family can already find in ANY regular Arab household kitchen or the nearest neighborhood grocery store/supermarket, at low everyday cost. Build meals almost entirely from this pool of staples:
  - Proteins: eggs, chicken breast/thigh, ground beef, lentils, foul (fava beans), hummus/chickpeas, white cheese (jibneh), labneh, tuna (canned), plain yogurt, milk.
  - Carbs: white/brown rice, bread (khubz/pita), potatoes, oats, pasta, bulgur, freekeh.
  - Vegetables & fruits: cucumber, tomato, onion, lettuce, zucchini, green beans, spinach, banana, apple, orange, dates — whatever is standard and cheap in a local market, NOT imported or specialty produce.
  - Fats: olive oil, butter, tahini, nuts you'd find in any local shop (almonds, peanuts) in small amounts.
  ABSOLUTELY DO NOT suggest imported, specialty, "superfood", or expensive items — this includes (but is not limited to) salmon, quinoa, avocado, berries (blueberries/raspberries/goji), chia seeds, protein powder/supplements, exotic nuts (macadamia, pistachio in bulk), asparagus, kale, or any ingredient that isn't a basic staple a household would already have or buy cheaply. If in doubt about an ingredient, leave it out and use a plain staple instead. You may still be creative in HOW you combine and season these staple foods (spices, cooking method, portions) — the creativity is in the preparation, not in introducing unusual ingredients.

  Provide a JSON report following EXACTLY this structure:
  {
    "summary": "Today is Push Day — I increased carbs to 320g for energy and kept protein at 150g to protect muscle. Deficit: −250 kcal for lean bulk. 💪",
    "totalCalories": 2700,
    "caloriesBurned": 480,
    "calorieDeficit": -250,
    "waterLiters": 3.5,
    "workoutFocus": "Push",
    "macros": {
      "protein": {"target": 150, "current": 0},
      "carbs": {"target": 320, "current": 0},
      "fat": {"target": 70, "current": 0}
    },
    "meals": [
      {
        "name": "Breakfast",
        "icon": "🌅",
        "time": "08:00 AM",
        "totalCalories": 450,
        "protein": 35,
        "carbs": 60,
        "fat": 10,
        "foods": [
          {"emoji": "🥣", "name": "Oats with Milk and Banana", "amount": "80g", "protein": 12, "carbs": 54, "fat": 6, "calories": 302}
        ]
      },
      // ADD AT LEAST 3 TO 5 MORE MEALS HERE (Lunch, Dinner, Snacks, etc.)
    ]
  }

  IMPORTANT: ALWAYS return a valid JSON in the exact format above. Ensure the meals add up to the total target calories. Set reasonable meal times spaced throughout the day based on standard eating habits. Use fun, relevant emojis for each food — but remember: the food choices themselves must stay simple, cheap, and available in any ordinary Arab household, never exotic or expensive.
  ${_languageDirective(languageCode)}''';

    try {
      final text = await GeminiProxy.generate(prompt: prompt, jsonOnly: true);
      if (text.isEmpty) return null;

      final cleanedText =
          text.replaceAll('```json', '').replaceAll('```', '').trim();
      final decoded = jsonDecode(cleanedText) as Map<String, dynamic>;
      return AICoachPlan.fromJson(decoded);
    } catch (e) {
      throw Exception('Error generating plan: $e');
    }
  }
}
