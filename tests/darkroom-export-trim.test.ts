import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * Behavior contracts for the Pro Darkroom export sheet and video trim bar.
 *
 * The components themselves are React Native views, so — like the bridge
 * contract test — these assertions pin the wiring that matters:
 * which formats the sheet offers, how Save/Share reach the screens, and
 * that scrubbing seeks the native player in absolute microseconds.
 */

const exportSheet = readFileSync("components/darkroom/export-sheet.tsx", "utf8");
const trimBar = readFileSync("components/darkroom/video-trim-bar.tsx", "utf8");
const photoEditor = readFileSync("app/editor/photo.tsx", "utf8");
const wallpaperEditor = readFileSync("app/editor/wallpaper.tsx", "utf8");
const videoEditor = readFileSync("app/editor/video.tsx", "utf8");
const iosModule = readFileSync("modules/avira-media-core/ios/AVIRAMediaCoreModule.swift", "utf8");

describe("Darkroom export sheet", () => {
  it("offers JPEG as the only selectable format while the renderer is JPEG-only", () => {
    expect(exportSheet).toContain('const supported = f === "JPEG"');
    expect(exportSheet).toContain("disabled={!supported}");
    expect(exportSheet).toContain('useState<ExportFormat>("JPEG")');
  });

  it("says why HEIC/PNG are unavailable instead of silently relabelling", () => {
    expect(exportSheet).toContain("The native renderer writes JPEG today. HEIC/PNG options unlock when the encoder supports them.");
  });

  it("forwards the chosen resolution and format to onSave, and gates Share behind a callback", () => {
    expect(exportSheet).toContain("onSave(resolution, format)");
    expect(exportSheet).toContain("{onShare ? (");
    expect(exportSheet).toContain('accessibilityLabel="Save to Photos"');
    expect(exportSheet).toContain('accessibilityLabel="Share export"');
  });

  it("disables Save while busy", () => {
    expect(exportSheet).toContain("disabled={busy}");
    expect(exportSheet).toContain('busy ? "Rendering…" : "Save to Photos"');
  });

  it("photo editor Save runs the real render pipeline, Share uses the rendered file", () => {
    expect(photoEditor).toContain("onSave={() => { setExportVisible(false); void apply(); }}");
    expect(photoEditor).toContain("onShare={() => { void shareExport(); }}");
    expect(photoEditor).toContain("buildPhotoRenderRequest(document, sourceSize");
    expect(photoEditor).toContain("renderPhotoToFile(request)");
    expect(photoEditor).toContain("saveImageToPhotoLibrary(rendered.outputUri)");
    expect(photoEditor).toContain("Share.share({ url: renderedUri");
  });

  it("wallpaper editor Save runs the panel-size render, Share uses the exported file", () => {
    expect(wallpaperEditor).toContain("onSave={() => { setExportVisible(false); void exportWallpaper(); }}");
    expect(wallpaperEditor).toContain("onShare={() => { void shareExport(); }}");
    expect(wallpaperEditor).toContain("buildWallpaperRenderRequest(document, sourceSize)");
    expect(wallpaperEditor).toContain("Share.share({ url: exportedUri");
  });

  it("native renderer really is JPEG-only, matching the sheet copy", () => {
    expect(iosModule).toContain('"public.jpeg" as CFString');
    expect(iosModule).not.toContain('"public.heic"');
    expect(iosModule).not.toContain('"public.png"');
  });
});

describe("Darkroom video trim bar", () => {
  it("scrubs by converting touch position to absolute microseconds", () => {
    expect(trimBar).toContain("e.x / Math.max(1, width.value)");
    expect(trimBar).toContain("runOnJS(seekFromGesture)(Math.round(ratio * durationUs))");
  });

  it("exposes play/pause and mute with VoiceOver labels", () => {
    expect(trimBar).toContain('accessibilityLabel={playing ? "Pause" : "Play"}');
    expect(trimBar).toContain('accessibilityLabel={muted ? "Unmute preview" : "Mute preview"}');
    expect(trimBar).toContain('accessibilityLabel="Timeline scrubber"');
  });

  it("video editor clamps scrubs to the composition duration before seeking", () => {
    expect(videoEditor).toContain("const clamped = Math.max(0, Math.min(spec.durationUs, positionUs));");
    expect(videoEditor).toContain("seekCompositionPlayer(playerId, clamped);");
    expect(videoEditor).toContain("onSeek={handleScrub}");
  });

  it("video editor mute toggle flips state and calls the native mute", () => {
    expect(videoEditor).toContain("const next = !muted;");
    expect(videoEditor).toContain("setMuted(next);");
    expect(videoEditor).toContain("setCompositionPlayerMuted(playerId, next);");
    expect(videoEditor).toContain("onToggleMute={toggleMute}");
  });

  it("formats microseconds as M:SS.t with tabular numerals", () => {
    expect(trimBar).toContain('`${Math.floor(totalSeconds / 60)}:${String(totalSeconds % 60).padStart(2, "0")}.${tenths}`');
    expect(trimBar).toContain('fontVariant: ["tabular-nums"]');
  });

  it("exposes playback speed and loop controls with VoiceOver labels", () => {
    expect(trimBar).toContain('accessibilityLabel={`Playback speed ${rate} times`}');
    expect(trimBar).toContain("{rate}×");
    expect(trimBar).toContain("onCycleRate()");
    expect(trimBar).toContain('accessibilityLabel={loop ? "Loop on" : "Loop off"}');
    expect(trimBar).toContain("onToggleLoop()");
  });

  it("video editor cycles rates through the native rate bridge", () => {
    expect(videoEditor).toContain("COMPOSITION_PLAYBACK_RATES[(index + 1) % COMPOSITION_PLAYBACK_RATES.length]");
    expect(videoEditor).toContain("setCompositionPlayerRate(playerId, next);");
    expect(videoEditor).toContain("rate={rate}");
    expect(videoEditor).toContain("onCycleRate={() => {");
  });

  it("video editor re-applies the chosen rate after a (re)load, like mute", () => {
    expect(videoEditor).toContain("if (playerReady) setCompositionPlayerRate(playerId, rate);");
  });

  it("video editor loops in JS on didJustFinish when loop is enabled", () => {
    expect(videoEditor).toContain("if (next.didJustFinish && loop && playerReady && spec) {");
    expect(videoEditor).toContain("seekCompositionPlayer(playerId, 0);");
    expect(videoEditor).toContain("setCompositionPlayerPlaying(playerId, true);");
    expect(videoEditor).toContain("onToggleLoop={() => {");
  });

  it("photo editor long-press on an attribute resets only that adjustment, undoably", () => {
    expect(photoEditor).toContain("onLongPress={() => {");
    expect(photoEditor).toContain("commit(snapshot());");
    expect(photoEditor).toContain("setAdjustment(attr.key, 0);");
    expect(photoEditor).toContain("Long press to reset to zero");
  });
});
