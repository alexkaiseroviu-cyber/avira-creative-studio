# AVIRA Native Apple Migration Ledger

**Architecture decision:** [Fully Native Apple-Only](./AVIRA_APPLE_NATIVE_ARCHITECTURE.md)  
**Tracking issue:** [#64 — Native Apple replatform](https://github.com/alexkaiseroviu-cyber/avira-creative-studio/issues/64)  
**Active integration:** [PR #79](https://github.com/alexkaiseroviu-cyber/avira-creative-studio/pull/79)  
**Status:** Accepted direction; implementation migration not complete. The current Phase 3 delivery is limited to the AVFoundation composition-player/native-media integration in the existing React Native app; it does not retire Android or begin a SwiftUI app-shell migration.

> This document supersedes the previous bare React Native / dual-platform migration matrix. Historical Android and React Native work remains part of the migration source until its responsibilities are replaced and verified. It is not a statement that the app is already native Apple-only.

## Verified repository baseline

- package.json still declares React Native, React, Expo SDK packages, Metro tooling, and the local avira-media-core package.
- ios/Podfile still integrates React Native pods.
- modules/avira-media-core/ios/AVIRAMediaCoreModule.swift is a React Native bridge module, not yet a standalone Swift application service.
- modules/avira-media-core/ios/AVIRACompositionPlayerView.swift contains the AVFoundation composition-player implementation and is a valuable implementation source for the native media engine.
- modules/avira-media-core/android/ still contains Android/React Native implementation files. They remain compatibility code for this phase; this work does not retire Android or claim multitrack parity.
- docs/AVFOUNDATION_COMPOSITION_PLAYER.md documents the composition-player milestone and known verification limitations.
- The SwiftUI application shell, native application state architecture, and direct Swift service layer have not yet been established by this migration.
- Native simulator/device playback and full end-to-end creative workflows must be verified; compile-only evidence is insufficient.

## Migration inventory

| Existing surface | Native Apple destination | Required disposition |
|---|---|---|
| React Native app entry and root layout | SwiftUI @main application and scene lifecycle | Replace after native shell and launch tests exist |
| React Native navigation / AppNavigator | SwiftUI NavigationStack, tabs, and deep-link routing | Map every route and callback before replacing |
| React Native screen components | SwiftUI feature screens and reusable components | Port in vertical slices; preserve behavior |
| TypeScript state and query orchestration | Swift concurrency, Observation, focused model/service layers | Port behavior and contracts; remove runtime dependency |
| avira-media-core React Native bridge | Direct Swift service APIs and native SwiftUI adapters | Replace bridge after callers are migrated |
| AVFoundation composition-player view | AVFoundation composition engine plus eventual native surface | Existing React Native `/editor/video` route now mounts the iOS player; multitrack structure, lifecycle wiring, and compile/test checks are documented, but runtime playback remains unverified |
| Existing photo-rendering implementation | Core Image pipeline; Metal for measured custom/GPU workloads | Reuse validated algorithms; add correctness/performance tests |
| Native iOS Keychain logic | Keychain service with typed Swift API | Preserve, isolate, test |
| Native iOS media picker and storage | PhotosUI, PhotoKit, Uniform Type Identifiers, FileManager | Preserve and migrate callers |
| Expo modules and Expo config | Native Apple frameworks and explicit Xcode configuration | Remove only after all call sites have replacements |
| React Native / Metro / JS toolchain | Xcode, Swift Package Manager where appropriate, Swift-native tests and CI | Retire after no shipped runtime/build dependency remains |
| Android app, Gradle, Media3, Android bridge | No disposition in this Phase 3 scope | Preserve existing files/configuration; no multitrack parity is claimed; defer retirement until a separate authorized decision |
| Android CI and Google Play metadata | None | Remove after iOS-only CI/release workflows are authoritative |
| Shared server/API integration | Native Swift networking and existing backend contracts | Preserve only active services |
| Existing project formats and media records | Versioned, documented native-compatible project model | Preserve compatibility; migration tests required |

## Required implementation phases

### 0. Baseline and feature inventory
- [ ] Confirm current PR head, repository tree, and CI state.
- [ ] Inventory all routes, screens, editor tools, creative workflows, project data, services, backend calls, permissions, media operations, and tests.
- [ ] Record each item as preserve, port, replace, retire, or investigate.
- [ ] Identify project-file and persisted-data compatibility requirements.
- [ ] Identify current native iOS code that can be reused without carrying the React Native bridge forward.

### 1. Native SwiftUI foundation
- [ ] Add a native SwiftUI application entry point and scene lifecycle.
- [ ] Establish native navigation, app state, dependency boundaries, persistence, logging, and error handling.
- [ ] Preserve bundle identifier, URL scheme, app identity, Kinetic-Prism design, and server configuration.
- [ ] Establish iOS simulator build, unit-test, and UI-test workflows.
- [ ] Verify launch, deep links, session restoration, and app lifecycle.

### 2. Native platform services
- [ ] Keychain and credential management.
- [ ] Photos/PhotoKit access and media import.
- [ ] Document import/export and durable media storage.
- [ ] Sharing, haptics, permissions, background tasks, and interruption handling.
- [ ] Native networking and server integration.
- [ ] Compatibility adapters and migration tests for existing projects.

### 3. Creative engines
- [ ] AVFoundation media ingestion, playback, multitrack composition, audio mixing, precise timeline seeking, and export.
- [ ] Progress, cancellation, resource cleanup, lifecycle interruption, and large-file behavior.
- [ ] Core Image image-processing and filter graph pipeline.
- [ ] Metal effects/rendering only where justified by performance or feature requirements.
- [ ] Photo export, metadata, color management, and Photos-library save.
- [ ] Unit, integration, performance, and runtime tests for each engine.

### 4. SwiftUI product surfaces
- [ ] Port every route and user workflow in testable vertical slices.
- [ ] Preserve editor capabilities and project compatibility.
- [ ] Implement iPhone and iPad adaptive layouts.
- [ ] Apply accessibility, Dynamic Type, keyboard, pointer, and Apple Pencil support where relevant.
- [ ] Verify feature parity against the inventory; no feature is considered migrated because a placeholder screen exists.

### 5. Retire cross-platform infrastructure
- [ ] Confirm no active product path imports React Native or JavaScript modules.
- [ ] Remove Android app/build/runtime/native modules and Media3 implementation.
- [ ] Remove Android CI jobs and Google Play release configuration.
- [ ] Remove Expo/EAS/Metro/React Native packages, configuration, scripts, and workflows from active paths.
- [ ] Remove the JS lockfile/toolchain only after all required scripts and tooling are replaced.
- [ ] Preserve active backend services, platform-neutral data formats, and reusable algorithms.
- [ ] Verify clean Xcode build and tests after each removal batch.

### 6. Release readiness
- [ ] Pass Swift lint/format, unit, integration, UI, security, privacy, accessibility, and performance checks.
- [ ] Pass iOS simulator builds on the same commit as the tests.
- [ ] Validate physical-device behavior when hardware is available.
- [ ] Verify project-data migration and backward compatibility.
- [ ] Complete independent Apple App Store readiness audit: current SDK/API targets, compatibility, functionality, accessibility, privacy, security, signing, release build, testing, metadata, screenshots/assets, support links, and submission requirements.
- [ ] Merge only when required checks pass, implementation is verified, and no material blockers or outstanding required reviews remain.

## Cleanup rule

No bulk deletion of Android or React Native files before their responsibilities have been inventoried and replaced. Do not delete shared backend services, project formats, media assets, or reusable algorithms simply because the app is Apple-only. No merge while the native app shell, required feature migrations, data compatibility, or verification gates remain incomplete.

## Preview rule

Provide a current preview after each implementation milestone when the environment supports it. A web preview, source inspection, or successful compile is not a substitute for a current iOS simulator/device preview or runtime media validation. State explicitly when those environments are unavailable.
