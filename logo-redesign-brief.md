# A.V.I.R.A. Logo Redesign Brief

## Why the current mark is being retired

The previous Direction B eye/aperture emblem is explicitly rejected by the user and is being removed from consideration. It reads too literally as an eye and does not feel sufficiently distinctive for a modern creative operating system. It must not be refined or reused as the final symbol.

## New identity requirements

The replacement mark must:

- Work as a one-color silhouette at small app-icon sizes.
- Feel modern, minimal, and premium rather than ornamental.
- Suggest creation, framing, motion, or transformation without depicting an eye, camera lens, or generic sparkle.
- Support a Platinum Silver micro-imprint without relying on gradients.
- Remain recognizable in a 16–24 px navigation context and a large launch lockup.
- Pair cleanly with the custom A.V.I.R.A. Display wordmark.
- Preserve maximum canvas space and avoid visual noise in the app UI.

## Identity rules that remain locked

- Core creative icons remain modern, compact, and dynamic.
- Primary icon artwork uses Obsidian Black `#0B0F14`.
- Every reusable icon carries a distinct Platinum Silver `#C8CDD4` A.V.I.R.A. logo micro-imprint.
- The full A.V.I.R.A. name remains a metallic-black wordmark.
- The wordmark receives a cinematic launch treatment: emblem resolution, controlled reveal, Platinum Silver light sweep, tagline appearance, and transition into Home.
- The redesigned logo must work as both a full lockup and a small micro-imprint without losing recognition.

## Candidate directions

### Direction C — Modular A/V planes

Three interlocking folded planes create an abstract A/V monogram. The construction should feel architectural and modular, with a strong negative-space silhouette and no literal eye shape.

### Direction D — Kinetic frame

Four offset corner brackets converge around a small negative-space diamond. This direction emphasizes editing, framing, cropping, and motion while staying extremely legible at small sizes.

### Direction E — Continuous prism ribbon

A single ribbon forms an abstract A/V prism with one deliberate break that communicates motion and transformation. This is the most expressive and fluid route.

## Selected production direction — Kinetic Prism

The selected production mark is a three-plane folded prism: three interlocking geometric faces resolve into a compact A/V-inspired volume. It replaces the rejected eye/aperture placeholder and is implemented as vector geometry in `AviraMicroMark`, so it remains crisp at navigation, launch, and icon-imprint sizes.

The Wallpaper, Photo, and Video editors use sector-specific prism constructions through `AviraSectorMark`. Each sector keeps the same three-plane design language while changing the fold geometry and metallic face treatment. A 680 ms perspective reveal animates the sector identity when the editor mounts or the sector changes. The parent VECTRA SIGNAL remains separate and unchanged.

The app-level launch, Home, Profile, and reusable icon imprints inherit the new prism through `AviraMicroMark`. Native launcher/adaptive icon PNGs and splash source artwork still require a separate binary-asset update and are not considered complete in this implementation pass.

## Current replacement concept batch

The first replacement batch is exploring two routes as visual concepts:

- **Monolithic frame monogram:** two interlocking angular planes forming a strong, architectural frame silhouette.
- **Split-plane A/V construction:** three offset planes forming an abstract A/V monogram that communicates layers and compositing.

Generated concepts are references for silhouette and lockup proportion only. The final A.V.I.R.A. wordmark will be typeset with the app's actual display font in production rather than relying on generated lettering.

## Approval rule

The selected Kinetic Prism mark is now implemented in the shared in-app brand component and the three creative editor sectors. Remaining brand rollout targets are:

- `AviraMicroMark`
- launcher and splash assets
- branded motion icons
- timeline playhead imprint
- Home and Profile identity surfaces
- the launch animation emblem

The wordmark and typography system remain reusable across all three routes.
