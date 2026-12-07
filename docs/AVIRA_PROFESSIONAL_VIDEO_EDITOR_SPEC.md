# AVIRA Professional Video Editor — Capability Specification and Delivery Plan

Status: target specification; implementation is staged and is not represented as complete.
Platforms: iPhone and iPad first; desktop-class interaction model adapted to touch, with external keyboard and pointer support where available.
Product principle: precision, reliability, non-destructive editing, and output integrity take priority over one-tap effects.

## 1. Current repository audit (verified against main)

The current editor is a useful early foundation, not yet a professional nonlinear editor.

### Present foundations
- Expo Router video-editor screen with preview, playback controls, timeline UI, title insertion, export profiles, batch-export queue, and job cancellation/retry flows.
- Timeline document model with video/audio/text clip kinds, tracks, clip selection, split, trim, move, delete, markers, and numeric keyframes for position X/Y and opacity.
- Undo/redo reducer history (in-memory state history).
- Local project persistence and media-asset registration.
- Native Expo module boundary with preview-frame extraction, proxy preparation, cancellation, and export progress events.
- iOS AVFoundation and Android Media3 Transformer adapters.
- Export profiles currently include Draft, Social 1080, and Master 4K; output format options are MP4/MOV in the TypeScript settings model.

### Verified limitations that must not be hidden
- The timeline model currently supports only video, audio, and text clips; it does not yet model image, title/shape, adjustment, effect, nested-sequence, multicam, or compound-clip tracks as first-class editable layers.
- Keyframes currently cover positionX, positionY, and opacity only.
- The native exporter explicitly accepts exactly one source-backed video clip with no additional clips or layers. It blocks unsupported timelines rather than silently dropping edits.
- Native capability flags currently report compositing=false and audioMixing=false.
- The media-core README describes single-source export and states native compilation/device runtime validation are still required.
- The current TypeScript export settings expose MP4/MOV and 24/30/60 fps, not a complete codec/bitrate/color-space matrix.
- Proxy support exists at the native boundary, but a complete user-facing proxy workflow and media library analysis pipeline are not established by this audit.
- Current native export is not proof of ProRes, RAW, HDR, multicamera, effects, advanced audio mixing, or background-rendering support.
- A stock Expo Go client cannot load a custom AVIRAMediaCore native module unless the capability is provided by that client; use an AVIRA development build for native-engine validation.

## 2. Product requirements and acceptance criteria

### A. Core media handling
- Import video, high-resolution stills, audio, fonts, LUTs (.cube), title/graphic assets, and supported project packages through Photos, Files, camera capture, and external storage.
- Detect and display container, codec, profile, bit depth, chroma subsampling, resolution, frame rate, duration, audio channels/sample rate, color primaries, transfer function, and file size when available.
- Clearly distinguish supported, hardware-dependent, proxy-required, and unsupported formats before editing.
- Media browser: folders/albums, favorites, search, filters, sort, metadata inspector, relink/missing-media workflow, duplicate detection.
- Proxy manager: configurable resolution/codec, background queue, progress, cancel/retry, original/proxy relink, per-project proxy policy, storage estimate, and offline availability.
- Generate thumbnails, contact sheets, audio waveforms, and scene-change suggestions as cancellable background jobs.
- Face/object detection is opt-in, privacy-aware, on-device where supported, and never blocks basic editing.
- Multicam groups: synchronize by waveform or timecode, choose angles, preserve source clips, and expose sync confidence/error.

Acceptance: import never silently transcodes or discards metadata; unsupported media receives a precise reason and recommended fallback.

### B. Timeline and edit precision
- Multiple independently addressable video, audio, title/graphics, effects, and adjustment tracks with a high practical track limit governed by device memory/performance, not a hard-coded small number.
- Track targeting, lock, mute, solo, hide, rename, reorder, color label, and grouping.
- Frame-accurate timebase and rational frame-rate support (including fractional rates); no floating-point drift in edit boundaries.
- Magnetic and freeform modes; snapping controls; ripple, roll, slip, slide, lift, overwrite, insert, split, join, and gap operations.
- Source in/out points, trim handles, precision nudge, J/L/K playback, shuttle, loop, range selection, markers, clip notes, and timeline notes.
- Speed changes: constant speed, reverse, freeze frame, variable speed ramps with editable bezier keyframes and optical-flow frame interpolation when supported.
- Nested sequences, compound clips, multicam clips, synchronized audio, and reusable sequence templates.
- Keyframe system for transform, crop, anchor, rotation, scale, opacity, blend mode, volume, pan, effects, masks, text, and supported color parameters.
- Non-destructive edit decision list (EDL) and project document; source media remains untouched.
- Persistent undo/redo history with named snapshots, autosave checkpoints, crash recovery, and project version restore.

