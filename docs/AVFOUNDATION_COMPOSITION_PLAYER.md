# AVFoundation composition player

The iOS preview player uses AVFoundation through the existing `avira-media-core` React Native module. It consumes the existing version 1 `CompositionSpec` produced by `buildCompositionSpec`; the shared TypeScript schema is unchanged. This is an integration milestone inside the existing application, not a replacement SwiftUI app.

## Application route and media flow

The registered `/editor/video` route in `navigation/app-navigator.tsx` renders `app/editor/video.tsx`. The screen loads the selected local project, imports video/audio through the native picker (which returns app-managed durable file URIs), probes media duration, appends clips sequentially after existing clips on the corresponding media track (so repeated imports do not collide at time zero), persists the project through the existing local repository, compiles that document to a preview `CompositionSpec`, and loads it into the mounted `CompositionPlayerView` on iOS. The transport exposes play/pause and five-second step seeks; playback status/time events update the screen. The route keeps the existing project ID and local persistence flow. On platforms without the iOS multitrack player it presents the non-parity message and does not claim multitrack playback.

A contract test checks that this app route remains registered and wires `CompositionPlayerView`, load, and status handling. That is source-level route/bridge regression coverage, not a simulator interaction test. Swift lifecycle contract assertions likewise protect observer/cleanup declarations, but do not prove runtime behavior.

## Composition contract

The player receives `videoClips`, `audioClips`, `canvas`, `timebase`, and the project duration from the compiled composition specification. Each media clip supplies a stable clip ID, timeline track ID, URI, timeline start and duration, and source in-point, all timed in integer microseconds. The native builder maps each microsecond value to `CMTime(value:timescale:)` at a one-million timescale.

On iOS, the React Native module exposes `compositionPlayerLoad(playerId, spec)` as a Promise that resolves to `true` only after the composition is built and installed in a mounted player view. Android exposes a Promise-shaped loader but currently supports only its partial single-item input, not this v1 `CompositionSpec`. Playback and seek remain player-ID commands. The view sends `onPlaybackStatus` as a direct React Native view event with position, duration, play state, completion state, and an optional error string.

## iOS playback behavior

The iOS builder asynchronously loads source tracks with `AVURLAsset.loadTracks(withMediaType:)`. It inserts video and audio source ranges into an `AVMutableComposition` at their timeline positions. Video clips share composition tracks by timeline track ID. Audio clips share tracks by timeline track ID and receive `AVMutableAudioMixInputParameters` for clip gain and volume ramps. One `AVPlayerItem` therefore drives audio and video from a shared playback clock.

An `AVMutableVideoComposition` creates instructions at clip boundaries and renders active video layers into the specification canvas using its rational frame timebase. The player supports play, pause, precise microsecond seek, periodic status updates, and end-of-item status events. Loading rejects empty specifications, missing local source files, clips without the required media track, invalid timing, and insertion failures. Failed loads resolve `false` and report the reason through the mounted view's status event.

The player does not edit or replace source assets. It builds an in-memory composition. The registry holds weak view references, invalidates pending loads when the view or player ID changes, and unregisters detached views. The player removes time, item-status, and end observers when replacing an item or deinitializing. It pauses when the app resigns active or enters background and removes its app lifecycle notification observers when deinitialized.

## Current limits

The preview compositor accepts local file/app-local media URIs. Text clips are ignored. It does not yet apply source preferred transforms, clip transforms, animated opacity ramps, transitions, or color grades. Those properties remain in the shared spec and are not claimed as preview support here. Real decoding, layer ordering, source in-point accuracy, audio synchronization/mixing, seek precision, event delivery, interruption/resume behavior, and observer teardown have not been validated through an iOS simulator runtime or physical device in this task. A simulator build is compile evidence only; the app-level import, project-save, and preview path have not been interactively exercised on Apple hardware.

Android remains in the repository as compatibility code, but its current composition view is a partial single-item player. It does not consume the shared `videoClips`/`audioClips` timeline as a multitrack composition; this document makes no Android multitrack parity claim. No Android files or configuration are retired by this Phase 3 work.

## Tests and validation

`tests/composition-player.test.ts` covers v1 TypeScript composition generation for multiple video/audio tracks, stable IDs, source in-points, timeline start/duration mapping, bridge load success/failure, playback controls, and seek normalization. `tests/timeline-import-placement.test.ts` checks same-kind sequential placement and independent audio/video track endpoints. `tests/native-bridge-contract.test.ts` checks native method/view registration, bridge signatures, app-route-to-player wiring, Android's explicit non-compositing capability, and lifecycle-cleanup declarations. Repository Vitest tests, TypeScript checking, lint, and production build provide additional non-runtime checks. The current production dependency audit reports one low-severity `minimatch` advisory in the existing Expo dependency graph; the attempted override migration was reverted because the repository's pnpm configuration/lockfile did not apply it safely.

Swift package tests exercise the package-level core but do not instantiate UIKit/AVFoundation playback. CI's iOS simulator compile checks compilation only; no player-specific XCTest or simulator playback automation is present. A green compile does not establish runtime behavior.

Keep issue #64 open while its full native-app replatform criteria remain incomplete. Keep PR #79 draft/open while simulator-runtime/device playback, broader acceptance criteria, and any other material blockers remain outstanding.
