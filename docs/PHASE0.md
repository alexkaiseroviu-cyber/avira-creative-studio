# AVIRA Phase 0 — Native Media Engine Reliability Foundation

Branch: `feature/avira-phase0-media-reliability` (from `main` @ `5679119`).
Status: implemented at the TypeScript layer with automated tests; native
Swift/Kotlin changes are code-reviewed only — **no native build or device run
has happened yet**, and no capability in this document is device-verified.

## Confirmed fixes (TypeScript, test-backed)

- **B — Autosave during playback.** `PLAYHEAD_SET` / `CLIP_SELECTED` never bump
  the document revision, and the editor now persists through
  `saveLocalProjectIfDurableChanged`, which compares a durable fingerprint
  (playhead + selection stripped) and performs **zero** AsyncStorage or
  sync-outbox writes when only ephemeral state changed. Real edits still save.
- **C — Import overwrites.** Routed imports now go through the pure helper
  `appendImportedClip` (`features/media/import-routing.ts`): the new clip is
  appended after the last clip on the correct-kind track, existing clips are
  never modified, the asset is registered on the document, and the document
  duration extends when needed.
- **D — Cancellation isolation (TS).** `MediaJobQueue` cancellation is per job
  id; regression tests prove cancelling a proxy job leaves an export job (and
  vice versa) untouched.
- **Durable paths (TS).** `features/media/paths.ts` defines the Phase 0
  contract: `local://avira/...` resolves to durable app-owned storage, with
  builders for export/batch outputs and cache-URI detection.
- **Atomic export (TS).** `registerCompletedExport`
  (`features/media/export-completion.ts`) registers a media asset **only**
  after the native result validates: durable non-cache URI, positive duration,
  and — via `expo-file-system` (`features/media/storage.ts`) — the file exists
  with non-zero size. Invalid outputs are removed and never registered. The
  editor's single, batch, and retry export paths all use it. The existing
  export safety gate (`canUseNativeSingleVideoExport` /
  `getNativeExportBlockReason`) is unchanged.
- **Proxy pipeline.** `expoNativeMediaImportAdapter.createProxy` no longer
  throws: it validates the request, enqueues it on a shared `MediaJobQueue`,
  and calls the native engine's `prepareProxy` with the existing profile /
  output-URI contracts. Callers keep dispatching `PROXY_READY` /
  `PROXY_FAILED` from the returned promise (the assets screen already does).
  The editor already prefers `proxyUri` when opening an asset.
- **Capability harness.** `app/dev/capabilities.tsx` (dev-gated by `__DEV__`)
  plus `features/media/capabilities.ts` report three distinct states —
  implemented-in-source / compiled / device-tested. Device-tested is set only
  when a probe actually runs and succeeds on the device; HDR is reported as
  unsupported, never inferred.

## Native changes (code-reviewed only — not compiled, not device-tested)

- **A — Duplicate natives removed.** `native/ios/AVIRAMediaCoreModule.swift`
  and `native/android/AVIRAMediaCoreModule.kt` deleted. Nothing in build
  config, autolinking, or docs referenced them (verified by repo-wide grep).
  `modules/avira-media-core/` is canonical; `native/avira-media-core/` (C++)
  and `native/platform-adapter-contract.md` are preserved.
  `expo-modules-autolinking search` resolves `avira-media-core` once with
  `duplicates: []`.
- **D — Android/iOS registries split.** Android: `activeProxyTransformers` /
  `activeExportTransformers` and `cancelledProxyOperations` /
  `cancelledExportOperations`. iOS: `activeProxyExporters` /
  `activeExportExporters` (previously one shared map on both platforms).
- **E — iOS preview files bounded.** Preview JPEGs go to a dedicated
  `avira-previews` temp subdirectory, pruned to the newest 24 files.
- **Durable storage.** iOS `local://` resolution: caches → documents
  directory. Android `local://` resolution: `cacheDir` → `filesDir`.
- **Atomic export/proxy (native).** Both platforms render exports and
  Transformer/AVAssetExportSession proxies into a temp sibling file, validate
  non-empty output (iOS also validates positive duration), rename into the
  final destination on success, and delete the temp file on failure/cancel.
  Android photo proxies were already synchronous with delete-on-failure.
- **Proxy dimensions.** Android video proxy uses
  `Presentation.createForWidthAndHeight(..., SCALE_TO_FIT)` when both bounds
  are given. iOS video proxy attaches a fit-scale `AVMutableVideoComposition`
  for the requested `maxWidth`/`maxHeight` instead of the MediumQuality
  preset alone.

## Dependency change

