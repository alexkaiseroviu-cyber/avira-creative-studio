# A.V.I.R.A. Creative Studio — Phase Tracker

**Last updated:** 2026-12-08  
**Branch:** `migration/no-expo-phase-2-rn-bridge-adapter`  
**PR #66:** draft, open, mergeable_state **dirty**

Status values: `done` | `in_progress` | `blocked` | `not_started`

---

## Phase 1 — Repository recovery & architecture audit

| Item | Status | Evidence |
|------|--------|----------|
| Full subsystem audit + docs | **done** | `docs/AVIRA_MASTER_AUDIT.md`, `docs/AVIRA_ARCHITECTURE.md` |
| Preserve existing work | **done** | No force-push / reset |
| Branch reconcile with main | **blocked** | See Phase 2 |

---

## Phase 2 — Branch reconciliation & baseline green

| Item | Status | Notes |
|------|--------|-------|
| Resolve PR #66 conflicts with main | **blocked** | `update_pull_request_branch` → **merge conflict** (2026-12-08) |
| Vitest + tsc on reconciled tip | **not_started** | Blocked on B1 |
| Bare Android / iOS CI green | **not_started** | Blocked on B1 |
| PR body updated with audit + conflict evidence | **in_progress** | Interactive PR update form pending user submit |

### Conflict evidence (verified)

- Updating the PR branch from current `main` failed with an explicit **merge conflict**.
- Main tip tree `9a54286b27b3e2ebbed55d5795f74179d1d09590` still contains EAS/native-prebuild workflows this branch deletes:
  - `.github/workflows/eas-build.yml`
  - `.github/workflows/eas-update.yml`
  - `.github/workflows/native-build.yml`
  - plus `quality.yml` / `restore-lockfile.yml`
- Migration branch removes those and adds `bare-native-build.yml`.
- Additional likely conflicts: `package.json` (main `main: expo-router/entry` vs migration `index.js`), `babel.config.js`, `metro.config.js`.

### Resolution rules (required)

1. Merge `main` into this branch (or rebase carefully); never discard migration commits.
2. **Workflows:** keep migration outcome (no EAS cloud build/update; bare native CI only), unless main has non-Expo quality improvements worth porting.
3. **Entry / package.json:** keep migration `index.js` + RN tooling; do not restore `expo-router/entry` as sole entry.
4. Port legitimate product fixes from main that are not Expo-CI related.
5. Push resolved tip; re-run CI until mergeable and green.

**Environment note:** Full git clone of this repo failed in the audit sandbox (I/O errors). Conflict resolution needs a full git client (local or CI) with write access.

---

## Phase 3 — Expo removal (runtime)

**Do not start until Phase 2 is green.** Follow `docs/EXPO_REPLACEMENT_MATRIX.md`.

| Track | Status |
|-------|--------|
| Navigation: expo-router → React Navigation | **not_started** |
| Entry/Metro/Babel fully non-Expo | **in_progress** |
| Image / picker / file-system | **in_progress** (source; device verify pending) |
| Linking / OAuth / secure-store / notifications / etc. | **not_started** |
| Remove Expo packages / scripts / eas.json | **not_started** |

---

## Phase 4 — Native media verification

| Item | Status |
|------|--------|
| Compile AVIRAMediaCore both platforms | **not_started** |
| Export / cancel / progress on device | **not_started** |
| Picker + durable storage on device | **not_started** |
| iOS composition player lifecycle | **not_started** |
| Android capability honesty | **not_started** |

---

## Phase 5 — Product completeness & release

| Item | Status |
|------|--------|
| Editor parity | **in_progress** |
| Project persistence | **in_progress** |
| Store release gate | **not_started** |

---

## Blockers

| ID | Blocker | Resolution |
|----|---------|------------|
| B1 | Merge conflict with main | Explicit merge with rules above |
| B2 | No green bare-native CI on tip | After B1 |
| B3 | Expo still required for nav/APIs | After B2, matrix execution |
| B4 | Audit sandbox cannot full-clone repo | Resolve conflicts outside this environment |

---

## SHAs

| Ref | SHA |
|-----|-----|
| Migration head (Phase 1 docs) | `42d49237ad1da71937bc142d13bfd2ece2498bd8` |
| PR base main (at open) | `14099b26cd3a4fe3b7954556fcc434c1afe91727` |
| Main tree at audit | `9a54286b27b3e2ebbed55d5795f74179d1d09590` |
