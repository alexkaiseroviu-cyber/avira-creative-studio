# A.V.I.R.A. Creative Studio — Phase 1 Plan

Parent company: **VECTRA TECHNOLOGIES**. A.V.I.R.A. remains the product name; VECTRA TECHNOLOGIES is the parent identity used across this app and future products.

The reusable parent-brand system is documented in `/home/ubuntu/avira/vectra-signal-system.md`: a geometric vector-triad imprint, `A VECTRA TECHNOLOGIES PRODUCT` lockup, shared placement rules, and reduced-motion behavior.

## Product decision

Build a portrait-first managed Expo mobile app in TypeScript with React Native, Expo Router, NativeWind, Reanimated, React Native Gesture Handler, and the fixed Expo starter's server/database foundation. The first vertical slice is the branded app shell plus a functional video-editing workspace backed by a shared non-destructive timeline document model.

## Phase 1 scope

The delivered first phase will include the A.V.I.R.A. cinematic launch-to-home experience, Obsidian Black interface, Platinum Silver micro-imprint language, branded motion icons, Home/Create/Projects/Assets/Profile navigation, project creation, a video-editor workspace, a multi-track timeline model, playback/scrubbing simulation, clip selection, trim/split command primitives, one text layer, keyframe add/move/evaluate primitives, undo/redo, local autosave, and an export-preview state.

Media decoding, native camera capture, production FFmpeg export, AI generation, cloud collaboration, subscriptions, and advanced color/motion tools are intentionally staged after this vertical slice. The first phase must establish the data contracts and interaction behavior that those later systems consume.

## Design

### Design movement

Probability 0.06: Quiet luxury creative OS — editorial whitespace, dense black typography, cinematic reveal, and precise tool surfaces.

Probability 0.04: Kinetic lens laboratory — high-contrast black surfaces, aperture motifs, and energetic motion trails.

Probability 0.03: Soft futurist studio — pale canvas, obsidian controls, cool metallic accents, and restrained AI signals.

**Chosen direction:** Quiet luxury creative OS with kinetic lens details.

### Core principles

1. Canvas first: creative content stays visible while controls arrive as bottom sheets or compact toolbars.
2. One-handed clarity: primary actions stay in the lower half and use 44–48 px targets.
3. Functional motion: animations explain framing, timing, generation, progress, and completion.
4. Premium restraint: three premium blacks—Obsidian Black `#0B0F14`, Carbon Fiber Black `#151A20`, and Graphite Black `#252B33`—balanced by Porcelain White `#F6F4EF`, Pearl White `#FCFCFA`, Arctic White `#F1F6FA`, and one Platinum Silver `#C8CDD4`.
5. Modern minimalism: keep the default surface quiet, reduce chrome, and reveal advanced controls only when the user enters the relevant tool or expands a focused panel.
6. Capability density without workspace loss: prioritize canvas pixels, use compact contextual rails and sheets, and avoid permanent tool palettes or decorative UI that competes with the work.
7. Performance by default: prefer native-backed media operations, immutable timeline snapshots, memoized rendering, virtualized asset lists, lightweight previews, and deliberate animation budgets.
8. Typographic ownership: develop a coherent A.V.I.R.A. type family with distinct display, UI, condensed, mono, and editorial roles instead of relying on arbitrary font substitutions.
9. Offline parity: the core creative workflow must remain responsive and functionally equivalent without a network connection. Network availability may improve sync, discovery, and cloud services, but must not gate local editing.

### Layout paradigm

Use a canvas-first mobile shell with a compact safe-area header, generous visual workspace, horizontally scrollable tool rail, bottom-sheet properties, and a persistent low-profile navigation bar. Avoid desktop-style side panels in portrait mode. Advanced capabilities should be progressive: show the most common action first, group specialist controls by task, and preserve a fast path back to the canvas.

### Signature elements

- A replacement A.V.I.R.A. symbol direction that is abstract and explicitly avoids eye/aperture imagery.
- Metallic-black cinematic wordmark reveal with silver light sweep.
- Platinum Silver micro-mark integrated into crop focus, timeline playhead, AI image frame, and future tool-specific focal points.

### Interaction and animation

