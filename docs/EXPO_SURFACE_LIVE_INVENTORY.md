# Expo surface — live inventory (migration branch)

**Branch:** `migration/no-expo-phase-2-rn-bridge-adapter`  
**Inventory date:** 2026-12-08  
**Companion:** `docs/EXPO_REPLACEMENT_MATRIX.md`

This is a source-level scan of remaining Expo usage. It does not claim runtime verification.

---

## Already moved off Expo Router

| Area | Status on this branch |
|------|------------------------|
| App entry | `index.js` → `AppRegistry` → `app/_layout` |
| Root layout | Uses `@/navigation/app-navigator`, not `expo-router` Stack |
| Screen routing | Custom navigator + `@/lib/navigation/router` |
| Editor/tabs imports | Prefer `@/lib/navigation/router` over `expo-router` |

**Phase 3 navigation work is partially done in source.** Remaining gap is verifying parity (deep links, OAuth params, back stack) on a bare native build — not starting router from zero.

---

## Remaining Expo imports in app source (scan)

| Module | Files |
|--------|-------|
| `@expo/vector-icons` (Ionicons) | `app/(tabs)/*`, editors, `settings/feedback`, `navigation/app-navigator` |
| `expo-audio` | `app/editor/video.tsx` (`useAudioPlayer`) |
| `expo-video` | `app/editor/video.tsx` (`useVideoPlayer`, `VideoView`) |
| `expo-symbols` | `components/ui/icon-symbol.tsx`, `icon-symbol.ios.tsx` |
| `expo-secure-store` | `lib/_core/auth.ts` |
| Comment only | `app/oauth/callback.tsx` (mentions expo-router in comment) |

---

## Still listed in package.json (may be unused or transitive)

`expo`, `expo-router`, `expo-asset`, `expo-constants`, `expo-document-picker`, `expo-file-system`, `expo-font`, `expo-haptics`, `expo-image`, `expo-image-picker`, `expo-keep-awake`, `expo-linking`, `expo-notifications`, `expo-splash-screen`, `expo-status-bar`, `expo-system-ui`, `expo-web-browser`, `expo-updates`, `expo-dev-client`, `@expo/metro-runtime`, `expo-build-properties`

Scripts still invoke Expo (`expo start`, `expo lint`, `expo export`).

---

## Recommended Phase 3 order (after merge is on origin + CI green)

1. **Icons** — replace `@expo/vector-icons` / `expo-symbols` with a non-Expo icon set or bundled fonts.
2. **Auth storage** — replace `expo-secure-store` with Keychain/Keystore RN package or native bridge.
3. **Video editor media** — replace `expo-video` / `expo-audio` with AVIRAMediaCore player + RN audio path where possible.
4. **Dead dependency purge** — remove packages with zero imports after the above.
5. **Scripts / config** — drop `expo` CLI scripts, `eas.json` plugins once nothing links them.

---

## Gate

Do not treat this inventory as “Expo removed.” Native builds and device runs are still required before closing the migration.
