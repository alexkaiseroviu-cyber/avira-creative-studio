# Native Apple Migration Inventory

Per Issue #64 rule 3: every current screen, route, user workflow, service, data model, native module, and test, inventoried before any React Native screen is replaced with a SwiftUI equivalent. This document is the replacement baseline; a SwiftUI slice must map one-to-one against it and call out any deliberate behavior change.

## Application shell and navigation

- Entry: `index.js` registers the React Native root; `app/_layout.tsx` provides providers (theme, feedback, navigation).
- `navigation/app-navigator.tsx` is a custom stack navigator with a tab bar (horizontal on narrow, vertical sidebar at width >= 760 or landscape >= 620) and hardware back handling.
- Routing: `lib/navigation/router.tsx` exposes `push`, `replace`, `back`, `useFocusEffect`, deep-link entry, and per-route params (projectId, assetUri, assetKind, assetName).
- Route table (13 screens): 5 tabs + 8 stack screens, below.

## Screens and user workflows

### Tabs
| Route | Screen | Workflow | Key services |
| --- | --- | --- | --- |
| `/(tabs)` | Home | Launch intro, recent projects, tool shortcuts (photo/video/wallpaper), profile and Vectra entry | `features/projects/local-repository` |
| `/(tabs)/projects` | Projects | Paged local project archive, empty state, open project in video editor | `features/projects/local-repository` |
| `/(tabs)/create` | Create | Creation chooser (Video Edit, Photo Edit, Wallpaper, Blank Canvas); video project form (title, canvas, frame rate, duration) persists and opens editor | `features/timeline/project-factory`, `local-repository` |
| `/(tabs)/assets` | Assets | On-device media import (photo/video/audio), proxy generation via job queue, paged local media library, open asset in editor | `features/media/assets`, `job-queue`, `engine`, `native-import`, `paths` |
| `/(tabs)/profile` | Profile | Application home launcher, feedback settings entry, studio identity, Vectra stamp | navigation only |

### Stack screens
| Route | Screen | Workflow | Key services |
| --- | --- | --- | --- |
| `/editor/photo` | Photo editor | Import photo, non-destructive adjustments (light, colour, looks, crop/framing), full-resolution render to file, save to photo library | `features/photo/model`, `render`, `native-picker`, `photo-library`, `paths` |
| `/editor/video` | Video editor | Multitrack timeline editing, native composition playback (AVIRACompositionPlayerView), import, export with support gate | `features/timeline/*`, `features/media/*`, `components/composition-player-view` |
| `/editor/wallpaper` | Wallpaper editor | Import image, device choice (iPhone/tablet), safe zones, parallax, export at panel pixel size, save to photo library | `features/wallpaper/*`, `photo-library` |
| `/oauth/callback` | OAuth callback | Session token capture (params, callback URL, initial URL), user info storage, redirect home | `lib/_core/api`, `lib/_core/auth`, Linking |
| `/settings/feedback` | Feedback settings | Haptics preference toggle, honest capability copy | `components/avira-feedback` |
| `/vectra` | Vectra launcher | Parent-company application home, open AVIRA product card | brand components only |
| `/dev/capabilities` | Capability harness | Dev-only probes for native module, decoding, proxy; honest unsupported reporting | `features/media/capabilities`, `engine` |
| `/dev/theme-lab` | Theme lab | Dev-only palette viewer, scheme toggle, press feedback | `constants/theme`, `lib/theme-provider` |

## Services and data models (shared, must survive the migration)

- Timeline/project: `features/timeline/model.ts` (TimelineDocument, clips, keyframes, canvas settings), `compiler.ts` (RenderGraph, CompositionSpec, requiredFeatures), `project-factory.ts`, `drag.ts`, `import-placement.ts`, `sample.ts`.
- Media: 19 modules under `features/media/` covering assets library, job queue and persistence, import routing, proxies, export and completion, support matrix, capabilities, probe, relink, storage, paths, photo library.
- Photo: `features/photo/model.ts`, `render.ts` (native `renderPhoto` request builder).
- Wallpaper: model, reducer, repository (parse/serialize with validation), composition, render.
- Projects: `local-repository.ts` (save/list/load with revisioning), `migrations.ts`, `native-migration.ios.ts` (device-side project data migration).
- Platform contracts: `ExportPlatform`/`NativeExportPlatform` = `"ios" | "web"`; `NativeMediaEngine` interface; `NativeMediaCapabilities`; error envelope domain `AVIRAMediaCore`.
- Data compatibility requirement: existing locally saved projects and media library documents must remain readable or gain a tested migration path.

## Native modules and packages (preserve and extend)

- `modules/avira-media-core/ios/`: `AVIRAMediaCoreBridge.m` (RCT_EXTERN registration), `AVIRAMediaCoreModule.swift` (capabilities, proxy, export, photo render, photo library save, probe, waveform, composition build/export), `AVIRACompositionPlayerView.swift` + manager (multitrack playback, lifecycle observers, status events), plus the podspec.
- `native/avira-media-core/`: platform-neutral C++ media core (shared algorithms; keep).
- `native/AVIRAStudioCore/`: Swift package with sources and tests (keep; this is the Swift-side home for migrated logic).
- `ios/AVIRA.xcodeproj`: bare React Native host app; bundle identifier, URL scheme, signing, assets. The SwiftUI app will live in this project; the RN shell is removed only after rule 8 verification.

## Design system to preserve (Kinetic-Prism)

- `components/avira-brand.tsx` (AVIRA_COLORS, gradients, marks, wordmark), `components/vectra-brand.tsx`, `components/avira-icons.tsx` (motion icons), `components/screen-container.tsx`, `components/avira-feedback.tsx` (haptics).
- Tokens: `constants/brand.ts`, `theme.config.js`, `constants/theme.ts` (light/dark schemes), `constants/typography.ts` (AVIRA_TYPE scale), `constants/font-catalog.ts`, `lib/_core/theme.ts` (Fonts: SF System, Georgia serif, Menlo mono).
- Color schemes: light and dark with runtime palette derivation (`buildRuntimePalette`).

## Tests (regression baseline)

- `tests/`: bridge contract (iOS), native media adapters, export, professional video (composition matrix), wallpaper model/composition/repository, plus feature-local tests (`features/wallpaper/composition.test.ts`) and others under `tests/`.
- Swift: `native/AVIRAStudioCore/Tests/AVIRAStudioCoreTests`.
- CI: Quality Gate (TypeScript, lint, tests, dependency security, CodeQL), bare-native-build (iOS simulator compile), apple-native-core (Swift package).

## Replacement plan (vertical slices)

1. App shell: SwiftUI `App` entry, tab root (5 tabs), stack navigation, deep links, theme, haptics. Screens: Home, Projects, Profile, Vectra launcher (static screens first).
2. Data layer in Swift: project local repository, timeline/project models, migrations, reusing `AVIRAStudioCore` and C++ core.
3. Create + video editor read path: project form, timeline rendering against the compiled spec, composition playback via the existing AVIRACompositionPlayerView (or its SwiftUI re-hosting).
4. Assets: PhotoKit import, proxy pipeline via AVIRAMediaCore, media library persistence.
5. Export path: export support matrix port, AVFoundation export, progress and cancellation.
6. Photo and wallpaper editors: Core Image render pipeline, PhotoKit save.
7. OAuth callback via ASWebAuthenticationSession; feedback settings.
8. Only then (rule 8): remove Expo/EAS/React Native/Metro dependencies and the RN shell, keeping Quality Gate green.

Each slice ships with Swift tests and CI verification; no slice removes the RN shell by itself.
