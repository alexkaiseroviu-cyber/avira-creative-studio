# Android Retirement

This document records the removal of the Android platform from AVIRA, per Issue #64 (native Apple replatform). AVIRA is now a native Apple application: iPhone and iPad. Shared TypeScript contracts, media-engine interfaces, and project schemas are preserved unchanged; the retired platform-specific implementation below no longer exists on this branch.

## Removed

### Android application target

- `android/` — the entire Gradle project: build scripts, wrapper, `app/build.gradle`, debug keystore, Proguard rules, `AndroidManifest.xml`, `MainActivity.kt`, `MainApplication.kt`, Android resources (styles, strings, file-provider paths, launcher icons), bundled fonts and sounds.

### Android native module code

- `modules/avira-media-core/android/` — `build.gradle`, `AVIRAMediaCorePackage.kt`, `AVIRAMediaCoreModule.kt`, `AVIRACompositionPlayerView.kt`, `AVIRACompositionPlayerViewManager.kt`.

### Android assets and tests

- `assets/images/android-icon-background.png`, `android-icon-foreground.png`, `android-icon-monochrome.png`.
- `tests/android-composition-player.test.ts`.

### Android build and CI

- `eas.json`: all three Android build profiles removed.
- `.github/workflows/bare-native-build.yml`: the `android` job and its path filter removed; the iOS job remains.
- `package.json`: the `"android"` script removed (dependencies unchanged, so `pnpm-lock.yaml` remains valid).
- `app.config.ts`: the Android package identifier, the `android` configuration block (adaptive icon, permissions, intent filters), and the `expo-build-properties` plugin entry (its only payload was Android props).
- `react-native.config.js`: autolinking platforms reduced to iOS.

### Android references in shared sources

- Types: `ExportPlatform` and `NativeExportPlatform` are now `"ios" | "web"`; `WallpaperDevice` is now `"iphone" | "tablet"`.
- Export matrix (`features/media/export-support.ts`): Android verdicts, the Android capability set, and Android-only block reasons removed; the iOS matrix is unchanged.
- Native engine (`features/media/native-engine.ts`): the Android MOV-export gate removed.
- Composition player (`features/media/composition-player.ts`, `components/composition-player-view.tsx`): iOS-only gating and comments.
- User-facing copy: media picker, video editor, wallpaper editor, and haptics settings now reference the native iOS app only.
- Tests: bridge contract, native adapters, export, professional-video, and wallpaper tests updated to iOS-only coverage.

## Preserved (not Android-specific)

- The platform-neutral C++ media core under `native/` and all shared TypeScript contracts: timeline/project models, media-engine interfaces, compiler, probe, export request types.
- The backend, server, and cross-platform data formats.
- The full iOS implementation: Swift packages, `modules/avira-media-core/ios/`, AVFoundation/Core Image/Metal/PhotoKit usage, signing configuration, URL schemes, bundle identifiers.
- Historical migration documents under `docs/` that describe the native Apple architecture and this retirement; they are kept as audit trail. This file records the removal itself.

## Behavioral notes

- Legacy locally-saved wallpaper documents with `device: "android"` now fail `parseStoredWallpaper` validation and reset to an empty/default document on restore. No other stored formats are affected.
- Web export remains gated with the message "Production export requires the native iOS AVIRA media module."

## Verification

- Repository-wide search on this branch confirms no Android references remain outside historical documents and this file.
- Quality Gate (`pnpm check`, lint, tests, build), the bare-native-build iOS job, and CodeQL run on the pull request; merge is blocked until they pass.
- Issue #64 remains open: Android removal is one slice of the native Apple migration; the React Native/Expo runtime retirement is tracked separately in the issue.
