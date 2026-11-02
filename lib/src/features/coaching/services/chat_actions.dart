import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../gym/data/exercises_repository.dart';
import '../../gym/models/exercise_model.dart';
import '../../smart_workout/models/routine_model.dart';
import '../../smart_workout/providers/coach_plan_provider.dart';
import '../../smart_workout/providers/routines_provider.dart';
import '../../smart_workout/providers/split_setup_provider.dart';
import '../../smart_workout/services/workout_plan_engine.dart';

/// What a chat reply asks the app to do, from the one action line the system
/// prompt allows at its end (see [chatActionsBlock]).
sealed class ChatAction {
  const ChatAction();
}

/// "A good exercise for my chest": a card that opens the exercise.
final class OpenExercise extends ChatAction {
  const OpenExercise(this.name);
  final String name;
}

/// "Change the leg press in my plan": [from] as the plan has it, [to] the
/// replacement the player asked for, if they named one.
final class SwapExercise extends ChatAction {
  const SwapExercise(this.from, this.to);
  final String from;
  final String? to;
}

/// "Give me a plan for this week": opens the plan setup.
final class NewPlan extends ChatAction {
  const NewPlan();
}

// The function server strips this block before its own model sees the system
// prompt (functions/nexus_llm.js): it was never trained on it.
const chatActionsStart = '[APP ACTIONS]';
const chatActionsEnd = '[/APP ACTIONS]';

final _actionLine = RegExp(r'<<\s*ACTION\s*:\s*(\{.*?\})\s*>>', dotAll: true);

/// The reply without its action line, and the action that line asked for
/// (the last one that parses, if the model wrote more than one).
(String, ChatAction?) splitChatAction(String reply) {
  ChatAction? action;
  for (final m in _actionLine.allMatches(reply)) {
    final json = _decode(m.group(1)!);
    if (json is Map) action = _actionOf(json) ?? action;
  }
  return (reply.replaceAll(_actionLine, '').trim(), action);
}

Object? _decode(String s) {
  try {
    return jsonDecode(s);
  } on FormatException {
    return null;
  }
}

ChatAction? _actionOf(Map<dynamic, dynamic> j) {
  String? text(String key) {
    final v = j[key];
    return v is String && v.trim().isNotEmpty ? v.trim() : null;
  }

  final name = text('name');
  final from = text('from');
  return switch (text('type')) {
    'exercise' when name != null => OpenExercise(name),
    'swap' when from != null => SwapExercise(from, text('to')),
    'new_plan' => const NewPlan(),
    _ => null,
  };
}

String _key(String name) => cleanExerciseName(
  name,
).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

/// The library exercise the model meant by [name]: the same name once the
/// scraped suffix and punctuation are gone, else the shortest library name
/// that starts with it ("Barbell Bench Press" finds "Barbell Bench Press -
/// Medium Grip"). Null when nothing fits: the reply then goes without a card.
ExerciseModel? libraryExercise(Iterable<ExerciseModel> library, String name) {
  final want = _key(name);
  if (want.length < 4) return null;
  ExerciseModel? best;
  var bestLength = 0;
  for (final e in library) {
    final k = _key(e.name);
    if (k == want) return e;
    if (k.startsWith('$want ') && (best == null || k.length < bestLength)) {
      best = e;
      bestLength = k.length;
    }
  }
  return best;
}

/// [libraryExercise] over the bundled library: the name to show a card for.
String? libraryExerciseName(WidgetRef ref, String name) {
  final groups = ref.read(allExercisesProvider).asData?.value;
  if (groups == null) return null;
  return libraryExercise(groups.expand((g) => g.exercises), name)?.name;
}

/// Whether the player may change their plan from the chat: their own plan,
/// set up, and not locked by a coach. A coach's plan is the coach's to change.
bool canEditPlanFromChat(PlanPrefs? prefs, bool setUp) =>
    setUp && !(prefs?.isCoach ?? false) && !(prefs?.lockedByCoach ?? false);

/// The player's own plan as it is saved: each training routine of the week,
/// with their edits. The same routines the plan suggestions panel changes.
List<RoutineModel> ownPlanRoutines(WidgetRef ref) {
  final result = ref.read(workoutPlanResultProvider);
  final mods = ref.read(routineModificationsProvider).value ?? const {};
  final ids = <String>{
    for (final d in result.days)
      if (!d.isRest && d.assignedRoutineId != null) d.assignedRoutineId!,
  };
  return [
    for (final id in ids)
      if ((mods[id] ?? result.routines[id]) != null)
        mods[id] ?? result.routines[id]!,
  ];
}

