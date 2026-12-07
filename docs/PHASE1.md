# AVIRA Phase 1 — Timeline Engine, Project Format, and Media Management

Branch: `feature/avira-phase1-timeline-engine` (from `main` @ `e304b9e`, the
Phase 0 merge). Status per item is stated honestly: **implemented**,
**partial**, or **deferred**. Native Swift/Kotlin changes in this phase are
compile-verified by CI only — nothing here is device-verified, and the
Phase 0 device checklist in `docs/PHASE0.md` is still outstanding.

## Item status

| # | Item | Status |
|---|---|---|
| 1 | Rational, frame-accurate timeline time | **Implemented** (TS, tested) |
| 2 | RenderGraph compiler | **Implemented** (TS, tested) |
| 3 | Project format schema v4 | **Implemented** (TS, tested; storage substrate unchanged) |
| 4 | Merged asset model, import probe, copy-in, missing media, waveforms | **Partial** — see below |
| 5 | Composition preview | **Partial** — TS compiler/spec + iOS composition builder shipped; native composition *playback* deferred on both platforms |
| 6 | C++ core | **Partial** — rational timing + TS↔C++ conformance implemented; JNI/ObjC++ bridges deferred |
| 7 | Dependencies | **No new dependencies** (`expo-sqlite` not added — v4 stays on AsyncStorage JSON in this PR) |

## 1. Rational timeline time — `features/timeline/model.ts`

- `Rational {num, den}` timebase on project settings, with 24000/1001,
  30000/1001, and 60000/1001 supported alongside integer 24/30/60.
  `getProjectTimebase()` derives `{frameRate, 1}` for pre-v4 documents.
  Microsecond (`…Us`) fields remain the stored representation; the timebase
  governs snapping.
- Pure helpers `frameDurationUs`, `frameIndexToUs`, `usToFrameIndex`,
  `snapToFrameUs` use exact integer arithmetic. `frameIndexToUs` returns the
  first whole microsecond belonging to a frame (ceiling of the exact
  rational instant) — truncation or round-to-nearest can land inside the
  previous frame and break the frame round-trip; the tests caught this and
  the semantics are documented in the code.
- All snapping edit operations (add / move / trim / split) snap to the
  **project** timebase. The legacy global 30 fps `FRAME_US` constant is
  deprecated and no longer used by the reducer.
- `durationUs` is recomputed from clip extents after add/move/trim/split/
  remove (`recomputeDurationUs`, one-second floor matching creation
  semantics). Adding media beyond the initial duration extends the project;
  the old add/move clamps against the previous duration are gone.
- Track controls: `muted / solo / locked / hidden` on tracks with a
  `TRACK_FLAGS_SET` reducer action. Locked tracks reject clip edits;
  `getActiveClip(..., { respectTrackControls, allTracks })` and the graph
  resolver honour hidden/mute/solo. The editor wires mute (audio) and hide
  (video) toggles in the track label.
- Undo: consecutive `TEXT_UPDATED` actions for the same clip coalesce into
  one undo entry. A full command-based undo rewrite is **deferred** — the
  snapshot stack remains, bounded only by edit count, as before.

## 2. RenderGraph compiler — `features/timeline/compiler.ts` (new)

- `compileTimeline(document)` → pure, deterministic `RenderGraph`: rational
  timebase, canvas, per-track clips with resolved source ranges, static
  transform/opacity, base audio gain, and an explicit `requiredFeatures`
  list (`singleClip`, `multipleClips`, `layers`, `text`, `audio`,
  `keyframes`, `compositing`) so the Phase 0 export-gate pattern can be
  generalised later. The export gate itself is unchanged in this PR.
- `resolveGraphAt(graph, timeUs)` is the single evaluator: active video
  stack (topmost first, hidden tracks excluded), active text, and audible
  audio with gains (mute/solo applied), with keyframe-evaluated
  opacity/position via the existing `evaluateKeyframes`.
- `buildCompositionSpec(graph, document, mode)` serialises the graph for
  the native composition builders; preview mode substitutes ready proxy
  URIs, export mode always uses originals.

## 3. Project format schema v4 — `features/projects/`

