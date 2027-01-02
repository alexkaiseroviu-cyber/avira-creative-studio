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
