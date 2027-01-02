# AVIRA App Store and Google Play Release Gate

## Release policy

AVIRA is not complete, ready, or eligible for a release candidate until every applicable gate below is implemented, tested, documented, and signed off. This is a release gate for **both Apple App Store and Google Play**, not a statement that approval is guaranteed. Store review decisions remain with Apple and Google.

Do not publish, tag a production release, or mark the project complete while any required item is open, failing, unverified, or dependent on placeholder content.

## 1. Product completeness and zero-scroll UX

- The complete production feature set works end-to-end; no placeholder screens, fake actions, dead buttons, mock data presented as real, or unfinished migration paths.
- The fixed-viewport, zero-scroll rule is enforced across every screen, modal, editor, settings page, and collection. No vertical or horizontal user scrolling.
- Navigation, contextual toolbars, pagination, segmented controls, focused panels, and inspectors expose all functionality without hiding controls or reducing accessible targets.
- Verify all supported phone and tablet sizes, orientations, safe areas, keyboard states, and large text settings. Reflow or change panel/navigation modes rather than introducing scroll.
- Media import, camera/microphone capture, editing, playback, rendering, export, project persistence, recovery, and error handling work on each supported platform.
- Audio/haptic feedback, background/foreground lifecycle, interruption handling, and permissions behave correctly.
- All navigation, deep links, OAuth callbacks, back behavior, and state restoration are tested.

## 2. Engineering and build quality

- Complete bare React Native integration. No Expo runtime, Expo Router, Expo Go, EAS, Expo prebuild, or Expo-hosted build/update dependency.
- Reproducible, locked dependency installation and clean release builds from a fresh checkout.
- iOS archive and Android signed release App Bundle build successfully in CI.
- Automated gates: type checking, lint, unit/integration tests, native compilation, static analysis, dependency/license/security audits, and regression tests.
- No unresolved critical/high security findings, crashes, ANRs, data corruption, memory leaks, or material performance regressions.
- Native modules are real implementations on both platforms; no production stubs or capability claims that exceed implementation.
- Validate supported OS versions and hardware tiers; test low-memory, low-storage, interrupted export, large media, offline, and permission-denied conditions.
- Verify 64-bit Android native support and 16 KB page-size compatibility for packaged native libraries.
- Profile launch time, editor responsiveness, playback, rendering/export, thermal behavior, and battery use on physical devices.

## 3. Privacy, security, and permissions

- Publish an accurate privacy policy and link it inside the app and store listings.
- Complete Apple App Privacy disclosures and Google Play Data safety declarations from an actual data-flow/SDK audit; declarations must match production behavior.
- Audit every dependency and native SDK for data collection, tracking, permissions, network access, and third-party sharing.
- Minimize permissions and request them only at the moment a feature needs them. Provide useful alternatives when permission is declined.
- Every permission purpose string is accurate, non-empty, and specific to the feature. Remove unused permission declarations, including empty usage-description strings.
- Verify secure credential/token storage, transport security, key handling, local media protection, deletion behavior, backup behavior, and log redaction.
- If accounts are supported, provide in-app account deletion and required server-side deletion flows; provide consent and revocation for connected services and third-party AI processing.
- Include and validate required Apple privacy manifests and required-reason API declarations for the app and all applicable third-party SDKs.
- No secret keys, signing credentials, debug certificates, or private tokens in source control or shipped binaries.

## 4. Apple App Store readiness

- Build and archive with the current Apple-required Xcode/iOS SDK at submission time.
- Confirm bundle identifier, version/build numbering, deployment target, supported devices/orientations, icons, launch assets, entitlements, URL schemes, and signing.
- Use a production distribution certificate and provisioning profile; never sign a production release with the debug identity.
- Validate archive, export compliance, privacy manifest aggregation, required-reason API declarations, and App Store Connect processing.
- Complete App Store Connect metadata: name, subtitle, description, keywords, category, age rating, copyright, support URL, privacy policy URL, screenshots/previews, and localized content as applicable.
- Supply reviewer notes, working review credentials/demo mode if sign-in is required, and accessible production backend services.
- Verify in-app purchases/subscriptions and restore flows if monetization is included.
- Run TestFlight internal/external testing, resolve all critical feedback, and complete final release-candidate smoke tests.

## 5. Google Play readiness

