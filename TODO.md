# A.V.I.R.A. Phase 1 Outcomes

## Stage 1 successor — premium dashboard and saved-project gallery
- [x] The existing Home route is refined—not replaced—into a mobile-first premium dashboard using Obsidian Black `#0A0A0B`, ivory/off-white text, Platinum Silver accents, and champagne gold only as gradient accents.
- [x] Home keeps the existing cinematic launch transition, exposes one focused create action, and provides direct entry points for photo editing, video editing, and wallpaper creation.
- [x] Home shows recent locally saved projects with title, type, duration, and last-saved state, and deep-links to the existing editor document.
- [x] Home communicates local/offline readiness without blocking creation on network services.
- [x] Projects is refined into a complete saved-project gallery using the existing local-first repository, with empty, loading, and populated states.
- [x] A private GitHub mirror contains the complete source while the Manus remote remains the canonical checkpoint remote.
- [ ] Supabase, Sentry, Vercel, Playwright, Cloudflare/R2, PostHog, and Stripe are integrated only through their available connectors and do not replace local-first editing; Stripe is reserved for premium subscriptions and no ads.

## Mobile shell and brand

- [x] The app opens with the cinematic A.V.I.R.A. launch animation: emblem reveal, metallic Obsidian Black wordmark, Platinum Silver sweep, tagline, and transition to Home.
- [x] A.V.I.R.A. is identified as a product of VECTRA TECHNOLOGIES across the launch identity, Profile brand lockup, and public runtime metadata.
- [x] The official product name is `A.V.I.R.A.` — `Adaptive Visual Intelligence for Refined Artistry`, with the expansion centralized in brand constants and public runtime metadata.
- [x] The app uses the reusable VECTRA SIGNAL parent imprint: geometric vector-triad mark, `A VECTRA TECHNOLOGIES PRODUCT` lockup, compact chrome mark, and reduced-motion rules documented for future apps.
- [x] VECTRA TECHNOLOGIES functions as the parent application home and launcher through the VECTRA route, with A.V.I.R.A. as the active product and an extensible future-app shelf.
- [x] The app uses portrait-first safe-area layout with one-handed touch targets of at least 44 px and a persistent navigation shell.
- [x] The visual system uses Obsidian Black `#0B0F14` for primary icons and controls, Platinum Silver `#C8CDD4` for the micro-imprint, pale studio surfaces, and the Direction B A.V.I.R.A. emblem.
- [x] The launch and icon animations provide reduced-motion fallbacks.

## Navigation and Home

- [x] The app provides Home, Projects, Create, Assets, and Profile destinations.
- [x] Home provides Create, Continue Editing, and Recent project entry points.
- [x] Create provides Photo Edit, Video Edit, Wallpaper, and Blank Canvas entry points.
- [x] Projects lists locally persisted video projects with title, duration, saved date, and deep links back to the exact editor document.
- [x] The A.V.I.R.A. wordmark and micro-mark appear in the Home header and Create entry point.
- [x] Home and Profile expose the VECTRA SIGNAL as an entry point to the parent application launcher.

## Project foundation

- [x] A project can be created with a title, canvas settings, frame rate, and duration.
- [x] The project document follows the normalized timeline schema with tracks, clips, assets, markers, selections, and revisions.
- [x] Local autosave persists the latest document and restores it after navigation or reload.
- [x] Document writes go through a reducer and committed commands increment the revision exactly once.

## Video editor vertical slice

- [x] The video editor shows a preview canvas and a multi-track timeline in portrait mode.
- [x] A seeded sample video project is available so the editor can be evaluated without an upload dependency.
- [x] The user can select a clip, select a track, move the playhead, play, pause, and scrub.
- [x] The user can add, move, and remove a clip using timeline commands.
- [x] The user can trim and split a clip while preserving source ranges and local keyframe timing.
- [x] The user can add one text overlay and edit its text and transform properties.
- [x] The user can add, move, and evaluate keyframes for at least text position and opacity.
- [x] The timeline supports undo and redo for committed editing commands.
- [x] The A.V.I.R.A. branded timeline icon uses the Platinum Silver micro-mark as the playhead edit point.
- [x] The editor has an export-preview state with progress and completion feedback.

## Quality and delivery

- [x] TypeScript diagnostics pass with `pnpm check`.
- [x] Lint passes with `pnpm lint`.
- [x] Focused timeline and keyframe reducer tests pass.
- [x] The managed API and Metro processes run through platform runtime management.
- [x] A phase checkpoint is saved to the canonical Manus-managed repository.

## Later phases

