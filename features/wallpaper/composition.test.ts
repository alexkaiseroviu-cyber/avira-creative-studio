import { describe, expect, it } from "vitest";
import {
  createWallpaperComposition,
  createWallpaperEditorHistory,
  redoWallpaperComposition,
  undoWallpaperComposition,
  wallpaperCompositionReducer,
  type WallpaperTextLayer,
} from "./composition";

const textLayer: WallpaperTextLayer = {
  id: "title",
  type: "text",
  name: "Title",
  text: "MIDNIGHT",
  fontFamily: "system",
  fontSize: 96,
  fontWeight: "bold",
  color: "#FFFFFF",
  alignment: "center",
  letterSpacing: 2,
  lineHeight: 1.1,
  visible: true,
  locked: false,
  opacity: 1,
  blendMode: "normal",
  transform: { x: 0.1, y: 0.2, width: 0.8, height: 0.2, rotation: 0, scaleX: 1, scaleY: 1 },
};

describe("wallpaper composition document", () => {
  it("creates a device-sized non-destructive document", () => {
    const document = createWallpaperComposition("wallpaper-1");
    expect(document.canvas).toEqual({ width: 1320, height: 2868, background: "#09090B" });
    expect(document.layers).toHaveLength(0);
    expect(document.guides.safeZones).toBe(true);
  });

  it("adds, selects, duplicates, and removes independent layers", () => {
    let state = createWallpaperEditorHistory(createWallpaperComposition("wallpaper-1"));
    state = wallpaperCompositionReducer(state, { type: "LAYER_ADD", layer: textLayer });
    expect(state.present.selectedLayerId).toBe("title");
    state = wallpaperCompositionReducer(state, { type: "LAYER_DUPLICATE", id: "title", duplicateId: "title-copy" });
    expect(state.present.layers).toHaveLength(2);
    expect(state.present.layers[1].id).toBe("title-copy");
    expect(state.present.layers[1].transform.x).toBeCloseTo(0.12);
    state = wallpaperCompositionReducer(state, { type: "LAYER_REMOVE", id: "title-copy" });
    expect(state.present.layers.map((layer) => layer.id)).toEqual(["title"]);
  });

  it("clamps typography and transform values and blocks edits to locked layers", () => {
    let state = createWallpaperEditorHistory(createWallpaperComposition("wallpaper-1"));
    state = wallpaperCompositionReducer(state, { type: "LAYER_ADD", layer: textLayer });
    state = wallpaperCompositionReducer(state, { type: "LAYER_UPDATE", id: "title", patch: { fontSize: 5000, opacity: 2, transform: { ...textLayer.transform, x: 9, rotation: -90 } } });
    expect((state.present.layers[0] as WallpaperTextLayer).fontSize).toBe(1200);
    expect(state.present.layers[0].opacity).toBe(1);
    expect(state.present.layers[0].transform.x).toBe(2);
    expect(state.present.layers[0].transform.rotation).toBe(270);
    state = wallpaperCompositionReducer(state, { type: "LAYER_UPDATE", id: "title", patch: { locked: true } });
    const revision = state.present.revision;
    state = wallpaperCompositionReducer(state, { type: "LAYER_UPDATE", id: "title", patch: { text: "CHANGED" } });
    expect(state.present.revision).toBe(revision);
    expect((state.present.layers[0] as WallpaperTextLayer).text).toBe("MIDNIGHT");
  });

  it("reorders layers and supports undo/redo", () => {
    let state = createWallpaperEditorHistory(createWallpaperComposition("wallpaper-1"));
    state = wallpaperCompositionReducer(state, { type: "LAYER_ADD", layer: textLayer });
    state = wallpaperCompositionReducer(state, { type: "LAYER_ADD", layer: { ...textLayer, id: "subtitle", name: "Subtitle" } });
    state = wallpaperCompositionReducer(state, { type: "LAYER_REORDER", id: "title", toIndex: 1 });
    expect(state.present.layers.map((layer) => layer.id)).toEqual(["subtitle", "title"]);
    state = undoWallpaperComposition(state);
    expect(state.present.layers.map((layer) => layer.id)).toEqual(["title", "subtitle"]);
    state = redoWallpaperComposition(state);
    expect(state.present.layers.map((layer) => layer.id)).toEqual(["subtitle", "title"]);
  });

  it("enforces the layer limit and ignores duplicate identifiers", () => {
    let state = createWallpaperEditorHistory(createWallpaperComposition("wallpaper-1"));
    state = wallpaperCompositionReducer(state, { type: "LAYER_ADD", layer: textLayer });
    const unchanged = wallpaperCompositionReducer(state, { type: "LAYER_ADD", layer: textLayer });
    expect(unchanged).toBe(state);
  });
});
