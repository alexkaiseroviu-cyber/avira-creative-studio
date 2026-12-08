# AVIRA Native Replatform — Migration Record

## Decision

AVIRA is moving away from Expo entirely. The target is a bare React Native application using the React Native Community CLI, checked-in iOS and Android projects, native autolinking, and standard Xcode/Gradle builds.

Expo Go, Expo Router, Expo Modules Core, EAS Build, EAS Update, and Expo-managed prebuild are not part of the target architecture.

## Phase 1 — Stop Expo-powered CI

This phase removes the repository workflows that invoke EAS Build, EAS Update, or `expo prebuild`. It deliberately does not change application dependencies or native module source yet.

Why the native-build workflow is removed in this phase: it generated the missing `ios/` and `android/` projects with `expo prebuild`. Keeping it would continue using Expo; replacing it safely requires the checked-in bare native projects first.

## Verified migration blockers

- `package.json` currently uses `expo-router/entry`, Expo SDK packages, `babel-preset-expo`, and Expo-specific scripts.
- `metro.config.js` imports `expo/metro-config`.
- `app.config.ts` is typed as `ExpoConfig` and contains Expo plugin/update/EAS configuration.
- 26 application/source files currently import Expo packages.
- `modules/avira-media-core/ios/AVIRAMediaCoreModule.swift` imports `ExpoModulesCore` and subclasses Expo's `Module`.
- `modules/avira-media-core/android/.../AVIRAMediaCoreModule.kt` imports Expo's Kotlin module APIs.
- The native module uses Expo module registration and its native view integration; the bridge must be ported on both platforms.
- The repository currently has no top-level checked-in `ios/` or `android/` project directories. The old CI generated these transiently.

## Next phases

1. Replace Expo Router with a bare React Native navigation and deep-link implementation while preserving every current route.
2. Replace Expo-specific APIs used by app code with non-Expo equivalents and document each mapping.
3. Port AVIRAMediaCore's complete iOS and Android method/event/view surface to React Native native modules. Preserve media export, composition playback, photo rendering, photo-library access, progress events, and cancellation behavior.
4. Add checked-in iOS and Android projects, CocoaPods configuration, Gradle configuration, and React Native autolinking.
5. Restore native GitHub Actions using Xcode simulator compilation and Android Gradle compilation. These must not call Expo or EAS.
6. Remove remaining Expo dependencies, configuration, scripts, secrets usage, OTA references, and lockfile entries only after replacement code is in place.
7. Run TypeScript, lint, unit tests, Android compile, and iOS simulator compile. Do not merge until the required checks pass.

## Safety and release constraints

- Do not delete or stub out the existing media engine implementation.
- Do not change the app's existing bundle identifiers or URL scheme as incidental cleanup.
- Do not remove app routes or user-facing features to make migration easier.
- Do not trigger paid cloud builds.
- A web preview is not proof that native media features work. Report the distinction clearly.

## Current phase status

Phase 1 removes Expo/EAS workflows on this branch only. The application itself is **not yet Expo-free** and no native build workflow is active on this branch until the bare native projects and replacement CI are implemented.
