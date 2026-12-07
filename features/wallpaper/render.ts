import { computeCropForAspect, mapPhotoAdjustments, type PhotoRenderRequest } from "@/features/photo/render";
import { DEFAULT_ADJUSTMENTS } from "@/features/photo/model";
import { createWallpaperOutputUri } from "@/features/media/paths";
import { getWallpaperExportSize, type WallpaperDocument } from "./model";

/**
 * Wallpaper render pipeline.
 *
 * A wallpaper export is a photo render with a device aspect: center-crop
 * the imported source to the device panel's aspect (with the parallax
 * overscan width when enabled) and scale down to the exact panel pixels.
 * The output is never upscaled — when the source is smaller than the
 * panel, the render stays at source resolution and the result reports
 * that honestly via `belowPanelResolution`.
 */

export type WallpaperRenderPlan = {
  request: PhotoRenderRequest;
  /** Panel pixel size the export targets. */
  targetWidth: number;
  targetHeight: number;
  /** True when the source cannot fill the panel and output stays below it. */
  belowPanelResolution: boolean;
};

export function buildWallpaperRenderRequest(
  document: WallpaperDocument,
  sourceSize: { width: number; height: number },
): WallpaperRenderPlan {
  if (!document.sourceUri) throw new Error("Wallpaper export requires an imported source image.");
  const target = getWallpaperExportSize(document);
  const aspect = target.width / target.height;
  const geometry = computeCropForAspect(sourceSize.width, sourceSize.height, 0, aspect, 1);
  const scale = Math.min(1, target.width / geometry.outputWidth, target.height / geometry.outputHeight);
  const outputWidth = Math.max(1, Math.round(geometry.outputWidth * scale));
  const outputHeight = Math.max(1, Math.round(geometry.outputHeight * scale));
  return {
    request: {
      sourceUri: document.sourceUri,
      outputUri: createWallpaperOutputUri(document.id, document.device),
      rotationDeg: 0,
      cropX: geometry.rect.x,
      cropY: geometry.rect.y,
      cropWidth: geometry.rect.width,
      cropHeight: geometry.rect.height,
      outputWidth,
      outputHeight,
      params: mapPhotoAdjustments(DEFAULT_ADJUSTMENTS),
    },
    targetWidth: target.width,
    targetHeight: target.height,
    belowPanelResolution: outputWidth < target.width || outputHeight < target.height,
  };
}
