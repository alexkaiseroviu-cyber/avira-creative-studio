# A.V.I.R.A. Creative Studio — Phase Tracker

**Last updated:** 2026-12-08  
**Branch:** `migration/no-expo-phase-2-rn-bridge-adapter`  
**PR #66:** draft, open — still **dirty** on GitHub until merge commit is pushed

Status values: `done` | `in_progress` | `blocked` | `not_started`

---

## Phase 1 — Repository recovery & architecture audit

| Item | Status |
|------|--------|
| Full subsystem audit + docs | **done** |
| Preserve existing work | **done** |
| Branch reconcile with main | **in_progress** (resolved locally; push blocked) |

---

## Phase 2 — Branch reconciliation & baseline green

| Item | Status | Notes |
|------|--------|-------|
| Resolve conflicts with main | **done locally** | Merge commit `4a57028` in sandbox; conflicts resolved |
| Publish merge commit to origin | **blocked** | No git credentials in agent environment for `git push` |
| Port main product files via API | **done** | brand.ts, identity test, bridge contract test, wallpaper export test |
| Vitest + tsc on reconciled tip | **not_started** | Needs published merge tip |
| Bare Android / iOS CI green | **not_started** | Needs published merge tip |

### Local merge resolution (verified)

Conflicts and outcomes:

| Path | Resolution |
|------|------------|
| `.github/workflows/eas-build.yml` | **Deleted** (migration keeps bare-native CI, not EAS) |
| `app/(tabs)/create.tsx` | **Ours** — `@/lib/navigation/router` |
| `app/editor/photo.tsx` | **Ours** — RN Image + native picker paths |
| `app/editor/video.tsx` | **Ours** — zero-scroll panel editor UI |
| `app/editor/wallpaper.tsx` | **Ours** — migration imports |
| `constants/brand.ts` | Merged comment without “Expo Router” wording |

Clean merges from main retained: branding SVG/components, wallpaper render export gate, completion inventory doc, native bridge + wallpaper export tests.

### Required human action

```bash
# On a machine with GitHub auth and the local merge:
cd /tmp/avira-finish   # or re-merge following the same rules
git log -1 --oneline   # expect merge(main) commit
git push origin migration/no-expo-phase-2-rn-bridge-adapter
```

After push: confirm PR #66 is no longer dirty, then run `pnpm test`, `pnpm check`, and bare-native CI.

---

## Phase 3 — Expo removal (runtime)

**Do not start until Phase 2 is green.** Follow `docs/EXPO_REPLACEMENT_MATRIX.md`.

| Track | Status |
|-------|--------|
| Navigation: expo-router → React Navigation | **not_started** |
| Entry/Metro/Babel fully non-Expo | **in_progress** |
| Image / picker / file-system | **in_progress** |
| Linking / OAuth / secure-store / notifications | **not_started** |
| Remove Expo packages / scripts / eas.json | **not_started** |

---

## Phase 4–5

Unchanged: native media verification and store release gates remain **not_started** / product work **in_progress**.

---

## Blockers

| ID | Blocker | Resolution |
|----|---------|------------|
| B1 | Merge commit not on origin | Authenticated `git push` of resolved branch |
| B2 | No green bare-native CI | After B1 |
| B3 | Expo still required for nav/APIs | After B2 |

---

## SHAs

| Ref | SHA |
|-----|-----|
| Remote tip (API ports) | see latest commits on branch |
| Local merge (sandbox) | `4a57028` |
| Main at merge | `9a54286` |
| PR base (at open) | `14099b26` |
