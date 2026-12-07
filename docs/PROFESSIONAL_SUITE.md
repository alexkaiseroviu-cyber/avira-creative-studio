# AVIRA Professional Suite Implementation

Status record for the professional editors implementation (photo,
video, wallpaper, media & export), executed against
`docs/AVIRA_PROFESSIONAL_VIDEO_EDITOR_SPEC.md` on top of Phase 0
(`docs/PHASE0.md`) and Phase 1 (`docs/PHASE1.md`). Branch:
`feature/avira-professional-suite-implementation`. Nothing in this
document claims device verification: no physical-device test has run
for any item below. Native changes are compile-gated by CI (Android
native compile + iOS simulator native compile jobs).

## Photo editor — implemented

- Real render pipeline (`features/photo/render.ts`): adjustment
  mapping (exposure/brightness/contrast/saturation/warmth), rotation
  normalisation, rotated-dimension and crop math (preset-aspect
  centred crop ÷ zoom, full resolution, never upscaled), and a native
  bridge that rejects honestly when the module is absent.
- Native `renderPhoto` in AVIRAMediaCore on both platforms:
  - iOS: ImageIO decode, Core Image rotation/crop/colour
    (`CIExposureAdjust`, `CIColorControls`, `CITemperatureAndTint`),
    JPEG 0.92 written temp → validated → renamed.
  - Android: sampled Bitmap decode, Matrix rotation, two-pass
    ColorMatrix colour, JPEG 92, temp → validate → rename.
- Native `saveToPhotoLibrary` on both platforms (iOS PHPhotoLibrary
  add-only; Android MediaStore `Pictures/AVIRA` on API 29+, typed
  unavailable below). No `expo-media-library` dependency was added —
  the sandbox could not rewrite the lockfile (`pnpm add` EPERM), and
  the existing native module covers the need.
- The editor's Apply button performs the render and reports the
  rendered size and the photo-library outcome truthfully.

## Wallpaper editor — implemented

- Device panel sizes in the model (iPhone 1320×2868, Android
  1440×3120, tablet 2048×2732) with parallax overscan (width × 1.1).
- `features/wallpaper/render.ts` builds a photo-pipeline render
  request cropped to the device aspect and downscaled to exact panel
  pixels; sources below panel resolution are flagged, never upscaled.
- Export renders at panel size and saves to the photo library. The UI
  states plainly that apps cannot set the system wallpaper directly
  (no public iOS API exists) — the user sets it from Photos.
- The previously nonfunctional **Layers** and **Live ready** controls
  were removed rather than left as dead UI; the underlying document
  fields remain only for restore compatibility of older saves.

## Video editor

### Model / compiler (implemented, unit-tested)

- Keyframes: `scale`, `rotation`, `volume` parameters join
  position/opacity; `hold` and cubic-Bézier interpolation join
  `linear` in TS evaluation, with per-parameter base values.
- Clip colour grade model (exposure/contrast/saturation/temperature,
  clamped ±100) and cross-dissolve transitions (duration clamped to
  the clip) with reducer actions and clamping.
- The RenderGraph compiler carries transforms, grade, and transitions
  into the composition spec; keyframes are sampled to native ramps
  (exact at keyframes, step points for hold, midpoint sample for
  Bézier). Cross-dissolve-in resolves as an opacity factor.
- C++ parity: `avira_cubic_bezier_easing` mirrors the TS easing;
  conformance is 47/47 (27 timing + 20 Bézier vectors).

### Composition playback (implemented on iOS, CI-compile pending)

- `AVIRACompositionPlayerView` (iOS): an `AVPlayer` whose item is an
  `AVMutableComposition` + `AVMutableAudioMix` built from the compiled
  preview spec — multitrack preview from ONE clock, replacing the
  dual-player + 0.25 s drift-correction path for eligible timelines.
- Eligibility is honest: single populated video track, no layered
  (overlapping) video. Layered timelines and Android keep the Phase 1
  preview paths and the "composition preview unavailable" labelling.