- [x] Photo editor workspace and non-destructive photo adjustments.
- [x] Stage 2 photo editor enhancement preserves the existing `/editor/photo` route and reducer contract while adding a canvas-first Obsidian workspace with safe-area handling, one-handed controls, visible export feedback, Adjust/Filters/Crop tool tabs, tonal controls, colour grading, four editable filter looks, reversible crop presets, rotation, zoom, and local/offline status.
- [x] Stage 2 photo reducer coverage verifies bounded crop zoom, reversible rotation/framing state, filter selection, and combined reset behavior without changing the source adjustment contract.
- [x] Stage 3 adds batch export and queue management to the existing video editor: queue Draft, Social 1080, and Master 4K delivery profiles together; process them sequentially through the existing media job queue; show per-export state and progress; support cancellation, retry of failed work, and clearing finished history; register completed outputs in the local media library; and keep the workflow usable offline.
- [x] Stage 3 keeps native audio transport behind a platform boundary so the Expo web preview can render the video editor and queue controls without attempting to instantiate the native audio player on web.
- [x] Wallpaper studio with device-safe zones, parallax, and live-wallpaper foundations.
- [x] Wallpaper Studio saves its versioned project settings locally, restores them on re-entry, serializes autosaves, and validates corrupted or unsupported stored documents and fails closed on transient storage read errors.
- [x] Wallpaper Studio undo/persistence/cancel flows implemented and simulator-verified (Phase 10).
- [x] Swift data layer twins the TypeScript timeline math, reducer, render-graph compiler, keyframe evaluation, project factory, media jobs, and missing-media integrity in `native/AVIRAStudioCore` (issue #64 slice 2). PR #108 reconciles the PR #105 work onto post-#107 `main`; all Swift unit tests are part of the required CI gate, with final merge pending green PR #108 checks.
- [x] Native playback, proxy generation, and production export in `AVIRAStudioCore` / SwiftUI editor (PR #107 merged; simulator build + runtime UI tests pass; physical-device validation still pending).
- [x] Media Job Queue orchestration with Assets tab integration (import, proxy generation, job persistence) — simulator-verified (Phase 10).
- [x] Native Video Timeline Editor fully wired to `AVIRATimelineReducer` (undo/redo/snap/import/export) — simulator-verified (Phase 10).
- [x] End-to-end video pipeline test (seeded H.264 fixture → timeline → export sheet) — simulator CI verified (Phase 10).
- [x] PhotoKit `.addOnly` permission policy for Photo Library (least-privilege write-only) — implemented in code (Phase 10).
- [x] PrivacyInfo.xcprivacy disk space declaration (`NSPrivacyCollectedDataTypes` includes `diskSpace` for export cache) — implemented in code (Phase 10).
- [x] CI video fixture generation (deterministic 2s 320×240 H.264 via `AVAssetWriter`) and Phase 10 UI test — integrated in `bare-native-build.yml` (Phase 10).
- [ ] Native PhotoKit import and camera capture (physical-device validation pending).
- [ ] Physical-device media playback/export validation (codec compliance, thermal, battery, real PhotoKit prompts).
- [ ] Signed distribution archive and TestFlight internal testing.
- [ ] App Store Connect metadata, final privacy declarations, reviewer notes.
- [x] SF Symbols iconography standard: centralized semantic catalog (`AVIRASymbol`), reusable `AVIRASymbolView`, availability fallbacks, brand mark restored to original vector artwork (no SF Symbol logo), runtime symbol diagnostics + CI tests — Phase 11 (simulator-verified; physical-device rendering pending).
- [x] Professional video effects engine: native Core Image compositor rendering per-clip color grades, effect stacks, keyframes (opacity/scale/rotation/position/volume) and transitions (dissolve, fades, dips, wipes, zoom, blur + easing) in both preview and export, with frame-level render-proof CI test — Phase 12 (simulator CI; physical-device pending).
- [x] Professional photo effects engine: 6 new rendered adjustments (tint, highlights, shadows, vibrance, sharpness, clarity), 8-renderable-effect creative stack, 21-preset/10-category filter library with intensity blending — preview/export parity — Phase 12.
- [ ] RGB curves, tone curves, HSL adjustments, selective color, split toning, LUT import (Phase 13).
- [ ] Wallpaper Studio effects (blur, tonal treatments, lighting), masking/adjustment layers, multi-track compositing UI, transitions editor (Phase 13).
- [ ] AI generation, object removal, generative fill, auto captions, and smart layouts (Phase 13+).
- [ ] Cloud project sync, collaboration, asset catalog, subscriptions, and team workspaces (Phase 13+).
