import { computeCropForAspect, mapPhotoAdjustments, type PhotoRenderRequest } from "@/features/photo/render";
import { DEFAULT_ADJUSTMENTS } from "@/features/photo/model";
import { createWallpaperOutputUri } from "@/features/media/paths";
import { getWallpaperExportSize, wallpaperDevices, type WallpaperDocument } from "./model";
import type { WallpaperCompositionDocument, WallpaperImageLayer } from "./composition";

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

/**
 * Build the PR #60 composition record for the editor's current legacy
 * document: the canvas is the device panel size (with parallax overscan),
 * the background is the studio canvas colour, and the imported image —
 * when present — is a single full-canvas cover image layer. This is the
 * bridge that lets the composition model describe what the editor is
 * actually showing, instead of existing only as an orphaned model.
 */
export function buildWallpaperComposition(document: WallpaperDocument): WallpaperCompositionDocument {
  const size = getWallpaperExportSize(document);
  const layers: WallpaperImageLayer[] = document.sourceUri
    ? [
        {
          id: `${document.id}-image`,
          name: "Imported image",
          type: "image",
          sourceUri: document.sourceUri,
          fit: "cover",
          visible: true,
          locked: false,
          opacity: 1,
          blendMode: "normal",
          transform: { x: 0, y: 0, width: 1, height: 1, rotation: 0, scaleX: 1, scaleY: 1 },
        },
      ]
    : [];
  return {
    schemaVersion: 1,
    id: document.id,
    title: "Wallpaper",
    device: document.device,
    canvas: { width: size.width, height: size.height, background: "#09090B" },
    layers,
    selectedLayerId: layers[0]?.id ?? null,
    guides: { safeZones: document.showSafeZones, grid: false, centerLines: false },
    revision: document.revision,
    updatedAt: new Date().toISOString(),
  };
}

export type WallpaperCompositionExportSupport = {
  supported: boolean;
  blockReasons: string[];
};

/**
 * Wallpaper composition export gate, mirroring the video composition
 * support matrix. The native wallpaper renderer (renderPhoto) renders
 * exactly one plain image layer: a centre-cropped, full-canvas source.
 * Anything beyond that — extra or non-image layers, a hidden image
 * layer, a mask, a non-normal blend mode, non-unity opacity, or a
 * partial-canvas transform — is blocked with a reason rather than
 * silently dropped from the exported file.
 */
export function getWallpaperCompositionExportSupport(
  composition: WallpaperCompositionDocument,
): WallpaperCompositionExportSupport {
  const blockReasons: string[] = [];
  const imageLayers = composition.layers.filter((layer) => layer.type === "image");
  const nonImage = composition.layers.filter((layer) => layer.type !== "image");
  if (composition.layers.length === 0) {
    blockReasons.push("Import an image first — the wallpaper composition has no layers to render.");
  }
  if (imageLayers.length > 1) {
    blockReasons.push("Multiple image layers are not rendered by the wallpaper exporter yet; only the single-image workflow can be exported.");
  }
  for (const layer of nonImage) {
    const kind = layer.type === "text" ? "Text" : layer.type === "shape" ? "Shape" : layer.type === "gradient" ? "Gradient" : "Adjustment";
    blockReasons.push(`${kind} layer "${layer.name}" is not rendered by the wallpaper exporter yet.`);
  }
  const [image] = imageLayers;
  if (image) {
    if (!image.visible) blockReasons.push("The image layer is hidden; a hidden layer cannot be the wallpaper export source.");
    if (image.mask?.enabled) blockReasons.push("Layer masks are not rendered by the wallpaper exporter yet.");
    if (image.blendMode !== "normal") blockReasons.push(`Blend mode "${image.blendMode}" is not rendered by the wallpaper exporter yet.`);
    if (image.opacity !== 1) blockReasons.push("Non-unity layer opacity is not rendered by the wallpaper exporter yet.");
    const t = image.transform;
    if (t.x !== 0 || t.y !== 0 || t.width !== 1 || t.height !== 1 || t.rotation !== 0 || t.scaleX !== 1 || t.scaleY !== 1) {
      blockReasons.push("Positioned, scaled, or rotated image layers are not rendered by the wallpaper exporter yet; only a full-canvas cover image can be exported.");
    }
    if (image.fit !== "cover") blockReasons.push(`Image fit "${image.fit}" is not rendered by the wallpaper exporter yet; only cover fit can be exported.`);
  }
  // The canvas must match the device panel the render plan targets
  // (parallax overscan may widen it, never narrow it).
  const device = wallpaperDevices[composition.device];
  if (composition.canvas.width < device.pixelWidth || composition.canvas.height !== device.pixelHeight) {
    blockReasons.push("The composition canvas does not match the selected device panel size.");
  }
  return { supported: blockReasons.length === 0, blockReasons };
}
