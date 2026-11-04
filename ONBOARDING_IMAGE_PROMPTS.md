# NEXUS — Onboarding image prompts

Six full-bleed phone images. Generate each at **1170 × 2532** (iPhone portrait,
9:19.5). Save as WebP at ~80% quality into `assets/images/onboarding/`.

## Rules every image must follow

These are not stylistic preferences — the layout breaks without them.

1. **The bottom 45% must be dark.** White headline and body text sit there. If
   the generator won't do it, we darken it in code with a gradient — but a
   natively dark lower half looks far better than an overlay.
2. **Keep the subject in the upper two-thirds.** Anything important below the
   midpoint gets covered by text and buttons.
3. **No text, no logos, no watermarks** in the image itself.
4. **One consistent look across all six**: cinematic photography, shallow depth
   of field, moody directional light, slight film grain. They are seen back to
   back — a mismatch is obvious.

---

## 1 — Welcome  ·  `onboarding_welcome.webp`

> Cinematic portrait of a determined athlete in a dark gym, shot from the
> chest up, face partly in shadow, single warm rim light from the left edge.
> Deep charcoal and black tones with a faint orange glow. Background heavily
> blurred. The lower half of the frame falls into near-black. Moody, premium,
> editorial fitness photography. Shot on 85mm, f/1.4, high contrast, subtle
> film grain. No text.

## 2 — Personalized plans  ·  `onboarding_plans.webp`

> Cinematic shot of an athlete mid-set on a bench in a dark gym, side lit with
> warm orange light, sweat catching the highlights. Shot from a low angle.
> Background dissolves into darkness. Bottom third almost black. Editorial
> fitness photography, 50mm, f/2, warm shadows, film grain. No text.

## 3 — Exercise library  ·  `onboarding_exercises.webp`

> A wall of dumbbells and barbell plates in a dark gym, racked in neat rows
> receding into shadow. Strong orange key light from the upper left, deep black
> shadows. Shallow depth of field — the nearest weights sharp, the rest
> falling out of focus. No people. Bottom of the frame in darkness. Cinematic
> product photography, 35mm, f/2.8, film grain. No text.

## 4 — Camera form analysis  ·  `onboarding_tracking.webp`

> Abstract dark visualisation of human motion: a glowing wireframe skeleton of
> joints and connecting lines mid-squat, thin luminous orange and white lines
> on a near-black background, faint data traces and grid in the far background.
> Futuristic, clean, high contrast. The lower half is pure black. Digital art,
> cinematic, subtle glow bloom. No text, no numbers, no UI.

## 5 — Nutrition  ·  `onboarding_nutrition.webp`

> Overhead cinematic shot of fresh whole foods on a dark slate surface —
> grilled chicken, brown rice, avocado, broccoli, almonds, eggs — arranged
> loosely with space between them. Warm directional light from the top left,
> deep shadows, rich saturated colour against near-black. The bottom of the
> frame fades to black. Editorial food photography, 50mm, f/4, film grain.
> No text.

## 6 — AI coach  ·  `onboarding_ai.webp`

> Abstract representation of artificial intelligence: a glowing network of
> orange and white nodes and filaments forming a loose human silhouette,
> suspended in deep black space, soft bloom and particles. Futuristic,
> elegant, restrained — not busy. Lower half fades to pure black. Digital art,
> cinematic lighting, high contrast. No text, no faces, no robots.

---

## One decision I need from you

The reference kit uses a woman in a sports bra and boxing gloves. Your app is
Arabic-first and serves gyms in Jordan, where that imagery may not suit every
club — the same screens are seen by players, coaches and gym owners.

Images 3, 4, 5 and 6 above have no people in them at all, which sidesteps this
entirely and keeps the set coherent. Images 1 and 2 do have athletes.

Tell me which you want and I'll rewrite 1 and 2 to match:

- **As written** — athletes shown, faces in shadow, modest framing
- **No people anywhere** — replace with equipment, textures, architecture
- **Men only**, or **both, modestly dressed** — say which and I'll adjust

---

## After you generate them

```bash
mkdir -p assets/images/onboarding
# drop the six files in, named exactly as above
```

`assets/images/` is already declared in pubspec.yaml, but a **subfolder is not
covered** by that entry — I'll add `assets/images/onboarding/` when the files
land.