The launch animation is approximately 3.7 seconds: emblem draw, wordmark resolve, metallic sweep, tagline reveal, then scale/fade into Home. Editor icons use distinct gestures: crop corners converge, timeline playhead sweeps, AI sparkles orbit. All motion has reduced-motion fallbacks.

### Typography and voice

Use the bespoke A.V.I.R.A. typography system described in `/home/ubuntu/avira/typography-spec.md`: A.V.I.R.A. Display, Studio Sans, Studio Sans Condensed, Studio Mono, and Studio Editorial Italic. Until the font files are generated, use the starter system stack behind semantic role tokens so layout geometry remains stable. Voice is confident, specific, and creatively encouraging. Example lines: “Make your next frame unforgettable.” and “Create beyond the frame.”

### Brand essence

A.V.I.R.A. is a professional creative studio for people who turn photos, videos, wallpapers, and ideas into finished visual work. Personality: cinematic, precise, inventive.

## Implementation approach

The editor is driven by a reducer that is the only writer to the durable timeline document. Playback, gestures, and rendering consume immutable snapshots. Gestures maintain transient preview state and commit one serializable command on completion. The timeline specification in `/home/ubuntu/avira-video-timeline-spec.md` is the source of truth for entity names, state transitions, keyframes, and invariants. Performance-sensitive surfaces should keep stable component boundaries, avoid unnecessary whole-screen re-renders, and use proxy media until production export.

### Offline and performance architecture

- Treat local project documents, imported media references, generated previews, fonts, icons, and core templates as locally cacheable resources.
- Keep editing commands, timeline playback, trimming, keyframes, captions, and export preparation available without authentication or network access.
- Use an explicit local-first repository adapter with versioned migrations, atomic writes, recovery snapshots, and an outbox for later sync.
- Never block the canvas on network requests; show cached state immediately and reconcile in the background.
- Use native media decoding, thumbnail/proxy generation, background task queues, and bounded memory caches for heavy assets.
- Prefer deterministic local fallbacks for AI, cloud assets, and unavailable services so the UI remains responsive and explains what is deferred.
- Measure cold launch, warm launch, first interactive frame, timeline scrub latency, preview frame consistency, memory pressure, battery impact, and offline recovery on representative devices.
- Keep online/offline visual states quiet and non-disruptive; connectivity should not alter the core editing layout.

The first implementation will use seeded sample projects and a simulated preview transport so the interaction model can be validated in Expo Web and Expo Go before adding native media modules. The data types will be structured to accept real assets, proxies, waveforms, and render jobs without a schema rewrite.

## Project structure

```text
app/
  (tabs)/              Home, Projects, Create, Assets, Profile routes
  editor/video.tsx     Video editor vertical slice
  create/index.tsx     Creation entry points
components/
  avira-brand.tsx      Logo, micro-mark, launch and branded icon motion
  editor/               Canvas, timeline, tracks, clips, tool rail
  ui/                   Shared controls and surfaces
features/
  timeline/             Types, reducer, commands, keyframe evaluator
  projects/             Seed data and persistence adapter
  launch/               Launch animation state
constants/              Palette and design tokens
assets/images/          Native launcher and splash assets
```

## Build workflow

Use the managed mobile starter. Before the first implementation checkpoint, keep Metro and API under platform runtime management, run `pnpm db:push`, configure TypeScript diagnostics through the starter, and use `pnpm check`, `pnpm lint`, and focused tests. Save the finished phase to the canonical Manus-managed Git remote; native release builds remain a later Dashboard action.

## Stage 1 successor — premium dashboard and project gallery

Continue from the delivered A.V.I.R.A. foundation; do not initialize a new app or replace the existing Expo project. The first new stage refines the existing Home and Projects routes into a premium, mobile-first dashboard with a dark `#0A0A0B` base, ivory text, Platinum Silver controls, and champagne gold used only as a gradient accent. The existing local-first project repository remains authoritative for offline editing and saved-project discovery.

