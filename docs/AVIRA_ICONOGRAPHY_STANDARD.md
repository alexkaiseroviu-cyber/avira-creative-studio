# AVIRA Iconography Standard (Phase 11)

Status: **Implemented and verified** — SF Symbols are AVIRA's interface
iconography standard for the native SwiftUI experience.

## Official Apple resources

- SF Symbols: https://developer.apple.com/sf-symbols/
- HIG — SF Symbols: https://developer.apple.com/design/human-interface-guidelines/sf-symbols/
- HIG — Icons: https://developer.apple.com/design/human-interface-guidelines/icons/
- `Image(systemName:)`: https://developer.apple.com/documentation/swiftui/image/init(systemname:)

## Symbol selection rules

1. Every interface glyph in the native SwiftUI app resolves through the
   centralized catalog `AVIRASymbol` (Swift package:
   `native/AVIRAStudioCore/Sources/AVIRAStudioCore/AVIRASymbolCatalog.swift`).
   Raw `Image(systemName: "…")` string literals are not permitted in
   `ios/AVIRA/**` — every call site uses `AVIRASymbol.…symbolName` or the
   reusable `AVIRASymbolView`.
2. Semantic accuracy outranks aesthetics. A symbol must communicate its
   action immediately (for example, timeline reorder is `arrow.left` /
   `arrow.right` — earlier/later in time — not `arrow.up`/`arrow.down`,
   which read as track reordering).
3. No third-party icon packs, no random internet SVGs, and no emoji as
   interface icons in the native launch path.
4. Outline variants for normal states, filled variants where the platform
   convention expects them (tab bars auto-select fills; selected-state
   toggles use `checkmark.circle.fill` vs `circle`).
5. Symbols are only for interface concepts. Brand artwork is original
   vector art (next section).

## Centralized catalog

`AVIRASymbol` cases are semantic identifiers — `navigationHome`,
`toolPhotoEditor`, `editorUndo`, `timelineTrimStart`, `exportSaveToPhotos`,
… — each resolving to one verified Apple SF Symbol name. Every case carries:

- `symbolName` — the verified Apple name.
- `fallbackSymbolName` — availability-safe fallback (only where the primary
  name postdates the deployment target).
- `accessibilityLabel` — VoiceOver label for interactive/informative glyphs;
  nil means decorative.
- `isDecorative` / `category` — decorative behavior and grouping.

The reusable component is `AVIRASymbolView` (app target:
`ios/AVIRA/DesignSystem/AVIRASymbols.swift`): configurable size, weight,
scale, rendering mode and tint, decorative handling, and availability-aware
fallback. Resolution is done by `AVIRASymbolResolver`, which checks the name
against the real OS symbol machinery (`UIImage(systemName:)`).

## Availability requirements

- App deployment target: **iOS 16.4** (SF Symbols 4.1).
- Every catalog name was verified against Apple's SF Symbols release data
  (names introduced per release). All names predate SF Symbols 5.0 except
  `photo.badge.plus` (SF Symbols 5.0 / iOS 17), which declares
  `photo.on.rectangle` as its fallback for iOS 16.4 devices.
- The runtime never silently hides a missing symbol: unresolved names render
  *nothing* (never a broken glyph), log a debug diagnostic, and appear as
  MISSING in the audit.
- `AVIRASymbolDiagnosticsView` (launch argument `-AVIRASymbolDiagnostics`)
  renders every catalog symbol live and reports
  `MISSING n · FALLBACK k · TOTAL m`. The simulator UI test
  `testPhase11SymbolCatalogResolvesOnSimulatorRuntime` asserts `MISSING 0`,
  so a renamed or unavailable symbol fails CI.
- Package tests (`AVIRASymbolCatalogTests`) verify every mapping on both CI
  platforms: `UIImage(systemName:)` on the iOS Simulator and
  `NSImage(systemSymbolName:)` on macOS, plus catalog invariants
  (shape of names, fallback rules, decorative labels, and a regression test
  that no brand mark can live in the catalog).

## Accessibility requirements

- Interactive symbols expose their action through `accessibilityLabel`
  (Undo, Redo, Split at playhead, Trim start/end, Zoom in/out, Play, Pause,
  …). Labels are data on the catalog case, not free text at call sites.
- Decorative symbols (tool-card glyphs, media-kind badges, status tints)
  are `accessibilityHidden` and must not duplicate the VoiceOver
  announcement of their parent control. Before Phase 11 the brand mark's
  `Image(systemName:)` was announced as "square on rectangle rotated" —
  decorative brand artwork now carries the correct label
  ("A.V.I.R.A. kinetic prism") or is hidden.
- Icon/text layouts use the surrounding font when size is nil so Dynamic
  Type scaling never breaks alignment.

## Custom brand asset rules

- `AVIRAPrismMark` and `AVIRANativePrismMark` both render
  `AVIRAKineticPrismArtwork` — **original AVIRA vector artwork** (shared
  facet geometry, two palettes: on-light-container and on-dark-surface).
- **The Phase 11 violation is fixed:** the brand mark no longer uses the SF
  Symbol `square.on.rectangle.rotated`. Brand artwork must never be an SF
  Symbol, an Apple symbol replica, or an SF Symbol lookalike.
- The app icon remains AVIRA's own asset (`Images.xcassets/AppIcon`).

## Visual standards (Pro Darkroom preserved)

- OLED-oriented surfaces and dark neutrals are unchanged; symbols use the
  existing accent / primary / secondary tints. No gold, bronze, copper or
  champagne accents; no extra gradients.
- Standard sizing: tab bar glyphs are system-managed; tool-card and status
  glyphs 16–20 pt (medium weight); hero/decorative glyphs 30–42 pt
  (light weight); transport controls 40 pt. Editor toolbar glyphs inherit
  the navigation bar font.
- Symbol effects and animation are used sparingly; no new icon animations
  were added in Phase 11.

## Legacy icon dependencies remaining

These are **retained, not reachable from the native SwiftUI launch path**,
and must not be expanded:

- `components/avira-icons.tsx`, `components/avira-brand.tsx` — legacy React
  Native custom SVG glyph implementations (crop/timeline/AI motion icons,
  kinetic prism). Retired candidates once the legacy RN surfaces are
  retired (issue #64 migration).
- Ionicons / `@expo/vector-icons` usage inside legacy RN screens
  (`app/**`, `components/**`) — same status.
- `modules/avira-media-core/ios/AVIRASF_SymbolViewManager.swift` — the
  React Native bridge view manager that renders SF Symbols into legacy RN
  screens. Reachable only from RN code, not the SwiftUI shell. Keep until
  the RN bridge retires; the SwiftUI replacement is `AVIRASymbolView`.

## Verified implementation status

- Catalog, component, resolver, audit, diagnostics screen: **implemented**.
- Package tests (macOS + iOS Simulator runtimes) and the simulator UI test
  asserting `MISSING 0`: **added**; results recorded on the Phase 11 pull
  request's CI runs.
- Simulator rendering of the icon system: **verified** by the CI simulator
  build and UI tests (including the diagnostics screen screenshot).
- Physical-device rendering: **not verified** in this phase.
