/**
 * Deterministic processing order for non-destructive photo pipeline.
 * Order is fixed so identical documents always produce identical pixels.
 */

import type { PhotoDocument, PhotoAdjustments } from "./types";

/**
 * Canonical order of global operations.
 * Crop / transform is applied last for preview (or first for export depending on pipeline).
 * Local adjustments are applied after global tone, before detail.
 */
export const GLOBAL_PROCESS_ORDER = [
  "whiteBalance", // temperature + tint
  "exposure",
  "contrast",
  "highlightsShadows", // highlights, shadows, whites, blacks
  "brightness",
  "parametricCurve",
  "toneCurve",
  "hsl",
  "vibranceSaturation",
  "blackAndWhite",
  "clarityTexture",
  "dehaze",
  "sharpen",
  "noiseReduction",
  "vignette",
  "grain",
  "cropTransform",
] as const;

export type ProcessStage = (typeof GLOBAL_PROCESS_ORDER)[number];

export function stagesRequired(doc: PhotoDocument): ProcessStage[] {
  const a = doc.adjustments;
  const stages: ProcessStage[] = [];

  if (a.temperature !== 0 || a.tint !== 0) stages.push("whiteBalance");
  if (a.exposure !== 0) stages.push("exposure");
  if (a.contrast !== 0) stages.push("contrast");
  if (a.highlights !== 0 || a.shadows !== 0 || a.whites !== 0 || a.blacks !== 0) {
    stages.push("highlightsShadows");
  }
  if (a.brightness !== 0) stages.push("brightness");

  const p = doc.parametricCurve;
  if (p.highlights !== 0 || p.lights !== 0 || p.darks !== 0 || p.shadows !== 0) {
    stages.push("parametricCurve");
  }

  const tc = doc.toneCurve;
  const isIdentity = (pts: { x: number; y: number }[]) =>
    pts.length === 2 && pts[0].x === 0 && pts[0].y === 0 && pts[1].x === 1 && pts[1].y === 1;
  if (!isIdentity(tc.rgb) || !isIdentity(tc.red) || !isIdentity(tc.green) || !isIdentity(tc.blue)) {
    stages.push("toneCurve");
  }

  const hslActive = Object.values(doc.hsl).some(
    (c) => c.hue !== 0 || c.saturation !== 0 || c.luminance !== 0,
  );
  if (hslActive) stages.push("hsl");

  if (a.vibrance !== 0 || a.saturation !== 0) stages.push("vibranceSaturation");
  if (doc.blackAndWhite) stages.push("blackAndWhite");
  if (a.clarity !== 0 || a.texture !== 0) stages.push("clarityTexture");
  if (a.dehaze !== 0) stages.push("dehaze");
  if (a.sharpen !== 0) stages.push("sharpen");
  if (a.luminanceNoise !== 0 || a.colorNoise !== 0) stages.push("noiseReduction");
  if (a.vignette !== 0) stages.push("vignette");
  if (a.grain !== 0) stages.push("grain");

  // Crop always last for final export geometry
  const c = doc.crop;
  if (
    c.preset !== "original" ||
    c.x !== 0 ||
    c.y !== 0 ||
    c.width !== 1 ||
    c.height !== 1 ||
    c.rotation !== 0 ||
    c.straighten !== 0 ||
    c.flipHorizontal ||
    c.flipVertical ||
    c.zoom !== 1 ||
    c.perspective
  ) {
    stages.push("cropTransform");
  }

  return stages;
}

/** Whether any pixel-affecting edit is present */
export function hasEdits(doc: PhotoDocument): boolean {
  return stagesRequired(doc).length > 0 || doc.layers.length > 0 || doc.localAdjustments.length > 0;
}

/** Keys that affect the given stage (for cache invalidation) */
export function adjustmentKeysForStage(stage: ProcessStage): (keyof PhotoAdjustments)[] {
  switch (stage) {
    case "whiteBalance":
      return ["temperature", "tint"];
    case "exposure":
      return ["exposure"];
    case "contrast":
      return ["contrast"];
    case "highlightsShadows":
      return ["highlights", "shadows", "whites", "blacks"];
    case "brightness":
      return ["brightness"];
    case "vibranceSaturation":
      return ["vibrance", "saturation"];
    case "clarityTexture":
      return ["clarity", "texture"];
    case "dehaze":
      return ["dehaze"];
    case "sharpen":
      return ["sharpen"];
    case "noiseReduction":
      return ["luminanceNoise", "colorNoise"];
    case "vignette":
      return ["vignette"];
    case "grain":
      return ["grain"];
    default:
      return [];
  }
}