The requested external services are staged around the app rather than allowed to gate local creation: GitHub mirrors the complete source to a private repository while the Manus remote remains the checkpoint remote; Supabase will own authenticated cloud project metadata and private media storage after an approved project is selected; Sentry will receive native/runtime error monitoring; Vercel will be used for any web/API deployment and build logs; Playwright will validate the browser preview; Cloudflare R2, PostHog, and Stripe remain optional integrations until their connectors and required credentials are available. Stripe is reserved for premium subscriptions and never for advertising.

Stage 1 acceptance: Home exposes a focused create action, recent saved projects, a local/offline workspace status, and clear routes into photo, video, and wallpaper creation; Projects exposes the complete locally saved gallery with duration and last-saved metadata; both screens preserve safe-area behavior, one-handed targets, reduced-motion compatibility, and deep links into the existing editors.

## Stage 2 — photo editor interface enhancement

### Preserve-mode decision record

Mode: **Redesign · Preserve** — evolve the existing `/editor/photo` route without replacing its reducer-driven editing foundation.

Preserve: the existing photo document identity, non-destructive adjustment model, route/deep-link contract, safe-area shell, branded A.V.I.R.A. mark, VECTRA TECHNOLOGIES imprint, and local-first editing promise.

Improve: canvas-first hierarchy, portrait header behavior, export visibility, tool discoverability, tonal and colour-grade grouping, filter selection feedback, crop framing controls, and accessibility labels for one-handed actions.

Remove: the previous pale editor surface and flat control hierarchy that made the creative canvas and tool context feel secondary.

Protected contracts: `/editor/photo`, `PhotoAdjustmentKey`, `PhotoPreset`, adjustment bounds of `-100..100`, reducer revision increments, and existing export boundaries remain intact. Crop state is additive and reversible; it does not replace source media.

Design Read + dials: mobile photo-editing workspace; quiet-luxury creative OS with kinetic lens details; preserve mode; visual variance 3/10; motion intensity 2/10; information density 7/10; asset dependence 2/10; brand fidelity 10/10. The 10 cm portrait viewing distance prioritizes a large preview, compact segmented tool rail, and progressive panels below the canvas.

Highest-risk change: introducing crop state while preserving the existing photo reducer semantics. The implementation keeps crop as a separate additive object, bounds zoom, normalizes rotation, and resets crop/filter/adjustments together.

Rollback / fallback: the Stage 2 checkpoint is isolated to `app/editor/photo.tsx`, `features/photo/model.ts`, `tests/photo.test.ts`, and project notes; reverting that checkpoint restores the Stage 1-compatible photo screen without changing the rest of the app.

### Stage 2 acceptance

The existing photo editor now provides a dark, portrait-first workspace with a visible preview, Adjust/Filters/Crop tabs, exposure/brightness/contrast/saturation/warmth controls, four non-destructive looks, reversible framing presets, rotation, bounded zoom, local export-ready feedback, safe-area behavior, and VECTRA brand continuity. The photo model remains offline-first and reducer-driven.

## Stage 3 — batch export and queue management

Stage 3 extends the existing video export path rather than creating a second media pipeline. The current `buildExportRequest`, native-engine capability check, `MediaJobQueue`, and completed-output registration remain the source of truth.

The new `features/media/batch-export.ts` reducer owns a lightweight immutable queue view: each item records its project, delivery preset, explicit settings snapshot, linked media-job ID, state, progress, output URI, error code, and creation time. The video editor queues Draft, Social 1080, and Master 4K as one sequential batch, links each row to the underlying media job, updates progress from queue snapshots, registers completed outputs in the local media library, and exposes cancel, retry, and clear-finished actions. A failed item can be retried without rebuilding the rest of the batch.

The queue is intentionally local-first and offline-capable. Native production export is used when the existing capability contract allows it; otherwise the existing deterministic local fallback continues to report progress. Native audio playback remains behind a `Platform.OS !== "web"` boundary so the web preview can validate the editor and queue surface without instantiating Expo's native audio player.

### Stage 3 acceptance

The video editor exposes delivery profiles, a Queue all profiles action, a queue drawer with per-item progress and state, cancellation for queued/running work, retry for failed work, finished-history cleanup, and local asset registration for completed outputs. The batch reducer has focused tests for enqueueing, job linking/progress, summary counts, retry reset, and history cleanup.