/// The system-prompt block that tells the model which actions it may ask for,
/// with the plan's exercise names when it may change them.
String chatActionsBlock({
  required List<RoutineModel> plan,
  required bool canEdit,
  required bool coachPlan,
}) {
  final b = StringBuffer('\n\n$chatActionsStart\n')
    ..writeln(
      'The app can act on what you suggest. ONLY when the player asks for '
      'one of the things below, end your reply with exactly one line in this '
      'form, after your normal answer:',
    )
    ..writeln(
      '- They want a good exercise (for a muscle, a goal, at home...): name '
      'ONE exercise in your answer and end with '
      '<<ACTION:{"type":"exercise","name":"<its English name>"}>> . The app '
      'shows a card that opens the exercise.',
    );
  if (canEdit) {
    b
      ..writeln(
        '- They want an exercise in their plan changed or replaced: end with '
        '<<ACTION:{"type":"swap","from":"<the exercise exactly as in THEIR '
        'PLAN>","to":"<English name of the replacement, same muscle>"}>> . '
        'Leave "to" out if they did not say what they want instead. The app '
        'shows the change and asks them to confirm it: say so, never say it '
        'is already changed.',
      )
      ..writeln(
        '- They want a new plan or schedule (for this week, a new goal, '
        'other days...): end with <<ACTION:{"type":"new_plan"}>> . The app '
        'opens the plan setup, where they choose their days and goal and get '
        'a plan built for them: tell them that.',
      )
      ..writeln('THEIR PLAN this week:');
    for (final r in plan) {
      b.writeln(
        '- ${r.routineName}: '
        '${r.exercises.map((e) => cleanExerciseName(e.name)).join(', ')}',
      );
    }
  } else if (coachPlan) {
    b.writeln(
      'Their plan is set by their coach: do not offer to change it and use '
      'no other action; tell them to ask their coach.',
    );
  } else {
    b.writeln(
      '- They want a plan or schedule (they have none yet): end with '
      '<<ACTION:{"type":"new_plan"}>> . The app opens the plan setup.',
    );
  }
  b
    ..writeln(
      'Never write the action line for anything else, never more than one, '
      'and never explain it.',
    )
    ..write(chatActionsEnd);
  return b.toString();
}

/// A swap the player still has to confirm: their routine as saved, and as it
/// would be.
class PlanSwap {
  const PlanSwap({
    required this.before,
    required this.after,
    required this.from,
    required this.to,
  });

  final RoutineModel before;
  final RoutineModel after;
  final String from;
  final String to;
}

/// Works out [a] on the player's own plan with the same engine as every other
/// swap in the app: the same muscle, their level and limits, nothing that is
/// already in the week. The player's pick is used when it passes; otherwise
/// the engine's. Null when the exercise isn't in the plan or has no
/// replacement.
PlanSwap? planSwapFor(WidgetRef ref, SwapExercise a) {
  final plan = ownPlanRoutines(ref);
  final want = _key(a.from);
  for (final routine in plan) {
    final i = routine.exercises.indexWhere((e) => _key(e.name) == want);
    if (i == -1) continue;
    final catalog = ref.read(firebaseExerciseCatalogProvider).value ?? const {};
    final from = routine.exercises[i].name;
    final to = a.to;
    final after = WorkoutPlanEngine.replaceExercise(
      routine: routine,
      exerciseName: from,
      catalog: catalog,
      experienceLevel:
          ref.read(splitSetupDataProvider).value?.experienceLevel ?? 'beginner',
      profile: ref.read(trainingProfileProvider),
      usedNames: {
        for (final r in plan)
          for (final e in r.exercises) e.name,
      },
      prefer: to == null
          ? null
          : libraryExercise(catalog.values.expand((l) => l), to)?.name,
    );
    if (after == null) return null;
    return PlanSwap(
      before: routine,
      after: after,
      from: from,
      to: after.exercises[i].name,
    );
  }
  return null;
}

/// Saves a confirmed swap, the way the plan suggestions panel saves its own.
/// False, and nothing saved, when the routine changed since the swap was
/// worked out (another swap, a new week): saving then would undo that change.
bool applyPlanSwap(WidgetRef ref, PlanSwap swap) {
  List<String> names(RoutineModel r) => [for (final e in r.exercises) e.name];
  final now = ownPlanRoutines(ref).where((r) => r.id == swap.before.id);
  if (now.isEmpty || names(now.first).join('|') != names(swap.before).join('|')) {
    return false;
  }
  ref
      .read(msRoutinesProvider.notifier)
      .updateRoutine(swap.after.id, swap.after);
  return true;
}