- `CURRENT_SCHEMA_VERSION` is now 4. Migrations are chained pure functions:
  legacy structural normalisation (v1/v2 → v3 shape, in
  `local-repository.migrateDocument`) then `migrateV3ToV4`
  (`features/projects/migrations.ts`): settings gain `timebase`,
  `workingColorSpace` (default `rec709`), `audioSampleRate`/`audioChannels`;
  tracks are wrapped in `sequences[0]` (main sequence) with track-control
  flags defaulted; assets are merged into the unified shape.
- The in-memory `tracks` field remains the canonical mirror of the active
  sequence for existing callers; `toStoredV4Document` re-derives the stored
  sequence from it at save time.
- Storage substrate is unchanged (AsyncStorage JSON with the existing
  pending/recovery writes) — the file-bundle/SQLite migration is a separate
  step and was deliberately not destabilised here. `expo-sqlite` was **not**
  added.
- Future versions (> 4): `migrateStoredProject` now returns a read-only
  recovery project (`readOnly: true` on the stored project and document)
  instead of `null`, so the project no longer vanishes from the library.
  `saveLocalProject` refuses to write read-only documents back (which would
  silently downgrade them). The editor is not required to edit them.
- Two existing test expectations changed with the format contract:
  migrated projects now report schema 4 (was 3), and a schema-99 project now
  recovers read-only (was dropped). Both are asserted in
  `tests/local-repository.test.ts`.

## 4. Assets, probe, copy-in, missing media, waveforms

- **Unified asset model.** `MediaAsset` and `TimelineAsset` gain the merged
  fields (`originalUri`, `durableUri`, `probe`, `sizeBytes`, `hash`,
  `waveformUri`, `lastSeenAt`, unified `status` incl. `missing`).
  `normalizeMediaAsset` upgrades stored library records on load; the v4
  migrator merges document assets. Existing fields/readers are untouched.
- **Copy-in (closes the Phase 0 partial).**
  `copyPickedMediaIntoDurableStorage` (`features/media/storage.ts`) copies a
  picked file into durable app-owned storage via `expo-file-system` and the
  editor's routed import now references the copy and records
  `originalUri`/`durableUri`. `ph://` and `content://` sources that
  expo-file-system cannot copy keep their original reference and return a
  durability warning — they are never silently claimed durable.
- **Native probe.** `probeMedia` is implemented in both native modules and
  normalised by `validateProbeResult` (`features/media/probe.ts`): duration,
  dimensions, rational frame rate, codec, colour primaries/transfer/matrix,
  HDR format detection (report only), audio channels/sample rate, rotation.
  Fields a platform cannot determine are null — never estimated. iOS reads
  AVFoundation format descriptions; Android reads MediaExtractor
  MediaFormat keys (colour from `KEY_COLOR_*`).
- **Missing media.** On project load the editor checks durable asset files;
  missing assets are flagged `missing` (records and clips preserved,
  editing continues). `markMissingAssets` does the same for the library.
  The export gate gains a minimal extension,
  `getMissingMediaExportBlockReason`: an export is blocked **only** when a
  clip actually references a missing asset. The existing single-clip gate
  is unchanged.
- **Waveform peaks.** iOS implements real PCM peak extraction
  (`AVAssetReader`, min/max buckets) and peaks can be stored as a compact
  sidecar via `saveWaveformPeaksSidecar`. Android returns a typed
  `{supported: false}` result — MediaExtractor+MediaCodec peak extraction
  was not simple enough to ship honestly in this PR, and no peaks are
  fabricated. **Partial.**

## 5. Composition preview — partial

- The editor's scrub preview now resolves its source clip and source time
  through the compiler (`resolveGraphAt`) with proxy preference, instead of
  first-track lookups.
- iOS gains `buildComposition`: it constructs a real `AVMutableComposition`
  (+ `AVMutableAudioMix` gain parameters) from the serialised spec and
  reports duration/track counts — the graph is provably buildable by
  AVFoundation. Android `buildComposition` returns a typed unsupported
  result.
