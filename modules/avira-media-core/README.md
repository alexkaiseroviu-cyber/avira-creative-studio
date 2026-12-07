# A.V.I.R.A. Media Core

Local native Expo module for the `AVIRAMediaCore` media boundary.

## Compatibility

- Expo SDK 58 / Expo Modules Core 58.x.
- React Native 0.88.x.
- This package is native-only. JavaScript resolves it with `requireNativeModule("AVIRAMediaCore")` and keeps the TypeScript fallback when the module is unavailable.

## Android

The module uses AndroidX Media3 Transformer for local video and audio proxy preparation, plus bounded BitmapFactory JPEG resizing for photo proxies. Media3 is pinned to **1.5.1** in `android/build.gradle` because the application currently targets the Expo SDK 58-era Android Gradle/Kotlin toolchain. All Media3 artifacts must remain on the same version until the project upgrades its native build stack.

The Android and iOS implementations expose `getCapabilities`, `prepareProxy`, `cancelProxy`, `renderPreview`, `exportProject`, and `cancelExport`. Proxy and production-export progress are emitted through operation-scoped module events with normalized `progress` values. Android polling uses operation-specific callbacks, so completing or cancelling one job cannot remove another job's progress callback. The TypeScript engine subscribes only for the active operation and maps its `AbortSignal` to the matching native cancellation method. `renderPreview` extracts a bounded JPEG frame from a supplied local video URI. The source-level production path exports an eligible single source-backed video with its immutable source start/end range and H.264/AAC-compatible platform settings. Virtual `local://` output destinations are resolved to durable app-owned storage (iOS documents directory, Android internal files directory — never the purgeable cache), encoders render into a temporary sibling file that is renamed into place only after a validated non-empty completion, and the native result returns the actual file URI. Native production export is intentionally limited to exactly one source-backed video clip with no other clips or layers; unsupported timelines are blocked rather than partially exported. Audio can be included or disabled. Android removes the audio track when disabled; iOS applies a zero-volume audio mix, which may retain a silent audio track in the container. The quality setting selects a platform export preset or best-effort encoder bitrate, not a guaranteed codec bitrate or visual-quality score. Native compilation and device runtime validation are still required before shipping this capability.

## iOS

The iOS implementation uses Apple AVFoundation for video/audio proxy export and ImageIO/Core Graphics for JPEG photo proxies. The generated development-build target must link the system frameworks used by the Swift source:

- AVFoundation
- CoreGraphics
- ImageIO

## Phase 0 reliability notes

- This module (`modules/avira-media-core/`) is the **only** native implementation. The former duplicate Swift/Kotlin copies under `native/ios/` and `native/android/` were removed in Phase 0; `native/avira-media-core/` remains the shared C++ scaffold and `native/platform-adapter-contract.md` the contract document.
- Proxy and production-export operations use **separate registries and cancellation sets** on both platforms, so cancelling one domain cannot cancel the other.
- iOS preview frames are written to a dedicated `avira-previews` subdirectory of the temporary directory, capped at 24 files with oldest-first pruning.
- Android video proxies honour both requested `maxWidth` and `maxHeight` (fit-inside presentation); iOS video proxies attach a fit-scale video composition for the requested bounds instead of relying on the MediumQuality preset alone.

## Build boundary

This module cannot be compiled by the current sandbox because it has no Xcode, Swift compiler, Android SDK, or Gradle toolchain. Native compilation and runtime validation require an Expo development build generated on a machine with the corresponding iOS or Android toolchain. TypeScript tests, Expo configuration, autolinking metadata, and native source inspection remain verifiable in the sandbox.
