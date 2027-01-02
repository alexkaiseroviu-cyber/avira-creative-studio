# AVIRA Effects & Rendering Standard (Phase 12)

Status: **Implemented and CI-verified** — effects, color grades, transitions,
keyframes and per-clip effects are rendered into actual previews and exports
by one authoritative native pipeline.

## Architecture: one parameter model, one renderer

- The **document** (`AVIRATimelineDocument` / `AVIRAPhotoDocument`) is the
  single parameter model. Preview playback, timeline scrubbing, and final
  export all read the same values through the same code paths.
- **Video:** `AVIRATimelineComposer` builds an `AVMutableComposition` with one
  composition track per primary-track clip plus an `AVMutableVideoComposition`
  driven by **`AVIRATransitionCompositor`** (`AVIRAVideoCompositor.swift`), a
  custom `AVVideoCompositing` renderer built on Core Image. The same object is
  attached to the `AVPlayerItem` (preview) and the `AVAssetExportSession`
  (export), which is why editor preview and exported media agree.
- **Photo:** `AVIRAPhotoRenderEngine` renders adjustments and the effect stack;
  live preview and full-resolution export call the same `render(document:)`.
- **Audio:** `AVMutableAudioMix` volume ramps render static volume, volume
  keyframes, and transition cross-fades; the mix is attached to both the
  player item and the export session.
- No parallel engines: everything routes through the existing
  `AVIRAStudioCore` types and the `AVIRATimelineReducer` for edits (undo/redo,
  revision bumps and persistence stay reducer-driven).

## Video rendering support matrix

| Feature | Model | Preview | Export | Notes |
|---|---|---|---|---|
| Per-clip color grade (exposure/contrast/saturation/temperature) | `AVIRAClipColorGrade` | rendered | rendered | Core Image chain per frame |
| Per-clip effect stack (vignette, film grain, gaussian blur, sharpen, bloom) | `AVIRAClipEffect` (new optional schema field) | rendered | rendered | Ordered; enable/disable; reorder via reducer |
| Keyframes: opacity, scale, rotation, position | `AVIRAKeyframe` | rendered | rendered | `AVIRAKeyframeEvaluation` incl. cubic Bézier easing |
| Keyframes: volume | `AVIRAKeyframe.volume` | rendered | rendered | Linear ramps via the audio mix |
| Transitions: cross dissolve, dip to black/white, fades, directional wipes, zoom, blur | `AVIRAClipTransition` | rendered | rendered | Outgoing source media is extended into the window; eased progress |
| Transition easing | `AVIRAClipTransition.easing` (new optional field) | rendered | rendered | linear / easeIn / easeOut / easeInOut |
| Audio cross-fade across a transition window | volume ramp | rendered | rendered | Requires adjacent audio clips |
| Extra video tracks | — | **not rendered** | **not rendered** | Explicit `extraVideoTracksNotRendered` warning |
| Still-image clips on the timeline | — | **not rendered** | **not rendered** | Explicit `stillImagesNotRendered` warning |
| Text clips | — | **not rendered** | **not rendered** | Explicit `unsupportedClipKind` warning |
| Unsupported transition type strings | — | rendered **as cross dissolve with an explicit diagnostic** | same | Never silently dropped |

The three "not rendered by the native pipeline yet" diagnostics for
transitions, color grades and keyframes were removed in this phase; the
composer now emits diagnostics only for genuinely unsupported features
(`unsupportedTransitionType`, `transitionSourceTooShort`, `transitionNotAdjacent`).

### Transition timing contract

- A boundary transition renders over `[outgoingClip.endUs, outgoingClip.endUs + d)`,
  i.e. inside the incoming clip's first `d` microseconds; the outgoing clip's
  source insert is extended by the same amount so both frames exist.
- `d` is capped by the incoming clip's duration and by media actually
  available in the outgoing source; capping emits a warning diagnostic.
- Transitions against non-adjacent clips are reported, never rendered.
- Edge fades (first/last clip) render over the clip's own head/tail and need
  no extension.

## Photo rendering support matrix