Acceptance: every edit operation is reversible, frame-accurate at project timebase, and round-trips through save/reopen without losing parameters or media references.

### C. Effects, transitions, compositing
- GPU-accelerated effect graph with ordered, bypassable, keyframeable effect stacks and per-effect controls.
- Transition library with editable duration, alignment, easing, and parameters.
- Blur, glow, sharpen, denoise, stylize, distortion, chromatic aberration, particles, and custom effect-pack architecture.
- Point/planar/object/face tracking with confidence display, manual correction, and trackable masks.
- Shape and freehand masks with feather, expansion, inversion, opacity, tracking, and keyframes.
- Chroma key with color sampling, matte preview, spill suppression, edge refinement, and garbage/holdout masks.
- Picture-in-picture, split-screen, transform, crop, blend modes, and multilayer compositing.
- Stabilization with strength/crop controls; optical-flow and gyro-assisted modes only when source metadata and hardware support them.
- Effect compatibility metadata and graceful fallback; never silently omit an effect during export.

Acceptance: preview and final render use the same effect graph and parameter interpretation within documented hardware tolerances.

### D. Color management and image quality
- Color-managed pipeline with explicit input/output color metadata and transform chain.
- Rec.709 baseline; P3 and Rec.2020/HDR paths only on validated device/codec/display combinations.
- Exposure, contrast, highlights, shadows, whites, blacks, temperature, tint, saturation, vibrance, curves, HSL secondary, selective color, vignette, and primary/secondary wheels.
- Waveform, RGB parade, vectorscope, and histogram with legal-range and HDR-aware modes.
- .cube LUT import, preview, strength, stacking, export, and missing-LUT relinking.
- Noise reduction and sharpening with performance presets and full-resolution render controls.
- Explicit tone mapping and metadata policy for HDR-to-SDR and SDR-to-HDR workflows.

Acceptance: export reports actual codec, bit depth, color primaries, transfer function, matrix, frame rate, and audio properties; no claim of HDR or ProRes without verified encoder support.

### E. Audio
- Multitrack audio mixer with meters, peak hold, clipping warnings, solo/mute, bus routing, and gain staging.
- Keyframable gain, pan, fades, and automation curves.
- EQ, compressor, limiter, reverb, de-esser, noise reduction, and dialogue isolation when implemented by validated native DSP or on-device models.
- Ducking with sidechain source, threshold, ratio, attack/release, and manual override.
- Detach/extract audio, waveform sync, sample-accurate alignment, channel mapping, and sync offset.
- Voiceover recording with monitoring, input meter, take selection, punch-in, and external microphone support.
- Multichannel audio metadata, channel layout mapping, sample-rate conversion, and clipping prevention.

Acceptance: audio mix preview and export share the same routing, automation, effects order, and channel map.

### F. Titles, captions, graphics, motion
- Font browser and font import with licensing/availability metadata.
- Typography controls: family, weight, size, tracking, leading, kerning where font engine supports it, alignment, stroke, shadow, background, and safe-area guides.
- Editable lower thirds, title templates, captions, shape layers, lines, paths, and basic 2D motion graphics.
- Keyframeable transform, opacity, text reveal, tracking, and shape properties.
- Caption import/export (SRT and supported subtitle formats), editable timing/style, and optional on-device auto-captioning with language/download status.
- Lottie import only for supported feature subsets with explicit unsupported-feature warnings; no promise of full After Effects project compatibility.

Acceptance: title/caption assets remain editable in project files and render consistently across preview/export.

### G. Export and delivery
- Export settings: container, codec, resolution, aspect ratio, exact frame rate, bitrate/quality, bit depth, chroma format, color space/HDR metadata, audio codec, sample rate, channel layout, and range.
- Presets for social, web, broadcast/master, archive, and custom user presets; preset labels must describe verified output.
- H.264/H.265/HEVC baseline; ProRes and RAW only where OS/device/encoder APIs support them and validation proves output.
- Render queue with background execution where platform policy permits, progress, ETA only when reliable, pause/cancel/retry, thermal/memory guardrails, and failure diagnostics.
- Batch/version exports with deterministic names, output destination, collision handling, and export manifest.
- Share sheet and platform-targeted presets; never claim direct platform publishing without an authenticated supported integration.
- Project package import/export including timeline, proxies policy, LUTs, fonts/assets subject to rights, and missing-media manifest.
- Cloud collaboration is optional and separate from offline editing; conflict resolution and version history required before collaborative edits are advertised.

