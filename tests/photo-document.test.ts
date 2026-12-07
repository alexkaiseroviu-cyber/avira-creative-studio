import { describe, expect, it } from "vitest";
import {
  createPhotoDocument,
  photoReducer,
  serializeDocument,
  deserializeDocument,
  DEFAULT_ADJUSTMENTS,
} from "../features/photo/document";
import { getPresetAdjustments } from "../features/photo/model";
import {
  exposureMultiplier,
  applyContrast,
  applyTemperature,
  evaluateCurve,
  identityCurve,
  rgbToHsl,
  hslToRgb,
} from "../features/photo/math";
import { stagesRequired, hasEdits } from "../features/photo/processing-order";

describe("Photo document v2", () => {
  it("creates a clean document with identity state", () => {
    const doc = createPhotoDocument("Test");
    expect(doc.version).toBe(2);
    expect(doc.title).toBe("Test");
    expect(doc.adjustments).toEqual(DEFAULT_ADJUSTMENTS);
    expect(doc.crop.width).toBe(1);
    expect(doc.history).toEqual([]);
    expect(doc.layers).toEqual([]);
    expect(hasEdits(doc)).toBe(false);
  });

  it("stores source without mutating adjustments", () => {
    const initial = createPhotoDocument();
    const next = photoReducer(initial, {
      type: "SOURCE_SELECTED",
      uri: "file://test.dng",
      width: 6000,
      height: 4000,
      colorSpace: "display-p3",
    });
    expect(next.sourceUri).toBe("file://test.dng");
    expect(next.sourceWidth).toBe(6000);
    expect(next.adjustments).toEqual(initial.adjustments);
    expect(next.revision).toBe(1);
  });

  it("bounds adjustment values", () => {
    const doc = createPhotoDocument();
    const next = photoReducer(doc, { type: "ADJUSTMENT_SET", key: "contrast", value: 250 });
    expect(next.adjustments.contrast).toBe(100);
    const low = photoReducer(doc, { type: "ADJUSTMENT_SET", key: "exposure", value: -300 });
    expect(low.adjustments.exposure).toBe(-100);
  });

  it("records grouped history commits", () => {
    let doc = createPhotoDocument();
    doc = photoReducer(doc, { type: "ADJUSTMENT_SET", key: "exposure", value: 12 });
    doc = photoReducer(doc, { type: "GROUPED_COMMIT", label: "Exposure" });
    expect(doc.history.length).toBe(1);
    expect(doc.history[0].label).toBe("Exposure");
    expect(doc.historyIndex).toBe(0);
  });

  it("creates and restores named snapshots", () => {
    let doc = createPhotoDocument();
    doc = photoReducer(doc, { type: "ADJUSTMENT_SET", key: "saturation", value: 40 });
    doc = photoReducer(doc, { type: "SNAPSHOT_CREATE", name: "Punchy" });
    expect(doc.snapshots.length).toBe(1);
    doc = photoReducer(doc, { type: "ADJUSTMENT_SET", key: "saturation", value: -20 });
    doc = photoReducer(doc, { type: "SNAPSHOT_RESTORE", id: doc.snapshots[0].id });
    expect(doc.adjustments.saturation).toBe(40);
  });

  it("serialises and deserialises round-trip", () => {
    let doc = createPhotoDocument("Round trip");
    doc = photoReducer(doc, { type: "ADJUSTMENT_SET", key: "temperature", value: 15 });
    doc = photoReducer(doc, { type: "CROP_PRESET", preset: "square" });
    const json = serializeDocument(doc);
    const restored = deserializeDocument(json);
    expect(restored.adjustments.temperature).toBe(15);
    expect(restored.crop.preset).toBe("square");
    expect(restored.title).toBe("Round trip");
  });

  it("applies legacy presets via compatibility helper", () => {
    const cinema = getPresetAdjustments("cinema");
    expect(cinema.contrast).toBe(18);
    expect(cinema.saturation).toBe(-4);
  });

  it("computes required stages correctly", () => {
    let doc = createPhotoDocument();
    expect(stagesRequired(doc)).toEqual([]);
    doc = photoReducer(doc, { type: "ADJUSTMENT_SET", key: "exposure", value: 10 });
    expect(stagesRequired(doc)).toContain("exposure");
    doc = photoReducer(doc, { type: "ADJUSTMENT_SET", key: "temperature", value: 5 });
    expect(stagesRequired(doc)).toContain("whiteBalance");
  });
});

describe("Adjustment mathematics", () => {
  it("exposure multiplier is exponential", () => {
    expect(exposureMultiplier(0)).toBeCloseTo(1);
    expect(exposureMultiplier(100)).toBeCloseTo(2);
    expect(exposureMultiplier(-100)).toBeCloseTo(0.5);
  });

  it("contrast preserves midpoint", () => {
    expect(applyContrast(0.5, 50)).toBeCloseTo(0.5);
    expect(applyContrast(0.8, 30)).toBeGreaterThan(0.8);
  });

  it("temperature warms red and cools blue", () => {
    const [r, , b] = applyTemperature(0.5, 0.5, 0.5, 50);
    expect(r).toBeGreaterThan(0.5);
    expect(b).toBeLessThan(0.5);
  });

  it("curve evaluation is identity for identity points", () => {
    const pts = identityCurve();
    expect(evaluateCurve(pts, 0.3)).toBeCloseTo(0.3);
    expect(evaluateCurve(pts, 0)).toBe(0);
    expect(evaluateCurve(pts, 1)).toBe(1);
  });

  it("rgb/hsl round trip is stable", () => {
    const [h, s, l] = rgbToHsl(0.8, 0.2, 0.3);
    const [r, g, b] = hslToRgb(h, s, l);
    expect(r).toBeCloseTo(0.8, 5);
    expect(g).toBeCloseTo(0.2, 5);
    expect(b).toBeCloseTo(0.3, 5);
  });
});
