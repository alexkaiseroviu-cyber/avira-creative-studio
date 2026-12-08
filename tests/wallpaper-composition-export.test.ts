import { describe, expect, it, vi } from "vitest";
import { createWallpaperComposition, type WallpaperLayer } from "../features/wallpaper/composition";
import { createWallpaperDocument, wallpaperReducer } from "../features/wallpaper/model";
import { buildWallpaperComposition, getWallpaperCompositionExportSupport } from "../features/wallpaper/render";

const { requireNativeModule } = vi.hoisted(() => ({ requireNativeModule: vi.fn() }));

vi.mock("expo-modules-core", () => ({ requireNativeModule }));
vi.mock("react-native", () => ({ Platform: { OS: "ios" } }));

function compositionWithImage() {
  const document = wallpaperReducer(createWallpaperDocument(), { type: "SOURCE_SELECTED", uri: "file:///photos/a.jpg" });
  return buildWallpaperComposition(document);
}

function withLayer(layer: WallpaperLayer) {
  const base = compositionWithImage();
  return { ...base, layers: [...base.layers, layer] };
}

const baseLayer = {
  visible: true,
  locked: false,
  opacity: 1,
  blendMode: "normal" as const,
  transform: { x: 0, y: 0, width: 1, height: 1, rotation: 0, scaleX: 1, scaleY: 1 },
};

describe("wallpaper composition builder", () => {
  it("describes an imported image as one full-canvas cover layer on the panel canvas", () => {
    const composition = compositionWithImage();
    expect(composition.canvas).toEqual({ width: 1320, height: 2868, background: "#09090B" });
    expect(composition.layers).toHaveLength(1);
    expect(composition.layers[0]).toMatchObject({ type: "image", sourceUri: "file:///photos/a.jpg", fit: "cover" });
    expect(composition.selectedLayerId).toBe(composition.layers[0].id);
  });

  it("widens the canvas when parallax overscan is enabled", () => {
    const document = wallpaperReducer(
      wallpaperReducer(createWallpaperDocument(), { type: "SOURCE_SELECTED", uri: "file:///photos/a.jpg" }),
      { type: "PARALLAX_TOGGLED" },
    );
    expect(buildWallpaperComposition(document).canvas.width).toBe(Math.round(1320 * 1.1));
  });

  it("has no layers before an image is imported", () => {
    expect(buildWallpaperComposition(createWallpaperDocument()).layers).toHaveLength(0);
  });
});

describe("wallpaper composition export gate", () => {
  it("supports the single plain image layer the native renderer can render", () => {
    expect(getWallpaperCompositionExportSupport(compositionWithImage())).toEqual({ supported: true, blockReasons: [] });
  });

  it("blocks an empty composition", () => {
    const support = getWallpaperCompositionExportSupport(createWallpaperComposition("w1"));
    expect(support.supported).toBe(false);
    expect(support.blockReasons[0]).toContain("no layers");
  });

  it("blocks text layers instead of dropping them at export", () => {
    const support = getWallpaperCompositionExportSupport(
      withLayer({
        ...baseLayer,
        id: "t1",
        name: "Title",
        type: "text",
        text: "Hello",
        fontFamily: "System",
        fontSize: 64,
        fontWeight: "bold",
        color: "#FFFFFF",
        alignment: "center",
        letterSpacing: 0,
        lineHeight: 1.2,
      }),
    );
    expect(support.supported).toBe(false);
    expect(support.blockReasons.join(" ")).toContain('Text layer "Title"');
  });

  it("blocks a second image layer, masks, blend modes, opacity, and transforms", () => {
    const base = compositionWithImage();
    const image = base.layers[0];
    if (image.type !== "image") throw new Error("expected image layer");
    const twoLayers = getWallpaperCompositionExportSupport({ ...base, layers: [image, { ...image, id: "second" }] });
    expect(twoLayers.supported).toBe(false);
    expect(twoLayers.blockReasons.join(" ")).toContain("Multiple image layers");
    const cases: WallpaperLayer[] = [
      { ...image, mask: { kind: "alpha", sourceUri: "file:///m.png", enabled: true } },
      { ...image, blendMode: "multiply" },
      { ...image, opacity: 0.5 },
      { ...image, visible: false },
      { ...image, transform: { ...image.transform, x: 0.25 } },
      { ...image, fit: "contain" },
    ];
    for (const layer of cases) {
      const support = getWallpaperCompositionExportSupport({ ...base, layers: [layer] });
      expect(support.supported).toBe(false);
      expect(support.blockReasons.length).toBeGreaterThan(0);
    }
  });

  it("blocks a canvas that does not match the device panel", () => {
    const base = compositionWithImage();
    const support = getWallpaperCompositionExportSupport({ ...base, canvas: { ...base.canvas, height: 1000 } });
    expect(support.supported).toBe(false);
    expect(support.blockReasons.join(" ")).toContain("device panel");
  });
});
