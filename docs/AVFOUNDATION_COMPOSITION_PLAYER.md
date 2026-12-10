# AVFoundation composition player

The iOS preview player uses AVFoundation through the existing `avira-media-core` React Native module. It consumes the version 1 `CompositionSpec` produced by `buildCompositionSpec`; the TypeScript composition model is unchanged. The Claude-owned C++ timing and interpolation interfaces remain separate and unchanged.

## Composition contract

The player receives `videoClips`, `audioClips`, `canvas`, `timebase`, and the project duration from the compiled composition specification. Each media clip supplies a stable clip ID, timeline track ID, URI, timeline start and duration, and source in-point, all timed in integer microseconds. The native builder maps each microsecond value to `CMTime(value:timescale:)` at a one-million timescale.

The React Native module exposes `compositionPlayerLoad(playerId, spec)` as a Promise that resolves to `true` only after the composition is built and installed in a mounted player view. Both native platforms already expose a Promise-shaped loader. Playback and seek remain player-ID commands. The view sends `onPlaybackStatus` as a direct React Native view event with position, duration, play state, completion state, and an optional error string.

## iOS playback behavior

The iOS builder asynchronously loads source tracks with `AVURLAsset.loadTracks(withMediaType:)`. It inserts video and audio source ranges into an `AVMutableComposition` at their timeline positions. Video clips share composition tracks by timeline track ID. Audio clips share tracks by timeline track ID and receive `AVMutableAudioMixInputParameters` for clip gain and volume ramps. One `AVPlayerItem` therefore drives audio and video from a shared playback clock.

An `AVMutableVideoComposition` creates instructions at clip boundaries and renders active video layers into the specification canvas using its rational frame timebase. The player supports play, pause, precise microsecond seek, periodic status updates, and end-of-item status events. Loading rejects empty specifications, missing local source files, clips without the required media track, invalid timing, and insertion failures. Failed loads resolve `false` and report the reason through the mounted view's status event.

The player does not edit or replace source assets. It builds an in-memory composition. The registry holds weak view references, invalidates pending loads when the view or player ID changes, and unregisters detached views. The player removes time, item-status, and end observers when replacing an item or deinitializing.

## Current limits

The player accepts local file and app-local media URIs. Text clips are ignored. The current preview compositor applies the clip's static opacity but does not yet apply transforms, animated opacity ramps, transitions, or color grades. Those properties remain in the shared spec for other native paths and are not claimed as preview support here. Playback has not been validated on a physical iOS device.

Android is a separate follow-up and is not composition-player parity. Its view currently loads one URI or the first video URI from a legacy `tracks` array. It does not consume the shared `videoClips`/`audioClips` timeline as a multitrack composition, does not insert multiple clips or mix audio tracks, and does not dispatch the declared `onPlaybackStatus` callback to React Native. Its status updates are not periodic during playback. The TypeScript loader now awaits the Promise returned by both native modules, but an Android load still returns false when the supplied version 1 composition specification has no URI in Android's legacy shape.

## Tests and validation

`tests/composition-player.test.ts` exercises the TypeScript bridge wrapper with mocked native modules, including Promise success, missing modules, rejected loads, seek normalization, and playback commands. `tests/native-bridge-contract.test.ts` checks native registration and bridge shape. Repository unit tests and CI native compile jobs provide additional checks.

The current iOS workflow builds the simulator app; it does not run an AVPlayer integration test. There is no player-specific XCTest target. Native event delivery, real media decoding, audio synchronization, video layering, seeking, and observer teardown require an Xcode simulator or physical Apple device and must be validated separately. A green compile does not establish those runtime behaviors.

Keep issue #64 open until the full bare React Native migration acceptance criteria are met. Keep PR #79 in draft while native runtime verification and Android composition parity remain incomplete.
