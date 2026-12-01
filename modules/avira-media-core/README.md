# A.V.I.R.A. Media Core

Local native Expo module for the `AVIRAMediaCore` media boundary.

## Compatibility

- Expo SDK 58 / Expo Modules Core 58.x.
- React Native 0.88.x.
- This package is native-only. JavaScript resolves it with `requireNativeModule("AVIRAMediaCore")` and keeps the TypeScript fallback when the module is unavailable.

## Android

The module uses AndroidX Media3 Transformer for local video and audio proxy preparation. Media3 is pinned to **1.5.1** in `android/build.gradle` because the application currently targets the Expo SDK 58-era Android Gradle/Kotlin toolchain. All Media3 artifacts must remain on the same version until the project upgrades its native build stack.

The Android implementation exposes `getCapabilities`, `prepareProxy`, `cancelProxy`, `renderPreview`, and `exportProject`. iOS exposes the same operation surface. Proxy progress is emitted through the `onProxyProgress` module event with an `operationId` and normalized `progress` value. The TypeScript engine subscribes only for the active operation and maps its `AbortSignal` to `cancelProxy`, so queue cancellation reaches the in-flight AVAssetExportSession or Media3 Transformer. Production export and preview remain explicitly unavailable until their native implementations are added.

## iOS

The iOS implementation uses Apple AVFoundation for video/audio proxy export and ImageIO/Core Graphics for JPEG photo proxies. The generated development-build target must link the system frameworks used by the Swift source:

- AVFoundation
- CoreGraphics
- ImageIO

## Build boundary

This module cannot be compiled by the current sandbox because it has no Xcode, Swift compiler, Android SDK, or Gradle toolchain. Native compilation and runtime validation require an Expo development build generated on a machine with the corresponding iOS or Android toolchain. TypeScript tests, Expo configuration, autolinking metadata, and native source inspection remain verifiable in the sandbox.
