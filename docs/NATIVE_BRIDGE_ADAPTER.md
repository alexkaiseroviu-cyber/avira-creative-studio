# AVIRAMediaCore React Native native bridge

## Implemented in this branch

- JavaScript resolves `NativeModules.AVIRAMediaCore` directly; there is no Expo Modules Core fallback.
- iOS uses an `RCTEventEmitter` module exported through an Objective-C extern bridge.
- iOS composition preview is exposed through an `RCTViewManager` backed by the existing AVPlayer view.
- Android uses `ReactContextBaseJavaModule`, `ReactPackage`, and React Native device-event emission.
- The package declares React Native autolinking metadata and is linked from the application through a local pnpm dependency.
- Existing media processing methods and operation-scoped cancellation/progress behavior are retained.

## Preserved JavaScript API

- `getCapabilities`
- `renderPreview`
- `prepareProxy` / `cancelProxy`
- `exportProject` / `exportComposition` / `cancelExport`
- `probeMedia` / `extractWaveformPeaks` / `buildComposition`
- `compositionPlayerLoad` / `compositionPlayerSetPlaying` / `compositionPlayerSeek`
- `renderPhoto` / `saveToPhotoLibrary`
- `onProxyProgress` / `onExportProgress` / `onPlaybackStatus`

## Platform capability boundary

Android continues to report composition preview and waveform extraction as unsupported. iOS composition preview remains supported in source. The bridge does not claim device verification.

## Remaining native integration

- Create checked-in bare React Native `ios/` and `android/` app projects.
- Wire the app's navigation, entry point, Metro, Babel, native permissions, fonts, assets, and app identity without Expo.
- Restore standard Xcode simulator and Gradle CI using the checked-in native projects.
- Compile both native platforms and exercise media export, cancellation, player lifecycle, photo rendering, and library saving.
- Remove remaining Expo runtime packages and route/API imports only after equivalent replacements are implemented.

## Verification boundary

The TypeScript quality gate previously passed before this native port. The new Swift/Objective-C and Kotlin registration code has not yet been compiled in a bare app project. Do not treat source migration as native build verification.
