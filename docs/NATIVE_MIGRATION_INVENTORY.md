# Native Apple Migration Inventory

Per Issue #64 rule 3: every current screen, route, user workflow, service, data model, native module, and test, inventoried before React Native screens are replaced with SwiftUI equivalents. A SwiftUI slice must map one-to-one against this list and call out any deliberate behavior change.

Android application code is retired (PR #81). Shared TypeScript contracts remain the source of truth for formats until each contract has a tested Swift twin.

## Application shell and navigation

- Entry: `index.js` registers the React Native root; `app/_layout.tsx` provides providers (theme, feedback, navigation). `SceneDelegate.swift` still boots React Native by default.
- `navigation/app-navigator.tsx` is a custom stack navigator with a tab bar (horizontal on narrow, vertical sidebar at width >= 760 or landscape >= 620) and hardware back handling.
- Routing: `lib/navigation/router.tsx` exposes `push`, `replace`, `back`, `useFocusEffect`, deep-link entry, and per-route params (projectId, assetUri, assetKind, assetName).
- Route table (13 screens): 5 tabs + 8 stack screens, below.
- Native SwiftUI shell (Home / Projects / Create / Assets / Profile) exists as an opt-in path in PR #83 and is not yet the shipped entry point.

## Screens and user workflows

### Tabs

| Route | Screen | Workflow | Key services |
| --- | --- | --- | --- |
| `/(tabs)` | Home | Launch intro, recent projects, tool shortcuts (photo/video/wallpaper), profile and Vectra entry | `features/projects/local-repository` |
| `/(tabs)/projects` | Projects | Paged local project archive, empty state, open project in video editor | `features/projects/local-repository` |
| `/(tabs)/create` | Create | Creation chooser (Video Edit, Photo Edit, Wallpaper, Blank Canvas); video project form persists and opens editor | `features/timeline/project-factory`, `local-repository` |
| `/(tabs)/assets` | Assets | On-device media import (photo/video/audio), proxy generation via job queue, paged local media library, open asset in editor | `features/media/assets`, `job-queue`, `engine`, `native-import`, `paths` |
| `/(tabs)/profile` | Profile | Application home launcher, feedback settings entry, studio identity, Vectra stamp | navigation only |

### Stack screens

| Route | Screen | Workflow | Key services |
| --- | --- | --- | --- |
| `/editor/photo` | Photo editor | Import photo, non-destructive adjustments, full-resolution render, save to photo library | `features/photo/model`, `render`, `native-picker`, `photo-library`, `paths` |
| `/editor/video` | Video editor | Multitrack timeline editing, native composition playback, import, export with support gate | `features/timeline/*`, `features/media/*`, `components/composition-player-view` |
| `/editor/wallpaper` | Wallpaper editor | Import image, device choice (iPhone/tablet), safe zones, parallax, export at panel pixel size, save to photo library | `features/wallpaper/*`, `photo-library` |
| `/oauth/callback` | OAuth callback | Session token capture, user info storage, redirect home | `lib/_core/api`, `lib/_core/auth`, Linking |
| `/settings/feedback` | Feedback settings | Haptics preference toggle, honest capability copy | `components/avira-feedback` |
| `/vectra` | Vectra launcher | Parent-company application home, open AVIRA product card | brand components only |
| `/dev/capabilities` | Capability harness | Dev-only probes for native module, decoding, proxy; honest unsupported reporting | `features/media/capabilities`, `engine` |
| `/dev/theme-lab` | Theme lab | Dev-only palette viewer, scheme toggle, press feedback | `constants/theme`, `lib/theme-provider` |

## Services and data models

- Timeline/project: `features/timeline/model.ts` (TimelineDocument, clips, keyframes, canvas settings), `compiler.ts` (RenderGraph, CompositionSpec, requiredFeatures), `project-factory.ts`, `drag.ts`, `import-placement.ts`, `sample.ts`.
- Swift twins in `native/AVIRAStudioCore`: schema v4 codec and file store, rational timebase, keyframe evaluation, timeline reducer, render-graph compiler, project factory, sample intro project, and missing-media integrity.
- Media: 19 modules under `features/media/` covering assets library, job queue and persistence, import routing, proxies, export and completion, support matrix, capabilities, probe, relink, storage, paths, photo library.
- Photo: `features/photo/model.ts`, `render.ts` (native `renderPhoto` request builder).
- Wallpaper: model, reducer, repository, composition, render.
- Projects: `local-repository.ts` (save/list/load with revisioning), `migrations.ts`, `native-migration.ios.ts`.
- Platform contracts: `ExportPlatform`/`NativeExportPlatform` = `"ios" | "web"`; `NativeMediaEngine` interface; `NativeMediaCapabilities`; error envelope domain `AVIRAMediaCore`.
- Data compatibility requirement: existing locally saved projects and media library documents must remain readable or gain a tested migration path.

## Native modules and packages

- `modules/avira-media-core/ios/`: RCT bridge, AVFoundation composition player, picker, photo render, export, probe, waveform.
- `native/avira-media-core/`: platform-neutral C++ media core (rational timing and Bézier easing; keep).
- `native/AVIRAStudioCore/`: Swift package with sources and tests (the Swift-side home for migrated logic).
- `ios/AVIRA.xcodeproj`: bare React Native host app; bundle identifier, URL scheme, signing, assets. The SwiftUI app will live in this project; the RN shell is removed only after rule 8 verification.

## Design system to preserve (Kinetic-Prism)

- `components/avira-brand.tsx`, `components/vectra-brand.tsx`, `components/avira-icons.tsx`, `components/screen-container.tsx`, `components/avira-feedback.tsx`.
- Tokens: `constants/brand.ts`, `theme.config.js`, `constants/theme.ts`, `constants/typography.ts`, `constants/font-catalog.ts`, `lib/_core/theme.ts`.
- Color schemes: light and dark with runtime palette derivation (`buildRuntimePalette`).

## Tests (regression baseline)

- `tests/`: bridge contract (iOS), native media adapters, export, professional video, wallpaper, plus feature-local tests.
- Swift: `native/AVIRAStudioCore/Tests/AVIRAStudioCoreTests` (codec, media store, timebase/keyframe conformance, reducer, render graph, integrity).
- CI: Quality Gate (TypeScript, lint, tests, dependency security, CodeQL), bare-native-build (iOS simulator compile), apple-native-core (Swift package).

## Replacement plan (vertical slices)

1. App shell: SwiftUI `App` entry, tab root (5 tabs), stack navigation, deep links, theme, haptics. **Implemented in PR #83 (opt-in launch argument); integrated on this branch, not yet merged to main.**
2. Data layer in Swift: project local repository, timeline/project models, migrations, reducer, render-graph compiler, reusing `AVIRAStudioCore` and C++ core. **PR #105; integrated on this branch.**
3. Create + video editor read path: project form, timeline rendering against the compiled spec, composition playback via AVIRACompositionPlayerView (or SwiftUI re-hosting). **Implemented in PR #83 (native SwiftUI editor + AVFoundation playback); integrated here.**
4. Assets: PhotoKit import, proxy pipeline, media library persistence. **Proxy pipeline and file-store import implemented in PR #83; PhotoKit import remains.**
5. Export path: export support matrix port, AVFoundation export, progress and cancellation. **Implemented in PR #83; device validation remains.**
6. Photo and wallpaper editors: Core Image render pipeline, PhotoKit save. Draft work exists in PR #95.
7. OAuth callback via ASWebAuthenticationSession; feedback settings. Draft work exists in PR #96.
8. Only then (rule 8): remove Expo/EAS/React Native/Metro dependencies and the RN shell, keeping Quality Gate green.

Each slice ships with Swift tests and CI verification; no slice removes the RN shell by itself.
