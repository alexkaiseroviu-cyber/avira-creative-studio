# A.V.I.R.A. Development Phases

**Product target:** native Apple creative studio for iPhone and iPad. Swift, SwiftUI, AVFoundation, Core Image, Metal where justified, PhotoKit, and system document APIs. Android is retired; React Native/Expo are temporary migration dependencies only and must not remain in the shipped app.

## Phase 1 — Product foundation and creative shell

**Status: Foundation delivered; native replacement still being integrated**

Product identity, VECTRA TECHNOLOGIES brand surface, Kinetic-Prism design, project persistence, timeline/document foundations, import flows, undo/redo, keyframes, and initial editor/export foundations exist across legacy and native implementations. The native SwiftUI shell is currently in an open migration PR and is not yet the default shipped entry point on main.

## Phase 2 — Native media playback and delivery

**Status: In progress; native implementation under review in PR #83**

**Outcome:** native Swift workflows handle media import, timeline playback, composition, proxying, and export without requiring a TypeScript/JavaScript runtime for core media behavior.

Acceptance milestones:
1. Native SwiftUI app shell becomes the default app launch path.
2. Media import supports Photos and Files, metadata, security-scoped access, relinking, and clear failure states.
3. Native AVFoundation playback handles multitrack video/audio, clip activation, source-range mapping, seeking, lifecycle changes, and interruptions.
4. Proxy generation supports progress, cancellation, retry, cache validation, and graceful fallback.
5. Export requests are validated and immutable; AVFoundation export supports progress, cancellation, finalization, error recovery, and structured results.
6. Existing project documents remain compatible and persistence/undo behavior is regression-tested.
7. Offline use, large assets, memory pressure, backgrounding, and cancellation are validated on simulator/device where possible.

## Phase 3 — Complete native application migration

**Status: In progress / not accepted**

**Outcome:** the native Apple application replaces the legacy React Native/Expo shell and all required JavaScript runtime paths.

Milestones:
1. Inventory every route, screen, user workflow, feature, service, model, permission, and native bridge.
2. Implement native SwiftUI replacements for all active product workflows, including photo and wallpaper editors.
3. Replace JavaScript/TypeScript runtime-dependent core services with native Swift or platform-neutral validated components.
4. Preserve app identity, bundle identifier, URL scheme, backend integrations, local-first workflows, project compatibility, and design identity.
5. Remove Expo, React Native, Metro, EAS, Android-only code/configuration, and unused JS dependencies only after replacement coverage and regression checks pass.
6. Make native launch the sole production entry path; no hidden opt-in switch or legacy runtime fallback in the shipped app.
7. Close migration issue #64 only after all acceptance criteria and release checks are evidenced.

## Phase 4 — Professional timeline editing

**Status: Planned**

**Outcome:** a robust native multitrack editor with precise editing primitives.

Milestones include clip trim/split/move/ripple operations, track management, waveform audio editing, captions, transitions, speed controls, blend modes, adjustment layers, masking, effects, multi-parameter keyframes, motion tracking, synchronized playback, undo/redo coverage, and performance testing on long projects.

## Phase 5 — Photo and wallpaper production tools

**Status: Planned**

**Outcome:** release-quality native photo and wallpaper workspaces.

Milestones include crop, perspective, masking, healing, curves, HSL, RAW support assessment, depth maps, true parallax, animated wallpapers, device-specific export, and wallpaper packaging with save/share validation.

## Phase 6 — AI-assisted creation

**Status: Planned**

**Outcome:** creation assistance integrated into the native app with clear online/offline capability boundaries.

Milestones include object removal, generative fill, background replacement, image generation, auto-layout, auto-captions, subject detection, beat-aware editing, and offline C++ inference adapters where practical.

## Phase 7 — VECTRA ecosystem services

**Status: Planned**

**Outcome:** functional services beyond the current brand/launcher surface.

Milestones include cloud project sync, conflict resolution, cross-device restore, collaboration, team workspaces, asset catalog, application registry, account entitlements, subscriptions, and shared templates. Preserve useful offline operation.

## Phase 8 — Release hardening and App Store readiness

**Status: Planned**

**Outcome:** verified, signed, installable native Apple release candidate.

Milestones include real iPhone/iPad testing, performance and thermal profiling, accessibility, localization, crash diagnostics, privacy/security review, signing, release configuration, App Store metadata/assets/support links, TestFlight distribution, and submission readiness verification.

## Migration safety and evidence rules

- Issue #64 is the single source of truth for the native Apple migration.
- PRs #81 and #83 remain unmerged until their combined changes are integrated, current required checks pass, conflicts are resolved, and actual native workflows are verified.
- A simulator compile alone is not functional acceptance.
- Never report a feature, preview, device test, signed IPA, TestFlight build, or App Store readiness as complete without current evidence.
- Do not delete legacy implementations before call-site inventory, replacement coverage, and data compatibility checks.
- Update phase status only from verified repository, CI, and runtime evidence.
