# A.V.I.R.A. Creative Studio — Phase Tracker

**Last updated:** 2026-12-25  
**Branch:** integration/native-migration-completion  
**Tracking issue:** #64  

Status values: `done` | `in_progress` | `blocked` | `not_started`

---

## Current Integration State

The native SwiftUI application shell is the default entry point.  
Legacy React Native shell remains available only via explicit launch argument `-AVIRALegacyReactNative`.

Core native creative workflows (Photo Editor, Wallpaper Studio, Timeline/Video Editor, Project persistence, OAuth) are implemented in Swift/SwiftUI + AVIRAStudioCore and covered by unit + UI/E2E tests that run on iOS Simulator in CI.

Edge & Notch navigation system integrated.  
SPM caching integrated for Apple Native Core CI.

---

## Phase 0 — Baseline & Inventory

| Item | Status |
|------|--------|
| Full subsystem audit + architecture docs | **done** |
| Android retirement | **done** (PR #81 merged) |
| Native feature inventory | **done** |

---

## Phase 1 — Native App Foundation

| Item | Status |
|------|--------|
| SwiftUI shell as default entry point | **done** |
| Navigation, lifecycle, design system | **done** |
| Project file store + integrity | **done** |
| Keychain secure storage | **done** |
| URL routing + deep links | **done** |
| iOS Simulator UI + E2E CI | **done** |

---

## Phase 2 — Native Platform Services

| Item | Status |
|------|--------|
| OAuth (ASWebAuthenticationSession) + session restore | **done** |
| Photos / File import | **done** |
| Missing media recovery | **done** |
| Export eligibility + pipeline | **in_progress** (core implemented, quality profiles ongoing) |

---

## Phase 3 — Creative Engines

| Item | Status |
|------|--------|
| Core Image photo render engine + document | **done** |
| AVFoundation timeline composer + playback engine | **done** |
| Proxy pipeline | **done** |
| Wallpaper document + composition | **done** |
| Brush / canvas (edge navigation) | **done** |

---

## Phase 4 — Native Product Surfaces

| Item | Status |
|------|--------|
| Home / Projects / Create / Assets / Profile shell | **done** |
| Photo Editor full workflow (import, adjust, crop, undo/redo, export) | **done** |
| Wallpaper Studio | **done** |
| Timeline Editor (playback, scrub, import, missing media) | **done** |
| Edge & Notch navigation | **done** |
| Adaptive iPhone/iPad layouts | **in_progress** |

---

## Phase 5 — Retire Cross-Platform Infrastructure

| Item | Status |
|------|--------|
| React Native still present as opt-in legacy | **in_progress** (to be retired after final verification) |
| Expo / Metro remnants | **in_progress** |
| Quality gate (TypeScript, tests, audit) | **in_progress** |

---

## Phase 6 — Verification & Release

| Item | Status |
|------|--------|
| Unit + integration tests | **done** |
| Simulator E2E / UI tests | **done** |
| Physical device validation | **not_started** |
| Store readiness | **not_started** |

---

## Next Milestone

Merge this integration branch after CI is green.  
Then complete remaining export quality profiles, full React Native retirement, and adaptive layouts.

---

## Phase 2 — Unified Creative Engine (in progress)

**Started:** 2026-12-25

| Milestone | Status | Notes |
|-----------|--------|-------|
| M1 Architecture audit | **done** | Existing PhotoDocument, WallpaperDocument, TimelineProject, ProjectFileStore, Integrity, ExportPipeline, Render engines identified. Specialized documents preserved. |
| M2 Shared project foundation | **in_progress** | Added AVIRAProjectMetadata, AVIRAProjectCategory, AVIRAProjectSaveState, AVIRAUndoRedoStack. |
| M3 Editing operations & history | **in_progress** | UndoRedoStack available for adoption by documents. |
| M4–M8 | **not_started** | Rendering, integration, reliability pending verification. |

### Architecture decisions
- Preserve existing specialized documents (Photo, Wallpaper, Timeline) rather than force a single generic model.
- Introduce shared metadata envelope and undo/redo stack for consistent lifecycle and history.
- ProjectFileStore remains timeline-oriented for now; photo/wallpaper persistence continues via their existing paths until unified storage is justified.
