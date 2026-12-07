/**
 * Public surface for the photo editor model.
 * Re-exports the v2 document system while preserving names used by app/editor/photo.tsx.
 *
 * Migration note: old PhotoAdjustmentKey / PhotoCropPreset types are widened.
 * Existing reducer consumers continue to work for the five original controls.
 */

export {
  createPhotoDocument,
  photoReducer,
  serializeDocument,
  deserializeDocument,
  DEFAULT_ADJUSTMENTS,
  DEFAULT_CROP,
  DEFAULT_HSL,
  DEFAULT_TONE_CURVE,
  DEFAULT_PARAMETRIC,
} from "./document";

export type {
  PhotoDocument,
  PhotoAction,
  PhotoAdjustments,
  PhotoAdjustmentKey,
  PhotoCrop,
  CropPreset as PhotoCropPreset,
  HslMixer,
  ToneCurve,
  ParametricCurve,
  Mask,
  PhotoLayer,
  LocalAdjustment,
  HistoryEntry,
  Snapshot,
  RenderRequest,
  RenderResult,
  ExportOptions,
  ExportFormat,
  RenderQuality,
} from "./types";

// Legacy preset helper kept for UI compatibility
export type PhotoPreset = "original" | "cinema" | "mono" | "warm";

import { DEFAULT_ADJUSTMENTS } from "./document";
import type { PhotoAdjustments } from "./types";

const LEGACY_PRESETS: Record<PhotoPreset, Partial<PhotoAdjustments>> = {
  original: {},
  cinema: { exposure: -4, contrast: 18, saturation: -4, temperature: -8 },
  mono: { saturation: -100, contrast: 22, brightness: 4 },
  warm: { exposure: 3, brightness: 5, contrast: 6, saturation: 12, temperature: 28 },
};

export function getPresetAdjustments(preset: PhotoPreset): PhotoAdjustments {
  const base = { ...DEFAULT_ADJUSTMENTS };
  return { ...base, ...LEGACY_PRESETS[preset] };
}
