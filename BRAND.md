# Chalk Brand Guide

> A free workout tracker for your first set or your thousandth. Quick to log, no account, and your history stays yours.

Chalk is a tool people hold between sets. The brand is flat and clean: few shapes, few colors, and plenty of space. Outside the logo, the app should look like it came with the phone.

## The mark

A block of gym chalk seen from its corner has six sides. The mark flattens that outline into a hexagon and opens it on the right to make a C. The block itself sits in the center.

| File | Use |
|---|---|
| `Brand/mark-on-cobalt.svg` | White ring, lilac block. The main version, on cobalt |
| `Brand/mark-on-white.svg` | Cobalt ring, violet block. On white and light photos |
| `Brand/mark-on-night.svg` | Periwinkle ring, lilac block. On Night and black |
| `Brand/mark-one-color.svg` | One flat color, for stamps, engraving and single-color print |

In the app, use `ChalkMark` (`Chalk/Shared/ChalkMark.swift`). It is the cobalt version, so always put it on `Brand.cobalt`.

- Keep a clear space around the mark as wide as its ring.
- Do not show it smaller than 16 points.
- Do not rotate it, round its corners, close the opening, or add shadows, gradients or textures.
- Use it where Chalk introduces itself: the app icon, the first launch, the About screen. It is not decoration for ordinary screens.

## The wordmark

"Chalk" in Familjen Grotesk Bold, stored as outlines so the font is not needed.

| File | Use |
|---|---|
| `Brand/wordmark-large.svg` | Tight letters, for headlines and posters |
| `Brand/wordmark-small.svg` | Looser letters, when the name is under about 40 points tall |

In the app, use `Image(.wordmark)`, which is the small version. It takes the text color. Next to the mark, make the wordmark about half the mark's height and center both.

## The lockup

The mark and the wordmark together, already spaced: `Brand/lockup-on-cobalt.svg`, `lockup-on-white.svg` and `lockup-on-night.svg`. Use one of these rather than placing the two by hand.

## App icon

| Appearance | Background | Ring | Block |
|---|---|---|---|
| Light | Cobalt | White | Lilac |
| Dark | Night | Periwinkle | Lilac |
| Tinted | Added by the system | White | Gray |
| Apple Watch | Cobalt, smaller mark for the round crop | White | Lilac |

People can pick another icon under Settings > App Icon. Cobalt is the default and the only one used in marketing.

| Icon | Background | Ring | Block | In dark mode |
|---|---|---|---|---|
| Pink | `#E0408A` | White | `#FFDCEA` | Pink ring on dark plum |
| Purple | `#5B2FD0` | White | Lilac | Light purple ring on dark purple |
| White | White | Cobalt | Violet | White ring on near-black |
| Night | Night | Periwinkle | Lilac | The same |

Do not edit the PNG files by hand. Change `Brand/make-artwork.swift` and run it from the repository root:

```sh
swift Brand/make-artwork.swift
```

`ChalkMark` draws the same shapes in code. If the geometry changes, change both.

## Color

| Name | Hex | Use |
|---|---|---|
| Cobalt | `#1B3BD1` | The brand color. Accent color in light mode |
| Lilac | `#C9B5FF` | The block in the mark, and highlights on cobalt |
| Violet | `#8B5CF6` | The block on white, and secondary shapes in marketing. Not for text |
| Night | `#170F42` | Dark backgrounds, and the wordmark on white |
| White | `#FFFFFF` | Chalk |

Cobalt is too dark to read on black, so dark mode uses lighter blues:

| Name | Hex | Use |
|---|---|---|
| Accent, dark | `#5F78FF` | `AccentColor` in dark mode, and always on the watch, which is always black |
| Widget, dark | `#8C9EFF` | `Chalk` in the widgets and Live Activity |
| Periwinkle | `#6F86FF` | The ring in the dark icon, and one of the covers for routines |
| Pale lilac | `#DDD4FF` | Small text on cobalt and Night, where lilac itself is too strong |

### Rules

- In the app, use the accent color (`.tint`) for buttons, links and progress, and never write a brand hex value. The fixed colors come from `Brand`, and are for the logo, workout covers, the rest screen and the finished workout.
- A routine's cover is cobalt, lilac, Night or periwinkle, by its place in the list (`CoverStyle`). The color only helps people find it again. The name is always beside it.
- Big areas of color mean something is next or something is done: the next workout, the rest, the finished workout. Lists, forms and settings stay on the system's backgrounds.
- A completed set is shown in the accent color with a checkmark. Color never carries the meaning alone.
- Switches use the accent color too, not the system's green. `RootView` sets this for the whole app.
- Red is only for deleting and for errors, apart from the small symbol tiles in Settings and the plates in plate drawings.
- Plate colors are the exception to using the accent color, because lifters know plates by them. The number is always on the plate, and the colors appear only in plate drawings.
- No green lead color, cream, tally marks, slashes or bowls. They would make Chalk look like another app.

## Type

- **Familjen Grotesk Bold** (`Brand/Fonts`, SIL Open Font License) for the wordmark, headlines and share images, outside the app. Letters slightly tight (-4.5% at large sizes, -2% at small ones).
- **San Francisco** for everything in the app, with the system text styles so Dynamic Type works.
- Use `.monospacedDigit()` where numbers change or line up.

## Store and repository pictures

`swift Brand/make-store-images.swift` draws the App Store screenshots, the README pictures, GitHub's social preview and the lockups from the captures in `Brand/Screens`. Do not edit the results by hand. `AppStore/README.md` explains how to take new captures.

- One flat background from the palette, one short headline, one device. No shadows or gradients.
- A headline says what the person can do, in at most two lines.

## Voice

Chalk talks to someone on their first day and someone on their thousandth, in the same words.

- Say what happened, then what is next. "Set 3 done. Rest 2:00."
- Use everyday words. If a gym term is needed, explain it the first time.
- Do not talk down to people who know their lifts, and do not cheer at every tap. A new record earns a sentence.
- Never shame anyone for a missed day.
- Be plain about data. "Your workouts are stored on this device."

| Write | Not |
|---|---|
| New bench press record: 82.5 kg. | You crushed it, beast! |
| 3 workouts this week. | Only 3 workouts. Don't quit now! |
| Finish your first workout and it will show up here. | No data. |

## Sound

When rest is over, Chalk plays one of two short sounds, chosen under Settings > Rest Sound:

- **Chime**, the default.
- **Knock**, two soft, low knocks on wood. `swift Brand/make-sound.swift` makes the file.

## Motion

The mark draws itself once, on the first launch: the ring is drawn in one stroke, then the block appears. With Reduce Motion on, it is simply there. The logo never moves again. Elsewhere in the app, motion is short and only shows what changed: see `docs/design/motion-and-polish.md`.