- Target the Play-required Android API level current at submission. As of this document's review on 2026-12-07, new apps and updates must target Android 16 / API 36 or higher.
- Produce a signed Android App Bundle (AAB), not only a debug APK. Configure production upload/app signing securely and protect signing credentials.
- Verify package ID, versionCode/versionName, min/target SDK, permissions, exported components, intent filters, network security, backup/data extraction rules, and release ProGuard/R8 configuration.
- Validate 64-bit native libraries and 16 KB memory page-size support.
- Complete Play Console store listing, feature graphic, screenshots, app icon, short/full descriptions, category, contact/support details, content rating, target audience, ads declaration, Data safety, app access/reviewer instructions, and privacy policy.
- Complete required testing tracks and any applicable new personal developer account testing requirements before production access.
- Test install, upgrade, rollback/recovery, app links, permissions, subscriptions/billing if applicable, and Play Integrity/anti-abuse requirements if adopted.

## 6. Release operations and support

- Define production monitoring, crash/ANR reporting, privacy-safe diagnostics, support contact, incident response, and rollback/hotfix procedures.
- Verify production backend availability, rate limits, backups, data retention, deletion requests, and service ownership.
- Prepare release notes, versioning, staged rollout plan, and post-release verification.
- Confirm legal rights for all fonts, icons, media, templates, bundled assets, and third-party components.
- Verify all links and contact channels; no placeholder copy or broken URLs.

## 7. Required evidence before sign-off

Attach or link the following to the release record:
1. Successful clean iOS Release archive and Android Release AAB CI runs.
2. Physical-device test matrix with OS/device coverage and pass/fail evidence.
3. Full zero-scroll viewport audit across every production route and editor state.
4. Automated test, static analysis, dependency/security, accessibility, and performance reports.
5. Permission/data-flow inventory, privacy manifest audit, App Privacy and Data safety declarations.
6. Store metadata/assets review and policy checklist.
7. TestFlight and Google Play testing results.
8. Final release-candidate smoke-test report and rollback plan.

## 8. Current known state — not release-ready

The following were verified from the repository during this review:
- Android application code has been retired (PR #81); the store gate's Google Play sections remain for historical reference only and are not an active release track.
- The native SwiftUI application (`AVIRAShellView`) is the default iOS entry point in `SceneDelegate` since PR #107; the legacy React Native shell is opt-in via `-AVIRALegacyReactNative` / `AVIRALegacyReactNativeEnabled`.
- An iOS PrivacyInfo.xcprivacy file exists with disk space declaration (`NSPrivacyCollectedDataTypes` includes `diskSpace` for export cache) added in Phase 10; API reasons and declarations still require a complete dependency/data-flow audit before submission.
- ios/AVIRA/Info.plist declares camera, microphone, photo-library read, and photo-library add usage descriptions; no location usage description is declared. PhotoKit `.addOnly` (write-only) policy implemented in Phase 10 — `NSPhotoLibraryAddUsageDescription` present, read access not requested. Re-verify at submission that each purpose string still matches the shipped feature set.
- Expo packages and Expo scripts/configuration are still present in the root package manifest for the retained legacy RN code. The full bare-native dependency removal (slice 8) is not complete.
- Scroll containers remain in parts of the shell/editor surfaces; the app-wide zero-scroll requirement is not met.
- An iOS simulator build and simulator UI tests (including Phase 10 video pipeline test with deterministic H.264 fixture) do not establish a signed distribution archive, physical-device media behavior, or App Store readiness.
- Physical-device testing, TestFlight, store metadata, final privacy declarations, and release credentials are not yet verified.

**Status: BLOCKED — development and migration continue. No production release approval.**

### Phase 10 updates to release gates (2027-01-02)

| Gate | Previous | Current | Notes |
|------|----------|---------|-------|
| PrivacyInfo.xcprivacy disk space declaration | Missing | **Declared** (`diskSpace` for export cache) | Requires final data-flow audit |
| PhotoKit least-privilege (`.addOnly`) | Read + Add declared | **Add-only declared** (`NSPhotoLibraryAddUsageDescription` only) | Read access removed; aligns with "save to library" workflow |
| Simulator video pipeline CI verification | Photo export only | **Video fixture → timeline → export sheet** | Deterministic 2s 320×240 H.264 via `AVAssetWriter`; screenshots captured |
| Physical-device media/export validation | Not started | **Pending** | Required: codec compliance, thermal, battery, real PhotoKit prompts, signed archive |
| TestFlight internal testing | Not started | **Pending** | Requires signed distribution profile and App Store Connect setup |
| App Store Connect metadata / privacy declarations | Not started | **Pending** | Final audit of PrivacyInfo.xcprivacy, Data Safety, reviewer notes |

This checklist must be re-audited against the live Apple and Google requirements at the actual submission date. Passing the checklist is a readiness condition, not a guarantee of store approval.
