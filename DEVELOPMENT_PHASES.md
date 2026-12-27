# A.V.I.R.A. Development Phases

## Phase 1 — Product foundation and creative shell

**Status: Delivered**

A.V.I.R.A. has its official product identity, cinematic launch experience, VECTRA TECHNOLOGIES parent-brand system and application launcher, portrait-first navigation shell, local-first project persistence, timeline reducer, undo/redo, keyframes, photo editor foundation, wallpaper studio foundation, media import flows, and initial export settings.

## Phase 2 — Native media playback and delivery

**Status: In progress — native pipeline implemented and under CI verification**

**Outcome:** imported media plays through the timeline transport and projects can be handed to a native production pipeline without bypassing the TypeScript-owned timeline document.

The Swift data layer in `native/AVIRAStudioCore` now twins the TypeScript timeline math, reducer, render-graph compiler, and missing-media integrity so later SwiftUI slices consume the same document contract. AVFoundation playback, proxy generation, and export are implemented in the native media pipeline (see [docs/NATIVE_MEDIA_PIPELINE.md](docs/NATIVE_MEDIA_PIPELINE.md)).

Implemented in the native slice:

1. Native playback engine: timeline-driven AVFoundation composition playback with play/pause, precise seeking, scrubbing, status events, end-of-timeline behavior, interruption handling, and full lifecycle/observer cleanup.
2. Clip activation and source-range mapping validated during composition, with explicit diagnostics for overlaps, invalid ranges, and unsupported features.
3. Native proxy generation with real progress, cancellation, retry, persistent metadata, cache budgeting, and automatic fallback to originals.
4. Immutable, validated native export-request construction (dimensions, frame rate, codec, quality, ranges, destination, storage).
5. Native export through AVAssetExportSession with real progress, cancellation, retry, concurrent-export protection, output validation, and atomic finalization.
6. Editor integration: import, playback transport, timeline strip, clip management, proxies, and export wired into the native SwiftUI editor; project persistence through the existing store.

Remaining before Phase 2 completion:

- Physical-device playback/export validation (CI covers macOS pipeline tests and iOS simulator compile).
- Still images, text clips, transitions, color grades, and keyframes remain explicitly unrendered by the native pipeline (reported, not silent).
- Photos-library (PhotoKit) import and still-image timeline placement.

## Phase 3 — Professional timeline editing

**Status: Planned**

**Outcome:** the editor supports production editing primitives rather than a vertical slice.

Milestones include waveform audio editing, captions, transitions, speed controls, blend modes, adjustment layers, masking, effects, multi-parameter keyframes, motion tracking, and synchronized multi-track playback.

## Phase 4 — Photo and wallpaper production tools

**Status: Planned**

**Outcome:** photo and wallpaper workspaces become release-quality creative tools.

Milestones include crop, perspective, masking, healing, curves, HSL, RAW support, depth maps, true parallax, animated wallpapers, device-specific export, and live-wallpaper packaging.

## Phase 5 — AI-assisted creation

**Status: Planned**

**Outcome:** A.V.I.R.A. can assist with generation, cleanup, layout, captions, tracking, and smart edits while maintaining offline-first behavior where possible.

Milestones include object removal, generative fill, background replacement, image generation, auto-layout, auto-captions, subject detection, beat-aware editing, and offline C++ inference adapters.

## Phase 6 — VECTRA ecosystem services

**Status: Planned**

**Outcome:** VECTRA TECHNOLOGIES becomes a functional application and asset ecosystem beyond the launcher surface.

Milestones include cloud project sync, conflict resolution, cross-device restore, collaboration, team workspaces, asset catalog, application registry, account entitlements, subscriptions, and shared templates.

## Phase 7 — Release hardening

**Status: Planned**

**Outcome:** A.V.I.R.A. is ready for controlled public distribution.

Milestones include real iPhone and iPad device testing, performance and thermal profiling, accessibility, localization, crash reporting, privacy review, signing, store metadata, TestFlight, App Store submission, and production release validation.
