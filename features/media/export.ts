import { validateExportRequest, type ExportRequest } from "./native-engine";
import { cloneDocument, type TimelineDocument } from "../timeline/model";

export type ExportPreset = "draft" | "social1080" | "master4k";
export type ExportFormat = "mp4" | "mov";
export type ExportQuality = "balanced" | "high" | "maximum";

export type ExportSettings = {
  preset: ExportPreset;
  width: number;
  height: number;
  frameRate: 24 | 30 | 60;
  format: ExportFormat;
  quality: ExportQuality;
  includeAudio: boolean;
};

export type ExportAction =
  | { type: "PRESET_SET"; preset: ExportPreset }
  | { type: "FRAME_RATE_SET"; frameRate: ExportSettings["frameRate"] }
  | { type: "FORMAT_SET"; format: ExportFormat }
  | { type: "QUALITY_SET"; quality: ExportQuality }
  | { type: "AUDIO_TOGGLED" };

const presets: Record<ExportPreset, Omit<ExportSettings, "preset">> = {
  draft: { width: 540, height: 960, frameRate: 30, format: "mp4", quality: "balanced", includeAudio: true },
  social1080: { width: 1080, height: 1920, frameRate: 30, format: "mp4", quality: "high", includeAudio: true },
  master4k: { width: 2160, height: 3840, frameRate: 60, format: "mov", quality: "maximum", includeAudio: true },
};

export function createExportSettings(preset: ExportPreset = "social1080"): ExportSettings {
  return { preset, ...presets[preset] };
}

export function exportReducer(state: ExportSettings, action: ExportAction): ExportSettings {
  switch (action.type) {
    case "PRESET_SET": return { ...state, preset: action.preset, ...presets[action.preset] };
    case "FRAME_RATE_SET": return { ...state, frameRate: action.frameRate };
    case "FORMAT_SET": return { ...state, format: action.format };
    case "QUALITY_SET": return { ...state, quality: action.quality };
    case "AUDIO_TOGGLED": return { ...state, includeAudio: !state.includeAudio };
    default: return state;
  }
}

export function getExportLabel(settings: ExportSettings): string {
  return `${settings.width}×${settings.height} · up to ${settings.frameRate}fps · ${settings.format.toUpperCase()}`;
}

export function buildExportRequest(document: TimelineDocument, settings: ExportSettings, outputUri: string): ExportRequest {
  const sourceClip = document.tracks.find((track) => track.kind === "video")?.clips.find((clip) => clip.kind === "video");
  const sourceUri = sourceClip?.sourceUri;
  const sourceStartUs = sourceClip?.sourceStartUs ?? 0;
  const sourceEndUs = sourceClip ? sourceStartUs + sourceClip.durationUs : undefined;
  return validateExportRequest({
    projectId: document.id,
    sourceUri,
    sourceStartUs,
    sourceEndUs,
    durationUs: document.durationUs,
    outputUri,
    width: settings.width,
    height: settings.height,
    frameRate: settings.frameRate,
    format: settings.format,
    quality: settings.quality,
    includeAudio: settings.includeAudio,
    timeline: cloneDocument(document),
  });
}
