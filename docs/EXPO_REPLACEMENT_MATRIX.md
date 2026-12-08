# Expo Removal — Dependency and Route Migration Matrix

This document is the implementation checklist for issue #64. It is intentionally explicit about the difference between an identified replacement strategy and a completed migration.

## App entry and build system

| Current Expo dependency / integration | Bare React Native replacement | Status |
|---|---|---|
| `expo-router/entry` | React Native `AppRegistry` entry point and a real navigation container | Not started |
| `expo-router` | React Navigation stack + bottom tabs, with route and deep-link parity | Not started |
| `expo/metro-config` | `@react-native/metro-config` with NativeWind integration retained | Not started |
| `babel-preset-expo` | `@react-native/babel-preset` with NativeWind and Reanimated/Worklets plugins verified | Not started |
| `expo/tsconfig.base` | React Native TypeScript base configuration | Not started |
| `expo lint` / `eslint-config-expo` | ESLint flat config for React Native + TypeScript | Not started |
| Expo app config / config plugins | Native iOS Info.plist, AndroidManifest, Gradle, and Xcode build settings | Not started |
| Expo autolinking / `expo-module.config.json` | React Native autolinking via package metadata and native package registration | Not started |
| EAS Build / EAS Update | Standard Xcode/Gradle builds and a separately selected non-Expo release/update strategy | CI workflows removed on migration branch |

## Expo runtime APIs

| Current package | Usage / capability to preserve | Replacement direction | Status |
|---|---|---|---|
| `expo-asset` | Bundled image/font asset resolution | React Native static assets and Metro asset registry | Not started |
| `expo-audio` | Audio capture/playback and media editing support | Native audio module or maintained RN audio package; preserve permission and background behavior | Not started |
| `expo-constants` | Public app/runtime configuration | Small typed app-config module backed by native build constants and safe public environment values | Not started |
| `expo-document-picker` | User-selected local media/document imports | Native document picker with content-URI handling on Android and security-scoped URLs on iOS | Not started |
| `expo-file-system` | Durable app-owned storage, copy/move/delete, cache and document directories | Native filesystem package or focused AVIRA storage bridge; preserve atomic writes and durable paths | Not started |
| `expo-font` | AVIRA custom typefaces | Bundle/link fonts in native projects; remove runtime font-loading dependency after both platforms are configured | Not started |
| `expo-haptics` | Tactile feedback on tabs and controls | Native haptics API or RN haptics package; preserve platform-specific feedback semantics | Not started |
| `expo-image` | Image rendering and caching | React Native Image or a maintained native image component after feature parity review | Not started |
| `expo-image-picker` | Photo/video library selection and camera access | Native image-picker package with equivalent permission and asset metadata handling | Not started |
| `expo-keep-awake` | Prevent display sleep during long editing/export tasks | Native keep-awake module/package | Not started |
| `expo-linking` | Deep links and OAuth callback parsing | React Native `Linking` plus explicit URL parsing and route integration | Not started |
| `expo-notifications` | Notification permissions and delivery | Native notification integration; decide local/remote behavior and APNs/FCM requirements before implementation | Not started |
| `expo-secure-store` | Secure token/credential storage | Keychain/Android Keystore-backed RN package or native bridge | Not started |
| `expo-splash-screen` | Native launch screen | Checked-in LaunchScreen storyboard / Android splash theme | Not started |
| `expo-status-bar` | Status bar appearance | React Native `StatusBar` | Partially migrated in this branch |
| `expo-symbols` | Platform symbols | Existing icon system / SF Symbols-compatible native mapping after usage audit | Not started |
| `expo-system-ui` | System appearance and navigation-bar styling | React Native Appearance plus explicit native system-bar configuration | Not started |
| `expo-video` | Video playback, PiP, background playback | Native video player package or AVIRA-owned native view; preserve playback, PiP and background capabilities | Not started |
| `expo-web-browser` | OAuth/browser handoff | React Native Linking or native in-app browser package, selected to preserve OAuth redirect behavior | Not started |
| `expo-dev-client` | Development launcher | Standard React Native debug builds | Not started |
| `expo-updates` | OTA update delivery | Remove Expo OTA; choose native store delivery or a separately approved RN-compatible update service | Not started |
| `@expo/metro-runtime` | Expo web/Metro runtime | Remove after the web and native entry architecture is separated | Not started |
| `@expo/vector-icons` | Ionicons and other icon glyphs | Adopt a non-Expo icon package or bundle the exact required icon fonts/glyph mappings | Not started |
| `@expo/ngrok` | Expo tunnel support | Remove; use a standard local/network development path | Not started |

