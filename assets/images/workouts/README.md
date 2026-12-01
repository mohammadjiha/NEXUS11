Workout hero photos for the dashboard card.

Filenames must match _workoutImageFor() in
lib/src/features/player/presentation/screens/player_dashboard_screen.dart:

  upper_body  lower_body  full_body  push  pull  chest  back
  legs  shoulders  arms  core  cardio  rest  default

All .webp. Prompts: WORKOUT_IMAGE_PROMPTS.md at the repo root.
Missing files are not an error — the card falls back to a plain dark panel.

home_hero.webp — optional. The home screen's workout card prefers it over the
muscle-group photo when present. Prompt: HOME_HERO_IMAGE_PROMPT.md.
