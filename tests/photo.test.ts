import { describe, expect, it } from "vitest";
import { createPhotoDocument, getPresetAdjustments, photoReducer } from "../features/photo/model";

describe("A.V.I.R.A. photo adjustments", () => {
  it("stores an imported source URI without changing editing values", () => {
    const initial = createPhotoDocument();
    const imported = photoReducer(initial, { type: "SOURCE_SELECTED", uri: "file://photo.jpg" });
    expect(imported.sourceUri).toBe("file://photo.jpg");
    expect(imported.adjustments).toEqual(initial.adjustments);
    expect(imported.revision).toBe(1);
  });

  it("bounds adjustments and increments the document revision", () => {
    const initial = createPhotoDocument("Test photo");
    const changed = photoReducer(initial, { type: "ADJUSTMENT_SET", key: "contrast", value: 180 });
    expect(changed.adjustments.contrast).toBe(100);
    expect(changed.revision).toBe(1);
  });

  it("applies presets and restores the original adjustment state", () => {
    const initial = createPhotoDocument();
    const cinema = photoReducer(initial, { type: "PRESET_APPLIED", preset: "cinema" });
    expect(cinema.adjustments).toEqual(getPresetAdjustments("cinema"));
    const reset = photoReducer(cinema, { type: "RESET" });
    expect(reset.adjustments).toEqual({ exposure: 0, brightness: 0, contrast: 0, saturation: 0, warmth: 0 });
    expect(reset.revision).toBe(2);
  });

  it("keeps crop framing non-destructive and bounds zoom", () => {
    const initial = createPhotoDocument();
    const portrait = photoReducer(initial, { type: "CROP_PRESET_SET", preset: "portrait" });
    const rotated = photoReducer(portrait, { type: "CROP_ROTATE", direction: "clockwise" });
    const zoomed = photoReducer(rotated, { type: "CROP_ZOOM_SET", value: 9 });

    expect(zoomed.crop).toEqual({ preset: "portrait", rotation: 90, zoom: 2.5 });
    expect(zoomed.adjustments).toEqual(initial.adjustments);
    expect(zoomed.revision).toBe(3);
  });

  it("resets crop, filter selection, and adjustments together", () => {
    const initial = createPhotoDocument();
    const changed = photoReducer(initial, { type: "PRESET_APPLIED", preset: "warm" });
    const cropped = photoReducer(changed, { type: "CROP_PRESET_SET", preset: "square" });
    const reset = photoReducer(cropped, { type: "RESET" });

    expect(reset.activePreset).toBe("original");
    expect(reset.crop).toEqual({ preset: "original", rotation: 0, zoom: 1 });
    expect(reset.revision).toBe(3);
  });
});
