# Phase 3 — Native media integration status

**Scope:** AVFoundation composition-player integration through the existing bare React Native app route only. This is not Phase 4, a SwiftUI-shell migration, an Android retirement, or a replacement app. The TypeScript `CompositionSpec` v1 and existing project identity/persistence routes remain unchanged.

**Status:** In progress / not complete. Code-level route wiring and automated checks do not prove AVPlayer runtime behavior. Keep issue #64 open and PR #79 draft/open until all required criteria are demonstrated.

## Acceptance checklist

| Criterion | Implementation / evidence | Status |
|---|---|---|
| Keep work in the existing AVIRA repository and PR #79 branch; preserve product formats/IDs and platform files | Existing `migration/issue-64-complete-bare-rn` branch; changes limited to current editor/player/docs/tests. Android files/configuration retained. | Verified locally; publish on existing PR branch |
| Keep the v1 TS composition contract and map multitrack video/audio, IDs, timeline positions, durations, source in-points/order | `features/timeline/compiler.ts`; native builder `AVIRAMediaCoreModule.swift`; tests in `tests/composition-player.test.ts` assert multiple video/audio tracks, clip order, IDs, timing, and source offsets. | TypeScript mapping tests pass; native playback semantics still need Apple runtime verification |
| Actual app entry route mounts the native composition view and status/transport path | `/editor/video` registered in `navigation/app-navigator.tsx`; `app/editor/video.tsx` loads the project and mounts `CompositionPlayerView`; new media is placed sequentially on its video/audio track by `features/timeline/import-placement.ts`, covered by `tests/timeline-import-placement.test.ts`; route contract regression test in `tests/native-bridge-contract.test.ts`. | Source-level contract test; runtime UI path not yet exercised |
| Native bridge registration and load/control/status/error surface | iOS bridge/module/view declarations in `modules/avira-media-core/ios`; `features/media/composition-player.ts`; `components/composition-player-view.tsx`; native bridge contract tests. | TypeScript tests and iOS compile CI; status delivery at runtime not verified |
| Invalid/empty specs, missing local files, unsupported media tracks, invalid timing, load failures, rapid replacement, repeated controls, seek, lifecycle cleanup | Native validation and load tokens in `AVIRAMediaCoreModule.swift` / `AVIRACompositionPlayerView.swift`; TS load false/rejection and normalized seek tests; source contract checks for observer teardown/background notifications. | Code inspection + TS contract coverage; no native playback XCTest/runtime suite; AVPlayer edge cases remain unverified |
| Android multitrack parity represented honestly; preserve compatibility fallback | Android implementation unchanged; docs state that it is a partial single-item fallback with no multitrack parity claim. | Documented; no Android expansion in scope |
| Import/store durability, balanced security scope, correct media metadata/type, safe managed-copy deletion and export isolation | Existing native picker/store/module and `AVIRAStudioCore` media-store implementations were inspected; relevant implementations remain in place. | Audit/inspection only; end-to-end native filesystem behavior not demonstrated by this Phase 3 route test |
| Persistence and migration idempotence, AsyncStorage authority/recovery/outbox preservation, full snapshot reconciliation, no stale/lost native projects across save/delete/relaunch | Existing TypeScript repository and native migration/store code were inspected; no replacement of the current app root or persistence authority. | Existing automated tests/CI must be reviewed on the final head; comprehensive native relaunch/runtime proof remains incomplete |
| Projects/Assets native views only navigable when complete; do not replace production root with incomplete shell | Production app entry and existing routes retained; this work only connects `/editor/video`. | Source audit; no routing change made |
| Automated quality gates | Local `pnpm check`, `pnpm test`, `pnpm lint`, `pnpm build`; dependency audit; CI TypeScript/lint/tests/security/CodeQL, Swift tests, and iOS simulator compile. | Local tests/typecheck/lint/build pass; `pnpm audit --prod` exits nonzero on one existing low-severity `minimatch` advisory (GHSA-3924-r96c-gp9w) through Expo fingerprint. PR CI security result must be refreshed on the final head |
| Native playback in simulator and physical device | No Apple runtime environment is available in the Sandbox. CI simulator compile is not runtime evidence. | Blocked/unverified; requires Xcode simulator execution and preferably physical iOS device validation |
| Completion docs match implementation | `docs/AVFOUNDATION_COMPOSITION_PLAYER.md`, `docs/BARE_RN_MIGRATION_MATRIX.md`, and this checklist. | Updated; final SHA and workflow evidence pending |

## Reproduction commands

```sh
pnpm check
pnpm test
pnpm lint
pnpm build
pnpm audit --prod
```

Native verification must distinguish Swift package tests from an iOS simulator compile and a simulator/device runtime session. No playback success should be inferred from source assertions, unit tests, or compile-only jobs.

## Final-head evidence

Record the pushed commit SHA and exact CI workflow/job results here after checks finish on that SHA. Earlier known green CI for `8b65365305b5a8b35fa85010bf5b00b5c02d4251` was: quality/security/CodeQL run `48537849408`; Apple Swift package tests run `48537849401`; iOS simulator compile and Android native compile run `48537849402`. These are baseline evidence for that prior head only, not evidence for subsequent changes and not iOS runtime validation.

## Remaining completion gates

- Re-run all required CI and security checks on the final pushed PR head.
- Verify playback, audio/video synchronization, seeking, error/status delivery, background/foreground behavior, rapid source replacement, and teardown in an actual iOS simulator or device.
- Add native runtime/integration test evidence where feasible; a successful simulator compile alone is insufficient.
- Keep the PR draft/open and issue open while those and the full issue #64 requirements remain unmet. Do not merge while material gates are outstanding.