| Feature | Status |
|---|---|
| Exposure, brightness, contrast, saturation, warmth (legacy contract) | rendered |
| Tint, highlights, shadows, vibrance, sharpness, clarity (new keys) | rendered |
| Effect stack: vignette, film grain, bloom, glow, gaussian blur, chromatic aberration, halation, monochrome | rendered (ordered, intensity 0–100, enable/bypass, reorder, remove) |
| Filter library: 21 presets across 10 categories, intensity-blended, editable after application | rendered |
| RGB curves, tone curves, HSL, selective color, color balance, split toning, LUT import | **not implemented** — documented as future work, no placeholder controls shipped |

Presets are recipes: applying one writes its adjustment/effect values into the
document (plus the preset id and intensity), so a saved project reproduces the
same look even if the library later changes.

## Parameter contracts

- Slider range −100…100 for all photo adjustments; effects intensity 0…100
  (photo) and 0…1 (video). Values are clamped at the model boundary.
- Video color grade: ±100 → ±1.5 EV exposure, ±0.5 contrast multiplier,
  ±1.0 saturation multiplier, ±60 000 mK-equivalent temperature shift — the
  same mapping as the photo engine.
- Backward compatibility: `AVIRAPhotoAdjustments`, `AVIRAPhotoDocument`,
  `AVIRAPhotoEditSnapshot`, `AVIRAClipTransition` (easing) and the clip
  `effects` field all decode documents written before this phase (missing
  keys default to neutral). No schema version bump was required.

## Performance considerations

- One `CIContext` per renderer (photo engine and compositor), created once
  with `cacheIntermediates: false`; frames are rendered directly into the
  `AVVideoCompositionRenderContext`'s pixel buffers (Rec. 709 color space).
- Effect stacks skip disabled and zero-intensity entries entirely.
- The compositor renders off the main actor by AVFoundation's design; SwiftUI
  state updates remain on the main actor.
- Photo preview uses the existing downscaled (≤1280 px) proxy; export uses the
  full-resolution source.
- Slider drags commit once at drag end (one undo entry, one playback reload).
- Known cost: per-frame Core Image chains add render latency versus the
  previous identity video composition; the 8 transition types and 5 video
  effects stay within the CI filter graph. Metal-backed CIContext is used
  automatically by the system where available — no justified custom Metal
  pipeline in this phase.

## Accessibility

All new controls expose VoiceOver labels, disabled states, and selected-state
traits; slider drags commit on end so VoiceOver users are not flooded with
announcements. Existing editor surfaces are unchanged.

## Automated coverage

- `AVIRAVideoEffectsTests` — transition parsing, planning windows (precedence,
  capping, adjacency, explicit fallback), eased progress, opacity factors,
  keyframe evaluation through the compositor's math, grade/effect contracts.
- `AVIRAPhotoEffectsTests` — new adjustment keys and clamps, legacy-JSON
  decode compatibility, effect-stack mutations and undo, filter library
  structure (unique ids, populated categories, recipe distinctness), intensity
  scaling, render-parameter mapping.
- `AVIRAPhase12ExportTests` — real AVFoundation export of a timeline with a
  color grade, effect stack, opacity keyframes and a cross dissolve; asserts
  the plan carries the native compositor, that no "not rendered" diagnostics
  remain, and that decoded exported frames prove the transition and grade
  actually changed pixels (midpoint luminance strictly between both clips).
- Existing suites untouched; reducer gained tested-by-contract actions
  (`keyframeRemoved`, `clipEffectUpsert/Removed/Moved`).

## Known limitations (explicitly not claimed)

- Still-image timeline clips, text clips, and additional video tracks are not
  rendered (explicit diagnostics as before).
- RGB curves / tone curves / HSL / selective color / split toning / LUT import
  are future work; no placeholder controls exist.
- Object/face/planar tracking: not implemented, no placeholder UI.
- Wallpaper effects (blur/grade treatments in Wallpaper Studio): **not in this
  phase** — documented as the next slice.
- Physical-device rendering (thermal, real PhotoKit, hardware codecs):
  pending, as in previous phases.
