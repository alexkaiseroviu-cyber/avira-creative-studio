# AVIRA Viewport-First Navigation Standard

## Product principle

AVIRA should minimize navigation friction and unnecessary scrolling. Primary destinations and frequently used actions belong in persistent navigation or contextual toolbars. Scrolling remains appropriate for genuinely unbounded content such as project archives, asset libraries, and editing timelines.

## Application shell

- Keep the five primary destinations visible in the persistent tab bar: Home, Projects, Create, Assets, and Profile.
- Preserve safe-area insets and reachable touch targets.
- Keep the active destination visually distinct and use consistent iconography and labels.
- Use contextual top bars inside editors for back/navigation, document identity, undo/redo where supported, and export/save actions.
- Use a fixed bottom tool dock or compact contextual tool strip for high-frequency editing actions when screen dimensions permit.
- Do not hide essential navigation behind swipe gestures alone.

## Viewport-first screen rules

- Home: fit the brand header, concise studio statement, primary create action, recent-work preview, and compact medium shortcuts in the available viewport. No vertical ScrollView.
- Create: present creation modes as a compact grid or segmented choice; avoid a long vertically stacked launcher.
- Photo and wallpaper editors: keep the canvas dominant; expose primary tools in a fixed contextual toolbar. Move secondary/advanced controls into focused sheets or panels rather than extending the whole page.
- Video editor: reserve a stable preview area, transport controls, and a timeline workspace. Timeline may scroll horizontally; avoid making the entire editor page vertically scroll.
- Projects and Assets: retain persistent app navigation and use efficient lists/grids. Scrolling is permitted for collections that exceed the viewport; keep filters, search, and sort controls anchored.
- Profile and Settings: group common actions into concise sections. Long preference catalogs may scroll, but global navigation must remain fixed.

## Adaptive behavior

- iPhone: prioritize one-hand reach, compact top bars, a persistent bottom tab bar, and contextual bottom toolbars.
- iPad: use a persistent side rail or split navigation with a larger canvas and inspector panel where space allows.
- Desktop: use persistent left navigation, a top command bar, central work surface, and optional inspector/tool panels. Support keyboard shortcuts without making them the only way to reach commands.

## Scroll policy

Avoid scroll containers nested inside other vertical scroll containers. Prefer fixed viewport composition for bounded dashboards and editors. Allow intentional horizontal scrolling for timelines and overflow tool strips, and vertical scrolling for genuinely long collections or documents. Never shrink controls below accessible touch-target sizes merely to force a no-scroll layout.

## Acceptance criteria

1. Home renders without a vertical ScrollView on supported phone sizes.
2. Primary destinations remain visible while navigating between top-level sections.
3. Editor navigation and primary actions remain reachable without scrolling the entire editor page.
4. Long project/asset collections remain usable and searchable; they are not artificially truncated to satisfy a zero-scroll slogan.
5. Layouts respect safe areas, text scaling, and compact device widths.
6. Automated lint, type-check, and native build checks pass before merge.
7. Verify on a physical iPhone and tablet-sized layout before claiming device-level validation.

## Implementation status

- Initial viewport-first Home dashboard implemented on branch `design/avira-viewport-first-navigation`.
- Remaining screens require a staged adaptation against this standard. This document does not claim those screens have already been converted.
