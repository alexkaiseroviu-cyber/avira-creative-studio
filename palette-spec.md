# A.V.I.R.A. Premium Palette

A.V.I.R.A. uses a restrained seven-color premium material system: three blacks, three whites, and one silver. The palette is semantic rather than decorative so the app can add capability without creating visual noise.

## Premium blacks

| Token | Hex | Role |
|---|---:|---|
| Obsidian Black | `#0B0F14` | Primary icon bodies, primary actions, text, play controls, and the default brand mark. |
| Carbon Fiber Black | `#151A20` | Deep media surfaces, preview shells, immersive editor stages, and elevated dark containers. |
| Graphite Black | `#252B33` | Secondary dark surfaces, dividers on dark stages, inactive media controls, and tonal depth. |

Carbon Fiber Black is a solid color token in the UI system. A future texture treatment may use a restrained carbon weave only in large, static surfaces; it must never be used inside small controls or editing canvases where it could reduce clarity.

## Premium whites

| Token | Hex | Role |
|---|---:|---|
| Porcelain White | `#F6F4EF` | Warm studio canvas and launch background; gives the brand a quiet editorial base. |
| Pearl White | `#FCFCFA` | Cards, sheets, buttons, and primary light surfaces. |
| Arctic White | `#F1F6FA` | Cool utility surfaces, selected states, timeline lanes, and technical metadata areas. |

## Premium silver

| Token | Hex | Role |
|---|---:|---|
| Platinum Silver | `#C8CDD4` | A.V.I.R.A. logo micro-imprint, playhead focal point, metallic sweep, keyframes, and restrained state emphasis. |

## Application rules

Obsidian Black remains the canonical icon-body color and the primary A.V.I.R.A. wordmark color. Carbon Fiber Black and Graphite Black create depth around the creative canvas without competing with content. Porcelain White, Pearl White, and Arctic White separate brand, content, and utility surfaces while keeping the app light and fast to render. Platinum Silver is the only metallic accent and should remain scarce enough to signal interaction, brand identity, or completion.

## Functional color exceptions

The premium neutrals do not override meaning-bearing colors. A specific element may use a functional color when that color materially improves recognition, accessibility, or editing precision:

- Success states may use a restrained green, such as `#16A34A`.
- Warnings and unsaved-risk states may use amber, such as `#D97706`.
- Destructive actions may use a clear red, such as `#DC2626`, never Carbon Fiber or Graphite alone.
- AI creation and generative tools may use the existing violet signal, such as `#7C3AED`.
- Timeline track colors may remain distinct when they communicate media type, waveform identity, or selection.
- Focus, keyboard, and accessibility indicators may use the highest-contrast available token rather than matching the surrounding surface.

Functional colors should be localized to the state or tool that needs them, not spread across the application as decoration.

Do not introduce additional blacks, whites, or metallic silvers without updating this specification and the semantic token map in `components/avira-brand.tsx`.