- Android composition player: **deferred** (cut list). No ExoPlayer
  composition view is shipped; nothing fakes it.

### Composition export (implemented, CI-compile pending)

- The Phase 0 single-clip gate is generalised by
  `features/media/export-support.ts`: a per-feature, per-platform
  matrix. The editor routes to the composition exporter only when
  every required feature is supported; otherwise the specific block
  reason is surfaced. Text timelines remain blocked on both
  platforms; colour grade is carried by the model/compiler/preview
  evaluation but is **blocked for video export on both platforms**
  rather than silently dropped.
- iOS `exportComposition`: per-segment `AVMutableVideoComposition`
  instructions (fit + position/scale/rotation transforms, opacity
  ramps, dissolve factors), `AVMutableAudioMix` volume ramps, atomic
  publish, export-domain progress/cancellation.
- Android `exportComposition`: Media3 Transformer `Composition` —
  one sequential video sequence (clipped items, `Presentation`
  fit) and one sequence per audio track. Per-clip gain is rejected
  natively as defence in depth (the TS matrix gates it first).
- Capability flags flipped only where code now exists: iOS
  compositing/audioMixing true; Android audioMixing true (multi-
  sequence export mixing), compositing stays false.

### Timeline UI (implemented)

- Px-per-second zoom (12–240) with controls; timeline width and
  ruler marks are generated from the actual duration (previously
  hard-coded 720 px and 0–12 s).
- Drag-to-move (body) and drag-to-trim (right-edge handle) with
  gesture-commit: gestures dispatch `CLIP_MOVED` / `CLIP_TRIMMED`
  only on release; sub-slop drags are taps (select). The math is in
  `features/timeline/drag.ts` and unit-tested.

## Cross-cutting

- **Persistent job queue**: job descriptors persist to AsyncStorage
  (`features/media/job-persistence.ts`); on launch, unfinished jobs
  restore — running jobs as interrupted/failed (never silently
  resumed), queued jobs as retryable. `MediaJobQueue.retryRestored`
  attaches a runner and re-queues exactly once. The editor wires
  persistence for its export jobs (descriptors carry project id +
  settings); restored failures surface in the existing job UI and
  the header Export button becomes Retry.
- **Missing-media relink**: `features/media/relink.ts` matches by
  content hash → size+duration (one-frame tolerance) → file name;
  ambiguity is flagged and one file is never assigned to two assets.
  The editor shows a relink bar when assets are missing; matched
  files are copied into durable storage and both the asset record
  and its clips are repointed.
- **Project bundle (.avira zip) import/export**: **deferred** (first
  item on the agreed cut list).
- **Loudness measurement**: **deferred** — no honest native path was
  available in this pass.
- **App identity**: bundle ID/scheme unchanged — changing them
  affects signing/EAS credentials whose values the owner has not
  provided. Flagged as an owner-input limitation, not done silently.

## Validation (local, this branch)

- `pnpm check` (tsc): pass.
- `pnpm exec eslint . --max-warnings=20`: 0 errors, 16 warnings —
  identical to the pre-existing baseline.
- `pnpm test`: 167 passed, 1 skipped (23 files). New suites:
  `tests/professional-editors.test.ts` (14),
  `tests/professional-video.test.ts`, and
  `tests/professional-media-systems.test.ts` (11).
- C++ conformance: 47/47 vectors pass.
- `pnpm build`: pass. `pnpm test:web`: pass — web export smoke test,
  9 routes, 20 HTML documents.
- Clean-copy `pnpm install --frozen-lockfile`: pass (run against the
  merged Phase 1 baseline during this work).

## Still required (device testing, all outstanding)

Everything in `docs/PHASE0.md` / `docs/PHASE1.md` checklists, plus:
composition preview actually playing multitrack timelines on iPhone/
iPad; composition export output inspection (transform geometry —
especially position/rotation sign conventions — opacity ramps,
dissolves, audio ramps) on both platforms; photo/wallpaper renders
and photo-library saves on device; relink and job-restore behaviour
across a real app kill.
