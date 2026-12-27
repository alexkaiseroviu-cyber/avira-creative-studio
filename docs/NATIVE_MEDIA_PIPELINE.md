# Native Media Pipeline (Phase 2)

The native Apple media pipeline lives in `native/AVIRAStudioCore` and the
SwiftUI editor in `ios/AVIRA/AVIRANativeTimelineEditorView.swift`. It is
derived from the existing schema v4 project document — there is no second
project model.

## Modules

| Module | File | Responsibility |
|---|---|---|
| `AVIRATimelineMath` | `AVIRATimelineMath.swift` | Pure clip activation, boundary, duration, and seek-clamping logic. |
| `AVIRAAssetProber` | `AVIRAMediaProbe.swift` | Duration, dimensions, rotation, audio/video track flags; source-range validation. |
| `AVIRATimelineComposer` | `AVIRATimelineComposer.swift` | Builds a validated `AVMutableComposition` + canvas-fit `AVMutableVideoComposition` from the timeline. |
| `AVIRAPlaybackEngine` | `AVIRAPlaybackEngine.swift` | Timeline-driven `AVPlayer` transport: play/pause, precise seek, scrubbing, status events, end-of-timeline, lifecycle cleanup. |
| `AVIRAExportEngine` | `AVIRAExportPipeline.swift` | Validated export requests, real encoder progress, cancellation, retry, output validation, atomic finalization. |
| `AVIRAProxyEngine` | `AVIRAProxyPipeline.swift` | Optional H.264 proxy transcoding with progress, cancellation, retry, persistent metadata, cache budgeting, original fallback. |

## Composition mapping rules

- The first video track with playable clips is the primary video track and is
  the one rendered; clips on additional video tracks are reported as
  warnings (`extraVideoTracksNotRendered`) and never silently dropped.
- Each document audio track becomes its own composition audio track, so
  parallel audio layers remain parallel.
- Clips map by `startUs`/`durationUs` against `sourceStartUs` in the source
  asset. Invalid source ranges and overlapping clips are reported and skipped —
  nothing is silently clamped.
- Text clips, still images, transitions, color grades, and keyframes produce
  explicit diagnostics; the native pipeline does not render them yet.
- The primary video track is aspect-fit into the project canvas at the project
  frame rate.

## Playback

`AVIRAPlaybackEngine` prepares everything off the main actor, guards against
stale asynchronous results with a generation token, and publishes main-actor
state (playing, buffering, scrubbing, playhead, active clips, reached end).
Observers (periodic time observer, KVO, end-of-item notification, audio
interruption) are removed on `shutdown()` and deallocation. Reloading a
project preserves the playhead.

## Import

Import uses the native Files picker (`fileImporter`), security-scoped access,
and the durable `AVIRAMediaFileStore` copy-on-import flow. Imported video and
audio are probed for metadata and appended to the matching timeline track and
asset table automatically; photos import durably and are reported explicitly
as not yet placeable on the timeline. Nothing loads whole media files into
memory; no originals are modified.

## Proxies

Proxies are optional H.264 MP4 transcodes (`light` preset by default) written
to the managed `proxies/` cache with persistent JSON sidecars and mirrored
into the project document (`asset.proxyUri`, `status`). Generation reports
real `AVAssetExportSession` progress, supports cancellation and retry, evicts
the oldest proxies when the 512 MB cache budget is exceeded, and never touches
originals. When a proxy is missing or deleted, playback and export fall back to
the original automatically.

## Export

`AVIRAExportEngine.makePlan` validates the request (file name, timeline range,
destination writability, free storage) and the timeline (playable clips,
present sources) before any encoding. `export` encodes through
`AVAssetExportSession` (H.264/MP4 or HEVC/MOV; Highest/High/Medium/Compact
presets), reports the genuine encoder progress, supports cancellation and
retry, rejects concurrent conflicting exports, validates the output
(exists, non-empty, duration within tolerance) and only then atomically moves
it to `Exports/`. Cancelled exports leave no partial files and never corrupt
the project.

## Editor workflow

Open a project → project overview → **Open in editor** (available from both
the native workspace and the opt-in SwiftUI shell). The editor provides the
black media canvas with `AVPlayerLayer`, a compact transport (play/pause, jump to
start, next edit point, scrubber, timecodes, buffering state), a proportional
timeline strip with playhead, drag-to-scrub ruler, and clip selection, clip
removal, Files import (video/audio are probed and appended to the matching
track; photos are stored durably and reported as not yet placeable), and the
export sheet (codec, quality, real progress, cancel, retry, share/save the
verified output). Playback resolves clips through the document asset table
(proxy first when present, original otherwise); export always uses originals.
Edits save through the existing `AVIRAProjectFileStore` with a bumped revision;
the React Native editor can reopen the same document unchanged. Proxy
generation controls are not surfaced in the editor UI yet.

## Verified by tests (macOS `swift test`)

- Composition: empty timeline, single/multiple clips, multi-track audio,
  video+audio sync placement, missing sources, invalid source ranges,
  overlaps, secondary video tracks, text clips, clip activation boundaries.
- Playback: preparation, play/pause, precise seek, scrub lifecycle,
  end-of-timeline + restart, reload-preserves-playhead, missing sources,
  rapid command safety, empty timeline, shutdown.
- Export: valid output with duration validation, video+audio track retention,
  cancellation with no partial files, concurrent-export rejection, empty
  timeline, invalid requests, missing sources, retry after cancellation.
- Proxy: playable proxy with persistent metadata, original fallback,
  regeneration, cancellation cleanup, audio-only rejection, missing source,
  cache budget eviction.
- Probe: duration/dimensions/flags for video and audio; missing and
  non-media files rejected; source-range validation.

## Known limitations (explicit, never silent)

- Still images, text clips, transitions, color grades, and keyframes are not
  rendered by the native pipeline yet; each produces a visible diagnostic.
- Additional video tracks beyond the primary one are not rendered; reported.
- Export codec/bitrate follows `AVAssetExportSession` presets; no custom
  bitrate control yet.
- Photos import durably but cannot be placed on the native timeline yet.
- Photos-library (PhotoKit) import is not part of the native slice yet; the
  native Files picker is used instead.
- iOS simulator rendering is validated by CI compile and the macOS pipeline
  tests; physical-device playback testing remains open.
