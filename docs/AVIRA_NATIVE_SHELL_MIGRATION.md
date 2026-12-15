# Native SwiftUI shell — migration inventory and status

**Tracking:** [Issue #64](https://github.com/alexkaiseroviu-cyber/avira-creative-studio/issues/64)
**Branch:** `feature/native-swiftui-shell-foundation`
**Status:** Implementation committed; **not yet compiled or tested in CI**. Nothing in this document claims verification.

## What this change is

A dual-boot application entry point. The native SwiftUI shell is selectable at
launch with `-AVIRAShell native` (or `AVIRA_SHELL=native`); with no override the
process starts the existing React Native host exactly as before.

The default is `.legacy` on purpose. Issue #64's approved decision record
(`docs/AVIRA_APPLE_NATIVE_ARCHITECTURE.md`, migration principle 4 and Phase 5)
requires the legacy shell to stay intact and runnable until every native
replacement has passed tests, and the milestone brief repeats the same rule in
its Section 10. Flipping the default is a product decision gated on migration
completion.

## Verification status — read this before trusting anything above

| Claim | Status |
|---|---|
| Swift package compiles | **Unknown** — no Swift toolchain in the authoring environment; CI is the first compiler this code meets |
| Package tests pass | **Unknown** — newly written, never executed |
| iOS app target compiles | **Unknown** — no Xcode available |
| Native shell launches in a simulator | **Not attempted** |
| Dashboard shows real project data at runtime | **Not attempted** — reads the native store, never observed executing |
| Photo Studio vertical slice | **Not implemented** — the route renders an explicit not-yet-migrated state |
| Media import through the UI | **Not implemented** — the coordinator path exists; no picker is wired yet |
| Export and sharing | **Not implemented** |
| Simulator screenshots | **Impossible here** — no native build has ever been run |

A successful simulator compile would prove compilation and nothing else. It would
not establish runtime behaviour, media correctness, persistence or permissions.

## Inventory: what exists now, and what replaces it

| Legacy responsibility | Existing implementation | Native replacement in this change | Data compatibility | Retirement status |
|---|---|---|---|---|
| App entry point | `ios/AVIRA/AppDelegate.swift` + `SceneDelegate.swift` starting the JS module `AVIRA` | `AppDelegate` selects a scene configuration; `AVIRANativeSceneDelegate` hosts SwiftUI | None needed | **Coexist** — legacy is still the default |
| Navigation (5 tabs) | `navigation/app-navigator.tsx` | Seven `AVIRADestination` cases with stable route paths | Route paths preserved where they map | **Native route contract added**; legacy routes untouched |
| Project persistence | AsyncStorage `avira.project.*`, schema v1–v4, recovery + pending keys | Reuses `AVIRAProjectFileStore` unchanged | **Preserved** — same schema, same JSON | Shared; no migration performed by this change |
| Project create | `features/projects/local-repository.ts` | `AVIRAProjectFactory.makeDocument` — same canvas, timebase, 48 kHz stereo defaults | Same schema-v4 output | Parallel implementations |
| Media storage | AsyncStorage media-library plus durable copies | Reuses `AVIRAMediaFileStore` unchanged | Preserved | Shared |
| Media import UI | `features/media/native-picker.ts` | Coordinator path only; **no picker wired** | n/a | **Not migrated** |
| Photo editing | `features/photo/*` + `/editor/photo` | **Not migrated** | n/a | Legacy only |
| Video timeline | `features/timeline/*` + `/editor/video` | **Not migrated** | n/a | Legacy only |
| Wallpaper studio | `features/wallpaper/*` | **Not migrated** | n/a | Legacy only |
| Design system | `constants/*`, NativeWind tokens | `AVIRATheme` + `AVIRAFont` + reusable components | n/a | Parallel |
| Diagnostics | ad-hoc `console.warn` | `AVIRALogSink` with console and in-memory sinks | n/a | Native added |

**No legacy module is deleted by this change.** React Native, Expo, Metro,
CocoaPods and the Android project are all still present and still building.

## What must happen next

1. **Compile it.** Run `apple-native-core.yml` and `bare-native-build.yml` on this
   branch and fix whatever the compiler reports. Until then the code is a draft.
2. **Add the new files to the Xcode target.** `AVIRANativeAppShell.swift`,
   `AVIRANativeShellView.swift` and `AVIRANativeSceneDelegate.swift` are not yet
   in `project.pbxproj`, and `Info.plist` does not yet declare the
   `AVIRANativeScene` configuration. Without both, the app target will not
   reference these files and the native scene cannot be selected.
3. **Observe it.** Run the shell in a simulator and confirm the dashboard reads
   real projects. That is the first point at which any runtime claim becomes
   possible.
4. **Then** build the Photo Studio vertical slice, media import, and export.

## What this change deliberately does not do

- Does not make SwiftUI the default entry point.
- Does not delete React Native, Expo, Metro, CocoaPods or Android.
- Does not claim native playback, simulator runtime, device testing or deployment.
- Does not implement the Photo Studio vertical slice, media import UI, export or sharing.
- Does not supply preview screenshots, because no native build has been run.
