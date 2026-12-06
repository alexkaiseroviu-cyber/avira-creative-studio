import { describe, expect, it } from "vitest";
import { createWallpaperDocument, wallpaperReducer } from "../features/wallpaper/model";

describe("A.V.I.R.A. wallpaper studio", () => {
  it("switches device presets and tracks revisions", () => {
    const initial = createWallpaperDocument();
    const tablet = wallpaperReducer(initial, { type: "DEVICE_SET", device: "tablet" });
    expect(tablet.device).toBe("tablet");
    expect(tablet.revision).toBe(1);
  });

  it("does not create revisions for no-op device changes", () => {
    const initial = createWallpaperDocument();
    expect(wallpaperReducer(initial, { type: "DEVICE_SET", device: initial.device })).toBe(initial);
  });

  it("restores a saved document without incrementing its revision", () => {
    const initial = createWallpaperDocument();
    const saved = { ...initial, device: "android" as const, revision: 8 };
    expect(wallpaperReducer(initial, { type: "DOCUMENT_RESTORED", document: saved })).toBe(saved);
  });

  it("enables composition foundations and bounds layers", () => {
    let document = createWallpaperDocument();
    document = wallpaperReducer(document, { type: "PARALLAX_TOGGLED" });
    document = wallpaperReducer(document, { type: "LIVE_WALLPAPER_TOGGLED" });
    expect(document.parallaxEnabled).toBe(true);
    expect(document.liveWallpaperEnabled).toBe(true);
    for (let index = 0; index < 30; index += 1) document = wallpaperReducer(document, { type: "LAYER_ADDED" });
    expect(document.layers).toBe(24);
    expect(document.revision).toBe(23);
    expect(wallpaperReducer(document, { type: "LAYER_ADDED" })).toBe(document);
  });
});
