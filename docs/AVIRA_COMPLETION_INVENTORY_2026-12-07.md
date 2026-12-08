# AVIRA Completion Inventory — 2026-12-07

Verified against live `main` at **14099b2** ("Harden Metro URL rewriting for
inline source maps"), fetched 2026-12-07 ~18:50 EST for the full-completion
mandate. This document distinguishes three verification levels honestly:
**implemented-in-source**, **CI-verified** (compiled / unit-tested), and
**device-verified**. Nothing in AVIRA is device-verified yet: physical-device
testing is parked by the user's 2026-12-07 decision, and the 19-check device
checklist (7 Phase 0, 7 Phase 1, 5 PR #56) remains the gate.

## Live GitHub state at audit time

| Item | State |
|---|---|
| `main` head | `14099b2` — 8 commits past `fccc8e2`: PR #62 merge (`7cfa146`) + 5 EAS-update/Metro source-map commits (`a30e69e`, `eccdc47`, `5a8b92e`, `70a584f`, `14099b2`) |
| PR #62 zero-scroll navigation | **Merged** into main (`7cfa146`). Bottom bar on phones, vertical rail ≥760pt wide / landscape ≥620pt; Create screen de-scrolled. Editor tool-dock adaptation was explicitly a follow-up slice in #62. |
| PR #61 Kinetic Prism identity | **Merged** (`fccc8e2`): in-app three-plane prism, sector marks for wallpaper/photo/video. Launcher/adaptive/splash raster assets NOT regenerated. |
| PR #60 Wallpaper composition | **Merged** (`37e350f`): composition document model + layer ops + undo/redo + tests. Model only — see Wallpaper below. |
| PR #57 OLED-neutral colour system | **Merged** (`0b4316f`). |
| PR #56 Professional editors | **Merged** (`1da6943`). |
| PR #55 Professional Photo Engine | **Open**, base `0c4beb7` (Phase 1), head `c1c751c`. See recovery decision below. |
| PR #58 iOS Media Module Recovery | **Open, draft**, base is the PR #55 branch (not main), head `dd2dfdf`. See recovery decision below. |
| PR #59 Kinetic-Prism identity + audit | **Open**, base `1da6943` (stale), head `c21abba`. See recovery decision below. |

Local baseline on `14099b2` before any completion changes:
`pnpm test` **172 passed, 1 skipped** (23 files passed, 1 skipped);
`tsc --noEmit` clean; `eslint . --max-warnings=20` **0 errors, 13 warnings**.

## PR recovery decisions (no blind merges)

### PR #55 — do NOT merge or cherry-pick wholesale
- Its TS photo engine (`features/photo/engine.ts`) calls native methods
  `renderPhotoPreview`, `renderPhotoFull`, `exportPhoto`,
  `getPhotoCapabilities`, `cancelPhoto`. **None of these exist** in main's
  `AVIRAMediaCore` on either platform (main registers a single
  `renderPhoto`). Adopting the TS engine without its native pipelines would
  ship calls to non-existent bridge methods.
- Its iOS module change **deletes ~537 lines** of
  `AVIRAMediaCoreModule.swift` (the damage PR #58 exists to repair).
- Its richer adjustment model (19 keys, HSL, curves, masks, layers) has no
  native renderer in main: iOS `renderPhoto` implements exactly exposure EV,
  brightness/contrast/saturation (`CIColorControls`), and temperature
  (`CITemperatureAndTint`); Android mirrors that set. Adding those controls
  to the UI/model without native rendering would be mock functionality.
- Useful, safe residue: the *contract discipline* in its `engine.ts`
  (`normalizeRenderResult` validating native output) is already matched by
  main's `validateExportResult` / `registerCompletedExport` and
  `validateProbeResult`. Nothing else is recovered in this pass; the
  remaining PR #55 scope is recorded as **deferred native work** below.

### PR #58 — superseded by main, nothing to recover
- Its only delta over PR #55 besides restoring the iOS module is `local://`
  resolution in `AVIRAPhotoPipeline.resolveURL`. Main already implements the
  identical resolution in `AVIRAMediaCoreModule.mediaURL(_:)` (Phase 0,
  lines ~1331): `local://` resolves to the durable Documents directory, and
  `renderPhoto` routes both source and output through `mediaURL` /
  `exportURL`. The separate `AVIRAPhotoPipeline.swift` file does not exist
  in main's architecture (single-module design is canonical).

### PR #59 — partially superseded; recover the portable pieces
- Superseded: its `AviraMicroMark` sector rework and brand geometry — main
  already ships the Kinetic Prism via PR #61, including per-sector marks
  (`AviraSectorMark`) with reduced-motion-aware reveal.
- Recovered in this completion pass (adapted, not cherry-picked, because
  PR #59's `_layout.tsx` floating-mark mounting would duplicate the sector
  marks the editors already render in their headers):
  - `resolveAviraSector(pathname)` route mapping in `constants/brand.ts`,
    with PR #59's unit tests (`tests/avira-identity.test.ts`).
  - The editable SVG master `assets/branding/avira-kinetic-prism.svg`.
  - A route-driven `AviraRouteMark` component that renders the studio
    MicroMark outside editors and the correct `AviraSectorMark` inside
    them, wired into the Create screen and all three editor headers
    (replacing hard-coded sector literals; rendered output is unchanged).
- Not recovered: PR #59's audit document (its baseline `1da6943` is stale;
  this inventory supersedes it) and its logo brief rewrite.

## Feature inventory

### Video engine — implemented-in-source, CI-verified, NOT device-verified
- Rational timebase timeline, trim/split/move, keyframes (opacity + volume,
  hold + Bézier in the model), text clips, undo/redo: TS model + compiler
  (Phase 1, PR #54). CI-verified by unit tests.
- RenderGraph compiler → `CompositionSpec`; native `buildComposition` on
  iOS and Android validates/builds the composition.
- Composition **playback**: iOS only (`AVIRACompositionPlayerView` +
  `compositionPlayerLoad/SetPlaying/Seek`, single video track, no layers —
  the editor gates eligibility and labels other timelines
  "COMPOSITION PREVIEW UNAVAILABLE IN THIS BUILD"). **Android: no
  composition player** — honestly reported (`compositing: false` in
  Android `getCapabilities`; TS fallback surfaces unavailable state).
- Composition **export**: iOS — multi-clip, layered tracks, static
  transforms, opacity/volume ramps, cross-dissolve. Android — sequential
  clips on one video track + mixed audio at unity gain (Media3
  Transformer). The TS support matrix (`export-support.ts`) blocks, with
  reasons, anything a platform cannot render: text overlays (both),
  colour grades (both), Android layers/transitions/keyframes/gain/
  transforms, iOS transform keyframes and Bézier easing. Blocked beats
  silently-wrong output.
- Legacy single-clip export (`exportProject`) on both platforms, gated by
  `canUseNativeSingleVideoExport`.
- Export safety: atomic temp-file-then-rename in native code; TS
  `registerCompletedExport` refuses cache-storage URIs, non-positive
  durations, and missing/empty files before an asset is registered. An
  export is never reported successful without a validated output file.
- Proxy generation + cancellation, preview frame extraction, waveform
  peaks, media probe, missing-media detection + relink, persistent job
  queue (serial, in-memory execution with persisted job records),
  batch export. All CI-verified in source; **none device-verified**.
- Unsupported / deferred: HDR export (reported unsupported, never
  inferred), Android composition playback, composition-export text
  rendering, composition-export colour grades, background (out-of-process)
  export execution.

### Photo engine — implemented-in-source (subset), CI-verified, NOT device-verified
- Non-destructive document: 5 adjustments (exposure, brightness, contrast,
  saturation, warmth→temperature), 4 presets, crop presets, 90° rotation,
  zoom centre-crop. Full-resolution native render (`renderPhoto`):
  Core Image on iOS, Bitmap/ColorMatrix on Android, atomic write to
  durable storage, JPEG q0.92 (iOS). Photo-library save via native
  `saveToPhotoLibrary` with add-only permission.
- **Not implemented** (PR #55 scope, deferred): highlights/shadows/whites/
  blacks, vibrance, clarity/dehaze, tint, HSL mixer, tone curves,
  selective/masked edits, layers, perspective/straighten, flip. The editor
  does not present controls for any of these.

### Wallpaper — implemented-in-source, CI-verified, NOT device-verified
- Independent workflow (own document, repository, editor route) on the
  legacy single-image model: device presets (iPhone 1320×2868, Android
  1440×3120, tablet 2048×2732), parallax overscan ×1.1 width, safe-zone
  overlay, dark/light lockscreen preview, panel-exact render via the
  photo pipeline (never upscales; reports `belowPanelResolution`
  honestly), save-to-photos with honest "apps cannot set the system
  wallpaper" copy. Live wallpaper is not offered (no iOS API).
- PR #60 composition model (typed image/text/shape/gradient/adjustment
  layers, ops, undo/redo) existed **only as a model + its own test** —
  no production code consumed it. This completion pass wires it in as the
  editor's composition record and adds an export gate
  (`getWallpaperCompositionExportSupport`): the native renderer renders
  exactly one plain image layer, so compositions containing additional
  or non-image layers, masks, non-normal blend modes, or non-unity
  opacity are **blocked with reasons** instead of being silently dropped
  at export. Rendering those layers natively remains deferred work.
- Not implemented: gradient/text/shape rendering, original (non-imported)
  canvas creation, native masks/blend modes.

### Interface & identity — implemented-in-source, CI-verified
- Zero-scroll primary navigation (PR #62, merged): fixed bottom bar /
  vertical rail, viewport-fit Create screen. Projects and Assets remain
  scrollable collections by design; editor screens scroll their tool
  panels (photo/wallpaper) — the #62 follow-up slice (editor tool-dock
  adaptation) is **not** done.
- Kinetic Prism in-app identity (PR #61) + route-aware sector resolution
  and SVG master (recovered from PR #59 in this pass).
- **Raster identity assets are still the pre-prism files**:
  `assets/images/icon.png` (1024×1024), `android-icon-*.png`,
  `splash-icon.png`, `favicon.png` predate the prism direction and were
  flagged as a separate binary-asset pass by both PR #61 and PR #59.
  They are consistent with `app.config.ts` paths but do not depict the
  Kinetic Prism. Regenerating them is a design-asset task, recorded here
  as incomplete rather than silently substituted.
- Reduced-motion support: `useAviraReducedMotion` gates the sector-mark
  reveal and brand animations.
- Loading/empty/error/success states exist in editors, Assets, Projects,
  and the `/dev/capabilities` harness.

### Native bridge audit — this pass
- Registration parity: iOS and Android both register `getCapabilities`,
  `renderPreview`, `prepareProxy`, `cancelProxy`, `exportProject`,
  `cancelExport`, `exportComposition`, `renderPhoto`,
  `saveToPhotoLibrary`, `probeMedia`, `extractWaveformPeaks`,
  `buildComposition`, and events `onProxyProgress` / `onExportProgress`.
  iOS additionally registers the composition-player functions and view
  (Android has none — JS treats them as optional and the editor labels
  playback unavailable there). A contract test
  (`tests/native-bridge-contract.test.ts`) now pins this parity so a
  future platform-only registration fails CI instead of drifting.
- Capability honesty: Android reports `compositing: false`; iOS reports
  `compositing: true` (player + composition export implemented in source,
  compile-verified only). `summarizeCapabilities` never upgrades a flag
  past "compiled" without a probe run.
- Errors: native errors carry `aviraCode` + `recoverable`; TS normalises
  them into `NativeMediaErrorEnvelope`. Cancellation routes through
  `cancelProxy` / `cancelExport` keyed by `operationId`; an already-aborted
  signal never starts native work.
- Fallbacks: `unavailableNativeMediaEngine` throws or returns typed
  `{supported: false, reason}` results — it never fabricates success.

### Expo / EAS configuration — verified, unchanged
- `app.config.ts`: owner `velvetcircuit`, slug `avira`,
  `extra.eas.projectId` **`caa7fb62-139d-4d27-ad8e-16e4c99fcb0a`**, and
  `updates.url` `https://u.expo.dev/caa7fb62-139d-4d27-ad8e-16e4c99fcb0a`
  — the two agree; the ID was **verified, not replaced or invented**.
- Bundle ID / Android package: `space.manus.avira.t109812631863021`
  (derived in config); scheme derived from it. iOS `supportsTablet: true`.
- `eas.json`: development (dev client, internal), preview, production
  (auto-increment, store / app-bundle), and development-simulator
  profiles present. No secrets in either file; no `EXPO_TOKEN` anywhere
  in source. Native autolinking points at `./modules`
  (`expo.autolinking.nativeModulesDir`), keeping
  `modules/avira-media-core` canonical.
- Workflows: `quality.yml` (tsc, lint ≤20 warnings, tests, CodeQL
  high/critical gate, OSV, pnpm audit, web export smoke, server build),
  `native-build.yml` (Android + iOS simulator compiles on PRs to main),
  `eas-update.yml`, `eas-build.yml`, `restore-lockfile.yml`.

### Security & stability — reviewed
- No secrets in source or config; server-only keys are kept out of the
  serialized Expo config by construction (see `app.config.ts` comment).
- Media lives in durable app storage (`local://avira/…` → Documents /
  filesDir); exports are atomic; preview cache is capped and pruned
  (24 files, iOS Phase 0). Cache-storage export URIs are rejected.
- Photo-library access is add-only. No paid services added.

## Remaining physical-device tests (the honest final gate)
The consolidated 19-check checklist (Phase 0 ×7, Phase 1 ×7, PR #56 ×5)
via a development build and `/dev/capabilities`, starting on iPhone 15:
decode/preview probes, single-clip export incl. kill-mid-export, proxy
dimensions and proxy-vs-export cancellation isolation, exports surviving
a cache purge, 24-file preview cap, SDR/HDR reporting, sequential
multi-import, composition playback + export on iOS, Android composition
export subset, photo full-res render, wallpaper panel-size render.
Check 9 (A/V drift < 1 frame over 60 s) remains blocked on device
composition-playback measurement. Until these run, every feature above
is **CI-verified, not device-verified**.
