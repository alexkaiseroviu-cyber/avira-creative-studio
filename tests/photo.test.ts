import { describe, expect, it } from "vitest";
import { createPhotoDocument, getPresetAdjustments, photoReducer } from "../features/photo/model";

describe("A.V.I.R.A. photo adjustments", () => {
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
});
