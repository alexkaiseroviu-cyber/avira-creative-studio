import { describe, expect, it } from "vitest";
import { createWallpaperDocument, wallpaperReducer } from "../features/wallpaper/model";

describe("A.V.I.R.A. wallpaper studio", () => {
  it("switches device presets and tracks revisions", () => {
    const initial = createWallpaperDocument();
    const tablet = wallpaperReducer(initial, { type: "DEVICE_SET", device: "tablet" });
    expect(tablet.device).toBe("tablet");
    expect(tablet.revision).toBe(1);
  });

  it("enables composition foundations and bounds layers", () => {
    let document = createWallpaperDocument();
    document = wallpaperReducer(document, { type: "PARALLAX_TOGGLED" });
    document = wallpaperReducer(document, { type: "LIVE_WALLPAPER_TOGGLED" });
    expect(document.parallaxEnabled).toBe(true);
    expect(document.liveWallpaperEnabled).toBe(true);
    for (let index = 0; index < 30; index += 1) document = wallpaperReducer(document, { type: "LAYER_ADDED" });
    expect(document.layers).toBe(24);
  });
});
