# A.V.I.R.A. Creative Studio — Phase Tracker

**Last updated:** 2027-01-02
**Tracking issue:** [#64](https://github.com/alexkaiseroviu-cyber/avira-creative-studio/issues/64)
**Integration:** PR #107 merged (`aa65b97`); PR #109 (Phase 10) merged (`20a0377`); Phase 11 (SF Symbols iconography) on `feat/phase-11-sf-symbols`

Status values: `done` | `in_progress` | `blocked` | `not_started`

---

## Native Apple migration (issue #64)

| Slice | Item | Status |
|------|------|--------|
| — | Android retirement | **done** (PR #81 merged) |
| 1 | SwiftUI app shell | **done** (PR #107 merged; `SceneDelegate` boots `AVIRAShellView` by default, legacy React Native shell is opt-in via `-AVIRALegacyReactNative`) |
| 2 | Swift data layer (models, reducer, compiler, integrity) | **in_progress** (PR #108 open; render graph, timeline reducer, project factory, keyframe evaluation, media jobs, media resolvers integrated and covered by Swift tests; CI verification tracked on the PR) |
| 3 | Create + video editor read path | **done** for create/open/import/playback/export (PR #107 merged and simulator-verified); **in_progress** for full editing controls (clip move/trim UI and undo/redo are reducer-tested but not exposed in the editor yet) |
| 4 | Assets / PhotoKit / proxy | **in_progress** (proxy pipeline, durable file-store import, persisted media-job core on PR #108; PhotoKit import + job-queue shell wiring pending) |
| 5 | Native export path | **in_progress** (AVFoundation export integrated and simulator-exercised via photo export; true video export round-trip on device pending) |
| 6 | Photo and wallpaper editors | **done** for native SwiftUI editors on main (PR #107); device-resolution wallpaper export verification pending |
| 7 | OAuth + feedback settings | **done** for native ASWebAuthenticationSession OAuth, callback parser, Keychain storage, and feedback settings (PR #107 merged) |
| 8 | Remove Expo / React Native / Metro | **not_started** (blocked on slices 2–5 completion and rule 8 verification) |

## Product foundation (already on main)

| Item | Status |
|------|--------|
| Phase 1 timeline engine, schema v4, local repository | **done** (TypeScript, unit-tested) |
| Photo editor vertical slice | **done** (TypeScript + native `renderPhoto`) |
| Wallpaper studio foundation | **done** (model + single-image export gate) |
| iOS composition player / export matrix | **done** in source; **simulator-exercised** via PR #107 UI tests; **not device-verified** |
| React Native host in `ios/` | **done**; legacy opt-in entry point, no longer the default launch path |

## Blockers

| ID | Blocker | Resolution |
|----|---------|------------|
| B1 | ~~SwiftUI shell is opt-in, not the shipped entry~~ | **Resolved by PR #107** (`SceneDelegate.nativeShellEnabled` default true) |
| B2 | No physical-device runtime evidence; simulator UI tests now run in CI | Physical-device test matrix for media/export and App Store archive |
| B3 | Expo/RN still present for the legacy opt-in shell | Remove only after slices 2–5 native parity and rule 8 |

## Verification rule

A successful compile is necessary but insufficient. Media correctness, persistence, permissions, lifecycle behavior, and user workflows require dedicated tests and runtime evidence. PR #107 passed all four required checks (Quality Gate, Swift package tests, iOS simulator build + UI tests, CodeQL) on `fd1aa54`; PR #108 must pass the same checks before merge.

---

## Phase 10 — Media Job Orchestration, Native Timeline Editor, Video Pipeline CI, Wallpaper Studio, Privacy & Release Gates

**Status:** Completed in simulator CI; physical-device validation pending.

| Deliverable | Status | Notes |
|-------------|--------|-------|
| Media Job Queue orchestration with Assets tab integration (import, proxy generation, job persistence) | **done** (simulator-verified) | Persisted job core in `AVIRAStudioCore`; Assets tab shows `assets-media-jobs-section`; simulator UI test `testPhase10AssetsMediaJobsVideoTimelineExportAndWallpaper` exercises the flow |
| Native Video Timeline Editor fully wired to `AVIRATimelineReducer` (undo/redo/snap/import/export) | **done** (simulator-verified) | All five toolbar controls present and exercised in CI UI test; reducer commands covered by Swift unit tests |
| End-to-end video pipeline test (seeded H.264 fixture → timeline → export sheet) | **done** (simulator CI) | Deterministic 2s 320×240 H.264 fixture generated via `AVAssetWriter` in CI; seeded via `-avira-seed-video`; timeline clip appears, export sheet opens, screenshots captured |
| PhotoKit `.addOnly` permission policy for Photo Library (least-privilege write-only) | **done** (code) | `Info.plist` declares `NSPhotoLibraryAddUsageDescription`; no read access requested; verified in source |
| Wallpaper Studio undo/persistence/cancel flows | **done** (simulator-verified) | `wallpaper-editor-undo`/`redo` controls verified in CI UI test; versioned local persistence with corruption validation already implemented |
| PrivacyInfo.xcprivacy disk space declaration (`NSPrivacyTrackingDomains` not used; `NSPrivacyCollectedDataTypes` includes `diskSpace` for export cache) | **done** (code) | Declaration present; requires final audit against actual data flows before submission |
| CI & simulator UI verification (bare-native-build.yml generates video fixture, runs new Phase 10 test) | **done** | Video fixture step added; `TEST_RUNNER_AVIRA_VIDEO_FIXTURE_PATH` env passed; new test runs in matrix |
| Physical-device testing requirements documented (media playback, export, thermal, battery, permission prompts) | **documented** | Listed as remaining gates in `AVIRA_STORE_RELEASE_GATE.md` and `TODO.md` |
| Phase 11 recommendations (multi-track compositing UI, transitions, audio tracks, captions, effects) | **planned** | Outlined in `TODO.md` and migration inventory; not started |

**Verification evidence (simulator CI):**
- `bare-native-build.yml` generates deterministic video fixture via inline Swift `AVAssetWriter` script (zero external deps)
- `AVIRAUITests.swift` `testPhase10AssetsMediaJobsVideoTimelineExportAndWallpaper` exercises Assets→Projects→Timeline→Export→Wallpaper flow
- Screenshots `06-assets-media-jobs`, `07-video-timeline-edited`, `08-video-export-sheet`, `09-wallpaper-studio` uploaded as artifacts
- All Swift package tests in `AVIRAStudioCore` pass (reducer, render graph, codec, media store, integrity)

**Remaining for release readiness (not Phase 10 scope):**
- Physical-device media playback/export validation (codec, thermal, battery, real PhotoKit prompts)
- Signed distribution archive + TestFlight internal testing
- App Store Connect metadata, privacy declarations final audit, reviewer notes
- Multi-track compositing, transitions UI, audio tracks, captions, effects (Phase 12)

---

## Phase 11 — Apple SF Symbols Integration, Native Iconography Standardization & Visual Consistency

**Status:** Implemented; simulator CI verification recorded on the Phase 11 pull request. Physical-device rendering pending.

| Deliverable | Status | Notes |
|------|--------|-------|
| Complete icon inventory of the active native interface (~50 distinct SF Symbols across 7 view files + design system) | **done** | Audited every `Image(systemName:)`, `Label(systemImage:)` call site in `ios/AVIRA/**`; no emoji-as-icons found; legacy Ionicons/RN SVG usage confirmed unreachable from the SwiftUI launch path |
| Centralized semantic catalog `AVIRASymbol` (Swift package) | **done** | `native/AVIRAStudioCore/Sources/AVIRAStudioCore/AVIRASymbolCatalog.swift`; semantic cases, per-case symbol name, availability fallback, VoiceOver label, decorative flag, category |
| Reusable `AVIRASymbolView` + `AVIRASymbolResolver` + `AVIRASymbolAudit` | **done** | `ios/AVIRA/DesignSystem/AVIRASymbols.swift`; availability-aware fallback, decorative handling, zero-literal rendering |
| All raw `Image(systemName: "…")` literals removed from `ios/AVIRA/**` | **done** | Every glyph resolves through the catalog (verified by repo search: 0 raw literals remain) |
| Brand-mark correction: `square.on.rectangle.rotated` replaced with original vector artwork | **done** | `AVIRAKineticPrismArtwork` (shared facet geometry, two palettes); `AVIRAPrismMark` and `AVIRANativePrismMark` both render it; VoiceOver previously announced the system glyph, now correctly labeled/hidden |
| Symbol selection corrections | **done** | Timeline reorder `arrow.up/down` → `arrow.left/right` (earlier/later in time); rotate buttons gained `rotate.left`/`rotate.right`; status/job/failure glyphs standardized |
| Availability verification at deployment target iOS 16.4 | **done** | All names verified against SF Symbols release data (≤ 4.1) except `photo.badge.plus` (5.0 / iOS 17) which declares the `photo.on.rectangle` fallback |
| Package tests for every mapping (structural + runtime `UIImage`/`NSImage` resolution) | **done** | `AVIRASymbolCatalogTests` runs on macOS and iOS Simulator CI jobs |
| Runtime diagnostics screen `-AVIRASymbolDiagnostics` + UI test asserting `MISSING 0` | **done** | `AVIRASymbolDiagnosticsView` renders every catalog symbol live; `testPhase11SymbolCatalogResolvesOnSimulatorRuntime` fails CI on any unresolved mapping |
| Iconography standard document | **done** | `docs/AVIRA_ICONOGRAPHY_STANDARD.md` |
| Pro Darkroom visual direction | **preserved** | No palette, gradient, or typography changes beyond the brand-mark artwork correction |

**Remaining (not Phase 11 scope):**
- Physical-device rendering of the icon system
- Legacy RN icon infrastructure retirement (see the standard's "Legacy icon dependencies remaining" section; blocked on issue #64 rule 8)

---

## Phase 12 — Professional Creative Effects, Color Grading, Transitions & Motion Engine

**Status:** Implemented; rendered in preview and export; verified by package tests and the CI simulator export test (frame-level render proof). Physical-device verification pending.

| Deliverable | Status | Notes |
|------|--------|-------|
| Native video renderer for effects/grades/keyframes/transitions (`AVIRATransitionCompositor`, custom Core Image `AVVideoCompositing`) | **done** | One renderer attached to both the AVPlayerItem and the AVAssetExportSession — preview/export parity by construction |
| Per-clip color grade rendered (exposure/contrast/saturation/temperature) | **done** | Previously diagnostic-only `colorGradeNotRendered`; diagnostic removed |
| Timeline transitions rendered (cross dissolve, fades, dips, wipes, zoom, blur + easing) | **done** | Previously diagnostic-only `transitionsNotRendered`; outgoing source extended into the window; unsupported types fall back explicitly |
| Keyframes rendered: opacity, scale, rotation, position (Core Image per frame), volume (audio mix ramps) | **done** | Previously diagnostic-only `keyframesNotRendered` |
| Per-clip effect stack (vignette, film grain, gaussian blur, sharpen, bloom) with order/enable/bypass/remove | **done** | New optional schema field, backward-compatible decode; reducer actions added |
| Audio: volume keyframes and transition cross-fades via `AVMutableAudioMix` | **done** | Mix attached to player item and export session |
| Photo adjustments extended (tint, highlights, shadows, vibrance, sharpness, clarity) | **done** | Rendered in preview and full-resolution export via the same engine |
| Photo creative effects stack (vignette, film grain, bloom, glow, gaussian blur, chromatic aberration, halation, monochrome) | **done** | Ordered, intensity-rated, enable/bypass, reorder, remove |
| Filter library (21 presets / 10 categories, intensity-blended, editable) | **done** | Presets stored as recipes; distinctness enforced by test |
| Photo editor effects workspace + looks library UI | **done** | Grouped Light/Colour/Detail adjustments, effect rows, category picker, before/after via undo; Pro Darkroom identity preserved |
| Timeline clip inspector (grade sliders, transition picker + duration, effect stack, keyframes) | **done** | All edits route through `AVIRATimelineReducer` (undo/redo/persistence/revision) |
| Frame-level render proof test (export → decode frames → transition/grade changed pixels) | **done** | `AVIRAPhase12ExportTests`; runs in the CI simulator job |
| Effects & rendering standard document | **done** | `docs/AVIRA_EFFECTS_RENDERING_STANDARD.md` |
| RGB curves / tone curves / HSL / selective color / split toning / LUT | **not implemented** | Explicitly documented; no placeholder controls |
| Wallpaper effects, masking/compositing layers, object tracking | **not implemented** | Next slices; documented in the standard |
