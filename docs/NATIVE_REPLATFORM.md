# AVIRA Native Replatform — Implementation Record

## Target architecture

AVIRA is moving to a bare React Native application using the React Native Community CLI, checked-in iOS and Android projects, native autolinking, and standard Xcode/Gradle builds.

Expo Go, Expo Router, Expo Modules Core, EAS Build, EAS Update, and Expo-managed prebuild are not part of the target architecture.

## Implemented

- Removed the EAS Build, EAS Update, and Expo-prebuild native build workflows from the migration branch.
- Replaced the Expo status-bar component with React Native's built-in StatusBar.
- Added a shared native media resolver based on `NativeModules.AVIRAMediaCore`.
- Ported the existing iOS media engine registration to React Native's `RCTEventEmitter` API and Objective-C extern bridge.
- Ported the iOS composition player view to `UIView` + `RCTViewManager`.
- Ported the Android media engine registration to `ReactContextBaseJavaModule` and `ReactPackage`.
- Added native package autolinking metadata and a local application dependency.
- Removed Expo-specific native module registration and the Expo Modules Core resolver fallback.

## Still required

- Replace Expo Router with a bare React Native navigation and deep-link implementation while preserving every route.
- Replace remaining Expo-specific app APIs and packages without removing functionality.
- Add checked-in bare `ios/` and `android/` projects, CocoaPods configuration, Gradle configuration, native permissions, fonts, icons, and launch assets.
- Restore native GitHub Actions using Xcode simulator compilation and Android Gradle compilation.
- Remove remaining Expo configuration, dependencies, scripts, secrets usage, OTA references, and lockfile entries after replacements are implemented.
- Run TypeScript, lint, unit tests, Android compile, and iOS simulator compile. Do not merge until required checks pass.

## Safety and release constraints

- Preserve the existing native media engine implementation; do not replace it with stubs.
- Preserve app routes and user-facing functionality during migration.
- Do not change bundle identifiers or URL schemes as incidental cleanup.
- Do not trigger paid cloud builds.
- A web preview is not proof that native media features work.
- No native compile or device test is claimed until CI runs against the checked-in bare native projects.
