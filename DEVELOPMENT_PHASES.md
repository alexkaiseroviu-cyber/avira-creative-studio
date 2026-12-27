# A.V.I.R.A. Development Phases

## Phase 1 — Product foundation and creative shell

**Status: Delivered**

A.V.I.R.A. has its official product identity, cinematic launch experience, VECTRA TECHNOLOGIES parent-brand system and application launcher, portrait-first navigation shell, local-first project persistence, timeline reducer, undo/redo, keyframes, photo editor foundation, wallpaper studio foundation, media import flows, and initial export settings.

## Phase 2 — Native media playback and delivery

**Status: In progress**

**Outcome:** imported media plays through the timeline transport and projects can be handed to a native production pipeline without bypassing the TypeScript-owned timeline document.

The Swift data layer in `native/AVIRAStudioCore` now twins the TypeScript timeline math, reducer, render-graph compiler, and missing-media integrity so later SwiftUI slices consume the same document contract. AVFoundation playback and export remain later slices.

Milestones:

1. Synchronize imported video and audio playback with editor play/pause state.
2. Add accurate clip activation and source-range mapping during playback.
3. Add native proxy generation with progress, cancellation, and recoverable errors.
4. Complete immutable native export-request construction.
5. Implement the native iOS encoder handoff and structured result handling.
6. Validate offline playback, large local assets, cancellation, and low-memory behavior.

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

Milestones include real iOS device testing, performance and thermal profiling, accessibility, localization, crash reporting, privacy review, signing, store metadata, TestFlight, and production release validation.
