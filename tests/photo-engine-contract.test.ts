import { describe, expect, it } from "vitest";
import { createPhotoDocument, photoReducer } from "../features/photo/document";
import { identityCurve, evaluateCurve } from "../features/photo/math";
import { normalizeRenderResult } from "../features/photo/engine";

describe("photo engine native boundary", () => {
  it("rejects missing or fabricated native preview metadata", () => {
    expect(() => normalizeRenderResult({ uri: "memory://placeholder", width: 0, height: 0 })).toThrow(/invalid output/i);
    expect(() => normalizeRenderResult({ uri: "undefined", width: NaN, height: 10 })).toThrow(/invalid output/i);
  });

  it("accepts only a concrete native render result", () => {
    expect(normalizeRenderResult({ uri: "file:///cache/preview.jpg", width: 640, height: 480, bytes: 1234 }))
      .toMatchObject({ uri: "file:///cache/preview.jpg", width: 640, height: 480, bytes: 1234, colorSpace: "srgb" });
  });

  it("retains crop preset aspect ratios and the complete HSL hue range", () => {
    let doc = createPhotoDocument();
    doc = photoReducer(doc, { type: "CROP_PRESET", preset: "square" });
    expect(doc.crop.width / doc.crop.height).toBeCloseTo(1);
    doc = photoReducer(doc, { type: "CROP_PRESET", preset: "portrait" });
    expect(doc.crop.width / doc.crop.height).toBeCloseTo(4 / 5);
    doc = photoReducer(doc, { type: "HSL_SET", channel: "red", component: "hue", value: -180 });
    expect(doc.hsl.red.hue).toBe(-180);
    doc = photoReducer(doc, { type: "HSL_SET", channel: "blue", component: "hue", value: 180 });
    expect(doc.hsl.blue.hue).toBe(180);
  });

  it("evaluates an identity curve without changing pixel values", () => {
    for (const x of [0, 0.1, 0.3, 0.5, 0.9, 1]) {
      expect(evaluateCurve(identityCurve(), x)).toBeCloseTo(x);
    }
  });
});
