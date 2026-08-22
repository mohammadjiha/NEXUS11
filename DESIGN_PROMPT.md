I want to redesign NEXUS, a Flutter gym app that is live on the App Store.
Before proposing anything, understand what exists and why.

## The product

One app, four kinds of user inside a gym:

- **Player** — trains, follows a workout split and a nutrition plan, logs sets
  and reps mid-workout, scans food with the camera, chats with an AI coach and a
  human one, posts to a gym community feed.
- **Coach** — manages assigned players, writes their plans, tracks who has paid.
- **Gym owner** — memberships, subscriptions, finances, attendance, a shop.
- **Super admin** — manages gyms across the platform.

The player's world is five bottom tabs: Home · Workout · Hub · Nutrition ·
Community. Coach and owner get their own dashboards.

**Arabic-first and RTL.** English exists but Arabic is the design language —
line lengths, letterforms, and number alignment must be judged in Arabic, not
in an English mock. iPhone only.

## What the current design is

An iOS-derived system: light-only, flat, heavy on white cards over a light grey
canvas, with Apple's system palette.

**Colours**, by actual frequency in the codebase:

| Hex | Uses | Role |
|---|---|---|
| `#1C1C1E` | 782 | Primary text, dark buttons |
| `#8E8E93` | 427 | Secondary text |
| `#34C759` | 380 | Success, active subscription |
| `#FF3B30` | 364 | Danger, expired, delete |
| `#E5E5EA` | 211 | Borders, dividers |
| `#007AFF` | 201 | Primary action, links |
| `#F5F5F7` | 200 | Screen background |
| `#FF9500` | 189 | Warning, expiring soon |
| `#5BA8FF` | 112 | Secondary blue |
| `#FA4D5E` | 96 | Accent pink-red |
| `#C7C7CC` · `#6E6E73` · `#3A3A3C` | ~180 | Greys |

**Type**: Tajawal, bundled at 400/500/700. Sizes cluster tightly —
14sp (409 uses), 13sp (357), 12sp (271), 15sp (230), 16sp (212), 11sp (185).
Weights run heavy: w600–w900 is the norm for anything structural.

**Shape**: rounded throughout. `BorderRadius.circular(3.w)` appears 286 times,
`2.w` 173, `4.w` 158. Cards are white, 1px `#E5E5EA` border, little or no
shadow.

**Sizing** uses the Sizer package: `.w` and `.h` are percentages of screen
width/height, `.sp` is a scaled font unit. There are ~3000 of these. They scale
with screen size but **ignore the OS text-size setting**, so Dynamic Type is
not supported today.

**Dark mode is deliberately off.** `themeMode` is pinned to light and
`darkTheme` points at the light theme, because some screens had white-on-white
text in dark. The dark palette exists in `app_theme.dart` but is unreachable.

## What I want from you

Propose a redesign. I care most about:

1. **A coherent visual identity.** Right now it looks like stock iOS. I want
   something that reads as a fitness product and still feels calm enough to use
   between sets, sweaty, one-handed.
2. **Arabic typography done properly** — not English layout with Arabic poured
   in.
3. **Hierarchy in the dense screens.** The owner's players view and the coach's
   player detail are thousands of lines of tables, money, and dates. They are
   the worst screens in the app.
4. **The in-workout experience** — large touch targets, glanceable, readable at
   arm's length, minimal chrome.

## Constraints that are not negotiable

- Flutter, one codebase, iPhone only.
- Arabic RTL first.
- Ads exist: a native ad card sits under exercise videos, and a fullscreen
  interstitial appears at screen transitions. The design has to absorb them
  without looking like an ad farm.
- Any redesign has to be reachable from a ~118k-line existing codebase. Tell me
  what can be done by swapping a theme and what genuinely needs screens rebuilt,
  and be honest about the difference.

## How to answer

Start by telling me what you think is actually wrong with the current design,
based on what I've described — not a generic list of design principles. Then
propose a direction. Show me colour and type choices concretely, with hex values
and sizes I can act on.

If you need to see a screen before judging it, ask me for a screenshot rather
than guessing.
