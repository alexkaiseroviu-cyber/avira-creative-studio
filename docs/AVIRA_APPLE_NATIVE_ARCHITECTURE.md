# AVIRA Architecture Decision: Fully Native Apple-Only

**Status:** Accepted  
**Decision date:** 2026-12-10  
**Tracking issue:** [#64](https://github.com/alexkaiseroviu-cyber/avira-creative-studio/issues/64)  
**Active integration:** [PR #79](https://github.com/alexkaiseroviu-cyber/avira-creative-studio/pull/79)

## Decision

AVIRA is a fully native Apple-only creative application. The long-term shipped application will use Swift and SwiftUI, with direct integration into Apple frameworks. Android and React Native are no longer product targets.

## Target stack

| Concern | Target |
|---|---|
| Application language | Swift |
| UI, navigation, accessibility | SwiftUI |
| Video/audio playback, composition, capture, export | AVFoundation |
| Image processing and filters | Core Image |
| GPU rendering and advanced effects | Metal |
| Photo library | Photos / PhotoKit |
| Drawing and stylus | PencilKit / Apple Pencil |
| Documents and file workflows | FileDocument, Uniform Type Identifiers, FileManager |
| Secure credentials | Keychain |
| Background work | BackgroundTasks and task-specific native APIs |
| Distribution | Apple App Store |

iPhone and iPad are the primary targets. Apple Silicon Mac support is evaluated separately and must not delay iPhone/iPad delivery.

## Migration principles

1. Preserve the existing product, user workflows, visual identity, project formats, backend contracts, bundle identifiers, and URL scheme.
2. Inventory before deletion. Build a screen/route/service/data/native-module map and identify every dependency and call site.
3. Migrate in vertical slices. Each slice must include native UI, native state/data flow, implementation, tests, and a verified build before moving on.
4. Keep core product behavior out of a JavaScript runtime. Shared data formats and proven algorithms may be ported or retained as language-neutral specifications, but the shipped app must not require React Native, Metro, Expo, or JavaScript to run.
5. Use AVFoundation as the authoritative media pipeline. The composition engine must support multitrack video/audio, timeline offsets, source in-points, duration, synchronization, precise seeking, playback status, lifecycle interruptions, cancellation, and export.
6. Use Core Image and Metal deliberately: Core Image for standard image operations and filter graphs; Metal for custom, performance-sensitive rendering. Avoid duplicating processing paths without a measured need.
7. Preserve offline workflows and durable project/media storage.
8. Retire Android, React Native, Expo, Metro, and JavaScript build infrastructure only after their product responsibilities have native replacements and regression coverage.
9. Keep server-side services that AVIRA still uses. Apple-only client scope does not imply deleting backend integrations.
10. Do not merge until all required checks pass, native functionality is verified, and material blockers/reviews are resolved.

## Migration sequence

### Phase 0 — Baseline and inventory
- Confirm current PR #79 head and CI state.
- Inventory every route, screen, feature, data model, project format, server call, permission, native module, and test.
- Classify each item as preserve, port, replace, retire, or investigate.
- Establish a native iOS build/test workflow that does not depend on Expo or React Native.
- Record compatibility and data migration requirements.

### Phase 1 — Native app foundation
- Establish the SwiftUI app entry point, app lifecycle, navigation, dependency boundaries, state ownership, persistence, logging, and error handling.
- Preserve bundle ID, URL scheme, app identity, and backend configuration.
- Add unit/UI test targets and simulator build CI.
- Keep the current app intact as a reference until the native shell is proven.

### Phase 2 — Native platform services
- Implement Keychain, document import/export, Photos access, file storage, sharing, haptics, permissions, deep links, and background lifecycle using Apple APIs.
- Add compatibility adapters for existing project data and server contracts.

### Phase 3 — Creative engines
- Port the validated image-editing and rendering pipeline to Core Image/Metal.
- Build AVFoundation media import, playback, multitrack composition, timeline synchronization, seeking, audio mixing, export, progress, and cancellation.
- Validate large files, memory pressure, interruptions, orientation, and background/foreground transitions.

### Phase 4 — Native product surfaces
- Rebuild screens and navigation in SwiftUI in vertical slices.
- Preserve the existing Kinetic-Prism design language while applying native Apple interaction patterns.
- Deliver iPhone and iPad adaptive layouts, accessibility, dynamic type, keyboard, pointer, and Pencil support where applicable.
- Keep a feature-by-feature parity matrix and regression suite.

### Phase 5 — Retire cross-platform infrastructure
- Remove React Native, Android, Expo, Metro, JavaScript dependencies, obsolete bridge code, Gradle projects, Android workflows, and Play Store configuration only after the relevant native replacements pass tests.
- Keep backend services and platform-neutral formats that remain in use.
- Regenerate lockfiles/build configuration as applicable and verify the repository contains no active legacy build paths.

### Phase 6 — Verification and release
- Run unit, integration, UI, performance, security, privacy, accessibility, and simulator/device tests.
- Verify migration of existing project data.
- Complete the independent Apple App Store readiness audit and submission package.
- Merge only after required checks pass and no material blockers remain.

## Explicit non-goals
- No Android or Google Play release.
- No React Native as the shipped app shell.
- No Expo, EAS, Metro, or JavaScript runtime dependency in the final app.
- No duplicate repository or parallel replacement application.
- No destructive cleanup before replacement verification.
- No claim of physical-device validation when only simulator/build evidence exists.

## Verification rule

A successful compile is necessary but insufficient. Media correctness, persistence, permissions, lifecycle behavior, data compatibility, and user workflows require dedicated tests and runtime evidence. When a simulator/device preview is unavailable, report that limitation instead of presenting a stale or mocked preview as current.
