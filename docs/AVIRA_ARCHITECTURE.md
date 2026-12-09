# A.V.I.R.A. Creative Studio — Architecture Overview

**Branch:** `migration/no-expo-phase-2-rn-bridge-adapter`  
**Head SHA at audit:** `c6b66fb29fce0299a5aafb89628fed943d33e91d`  
**Companion:** `docs/AVIRA_MASTER_AUDIT.md`, `docs/AVIRA_PHASE_TRACKER.md`

---

## 1. System context

```
┌─────────────────────────────────────────────────────────────┐
│                     A.V.I.R.A. Client                        │
│  React Native 0.88 + (still mixed Expo runtime)             │
│  index.js → AppRegistry → app/_layout (expo-router tree)    │
│  Editors: photo / video / wallpaper                         │
│  Tabs: home, projects, create, assets, profile              │
└───────────────┬─────────────────────────────┬───────────────┘
                │ NativeModules               │ tRPC / HTTP
                ▼                             ▼
┌───────────────────────────┐   ┌─────────────────────────────┐
│  modules/avira-media-core │   │  server/ (Express + tRPC)   │
│  iOS: RCTEventEmitter     │   │  Drizzle + MySQL            │
│  Android: RN Java module  │   │  Auth, projects, media meta │
│  Processing: Swift/Kotlin │   └─────────────────────────────┘
└───────────────────────────┘
```

---

## 2. Client layers

| Layer | Path | Responsibility |
|-------|------|----------------|
| Entry | `index.js` | `AppRegistry.registerComponent` → `app/_layout` |
| Routes / screens | `app/` | expo-router file routes (tabs, editors, oauth, settings, dev) |
| UI components | `components/` | Shared UI |
| Feature modules | `features/` | Editor logic, media workflows, project factories |
| Lib / adapters | `lib/` | Storage, media adapters, utilities |
| Navigation helpers | `navigation/` | Present on migration branch |
| Theme / tokens | `constants/`, `theme.config.js`, palette/typography specs | Design system |

**Important tension:** Native entry is bare RN; routing and many runtime APIs remain Expo. Full Expo removal requires replacing `expo-router` with React Navigation (or equivalent) and clearing remaining Expo packages per `docs/EXPO_REPLACEMENT_MATRIX.md`.

---

## 3. Native media core

**Package:** `avira-media-core` (local link: `./modules/avira-media-core`)

### Bridge contract (preserve names)

- Sync: `getCapabilities`
- Async jobs: `renderPreview`, `prepareProxy`, `cancelProxy`, `exportProject`, `exportComposition`, `cancelExport`, `probeMedia`, `extractWaveformPeaks`, `buildComposition`, `renderPhoto`, `saveToPhotoLibrary`
- Player: `compositionPlayerLoad`, `compositionPlayerSetPlaying`, `compositionPlayerSeek`
- Files / picker: `pickMedia`, `ensureMediaDirectories`, `inspectMediaFile`, `deleteMediaFile`, `copyMediaFile`, `writeTextFile`
- Events: `onProxyProgress`, `onExportProgress`, `onPlaybackStatus`

### Platform notes

- **iOS:** Full bridge + composition player view + media picker.
- **Android:** Bridge + processing; composition preview / waveform reported unsupported — keep capability flags honest.

Do not stub or rewrite the Swift/Kotlin processing bodies when only the registration layer needs to change.

---

## 4. Native app projects (migration branch)

| Project | Location | Role |
|---------|----------|------|
| Android | `android/` | Gradle app, MainActivity, FileProvider, fonts, icon |
| iOS | `ios/` | Xcode workspace/scheme AVIRA, CocoaPods, fonts, launch assets |

CI workflow: `.github/workflows/bare-native-build.yml` (Android assembleDebug + iOS simulator build). EAS workflows removed on this branch.

---

## 5. Backend

| Piece | Location | Notes |
|-------|----------|-------|
| HTTP / tRPC | `server/_core` | Express entry; `pnpm build` → `dist/` |
| DB | Drizzle + `drizzle/` migrations | MySQL via `mysql2` |
| Auth / cookies | server + tests | Cookie parsing, CORS, logout covered by unit tests |

Client talks to server over tRPC (`@trpc/client` / `@trpc/react-query`).

---

## 6. Data and media flow (simplified)

1. User picks media → AVIRAMediaCore `pickMedia` / camera → durable app storage (`copyMediaFile`).
2. Project model stored via local repository adapters + optional server sync.
3. Edit operations update in-memory / persisted project state.
4. Preview / proxy / export call native methods; progress events update UI.
5. Save to library uses `saveToPhotoLibrary` where implemented.

---

## 7. Testing architecture

- **Unit / contract:** Vitest under `tests/` (Node-friendly).
- **Native compile:** GitHub Actions bare-native workflow (not verified green for current head in this audit).
- **Device / simulator E2E:** Not established as a green gate on this branch.

---

## 8. Design system

Documented in-repo:

- OLED neutral color architecture
- Viewport-first navigation
- Wallpaper studio architecture
- Typography / palette / VECTRA signal specs
- Professional video editor and suite specs

UI work should continue to respect these documents rather than inventing a parallel system.

---

## 9. Architectural constraints for next phases

1. Preserve AVIRAMediaCore processing code and public method names unless every caller and test is updated in the same change.
2. Do not claim Expo-free until package.json, scripts, Metro/Babel, and route layer no longer depend on Expo.
3. Reconcile `migration/no-expo-phase-2-rn-bridge-adapter` with `main` without discarding either side’s legitimate commits.
4. Prefer small, verifiable migrations aligned with `EXPO_REPLACEMENT_MATRIX.md` over large speculative rewrites.
