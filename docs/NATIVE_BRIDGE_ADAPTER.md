# AVIRAMediaCore React Native bridge adapter

## Status

Phase 2 is a JavaScript compatibility layer only. It is not a completed native-module port and does not make AVIRA Expo-free.

## Resolver behavior

All AVIRAMediaCore TypeScript entry points resolve the module through
`modules/avira-media-core/native-bridge.ts`:

1. On native platforms, prefer `NativeModules.AVIRAMediaCore` when a bare React Native module is registered.
2. During the transition, fall back to Expo Modules Core's `requireNativeModule`.
3. On web, report the native module as unavailable.

Progress events use React Native's `NativeEventEmitter` for a registered RN module and the existing Expo event subscription for the compatibility fallback.

## Preserved API

The adapter does not rename or reshape the existing media API:
- Preview, proxy preparation, proxy cancellation
- Project and composition export, export cancellation
- Media probing and waveform capability reporting
- Composition build and iOS composition-player controls
- Photo rendering and photo-library saving
- Proxy/export progress events

## Remaining native work

- Port the iOS Swift module registration to a React Native module and preserve all processing methods.
- Port the Android Kotlin module registration to a React Native module and preserve all processing methods.
- Implement the iOS composition-player view as a React Native view manager.
- Register both native modules through bare React Native autolinking.
- Add/verify native dependencies, permissions, lifecycle behavior, and event cleanup.
- Add bare `ios/` and `android/` projects and compile both platforms in CI.
- Remove Expo Modules Core only after the bare modules are registered and parity tests pass.

## Verification boundary

The adapter and its unit tests are committed for review. No native module has yet been registered in a bare project, and no iOS/Android compile or device test is claimed by this phase.
