// lib/src/core/constants/feature_flags.dart
//
// On/off switches for features that are built but not shown to players yet.
// Flip one to `true` to bring its feature back; the code behind it stays in
// place.

/// Feature switches.
abstract final class FeatureFlags {
  /// «الذكاء يختار لك»: the split option where the AI picks the split.
  /// Off: the option is not offered in the setup, except for 7 days a week
  /// when the player isn't advanced (it is their only ready-made split
  /// there); it then shows as «التطبيق يختار لك» and the app picks.
  static const bool aiSplitPick = false;

  /// The AI plan builder: «دع الذكاء يبني تماريني» / «الذكاء يبني خطتك…» on
  /// the plan page, the build that runs when the player reaches that page,
  /// and the rebuild when their answers change. Off: no call to the AI is
  /// made, and the plan is the rule engine's.
  static const bool aiPlanBuilder = false;
}
