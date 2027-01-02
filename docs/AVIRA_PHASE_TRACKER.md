# A.V.I.R.A. Creative Studio — Phase Tracker

**Last updated:** 2026-12-27
**Tracking issue:** [#64](https://github.com/alexkaiseroviu-cyber/avira-creative-studio/issues/64)
**Branch:** `migration/issue-64-swift-data-layer` (integrates PR #83 and PR #105)

Status values: `done` | `in_progress` | `blocked` | `not_started`

---

## Native Apple migration (issue #64)

| Slice | Item | Status |
|------|------|--------|
| — | Android retirement | **done** (PR #81 merged) |
| 1 | SwiftUI app shell (opt-in) | **in_progress** (PR #83 integrated here; shipped entry remains React Native) |
| 2 | Swift data layer (models, reducer, compiler, integrity) | **in_progress** (this branch, PR #105) |
| 3 | Create + video editor read path | **in_progress** (PR #83 integrated here) |
| 4 | Assets / PhotoKit / proxy | **in_progress** (proxy pipeline, file-store import, and native job persistence core integrated; PhotoKit import + shell wiring pending) |
| 5 | Native export path | **in_progress** (AVFoundation export integrated; device validation pending) |
| 6 | Photo and wallpaper editors | **not_started** on main (draft PR #95) |
| 7 | OAuth + feedback settings | **not_started** on main (draft PR #96) |
| 8 | Remove Expo / React Native / Metro | **not_started** (blocked on slices 1–7) |

## Product foundation (already on main)

| Item | Status |
|------|--------|
| Phase 1 timeline engine, schema v4, local repository | **done** (TypeScript, unit-tested) |
| Photo editor vertical slice | **done** (TypeScript + native `renderPhoto`) |
| Wallpaper studio foundation | **done** (model + single-image export gate) |
| iOS composition player / export matrix | **done** in source; **not device-verified** |
| React Native host in `ios/` | **done**; still the default launch path |

## Blockers

| ID | Blocker | Resolution |
|----|---------|------------|
| B1 | SwiftUI shell is opt-in, not the shipped entry | Slice 1 review + later default-entry change |
| B2 | No iOS simulator/device runtime evidence on this Linux lane | Apple Native Core CI for Swift tests; device checks later |
| B3 | Expo/RN still required to launch | After slices 1–7 have native replacements |

## Verification rule

A successful compile is necessary but insufficient. Media correctness, persistence, permissions, lifecycle behavior, and user workflows require dedicated tests and runtime evidence.