Acceptance: exported file is probed after render; actual properties are checked against requested settings and a clear warning is shown when a hardware encoder substitutes or rejects a setting.

### H. Professional workflow and mobile strengths
- Non-destructive adjustment layers, effect stacks, templates, reusable title/effect presets.
- External keyboard shortcuts, pointer/trackpad support, configurable gestures, accessible labels, scalable controls, one-handed layout option, and high-contrast/focus states.
- Performance profiles: full, balanced, proxy, and low-power; preview resolution controls; memory and thermal-aware quality reduction.
- GPU acceleration where available, with CPU fallback and explicit capability reporting.
- Autosave, recovery journal, project snapshots, backup/restore, storage manager, and safe cleanup of orphaned proxies.
- Background job policy respects iOS/Android suspension and resumes/retries safely.
- External display preview and hardware-accelerated decode/encode only where validated.
- Offline editing is a core requirement; optional online services must not block local projects.

Acceptance: app remains responsive during background media work, survives interruption, and can recover the latest consistent project state.

## 3. UX architecture

- Preview/canvas remains the dominant surface.
- Persistent editor top bar: back/project title, undo, redo, project status, export.
- Context-sensitive tool dock: Select, Trim, Split, Transform, Audio, Color, Effects, Titles, Mask, Speed.
- Timeline workspace with track headers, ruler, playhead, snapping, zoom, horizontal navigation, and track controls.
- Inspector panel/sheet changes with selected object and exposes all supported parameters without burying frequent controls.
- iPhone: compact contextual bottom tool dock, precise touch targets, pinch zoom, scrubber, and inspector sheets.
- iPad: expanded timeline, persistent tool rail, canvas, and inspector side panel.
- External display/desktop: keyboard shortcuts, pointer precision, multi-panel workspace, and scalable timeline.
- Avoid whole-page vertical scrolling in the editor. Horizontal timeline navigation and focused inspector sheets are intentional; long media bins/lists may scroll.
- Never reduce touch targets or hide critical controls just to satisfy a zero-scroll slogan.

## 4. Delivery phases and gates

### Phase 0 — capability contract and truthful UX
- Implement capability registry by platform/device/OS/codec.
- Gate every feature by actual native capability; unsupported actions explain why.
- Create golden test media set and export-probe validation.
- Replace ambiguous "Master 4K" promises with verified presets until full render path supports timeline composition.

### Phase 1 — dependable NLE foundation
- Expand project schema with stable IDs, rational timebase, track types, source metadata, clip effects, transform, audio automation, and serialization migrations.
- Implement frame-accurate multi-track timeline operations and bounded snapshot history.
- Complete media browser, relink workflow, waveform generation, thumbnails, and proxy lifecycle.
- Build a native render graph that exports all supported tracks without silently dropping layers.
- Add render queue recovery and export-file verification.

### Phase 2 — compositing and motion
- Multiple video/title/graphic layers, transitions, blend modes, masks, keyframe curves, speed ramps, freeze/reverse, compound/nested sequences.
- GPU preview/render parity and tracking/stabilization.

### Phase 3 — color and audio post
- Color-managed pipeline, scopes, curves/wheels/HSL, LUTs, HDR where verified.
- Multitrack audio mixer, DSP effects, voiceover, ducking, sync tools.

### Phase 4 — advanced ingest and finishing
- Multicam, RAW/ProRes ingest/encode where hardware allows, scene analysis, face/object tools, advanced captions and motion graphics.
- Project package exchange, external display, batch delivery and collaboration.

### Phase 5 — platform polish and certification
- Device matrix for supported iPhones/iPads, thermal/battery/memory testing, accessibility, keyboard/trackpad/gesture QA, interruption/recovery tests, export conformance and long-duration soak tests.

## 5. Definition of done

A feature is complete only when:
1. It exists in the project model and user interface.
2. It is non-destructive and serializes/reopens correctly.
3. Preview and export implement the same behavior.
4. It has unit/integration tests and golden media validation.
5. Unsupported hardware is handled explicitly.
6. It passes iOS and Android native builds and device runtime tests on declared devices.
7. Performance, memory, battery, thermal, and interruption behavior are measured.
8. Documentation and capability reporting match the actual implementation.

Do not mark a capability as supported based on a visible control, mock UI, stub, TypeScript-only reducer, or successful web build. Do not silently discard timeline layers during export.
