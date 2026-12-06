export type PhotoAdjustmentKey = "exposure" | "brightness" | "contrast" | "saturation" | "warmth";

export type PhotoAdjustments = Record<PhotoAdjustmentKey, number>;

export type PhotoCropPreset = "free" | "original" | "square" | "portrait" | "landscape";

export type PhotoCrop = {
  preset: PhotoCropPreset;
  rotation: number;
  zoom: number;
};

export type PhotoDocument = {
  id: string;
  title: string;
  sourceUri?: string;
  adjustments: PhotoAdjustments;
  crop: PhotoCrop;
  activePreset: PhotoPreset;
  revision: number;
};

export type PhotoAction =
  | { type: "ADJUSTMENT_SET"; key: PhotoAdjustmentKey; value: number }
  | { type: "PRESET_APPLIED"; preset: PhotoPreset }
  | { type: "CROP_PRESET_SET"; preset: PhotoCropPreset }
  | { type: "CROP_ROTATE"; direction: "clockwise" | "counterclockwise" }
  | { type: "CROP_ZOOM_SET"; value: number }
  | { type: "RESET" }
  | { type: "SOURCE_SELECTED"; uri: string }
  | { type: "APPLY" };

export type PhotoPreset = "original" | "cinema" | "mono" | "warm";

export const DEFAULT_ADJUSTMENTS: PhotoAdjustments = { exposure: 0, brightness: 0, contrast: 0, saturation: 0, warmth: 0 };
export const DEFAULT_CROP: PhotoCrop = { preset: "original", rotation: 0, zoom: 1 };

const PRESETS: Record<PhotoPreset, PhotoAdjustments> = {
  original: DEFAULT_ADJUSTMENTS,
  cinema: { exposure: -4, brightness: 2, contrast: 18, saturation: -4, warmth: -3 },
  mono: { exposure: 0, brightness: 4, contrast: 22, saturation: -100, warmth: 0 },
  warm: { exposure: 3, brightness: 5, contrast: 6, saturation: 12, warmth: 28 },
};

export function createPhotoDocument(title = "Untitled photo"): PhotoDocument {
  return {
    id: `photo-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
    title: title.trim() || "Untitled photo",
    adjustments: { ...DEFAULT_ADJUSTMENTS },
    crop: { ...DEFAULT_CROP },
    activePreset: "original",
    revision: 0,
  };
}

export function photoReducer(document: PhotoDocument, action: PhotoAction): PhotoDocument {
  if (action.type === "SOURCE_SELECTED") return { ...document, sourceUri: action.uri, revision: document.revision + 1 };
  if (action.type === "RESET") return { ...document, adjustments: { ...DEFAULT_ADJUSTMENTS }, crop: { ...DEFAULT_CROP }, activePreset: "original", revision: document.revision + 1 };
  if (action.type === "PRESET_APPLIED") return { ...document, adjustments: { ...PRESETS[action.preset] }, activePreset: action.preset, revision: document.revision + 1 };
  if (action.type === "CROP_PRESET_SET") return { ...document, crop: { ...document.crop, preset: action.preset }, revision: document.revision + 1 };
  if (action.type === "CROP_ROTATE") return { ...document, crop: { ...document.crop, rotation: (document.crop.rotation + (action.direction === "clockwise" ? 90 : -90) + 360) % 360 }, revision: document.revision + 1 };
  if (action.type === "CROP_ZOOM_SET") return { ...document, crop: { ...document.crop, zoom: Math.max(1, Math.min(2.5, Number(action.value.toFixed(2)))) }, revision: document.revision + 1 };
  if (action.type === "APPLY") return { ...document, revision: document.revision + 1 };
  const value = Math.max(-100, Math.min(100, Math.round(action.value)));
  return { ...document, adjustments: { ...document.adjustments, [action.key]: value }, activePreset: "original", revision: document.revision + 1 };
}

export function getPresetAdjustments(preset: PhotoPreset): PhotoAdjustments {
  return { ...PRESETS[preset] };
}
