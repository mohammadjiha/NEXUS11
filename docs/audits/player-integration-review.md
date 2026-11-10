# Player integration review

Reviewed source: latest recheck at 453466a. Scope: player ↔ coach/admin/superadmin messaging, notifications, recorded workouts/sets, assigned workout/nutrition plans and nutrition monitoring. This is a source and local-test audit, not certification of every production screen/device. No production data or rules were modified.

## Findings, in priority order

### P1 — A nonparticipant can join an existing private chat
`firebase/firestore.rules:2442` permits an update if the caller appears in the *new* participants list. An authenticated outsider who knows the chat ID can add their UID, then read the messages under the parent chat. Require membership in the existing chat and prevent unauthorized participant changes. Validate new rooms against the intended coach/player or accepted buddy relationship.

Local Firestore emulator reproduction with synthetic users: outsider read initially denied; outsider participant update accepted; subsequent private message read accepted. No real conversations were accessed. The relevant rules remain unchanged in the latest recheck.

### P1 — Staff can delete conversations outside their gym
`firebase/firestore.rules:2449` and `:2471` accept `canManageGym()` without verifying the chat's gym/participants. Local emulator reproduction: coach2 from gym2 deleted a message between gym1's player and coach. Constrain staff deletion to the intended relationship/gym, retaining explicitly authorized superadmin moderation.

### P1 — Monitoring feedback says sent without sending
`lib/src/features/coach/presentation/screens/coach_monitoring_screen/nut_hero.dart:437` only validates text, displays the success toast and clears the controller. There is no repository write, callable invocation or notification creation. The same form is used for general, workout and nutrition feedback. Connect it to persisted delivery, await success, retain text on failure, and prevent duplicate taps.

### P2 — Coach-plan meal completion does not populate monitoring macros
`lib/src/features/nutrition/data/daily_meal_tracking_repository.dart:94` writes `coachMealTracking` and a timestamp. The monitoring nutrition tab reads `proteinCurrent`, `carbsCurrent`, `fatCurrent` and target fields (`coach_monitoring_screen/workout_day_scroller.dart:521`). Marking coach-plan meals completed therefore does not update these totals; the monitor can show zero or values from another nutrition flow. The separate coach meal-compliance screen reads the tracking list correctly; it should not be confused with the broken macro summary. Use a shared calculation tied to the active plan and day's completed meals.

### P2 — Water in the monitoring summary is always zero
`coach_monitoring_screen/nut_hero.dart:114` displays the literal `0L`, while `nutrition/data/water_repository.dart` stores `waterMl` on the same daily nutrition document. Bind the displayed amount to the persisted field and convert millilitres to litres.

### P2 — Coach and player calorie totals can disagree
`coach_monitoring_screen/workout_day_scroller.dart:527` reconstructs calories from rounded macros using 4/4/9. The player's daily plan saves actual item-calorie totals as `caloriesCurrent` in `nutrition/presentation/screens/daily_meal_plan_screen/plan_id.dart`. Prefer that field; use macro reconstruction only for legacy documents without it.

### P2 — One notification token per account causes devices to displace each other
`functions/shared.js` reads a single `users/{uid}.fcmToken`. `notification_service.dart` overwrites it on registration, and `auth_repository.dart` removes it during logout through `updateFcmToken(uid, null)`. With the same account on two devices, the most recently registered device replaces the other; logout can remove the other device's token. This is a source-confirmed limitation, not proof of the specific iPhone failure's root cause. Use per-installation registrations and remove only the signing-out installation, with matching server fan-out and access rules.

### P2 — Saving a nutrition plan does not notify the player
`coach_set_nutrition_screen/load_existing.dart` calls `CoachNutritionRepository.setPlan`, which only writes the plan document. `functions/club360.js:onCoachNutritionWritten` only logs coach activity. The plan can update in-app through its stream, but this path does not create an assigned/updated-plan notification. Add a deduplicated notification when meaningful plan content changes.

## Connections found in the source

- Completed workouts persist exercise names, per-set kg/reps, skipped status and prescribed targets. Coach monitoring consumes the same workout history and displays logged sets. This supports post-session monitoring; it is not evidence of live, in-progress set streaming.
- Workout plans and plan preferences use shared `appData/coach_plan` and `appData/plan_prefs` documents with streams for the player and coach.
- Coach nutrition plans use `coachNutritionPlan/current`; the player reads that same document.
- Superadmin, admin and coach direct notifications converge on user notification documents and the server push trigger. The feedback form above bypasses this path entirely by never writing a document.
- Workout, metrics, nutrition and plan rules generally scope staff access to the player's gym and allow superadmin access. The chat deletion rules are a specific exception, not a blanket assertion that all isolation is broken.

## Validation and limits

60 existing tests passed during this audit across player dashboard providers, chat actions, coach player-file widgets, player dashboard widgets and nutrition widgets. These tests do not cover every finding above. Two security cases were reproduced in a local Firestore emulator using synthetic users only. Latest relevant source was rechecked after other commits arrived; full tests were not rerun on the newer head.

Still needed after fixes: regression tests for unauthorized chat edits/deletes; feedback success/failure and actual recipient delivery; coach meal completion updating macros/water; multi-device push/logout; signed iPhone testing and Android background notification testing. Production rule deployment and any app-store release remain separate from this audit.
