# AVIRA OLED-Neutral Color Architecture

## Intent

AVIRA's wallpaper, photo, and video workspaces share one dark, color-neutral interface. The UI communicates tool state and media type without tinting, filtering, compositing, or otherwise changing the pixels being previewed or exported.

## Neutral surfaces

| Role | Token | Value |
|---|---|---|
| App root | background | #09090B |
| Media matte | mediaCanvas | #000000 |
| Main sheets and panels | surface | #121215 |
| Floating controls | surfaceElevated / surfaceFloating | #1A1A1F |
| Subtle separators | border | #2A2A32 |
| Primary text | foreground | #F2F4F7 |
| Secondary text | muted | #9CA3AF |
| Tertiary text | mutedSubtle | #646B75 |

The media matte is a presentation surface only. It must remain outside the source image/video and outside the export render graph. It is used to fill unused canvas area around contained media and letterboxing, never to composite black into the exported pixels.

## Semantic mode and layer accents

| Role | Token | Value |
|---|---|---|
| Active tools and P3/HDR indicators | primary / p3Hdr | #38BDF8 |
| AI and masking | aiMask | #8B5CF6 |
| Video clips | videoClip | #2D6CDF |
| Audio and beat sync | audioBeat | #10B981 |
| LUT/color layers | lutLayer | #EC4899 |
| Typography overlays | typeOverlay | #F59E0B |
| Timeline playhead / recording | playhead | #FF453A |
| Rec.709 indicator | rec709 | #22C55E |
| HDR peak warning | hdrPeak | #F59E0B |
| Clipping warning | clipping | #EF4444 |
| Light lockscreen preview | wallpaperPreviewLight | #F8FAFC |

Semantic accents are UI-only. Never apply them as image overlays, color transforms, LUTs, waveform tints, or media export processing.

## Runtime rules

- AVIRA editor chrome defaults to dark appearance; the wallpaper editor exposes an independent dark/light lockscreen preview toggle without switching app chrome.
- theme.config.js is the shared source of truth for NativeWind and runtime theme tokens.
- AVIRA_COLORS remains the legacy brand compatibility layer. AVIRA_OLED_COLORS is applied to the wallpaper, photo, and video editing workspaces so unrelated brand/marketing surfaces are not unintentionally recolored.
- Video timeline clip colors use the semantic video, audio, and typography roles. The playhead uses the recording/playhead red.
- Keep media preview surfaces at true black where the matte is visible. Do not tint the media itself.
- Preserve the source media's declared color space and transfer function. P3/HDR indicators are status signals, not color-management transforms.

## Display note

On OLED displays, true-black matte pixels can be switched off by the panel. This can reduce emitted light in those regions, but actual battery savings depend on display technology, brightness, and how much of the screen is black. A black UI matte does not expand the encoded dynamic range of the media itself.