- **Deferred:** a native composition *player view* (AVPlayer/ExoPlayer
  driven by the composition) on both platforms. An Expo module cannot hand
  a player to expo-video's `VideoView`, and shipping a parallel native
  player view was judged too destabilising for this PR. Until it lands,
  multi-clip timelines keep the still-frame scrub preview plus the
  single-clip player, and the preview is labelled "COMPOSITION PREVIEW
  UNAVAILABLE IN THIS BUILD" in the editor. The `compositing` /
  `audioMixing` capability flags remain **false** — nothing fakes
  multitrack playback. Export path and gate are unchanged.

## 6. C++ core — partial

- `frame_time_us_rational(frame_index, rate_num, rate_den)` added to the
  C++ core and the C API, using `__int128` internally, with ceiling
  semantics identical to the TS twin.
- Conformance: `native/avira-media-core/tests/conformance.cpp` asserts the
  same 27 vectors as `tests/phase1-timeline.test.ts`. Compiled and run in
  this environment with the system C++ compiler: **27/27 passed**. This is
  evidence for the pure math only.
- **Deferred:** JNI / Objective-C++ bridges into the Expo module. Wiring
  them risks destabilising the native builds for a function the TS
  evaluator already provides; the C++ core remains an offline-verified
  math library, not a wired engine, and the docs say so.

## Validation performed in this environment

- Clean copy: `pnpm@9.12.0 install --frozen-lockfile` — **passes** (no
  dependency changes in this PR; lockfile untouched).
- `pnpm test` (Vitest) — **20 files: 128 passed, 1 skipped** (pre-existing
  skip), including 23 new Phase 1 tests across
  `tests/phase1-timeline.test.ts` and `tests/phase1-format.test.ts`, in both
  the working clone and the clean copy.
- `pnpm check` (`tsc --noEmit`) — **passes**.
- CI lint command `pnpm exec eslint . --max-warnings=20` — **passes** with
  16 warnings (the pre-existing baseline; this PR adds none).
- `pnpm build` (server bundle) — **passes**.
- `pnpm test:web` (`expo export --platform web` + verify script) —
  **passes**: "Web export smoke test passed: 9 routes, 20 HTML documents."
- C++ conformance harness — **27/27 vectors passed**.

## Native build status

No Java/Gradle/Android SDK and no Xcode/Swift toolchain exist in this
environment, so the Swift/Kotlin changes (probe, waveform, composition
builder) are **not compiled here**. They must be validated by CI
(`native-build.yml`: Android native compile, iOS simulator native compile)
and by the EAS development build. Every native API used was checked against
real signatures (notably: no invented Media3 factories — Android probe uses
framework `MediaExtractor`/`MediaFormat`, not Media3).

## Device tests still required (none performed)

All of the Phase 0 checklist (`docs/PHASE0.md`), plus Phase 1:

1. Composition-preview honesty check: multi-clip timeline shows the
   unavailable state; single-clip preview plays as before.
2. A/V drift < 1 frame over 60 s — measurable only once the composition
   player ships; **blocked on the deferred player**, listed here so it is
   not silently dropped.
3. Import a 4K HLG clip → probe reports dimensions/codec/HDR format →
   proxy generates → preview uses the proxy; original untouched.
4. Missing-media flow: delete an asset file, reopen the project — clips
   load as missing, editing works, export of a timeline referencing the
   asset is blocked, an unrelated export is not; relink restores `ready`.
5. Copy-in: import from Files (copied, durable) and from the photo library
   (warning surfaced when copy is impossible).
6. Schema v4 round-trip on device: v3 project from Phase 0 opens, migrates,
   saves, and reopens identically; a future-version fixture opens read-only.
7. Waveform peaks on iOS for an audio asset; Android shows no waveform
   (typed unsupported), not a fabricated one.

## Reproducing the validation

```bash
git checkout feature/avira-phase1-timeline-engine
pnpm install --frozen-lockfile   # pnpm 9.12.0
pnpm test && pnpm check
pnpm exec eslint . --max-warnings=20
pnpm build
c++ -std=c++17 -I native/avira-media-core/include \
  native/avira-media-core/src/avira_media_core.cpp \
  native/avira-media-core/tests/conformance.cpp -o /tmp/avira-conformance
/tmp/avira-conformance
```
