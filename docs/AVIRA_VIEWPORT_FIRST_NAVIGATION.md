# AVIRA Zero-Scroll Interface Standard

## Non-negotiable product rule

AVIRA is a fixed-viewport application. **There is no page scrolling—vertical or horizontal—anywhere in the product UI.** Navigation bars, contextual toolbars, segmented controls, tabs, pagination, inspectors, and focused panels provide access to functionality. Users must never need to scroll a screen to discover or reach a primary action.

This rule applies to Home, Projects, Create, Assets, Profile, Settings, photo editing, video editing, wallpaper editing, dialogs, and all future screens.

## Layout contract

- Every screen occupies the available safe-area viewport and uses a bounded layout.
- Persistent app navigation remains visible: bottom tab bar on compact iPhone layouts; side rail on wide/tablet layouts.
- Editors use fixed top command bars, contextual toolbars, a bounded canvas/preview, and a fixed inspector or tool dock.
- Do not use vertical or horizontal ScrollView, FlatList, SectionList, or other user-scrollable page containers.
- Do not solve overflow by clipping controls, shrinking touch targets, hiding actions, or placing essential controls off-screen.
- Use pagination, category tabs, segmented controls, searchable/filterable lists, compact grids, and dedicated detail screens for collections.
- Use focused sheets or panels for secondary/advanced controls; each panel itself must fit the viewport.
- Video timelines must fit the editor workspace. Provide zoom, track selection, and focused clip/track panels; do not require horizontal scrolling to reach timeline content.
- Long project and asset collections use page-based navigation with explicit previous/next controls and visible result counts.
- Any content that cannot fit at the current size must be reorganized into another navigable view, not made scrollable.

## Adaptive behavior

- iPhone: bottom navigation, compact top command bar, and a fixed bottom contextual tool dock. Keep all controls reachable without scrolling.
- iPad: persistent side rail, central work surface, and fixed inspector/tool panels.
- Desktop: persistent left navigation, top command bar, central work surface, and fixed inspector/tool panels.
- Respect safe areas, dynamic type, keyboard visibility, and accessible touch targets. If a layout cannot fit, switch to a more compact navigation/panel arrangement rather than introducing scroll.

## Acceptance criteria

1. No user-scrollable containers remain in production UI.
2. Every screen fits within its available viewport at supported phone, tablet, and desktop sizes.
3. All primary and secondary actions are reachable through visible navigation or toolbars.
4. Collections use search/filter/page navigation instead of scrolling.
5. Editors use fixed tool docks and inspectors; no editor page scrolling or timeline overflow scrolling.
6. No controls are clipped, hidden, or reduced below accessible target sizes to force a fit.
7. Automated lint, type-check, native builds, and viewport layout checks pass.
8. Physical-device verification is required before claiming device-level validation.

## Implementation status

The Home dashboard and primary navigation shell use a bounded viewport layout. Other screens still contain scroll containers and must be refactored to this standard. This document defines the required end state; it does not claim the entire app is already zero-scroll.
