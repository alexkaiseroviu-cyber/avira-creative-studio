import { Platform } from "react-native";
import type { PhotoAdjustments, PhotoCrop, PhotoDocument } from "./model";
import { getAviraMediaCore } from "../../modules/avira-media-core/native-bridge";

/**
 * Photo render pipeline.
 *
 * The document model stores non-destructive edits (adjustments, crop preset,
 * rotation, zoom). This module turns those edits into a concrete, testable
 * render request — pixel crop geometry in the rotated frame and adjustment
 * values mapped into native filter units — and hands it to the
 * AVIRAMediaCore `renderPhoto` implementation, which performs the actual
 * pixel work (Core Image on iOS, Bitmap/ColorMatrix on Android) and writes
 * a full-resolution JPEG to durable app-owned storage.
 *
 * Nothing here fabricates a result: when the native module is absent
 * (Expo Go, web) the render call rejects with an explicit error.
 */

export type PhotoRenderParams = {
  /** Exposure in EV stops, -1.5..1.5. */
  exposureEv: number;
  /** Additive brightness, -0.4..0.4 (0 = unchanged). */
  brightness: number;
  /** Contrast multiplier, 0.5..1.5 (1 = unchanged). */
  contrast: number;
  /** Saturation multiplier, 0..2 (1 = unchanged, 0 = monochrome). */
  saturation: number;
  /** White-balance shift in Kelvin relative to 6500K neutral. */
  temperatureDeltaK: number;
};

export function mapPhotoAdjustments(adjustments: PhotoAdjustments): PhotoRenderParams {
  return {
    exposureEv: (adjustments.exposure / 100) * 1.5,
    brightness: (adjustments.brightness / 100) * 0.4,
    contrast: 1 + (adjustments.contrast / 100) * 0.5,
    saturation: Math.max(0, Math.min(2, 1 + adjustments.saturation / 100)),
    temperatureDeltaK: adjustments.warmth * 20,
  };
}

/** Normalize any accumulated rotation to one of 0/90/180/270. */
export function normalizeRotationDeg(rotation: number): number {
  const normalized = ((Math.round(rotation) % 360) + 360) % 360;
  return Math.round(normalized / 90) * 90 % 360;
}

/** Frame dimensions after applying a quarter-turn rotation. */
export function rotatedDimensions(width: number, height: number, rotationDeg: number): { width: number; height: number } {
  const quarter = normalizeRotationDeg(rotationDeg);
  return quarter === 90 || quarter === 270 ? { width: height, height: width } : { width, height };
}

const CROP_ASPECTS: Record<PhotoCrop["preset"], number | null> = {
  free: null,
  original: null,
  square: 1,
  portrait: 4 / 5,
  landscape: 16 / 9,
};

export type PhotoCropGeometry = {
  /** Crop rectangle in the rotated frame's pixel coordinates. */
  rect: { x: number; y: number; width: number; height: number };
  outputWidth: number;
  outputHeight: number;
};

/**
 * Center-crop geometry: fit the preset aspect inside the rotated frame,
 * then shrink by the zoom factor (zoom 2 = crop half the width/height).
 * Output size is the crop size — full resolution, never upscaled.
 */
export function computePhotoCrop(sourceWidth: number, sourceHeight: number, crop: PhotoCrop): PhotoCropGeometry {
  const frame = rotatedDimensions(Math.round(sourceWidth), Math.round(sourceHeight), crop.rotation);
  const aspect = CROP_ASPECTS[crop.preset] ?? frame.width / frame.height;
  return computeCropForAspect(sourceWidth, sourceHeight, crop.rotation, aspect, crop.zoom);
}

/**
 * Center-crop geometry for an explicit target aspect (used by the
 * wallpaper pipeline, whose aspects come from device resolutions rather
 * than photo presets). Output is the crop size — never upscaled.
 */
export function computeCropForAspect(
  sourceWidth: number,
  sourceHeight: number,
  rotationDeg: number,
  aspect: number,
  zoom: number,
): PhotoCropGeometry {
  if (!Number.isFinite(sourceWidth) || !Number.isFinite(sourceHeight) || sourceWidth <= 0 || sourceHeight <= 0) {
    throw new Error("Photo render requires a positive source size.");
  }
  if (!Number.isFinite(aspect) || aspect <= 0) throw new Error("Crop requires a positive aspect ratio.");
  const frame = rotatedDimensions(Math.round(sourceWidth), Math.round(sourceHeight), rotationDeg);
  let width = frame.width;
  let height = Math.round(width / aspect);
  if (height > frame.height) {
    height = frame.height;
    width = Math.round(height * aspect);
  }
  const boundedZoom = Math.max(1, Math.min(2.5, zoom));
  width = Math.max(1, Math.round(width / boundedZoom));
  height = Math.max(1, Math.round(height / boundedZoom));
  const x = Math.floor((frame.width - width) / 2);
  const y = Math.floor((frame.height - height) / 2);
  return { rect: { x, y, width, height }, outputWidth: width, outputHeight: height };
}

export type PhotoRenderRequest = {
  sourceUri: string;
  outputUri: string;
  rotationDeg: number;
  cropX: number;
  cropY: number;
  cropWidth: number;
  cropHeight: number;
  outputWidth: number;
  outputHeight: number;
  params: PhotoRenderParams;
};

export function buildPhotoRenderRequest(
  document: PhotoDocument,
  sourceSize: { width: number; height: number },
  outputUri: string,
): PhotoRenderRequest {
  if (!document.sourceUri) throw new Error("Photo render requires an imported source image.");
  if (!outputUri.trim()) throw new Error("Photo render requires an output URI.");
  const geometry = computePhotoCrop(sourceSize.width, sourceSize.height, document.crop);
  return {
    sourceUri: document.sourceUri,
    outputUri,
    rotationDeg: normalizeRotationDeg(document.crop.rotation),
    cropX: geometry.rect.x,
    cropY: geometry.rect.y,
    cropWidth: geometry.rect.width,
    cropHeight: geometry.rect.height,
    outputWidth: geometry.outputWidth,
    outputHeight: geometry.outputHeight,
    params: mapPhotoAdjustments(document.adjustments),
  };
}

export function isIdentityRender(request: PhotoRenderRequest): boolean {
  const p = request.params;
  return (
    request.rotationDeg === 0 &&
    p.exposureEv === 0 &&
    p.brightness === 0 &&
    p.contrast === 1 &&
    p.saturation === 1 &&
    p.temperatureDeltaK === 0
  );
}

type NativePhotoModule = {
  renderPhoto?: (request: PhotoRenderRequest) => Promise<{ outputUri: string; width: number; height: number }>;
};

function nativePhotoModule(): NativePhotoModule | null {
  if (Platform.OS === "web") return null;
  try {
    return getAviraMediaCore<NativePhotoModule>();
  } catch {
    return null;
  }
}

/**
 * Render the document's edits to a durable JPEG via the native module.
 * Rejects when the native renderer is unavailable in this build — the
 * caller surfaces that state instead of pretending the edit was applied.
 */
export async function renderPhotoToFile(request: PhotoRenderRequest): Promise<{ outputUri: string; width: number; height: number }> {
  const module = nativePhotoModule();
  if (!module?.renderPhoto) {
    throw new Error("Native photo rendering is unavailable in this build. Install a development build that includes AVIRAMediaCore.");
  }
  const result = await module.renderPhoto(request);
  if (!result?.outputUri) throw new Error("Native photo rendering returned no output.");
  return result;
}
