# AVIRA Wallpaper Studio — Composition Architecture

**Status:** Foundation milestone, implementation in progress  
**Target:** iOS and Android phones and tablets  
**Existing route:** `app/editor/wallpaper.tsx`

## Product boundary

Wallpaper Studio is a dedicated composition editor, not a renamed Photo editor. It owns device-aware wallpaper layout, lock-screen/home-screen safe zones, typography, layered artwork, preview simulation, and wallpaper-specific export. It may reuse AVIRA's media asset, photo-render, storage, and native media infrastructure, but it must not make the Photo editor's document model the source of truth.

## Current implementation baseline

The existing editor supports iPhone/Android/tablet presets, a single imported still image, safe-zone preview, horizontal parallax overscan, local settings persistence, and still-image export through the Photo renderer. Its clock/date and safe-zone overlays are preview-only. It does not yet render a layered composition.

## Composition document model

The new `features/wallpaper/composition.ts` foundation defines a versioned document with:
- Explicit canvas pixel dimensions and background.
- Ordered, independently editable layers.
- Image, text, shape, gradient, and adjustment layer types.
- Normalized canvas-relative transforms, rotation, scale, opacity, visibility, lock state, blend mode, and optional alpha/luminance mask metadata.
- Safe-zone, grid, and center-line guide state.
- Selected-layer identity and bounded undo/redo history.

Layer IDs are caller-supplied so reducers remain deterministic. The document model does not claim that every layer type is already rasterized by the native export engine.

## Rendering milestones

1. **Document foundation:** typed composition model, layer reducer, bounded undo/redo, deterministic unit tests. (This milestone.)
2. **Editor interaction:** canvas selection, transform handles, layer panel, add/reorder/duplicate/lock/hide/delete, text/shape/gradient inspectors.
3. **Preview renderer:** compose layers in z-order at preview resolution; isolate preview-only device UI and safe-zone guides from export content.
4. **Export renderer:** render composition to a durable flattened output at requested dimensions, with source-resolution and memory limits, cancellation, and output verification.
5. **Device simulation:** device-specific status/clock/widget obstruction guides, lock-screen and home-screen preview variants.
6. **Depth and motion:** subject segmentation/depth assets, parallax controls, animation timeline and platform-specific export adapters.

## Platform honesty

- Static wallpaper artwork can be exported on both platforms.
- iOS system wallpaper application remains a user-mediated Photos/Settings workflow; do not claim direct installation.
- Android may offer a native wallpaper-setting flow through a platform adapter after explicit user action and permission/intent handling.
- Android live wallpapers require a separately implemented Android service. Do not expose live-wallpaper controls until that service exists.
- iOS animated/live wallpaper behavior is system-restricted; do not promise parity with Android.
- Lock-screen clocks, widgets, status bars, and system UI shown in preview are simulated overlays unless an OS API explicitly provides the element.

## Acceptance criteria for this foundation

- Strict TypeScript types; no `any` escape hatch in the public document model.
- Reducer operations preserve layer identity and immutable state.
- Locked layers reject content/transform edits.
- Opacity, typography, and transforms are bounded.
- Duplicate IDs and layer-limit overflow are rejected without mutating state.
- Reorder, undo, and redo are deterministic.
- Unit tests cover creation, add/remove/duplicate, locking, clamping, reordering, history, and limits.

## Explicitly not complete in this milestone

No claim is made that the UI has a finished layer panel, the composition preview renderer is integrated, masks are rendered, blend modes are supported by native export, or multi-layer wallpaper export is production-ready. Those are subsequent milestones and must be validated independently on iOS and Android.