- Added `expo-file-system@~58.0.14` (first-party Expo, SDK 58 line; the
  version already resolved in `pnpm-lock.yaml` as Expo's own dependency).
  Note: `npx expo install expo-file-system` selected `~58.0.16` but pnpm
  cannot rewrite the lockfile in this sandbox (EPERM on chown), so the
  importer entry was added to `pnpm-lock.yaml` manually against the existing
  58.0.14 snapshot. Re-run `pnpm install` on a normal workstation to let pnpm
  regenerate the lockfile cleanly. No SQLite migration in this phase.

## Modified files and why

| File | Why |
|---|---|
| `native/ios/AVIRAMediaCoreModule.swift`, `native/android/AVIRAMediaCoreModule.kt` | Deleted — divergent duplicate native implementations (A) |
| `features/projects/local-repository.ts` | Ephemeral-state fingerprint + `saveLocalProjectIfDurableChanged` (B) |
| `features/media/import-routing.ts` | New pure append-import helper (C) |
| `app/editor/video.tsx` | Uses append helper, durable-change autosave, validated export registration, durable output URIs (B, C, atomic) |
| `features/media/paths.ts` | Durable-storage contract, export URI builders, cache detection |
| `features/media/export-completion.ts` | New validate-then-register export completion (atomic) |
| `features/media/storage.ts` | New expo-file-system durable storage helpers |
| `features/media/native-import.ts` | Real proxy adapter via engine + job queue (proxy) |
| `features/media/capabilities.ts`, `app/dev/capabilities.tsx` | New dev-only capability harness |
| `modules/avira-media-core/ios/AVIRAMediaCoreModule.swift` | Split exporter registries, bounded preview cache, documents storage, atomic export/proxy, proxy sizing (D, E, storage, atomic, proxy) |
| `modules/avira-media-core/android/.../AVIRAMediaCoreModule.kt` | Split transformer registries/cancel sets, filesDir storage, width+height proxy, atomic proxy/export (D, storage, proxy, atomic) |
| `package.json`, `pnpm-lock.yaml` | Add `expo-file-system` |
| `modules/avira-media-core/README.md`, `native/platform-adapter-contract.md` | Document canonical module, durable + atomic contract |
| `tests/phase0-reliability.test.ts` | New: imports append, no playback autosave, atomic registration, proxy adapter success/failure, capability honesty |
| `tests/media-job-queue.test.ts`, `tests/media-paths.test.ts` | Independent proxy/export cancellation; durable path builders/classification |

## Validation performed in this environment

- `pnpm test` — 17 files passed, 1 skipped (pre-existing); 105 tests passed,
  1 skipped.
- `pnpm check` (`tsc --noEmit`) — passes.
- `pnpm lint` (`expo lint`) — passes.
- `npx expo-modules-autolinking search` — `avira-media-core` resolves once,
  `duplicates: []`; `expo-file-system@58.0.14` linked.

## Build status — blockers, not failures

No Java/Gradle/Android SDK and no Xcode/Swift toolchain exist in this
environment (verified: `java`, `gradle`, `swift`, `xcodebuild` absent), so
neither native build could run here. That is an unavailable toolchain, not a
build failure. Validate with:

```bash
# Android (workstation with Android SDK + JDK 17)
cd modules/avira-media-core/android && ./gradlew :avira-media-core:assembleDebug
# or a full development build
npx expo run:android
# iOS (Mac with Xcode)
npx expo run:ios
# or EAS
eas build --profile development --platform all
```

## Device tests still required (none performed)

On iPhone, iPad, Pixel, and a Samsung device, using the dev harness
(`/dev/capabilities`) and the editor:

1. Decode probe + preview-frame extraction from a real local clip.
2. Single-clip export end-to-end; kill the app mid-export and confirm the
   final file is either complete-and-valid or absent (temp file cleaned).
3. Proxy generation at 1280×720 max bounds; confirm output dimensions and
   that cancelling a proxy does not cancel a concurrent export (and reverse).
4. Confirm exports/proxies survive an OS storage-pressure/cache purge
   (they now live in documents/files storage).
5. Scrub preview repeatedly and confirm the preview cache stays ≤ 24 files.
6. SDR clip handling; HDR input must be reported as unsupported, not
   silently claimed.
7. Import two videos and one audio file in sequence and confirm all clips
   remain on their tracks.

## Remaining blockers / follow-ups

- Native compilation is unverified until the builds above run; Swift/Kotlin
  changes may surface compile errors that this environment cannot detect.
- Imported picker URIs are still not copied into app-owned storage at import
  time (the copy-in step needs the native/dev build to validate
  `expo-file-system` behaviour against `ph://` / `content://` URIs); exports
  and proxies are durable, originals are the remaining gap.
- The job queue is still serial and in-memory (pre-existing design); a
  persistent queue is Phase 5 work, out of scope here.
- Project persistence remains AsyncStorage schema v3 by design in Phase 0;
  the SQLite/file migration stays scheduled for Phase 1.
