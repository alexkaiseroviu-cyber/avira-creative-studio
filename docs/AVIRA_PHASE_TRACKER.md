# A.V.I.R.A. Creative Studio — Phase Tracker

**Last updated:** 2027-01-02
**Tracking issue:** [#64](https://github.com/alexkaiseroviu-cyber/avira-creative-studio/issues/64)
**Integration:** PR #107 merged (`aa65b97`); PR #108 (`migration/reconcile-105-onto-main`) open on top of `main`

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
- Multi-track compositing, transitions UI, audio tracks, captions, effects (Phase 11)
