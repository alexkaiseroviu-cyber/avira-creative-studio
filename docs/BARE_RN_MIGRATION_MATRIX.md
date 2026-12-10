# Bare React Native Migration Matrix

**Tracking issue:** [#64 — Native replatform: remove Expo and migrate AVIRA to bare React Native](https://github.com/alexkaiseroviu-cyber/avira-creative-studio/issues/64)  
**Baseline:** `main` at merge commit `1d9ff6ddedc43011d9d269f9ddfdd2e224477b3f` (PR #66)  
**Status:** In progress. This document is an implementation ledger, not a completion claim.

## Verified baseline

- Bare React Native entry point and checked-in native projects exist.
- AVIRAMediaCore has React Native module registration on iOS and Android.
- Android debug APK compile passed in Bare Native Builds run #59.
- Quality Gate run #338 passed.
- iOS simulator compile in Bare Native Builds run #59 was still running at the time this baseline was recorded.
- The AVFoundation iOS composition-player implementation and its current Android parity gaps are tracked in [AVFOUNDATION_COMPOSITION_PLAYER.md](./AVFOUNDATION_COMPOSITION_PLAYER.md); simulator compile and device playback remain verification gates.
- Expo packages, configuration, and imports remain. The app is not yet Expo-free.
- Android registers a single-item ExoPlayer view but does not implement shared multitrack composition playback or deliver playback-status events; iOS has the AVFoundation composition-player view.

## Dependency replacement matrix

| Existing Expo dependency / surface | Required bare replacement | Current status |
|---|---|---|
| `expo` | Remove Expo runtime/config after all imports and plugins are replaced | Blocking; still in dependencies |
| `expo-router` | Existing `AppNavigator` plus explicit React Native navigation and native deep-link integration | Partial; source imports remain and route parity must be audited |
| `expo-audio` | AVIRAMediaCore / platform-native audio session, capture, playback, and interruption handling | Incomplete; source imports remain |
| `expo-video` | AVIRAMediaCore native video views and Media3/AVPlayer implementation | Incomplete; source imports remain; Android composition view absent |
| `expo-image` | React Native `Image` or a maintained bare-RN image component | Incomplete; source imports remain |
| `expo-image-picker` | Native iOS Photos picker and Android system Photo Picker / content resolver | Partial; native picker adapter exists; legacy imports remain |
| `expo-document-picker` | Native iOS document picker and Android Storage Access Framework | Partial; native picker adapter exists; legacy imports remain |
| `expo-file-system` | AVIRAMediaCore durable file APIs using app sandbox storage | Partial; native storage adapter exists; legacy imports remain |
| `expo-secure-store` | iOS Keychain and Android Keystore-backed encrypted storage | Implemented in native bridge; package still listed and import audit required |
| `expo-font` | Metro-bundled font assets with native iOS/Android registration | Incomplete; app layout import remains |
| `expo-haptics` | AVIRAMediaCore platform haptic feedback | Partial; native bridge method exists; legacy component usage/import audit required |
| `expo-constants` | Explicit typed app-runtime configuration generated from build-time environment/native metadata | Incomplete; source import remains |
| `expo-linking` | React Native `Linking` plus native URL scheme/intent filters | Partial; React Native Linking already used elsewhere; OAuth callback/cold-start parity unverified |
| `expo-web-browser` | React Native `Linking.openURL` or a dedicated native auth-session implementation where required | Partial; external-link component migrated; legacy imports remain |
| `expo-notifications` | Native APNs/FCM integration only if product notification behavior is required | Not implemented; dependency remains |
| `expo-keep-awake` | Native screen-awake module or removal where no user-facing requirement exists | Not implemented; dependency remains |
| `expo-asset` | Metro static asset bundling and React Native asset resolution | Incomplete; Expo config plugin remains |
| `expo-status-bar` | React Native `StatusBar` | Replaced in root layout; dependency remains |
| `expo-symbols` | Native iOS SF Symbols manager and platform-neutral Android vector icons | Partial; components exist; all call sites and native registration require audit |
| `@expo/vector-icons` | AVIRA-owned icon registry backed by `react-native-svg` or native platform symbols | Incomplete; editor still imports Ionicons |
| `expo-system-ui` | Native iOS/Android system bar and appearance configuration | Not verified; dependency remains |
| `expo-splash-screen` | Native LaunchScreen storyboard and Android splash resources | Native resources require audit; plugin remains in Expo config |
| `expo-build-properties` | Direct Gradle, Android manifest, Podfile, and Xcode build settings | Partial; native projects exist; plugin remains in Expo config |
| `expo-updates` | No OTA runtime; distribute versioned native releases through App Store / Google Play | Must remove; dependency and EAS update metadata remain |
| `expo-dev-client` | React Native Community CLI development builds | Must remove; dependency remains |
| `@expo/metro-runtime` | React Native Community Metro runtime | Must remove; dependency remains |
| `eslint-config-expo` | React Native-compatible ESLint configuration | Must replace before package removal |
| `@expo/ngrok` | Remove if no explicit tunnel requirement; use Metro/CLI supported networking | Must remove or justify |
| Expo autolinking config | React Native Community CLI autolinking and local native package config | Incomplete; `react-native.config.js` currently suppresses Expo package linking while packages remain |

## Native parity and product behavior gates

- [ ] Preserve all existing routes and tab destinations.
- [ ] Preserve OAuth URL scheme, redirect URI, cold-start callback, warm-start callback, and session persistence.
- [ ] Preserve native media picker/camera, cancellation, permissions, metadata, and import durability on both platforms.
- [ ] Preserve preview rendering, proxy generation, progress, operation-scoped cancellation, and error semantics.
- [ ] Implement Android composition-player view parity; do not report it as supported until tested.
- [ ] Verify iOS composition playback and lifecycle behavior.
- [ ] Verify photo rendering, export, and photo-library save on both platforms.
- [ ] Verify video/audio import, playback, timeline, export, and interruption behavior on both platforms.
- [ ] Preserve app identifiers, URL scheme, server integration, and Kinetic-Prism design.
- [ ] Audit all source imports, configuration files, scripts, native projects, CI workflows, and lockfile for Expo/EAS references.
- [ ] Regenerate `pnpm-lock.yaml` using pnpm after dependency replacement; never hand-edit it.
- [ ] Pass TypeScript, lint, unit tests, dependency/security checks, Android native compile, and iOS simulator compile on the same commit.
- [ ] Validate physical-device behavior when hardware becomes available.
- [ ] Produce a current preview and clearly distinguish web preview from native media validation.
- [ ] Independently complete App Store and Google Play release-readiness audits at the final release gate.

## Merge rule

Do not merge the continuation PR until the active Expo dependency/import/configuration inventory is empty, replacements are implemented rather than stubbed, platform parity limitations are explicitly resolved or accepted, and all required checks pass on the same head commit. A successful compile alone does not establish media feature parity.
