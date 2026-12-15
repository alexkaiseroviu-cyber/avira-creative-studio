# AVIRAMediaCore

AVIRAMediaCore is AVIRA Creative Studio's native React Native media package.

## Native registration

- iOS: CocoaPods autolinking through `ios/AVIRAMediaCore.podspec` and the Objective-C extern bridge.
- Android: React Native autolinking through `react-native.config.js` and `AVIRAMediaCorePackage`.
- JavaScript access: `NativeModules.AVIRAMediaCore`.

## Preserved native capabilities

- Preview frame rendering.
- Photo, video, and audio proxy preparation with operation-scoped cancellation and progress.
- Single-source and composition export with operation-scoped cancellation and progress.
- Media probing and iOS waveform extraction.
- iOS multitrack composition preview player view.
- Native photo rendering and system photo-library saving.

Android continues to report unsupported composition preview and waveform extraction honestly; those features are not fabricated by the bridge.

## Verification

The native bridge has been ported in source. A bare iOS/Android app project and native CI compile are still required before this package can be considered build-verified or device-tested.
