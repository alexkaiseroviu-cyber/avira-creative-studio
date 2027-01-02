# AVIRAMediaCore

AVIRAMediaCore is A.V.I.R.A. Creative Studio's native iOS media package for the
React Native host. A.V.I.R.A. is an iOS-only application; there is no second
mobile platform target. Long term, these capabilities move into the Swift
package `native/AVIRAStudioCore` that backs the native SwiftUI app (issue #64).

## Native registration

- iOS: CocoaPods autolinking through `ios/AVIRAMediaCore.podspec` and the Objective-C extern bridge.
- JavaScript access: `NativeModules.AVIRAMediaCore`.

## Preserved native capabilities

- Preview frame rendering.
- Photo, video, and audio proxy preparation with operation-scoped cancellation and progress.
- Single-source and composition export with operation-scoped cancellation and progress.
- Media probing and waveform extraction (AVAssetReader PCM decode).
- Multitrack composition preview player view.
- Native photo rendering and system photo-library saving.

## Verification

The iOS bridge compiles in the bare iOS app project on macOS CI
(`.github/workflows/bare-native-build.yml`). Physical-device validation is
still required before this package can be considered device-tested.
