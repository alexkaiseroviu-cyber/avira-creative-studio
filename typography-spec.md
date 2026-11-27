# A.V.I.R.A. Typography System

## Direction

A.V.I.R.A. will use a bespoke modern type system designed specifically for a creative editing workspace. The goal is not to introduce five unrelated typefaces. It is to create one coherent visual language with five controlled voices that share proportions, terminals, spacing logic, and rendering behavior.

The system should feel precise, cinematic, contemporary, and quiet. It must remain highly legible at compact mobile sizes and preserve canvas space rather than making the interface feel typographically busy.

## Font roles

### 1. A.V.I.R.A. Display

The signature wordmark and major launch statements. High-contrast geometric grotesk with custom A, V, R, and period forms. Tight optical spacing, strong silhouette, and a metallic treatment in launch contexts.

Use for:

- Launch wordmark
- Major campaign headlines
- Branded title cards

### 2. Studio Sans

The primary UI and UX family. Neutral geometric sans with open counters, compact widths, high x-height, and carefully tuned numerals. This is the workhorse face for navigation, labels, buttons, settings, and editor controls.

Use for:

- Navigation
- Tool labels
- Buttons
- Settings
- Timeline labels
- Body copy

### 3. Studio Sans Condensed

A space-efficient companion cut for dense creative workspaces. It should preserve the same letter construction as Studio Sans while reducing horizontal footprint.

Use for:

- Timeline track names
- Metadata
- Export status
- Compact inspector labels
- Asset category chips

### 4. Studio Mono

A technical mono face with tabular numerals and clear punctuation. It provides a precise engineering layer without making the product feel developer-oriented.

Use for:

- Timecode
- Frame counts
- Dimensions
- Coordinates
- Revision numbers
- Render progress

### 5. Studio Editorial Italic

A restrained italic accent cut for creative prompts, AI suggestions, captions, and occasional editorial emphasis. It should be used sparingly so the product remains minimal.

Use for:

- AI prompt suggestions
- Empty-state encouragement
- Creative notes
- Occasional campaign copy

## Initial weight set

Keep the first release compact:

- Light / 300: only for large display or quiet metadata
- Regular / 400: body and supporting text
- Medium / 500: controls and secondary emphasis
- Semibold / 600: navigation and section headings
- Bold / 700: primary actions and major headlines
- Black / 800: launch identity and hero display only

Avoid shipping every possible weight. Use variable-font interpolation where the platform supports it, with static fallback cuts for native compatibility.

## Mobile sizing scale

The initial scale is designed for portrait editing workflows:

| Token | Size | Primary use |
|---|---:|---|
| `display-xl` | 42–48 | Home hero or campaign statement |
| `display-lg` | 32–38 | Screen title and launch wordmark companion |
| `heading-md` | 19–22 | Section titles and editor panels |
| `body-lg` | 15–16 | Explanatory copy |
| `body-md` | 13–14 | Standard UI copy |
| `label-md` | 11–12 | Navigation and tool labels |
| `label-sm` | 9–10 | Timeline metadata and compact status |
| `mono-md` | 12–14 | Timecode and measurements |

All sizes must be validated against Dynamic Type / accessibility scaling before final release. The canvas and primary controls must remain understandable at larger text sizes.

## Spacing rules

- Use optical tracking, not uniform tracking, for the wordmark.
- Keep UI labels compact but never below the platform's readable minimum.
- Use uppercase only for eyebrows, statuses, metadata, and branded lockups.
- Use sentence case for primary actions and user-facing instructions.
- Use tabular numerals in all time, frame, and measurement displays.
- Prefer two-line wrapping over shrinking below readable sizes.

## Implementation path

1. Finalize glyph construction and distinctive A.V.I.R.A. forms.
2. Generate a specimen sheet covering Latin, punctuation, numerals, symbols, and common creative terminology.
3. Produce variable or static font files in WOFF2 for web preview and TTF/OTF-compatible native assets.
4. Place native font assets under `assets/fonts/`.
5. Register fonts through `expo-font` and expose semantic typography tokens through a single `constants/typography.ts` module.
6. Replace ad-hoc `fontSize`, `fontWeight`, `letterSpacing`, and color combinations with semantic text roles.
7. Test at normal, large, and accessibility text sizes on Home, Create, Editor, Assets, and Profile.

## Performance rules

- Load only the font cuts needed for the current product phase.
- Preload the primary UI family before the Home shell becomes interactive.
- Keep display and editorial cuts lazy-loaded for screens that use them.
- Avoid more than two font-family changes in a single viewport.
- Use native text rendering for UI; reserve SVG text for the branded launch lockup.
- Verify that custom fonts do not increase launch time enough to harm perceived performance.

## Current bridge

The app now registers `AVIRAStudioSansPrototype-Regular.ttf` through `expo-font` and routes the semantic UI roles through the `AVIRAStudioSansPrototype` family name. This asset is an explicitly labeled open-source scaffold for layout and rendering validation, not the final bespoke typeface.

The first hand-authored display asset is also registered as `AVIRADisplayPrototype-Regular.ttf`. It contains custom vector outlines for the A.V.I.R.A. signature characters and is used by the cinematic metallic wordmark. It is intentionally a focused display prototype rather than a full UI alphabet.

The next type-design phase is to replace the scaffold with the custom Studio Sans glyph construction, beginning with the A.V.I.R.A. signature forms, numerals, punctuation, and the compact UI widths required by the editor.
