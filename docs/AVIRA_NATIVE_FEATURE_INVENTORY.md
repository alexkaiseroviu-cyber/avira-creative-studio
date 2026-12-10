# AVIRA Native Feature and Route Inventory

**Decision:** Fully native Apple-only; Swift and SwiftUI.  
**Tracking:** [Issue #64](https://github.com/alexkaiseroviu-cyber/avira-creative-studio/issues/64)  
**Implementation:** [PR #79](https://github.com/alexkaiseroviu-cyber/avira-creative-studio/pull/79)  
**Inventory baseline:** branch `migration/issue-64-complete-bare-rn`, 2026-12-10.  
**Status:** Initial source-derived inventory; not a claim of native parity.

## Current launch and runtime facts

- The checked-in iOS target is a React Native host. `SceneDelegate.swift` imports React Native app-delegate and linking types and starts the JS module named `AVIRA`.
- `ios/Podfile` resolves and installs React Native pods.
- The Xcode target has a React Native bundle build phase and links CocoaPods.
- `package.json` still declares React Native, Expo SDK packages, Metro, AsyncStorage, and JavaScript/TypeScript app runtime dependencies.
- The iOS AVIRAMediaCore implementation already contains valuable AVFoundation, Core Image, ImageIO, Photos, Keychain, file-storage, proxy, render, export, and composition-player work, but is exposed through a React Native module.
- Existing project storage is AsyncStorage-backed and uses project schema v4. The timeline document contains rational frame timebase, tracks/clips/keyframes, assets, markers, selections, sequences, colour-space and audio settings. Legacy versions are migrated and future versions are surfaced read-only.
- This branch's video editor screen explicitly identifies itself as a placeholder; the full timeline editing experience is not currently delivered by that screen.
- Existing preview/player compilation does not establish actual media decode, synchronized audio/video, export, or device behavior.

## Existing route inventory

Routes are taken from `navigation/app-navigator.tsx`. Every route must receive a native destination before React Native navigation is retired.

| Route | Existing screen | Native destination | Status |
|---|---|---|---|
| `/(tabs)` | Home | SwiftUI StudioHomeView | Not started |
| `/(tabs)/projects` | Projects / local archive | `AVIRANativeProjectsView` | SwiftUI component implemented; not yet wired to native root/navigation |
| `/(tabs)/create` | New project and canvas setup | Native create-project sheet within `AVIRANativeProjectsView` | Creation workflow implemented as a component; dedicated Create tab not yet wired |
| `/(tabs)/assets` | Media library, import and proxy queue | SwiftUI MediaLibraryView | Not started |
| `/(tabs)/profile` | Product profile, settings and VECTRA entry | SwiftUI ProfileView | Not started |
| `/editor/photo` | Photo adjustments, presets, crop and export | SwiftUI PhotoEditorView | Not started |
| `/editor/video` | Current placeholder editor screen | SwiftUI TimelineEditorView | Not started; feature implementation required |
| `/editor/wallpaper` | Device canvas preview and wallpaper export | SwiftUI WallpaperEditorView | Not started |
| `/oauth/callback` | OAuth callback and session persistence | Native URL handling + Swift auth callback coordinator | Not started |
| `/settings/feedback` | Feedback settings | SwiftUI FeedbackSettingsView | Not started |
| `/vectra` | VECTRA product launcher | SwiftUI ProductLauncherView | Not started |
| `/dev/capabilities` | Native capability diagnostics | SwiftUI diagnostics view or debug-only tooling | Not started |
| `/dev/theme-lab` | Theme/design diagnostics | SwiftUI design-system preview tooling | Not started |

The five primary tabs are Home, Projects, Create, Assets, and Profile. Existing adaptive navigation uses a horizontal tab bar on compact layouts and a vertical rail on wider/landscape layouts. Preserve the information architecture and provide native iPad adaptation rather than copying the React Native layout mechanically.

## Feature and service inventory

| Domain | Existing source behavior / contract | Native owner | Migration requirement |
|---|---|---|---|
| Project persistence | AsyncStorage key prefix `avira.project`; schema v1-v4 migrations; recovery and pending keys; future schema read-only; sync outbox | `AVIRAStudioCore` + Application Support file store / SwiftData only if justified | Preserve IDs, schema, timestamps, track/clip data, recovery and forward-compatibility behavior |
| Timeline domain | Video/audio/text clips, source offsets, microsecond timing, rational frame rates, tracks, keyframes, interpolation, colour grade, transitions, markers, selections, sequences | Swift value types and tested timeline engine | Exact timebase conformance; deterministic edits; preserve project JSON |
| Media library | AsyncStorage `avira.media-library`; photo/video/audio assets, metadata, proxies, waveform, status, missing-media relink | SwiftData or versioned Codable repository plus file store | Preserve asset IDs and URI migration; do not lose missing references |
| Media import | Native picker/camera adapters; image, video and audio; durable app-owned copies | PhotosUI, PHPicker/PhotoKit, AVFoundation capture, UTType/documentImporter | Preserve cancellation, permissions, metadata, durability and errors |
| Proxy pipeline | Media job queue, progress, cancellation, profile selection and local proxy paths | Swift concurrency task queue + AVFoundation/ImageIO | Operation-scoped cancellation, bounded memory and durable outputs |
| Photo editing | Exposure, brightness, contrast, saturation, warmth; crop presets, rotation, zoom; presets | Core Image + SwiftUI editor state | Match current units, crop geometry and render output |
| Photo export | Full-resolution render to app-owned file, then Photos save | Core Image / ImageIO / PhotoKit | Atomic writes, permissions, metadata, no false success |
| Wallpaper | iPhone/Android/tablet legacy preview profiles, safe zones, parallax, source image, device-size render | SwiftUI canvas and Core Image | Preserve existing saved docs; remove Android device preset only after migration policy; no unsupported live wallpaper claim |
| Video/audio | Timeline project model, media probing, waveform extraction, composition preview and export bridge | AVFoundation composition and export services | Implement actual editor and multitrack sync; validate real media and interruptions |
| Authentication | OAuth portal/server config, custom URL scheme, state, session token and user profile | AuthenticationServices / ASWebAuthenticationSession, URL routing, Keychain | Preserve exact callback scheme, state validation, cold/warm launch and server contracts |
| Backend | tRPC client, API base URL, auth headers, cookie behavior on web | URLSession + typed Swift client generated/adapted to server contract | Keep only active backend calls; preserve auth semantics |
| App feedback | Feedback provider, sound/haptic feedback | UIKit haptics / Core Haptics / AVAudioPlayer as appropriate | Preserve event semantics and respect system settings |
| Design system | Kinetic-Prism/AVIRA brand, typography, icons, theme tokens, adaptive navigation | SwiftUI design tokens, SF Symbols, custom brand assets | Preserve identity while adopting native control behavior and accessibility |

## Native core foundation and data migration bridge

The native package is `native/AVIRAStudioCore` and is now linked into the iOS Xcode application target through a local Swift Package dependency.

- `AVIRATimelineDocument` and related Codable value types mirror the existing v4 project domain.
- Decoder defaults normalize older project records, reads the legacy top-level track list or v4 sequence-wrapped tracks, and keeps a future-schema project read-only.
- Rational frame timebases include integer and NTSC rates.
- `AVIRAProjectFileStore` is an actor-backed, atomic Application Support file store with path-safe IDs.
- Swift Package tests cover legacy decode, v4 sequence shape, future-schema preservation, rational frame boundaries, and durable store behavior.
- A macOS Swift package workflow builds and tests this core independently of the current React Native host.

This is a native domain/persistence foundation only. It is not yet wired into the app's launch path or existing AsyncStorage data. A tested import/migration bridge must be implemented before changing the active repository.

## First native SwiftUI surface

`ios/AVIRA/AVIRANativeProjectsView.swift` is now included in the iOS Xcode target.

Implemented behavior:
- Native SwiftUI project library backed by `AVIRAProjectFileStore`.
- Async loading, pull-to-refresh, empty state, project count, canvas dimensions, track count, and saved-date display.
- Native create-project sheet with portrait, landscape, and square canvas presets plus 24/30/60 fps selection.
- New projects are saved as schema-v4 documents with initial video/audio tracks and 48 kHz stereo settings.
- Future-schema projects are visibly read-only but can still be opened by the supplied navigation callback; destructive deletion is disabled for those records.
- Project deletion also removes that project's pending native sync-outbox entries.

This view is compiled as a reusable native screen but is not yet connected to the application launch/navigation root. The root remains React Native until all existing routes and creative workflows have native equivalents. The screen has not yet been verified in an iOS simulator/device preview.

## Migration order

1. Native core and project-format compatibility (in progress).
2. Native project import and repository migration, including recovery/outbox behavior.
3. Native application shell, URL routing, session restoration, and dependency boundaries.
4. Native media library, file storage, PhotosUI import, proxy/probe/waveform services.
5. Core Image photo editor and wallpaper editor.
6. AVFoundation timeline player/editor, multitrack composition, and export.
7. Remaining settings, feedback, product launcher, and diagnostics routes.
8. Remove React Native/Expo/Metro and Android infrastructure after the replacement matrix is fully verified.
9. App Store readiness audit and release validation.

## Verification rules

- No destructive deletion before the corresponding native feature is implemented and tested.
- Do not treat a source-level implementation or simulator compile as runtime media verification.
- Do not mark a route complete until the actual native workflow is implemented, persisted, and tested.
- Preserve current project data and provide a tested migration/rollback strategy.
- Keep issue #64 open and PR #79 draft until the complete native app and release gates are verified.
