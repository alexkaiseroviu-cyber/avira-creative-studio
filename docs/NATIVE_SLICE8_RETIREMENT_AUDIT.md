# Slice 8 Audit — React Native / Expo Retirement Readiness

Evidence-based inventory for issue #64 rule 8. **Audit only: no React Native,
Expo, Metro, or Android files were removed while producing this document.**
Baseline: branch `vibe/slice-7-oauth-callback-50f7fa` (stacked on PR #83 →
PR #95). Route and dependency lists were read from the repository tree, not
from memory.

## 1. Remaining React Native screens (app/ route table)

| Route | Screen | Native replacement | Status |
| --- | --- | --- | --- |
| `/(tabs)` Home | Launch intro, tools, recents | `AVIRAShellView` Home | Native (slice 1, PR #83, unmerged) |
| `/(tabs)/projects` | Project archive | `AVIRAShellProjectsView` → `AVIRANativeProjectsView` | Native (slice 1) |
| `/(tabs)/create` | Creation chooser + video project form | Shell Create tool launcher | **Partial** — video project form (`features/timeline/project-factory`) still RN |
| `/(tabs)/assets` | Import, proxy jobs, library | Shell Assets via `AVIRAMediaFileStore` | **Partial** — proxy generation/job queue (`features/media`) still RN |
| `/(tabs)/profile` | Profile, feedback, Vectra | Shell Profile + feedback settings | Native (slice 1; feedback settings present) |
| `/editor/photo` | Photo editor | `AVIRAPhotoEditorView` + Core Image engine | Native code complete (slice 6, PR #95) — **not yet runtime-verified** |
| `/editor/video` | Multitrack timeline editor | `AVIRANativeTimelineEditorView` + AVIRAStudioCore playback/export | **Partial** — native editor exists; feature parity and RN route retirement unverified |
| `/editor/wallpaper` | Wallpaper studio | `AVIRAWallpaperEditorView` | Native code complete (slice 6, PR #95) — **not yet runtime-verified** |
| `/oauth/callback` | OAuth callback | `AVIRAOAuthService` + `AVIRAOAuthSessionManager` (ASWebAuthenticationSession) | Native (slice 7, this PR) |
| `/settings/feedback` | Feedback settings | `AVIRAShellFeedbackSettingsView` | Native (slice 1) |
| `/vectra` | Vectra launcher | Shell Vectra view | Native (slice 1) |
| `/dev/capabilities` | Dev-only probes | None | **RN-only** (dev-only; candidate for removal with RN shell) |
| `/dev/theme-lab` | Dev-only palette lab | None | **RN-only** (dev-only; candidate for removal with RN shell) |

## 2. JavaScript-dependent core workflows

- Video project creation form and project factory (`features/timeline/project-factory`, RN Create tab).
- Asset proxy generation and job queue (`features/media` job-queue, proxies) — native `AVIRAProxyPipeline` exists in AVIRAStudioCore but is not wired to the shell Assets tab.
- Full timeline editing feature set beyond the native editor's current read/playback/export path.
- Export path port (inventory slice 5): native `AVIRAExportPipeline` exists; RN export support matrix and completion flows remain the shipped implementation.
- Web export target (`react-native-web`, `vercel.json` static export) — product direction is Apple-only; web retirement needs an explicit product decision, it is not covered by issue #64's platform list.

## 3. Expo / Metro / RN runtime dependencies (package.json)

- Core: `expo ~58.1.3`, `expo-router`, `react-native 0.88.1`, `react-native-web`, `@expo/metro-runtime`.
- Expo modules still depended on: `expo-asset`, `expo-audio`, `expo-build-properties`, `expo-constants`, `expo-document-picker`, `expo-file-system`, `expo-font`, `expo-haptics`, `expo-image`, `expo-image-picker`, `expo-keep-awake`, `expo-linking`, `expo-notifications`, `expo-secure-store`, `expo-splash-screen`, `expo-status-bar`, `expo-symbols`, `expo-system-ui`, `expo-video`, `expo-web-browser`, `expo-updates`, `expo-dev-client`.
- Runtime/config files: `index.js`, `app/_layout.tsx`, `app.config.ts` (imports `expo/config`), `babel.config.js`, `metro.config.js`, `react-native.config.js`, `eas.json`, `ios/Podfile` (RN pods), `nativewind`, `react-native-reanimated`, `react-native-gesture-handler`, `react-native-screens`, `react-native-safe-area-context`, `react-native-svg`.
- Server-side dependencies (express, drizzle, mysql2, jose, trpc) are backend/shared — **must be preserved** per issue #64 rule 10.

## 4. Authentication and deep-link dependencies

- RN side: `constants/oauth.ts` (`Linking.openURL` login start), `app/oauth/callback.tsx`, `hooks/use-auth.ts`, `lib/_core/auth.ts` (reads tokens through the `AVIRAMediaCore` NativeModules Keychain bridge), `lib/_core/api.ts` (Bearer token header).
- Native replacement (slice 7, this PR): `AVIRAOAuthService` (ASWebAuthenticationSession), `AVIRAOAuthSessionManager` (deduplicating callback state machine), `AVIRAKeychainSecureStorage` (identical Keychain service/keys/accessibility as the RN module, so sessions carry over both directions), URL routing in `SceneDelegate` + `AVIRANativeURLRouter`.
- Remaining coupling: the **shipped default boot path is still React Native**; the native shell is opt-in via `-AVIRANativeShell`. RN auth stays the production path until rule 8 executes.

## 5. Native module replacements

- `modules/avira-media-core/ios/AVIRAMediaCoreModule.swift` still bridges RN (media, secure storage, pickers, feedback). Native SwiftUI surfaces increasingly bypass it (photo/wallpaper editors use PhotosPicker/PhotoKit directly; OAuth uses Keychain directly), but the RN app still needs the module.
- `native/AVIRAStudioCore` grows with each slice: timeline/project stores, media stores, playback/proxy/export pipelines, photo/wallpaper documents and render engines, OAuth models/manager.
- Platform-neutral C++ core (`native/avira-media-core`) is shared — keep per rule 9.

## 6. Persistence and data compatibility risks

- `.avproject` files via `AVIRAProjectFileStore` + `AVIRALegacyProjectImporter` (legacy RN AsyncStorage migration) — must stay readable; tested in AVIRAStudioCore.
- Keychain session keys (`app_session_token`, `manus-runtime-user-info`, service `space.manus.avira.t109812631863021.secure-storage`) are shared with RN — removing the RN module must not drop the Keychain items.
- Legacy wallpaper document reset behavior is documented in `docs/ANDROID_RETIREMENT.md`.
- Removing AsyncStorage (`@react-native-async-storage/async-storage`) requires every remaining RN feature to have moved off it first (project repo, wallpaper repository, auth cache).

## 7. Build configuration and CI dependencies

- `package.json` scripts (`start`, `ios`, `web`, ...), pnpm workspace, `pnpm-lock.yaml` RN/Expo graph.
- CI: Quality Gate (TypeScript/ESLint/Vitest/OSV/dependency-review) tests the RN/web code; `bare-native-build` installs RN pods and compiles the RN host app; `apple-native-core` runs SwiftPM build/tests. After retirement, Quality Gate must be re-scoped to backend/shared code only, and `bare-native-build` becomes a pure native build.
- This PR also fixes a CI gap found during slice 6/7 verification: Apple workflows previously ran only for PRs targeting `main`, so stacked migration PRs (#95 and this one) received no verification. Triggers now accept any target branch with path filters intact.

## 8. Android status

- Already retired and merged via PR #81 (`docs/ANDROID_RETIREMENT.md`): `android/` Gradle project, Media3 modules, Android CI jobs, Play configuration removed. No Android work remains for slice 8.

## 9. Blockers to a native-only launch (ordered)

1. PR #83 (shell) and PR #95 (photo/wallpaper) are unmerged; the default boot path is still RN. Slice 6 additionally has **no CI or runtime verification yet** — the trigger fix in this PR is what allows it to be verified.
2. Inventory slices 2–5 are incomplete: data-layer parity, Create/video editor read path, Assets PhotoKit/proxy parity, export path port.
3. `/dev/capabilities` and `/dev/theme-lab` have no native equivalents (dev-only).
4. Web target (`react-native-web`, Vercel export) needs an explicit keep/remove product decision.
5. EAS Update / dev-client distribution must be replaced by native distribution before `expo-updates`/`expo-dev-client`/`eas.json` can go.
6. Backend services stay (rule 10) — retirement touches the app runtime only.

## 10. Safe retirement plan (each step gated on verification)

1. Land slices in order: #83 → #95 (after CI + simulator verification) → slice 7 (this PR) → remaining inventory slices 2–5.
2. Verify each slice on macOS CI (SwiftPM tests, iOS simulator compile) **and** on simulator/device for runtime behavior; record evidence in issue #64.
3. Flip the default boot path to the native shell (remove the opt-in gate) only when every shipped screen has a verified native replacement.
4. Remove RN routes screen by screen with regression tests; then remove `app/`, navigation, and RN-only features (`/dev/*`).
5. Remove RN/Expo/Metro dependencies and config (`package.json` graph, `metro.config.js`, `babel.config.js`, `app.config.ts`, `eas.json`, `expo-*`, `react-native-*`, AsyncStorage after its call sites are gone).
6. Remove the RN host: `RCTLinkingManager`/RN factory paths in `SceneDelegate`, RN pods in `ios/Podfile`, and re-scope CI (Quality Gate to backend/shared, native builds to pure Xcode).
7. Final gate: App Store release readiness per `docs/AVIRA_STORE_RELEASE_GATE.md` and issue #64 acceptance criteria.