## AVIRAMediaCore native bridge parity

The existing JS surface expects the following bridge methods and events. The native rewrite must retain these names or update every caller and test in one atomic migration.

| API | Contract |
|---|---|
| `getCapabilities` | Synchronous capability flags |
| `renderPreview` | Async preview-frame render |
| `prepareProxy` | Async proxy generation |
| `cancelProxy` | Cancel a proxy operation by operation ID |
| `exportProject` | Async single-source project export |
| `exportComposition` | Async composition export |
| `cancelExport` | Cancel an export operation by operation ID |
| `probeMedia` | Async media metadata probe |
| `extractWaveformPeaks` | Async waveform peak extraction |
| `buildComposition` | Async composition validation/build |
| `compositionPlayerLoad` | Load a compiled timeline into the native player |
| `compositionPlayerSetPlaying` | Start/pause native composition playback |
| `compositionPlayerSeek` | Seek native composition playback |
| `renderPhoto` | Async native photo render |
| `saveToPhotoLibrary` | Async export/save to the photo library |
| `onProxyProgress` | Progress event keyed by operation ID |
| `onExportProgress` | Progress event keyed by operation ID |
| `onPlaybackStatus` | Player view status event |

**Known platform gap:** the current iOS implementation contains the composition player view; the existing TypeScript comments state Android does not yet provide that player. Migration must preserve honest capability reporting rather than claiming parity that does not exist.

**Critical constraint:** preserve the complete Swift/Kotlin processing implementation and port only the bridge/registration layer where possible. Do not replace the current native source files with stubs.

## Existing route inventory

| Route | Role |
|---|---|
| `app/(tabs)/index.tsx` | Home |
| `app/(tabs)/projects.tsx` | Projects |
| `app/(tabs)/create.tsx` | Create |
| `app/(tabs)/assets.tsx` | Assets |
| `app/(tabs)/profile.tsx` | Profile |
| `app/editor/photo.tsx` | Photo editor |
| `app/editor/video.tsx` | Video editor |
| `app/editor/wallpaper.tsx` | Wallpaper editor |
| `app/oauth/callback.tsx` | OAuth callback |
| `app/settings/feedback.tsx` | Feedback settings |
| `app/vectra.tsx` | VECTRA ecosystem route |
| `app/dev/capabilities.tsx` | Native capability diagnostics |
| `app/dev/theme-lab.tsx` | Theme diagnostics |

The current route code uses router push/replace/back operations and local search parameters. The bare navigation layer must preserve editor parameters, OAuth callback parameters, back behavior, and the five-tab layout, including its responsive vertical navigation behavior.

## Changes completed in this branch

- Removed the EAS Build, EAS Update, and Expo-prebuild native-build workflows.
- Replaced the root layout's `expo-status-bar` component with React Native's built-in `StatusBar` (`barStyle="light-content"`).
- Kept the package dependency temporarily; it must not be removed until lockfile regeneration is available and the migration is validated.

## Validation status

This branch has not yet completed a bare React Native build. The app still contains Expo imports, Expo configuration, and Expo-based native module registration. This matrix is a migration contract, not a claim that Expo has already been fully removed.
