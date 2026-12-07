import type {
  ExportOptions,
  PhotoDocument,
  RenderQuality,
  RenderRequest,
  RenderResult,
} from "./types";
import { documentContentHash, serializeDocument } from "./document";
import { hasEdits, stagesRequired } from "./processing-order";

export type PhotoEngineCapabilities = {
  preview: boolean;
  fullResolution: boolean;
  gpu: boolean;
  rawDecode: boolean;
  highBitDepth: boolean;
  displayP3: boolean;
  selective: boolean;
  layers: boolean;
};

export type PhotoEngine = {
  getCapabilities(): Promise<PhotoEngineCapabilities>;
  renderPreview(request: RenderRequest): Promise<RenderResult>;
  renderFull(request: RenderRequest): Promise<RenderResult>;
  exportImage(
    document: PhotoDocument,
    options: ExportOptions,
    outputUri: string,
    signal?: AbortSignal,
    onProgress?: (p: number) => void,
  ): Promise<RenderResult>;
  cancel(operationId: string): Promise<void>;
};

type NativePhotoModule = {
  renderPhotoPreview: (req: Record<string, unknown>) => Promise<Record<string, unknown>>;
  renderPhotoFull: (req: Record<string, unknown>) => Promise<Record<string, unknown>>;
  exportPhoto: (req: Record<string, unknown>) => Promise<Record<string, unknown>>;
  getPhotoCapabilities: () => Promise<Record<string, boolean>>;
  cancelPhoto: (id: string) => Promise<void>;
};

const PREVIEW_CACHE_MAX = 12;
const previewCache = new Map<string, RenderResult>();

function cacheKey(doc: PhotoDocument, quality: RenderQuality, maxDim?: number, region?: string): string {
  return `${documentContentHash(doc)}|${quality}|${maxDim ?? "full"}|${region ?? "all"}`;
}

function putCache(key: string, result: RenderResult): void {
  if (previewCache.size >= PREVIEW_CACHE_MAX) {
    const oldest = previewCache.keys().next().value;
    if (oldest !== undefined) previewCache.delete(oldest);
  }
  previewCache.set(key, result);
}

/** Validate native responses at the boundary: never convert missing values to "undefined" or NaN. */
export function normalizeRenderResult(
  raw: Record<string, unknown>,
  fallbackColorSpace = "srgb",
  durationMs = 0,
): RenderResult {
  const uri = typeof raw.uri === "string" ? raw.uri.trim() : "";
  const width = Number(raw.width);
  const height = Number(raw.height);
  const bytes = Number(raw.bytes ?? 0);
  if (!uri || !Number.isFinite(width) || !Number.isInteger(width) || width <= 0 ||
      !Number.isFinite(height) || !Number.isInteger(height) || height <= 0 ||
      !Number.isFinite(bytes) || bytes < 0) {
    throw new Error("Native photo renderer returned an invalid output (expected a URI, positive dimensions, and a valid byte count).");
  }
  return {
    uri,
    width,
    height,
    bytes,
    colorSpace: typeof raw.colorSpace === "string" && raw.colorSpace.length > 0 ? raw.colorSpace : fallbackColorSpace,
    durationMs,
  };
}

async function getNativePhotoModule(): Promise<NativePhotoModule | null> {
  try {
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { requireNativeModule } = require("expo-modules-core");
    const mod = requireNativeModule("AVIRAMediaCore") as Partial<NativePhotoModule> | null;
    if (mod && ["renderPhotoPreview", "renderPhotoFull", "exportPhoto", "getPhotoCapabilities", "cancelPhoto"]
      .every((name) => typeof mod[name as keyof NativePhotoModule] === "function")) {
      return mod as NativePhotoModule;
    }
  } catch {
    // Expo Go, web, and builds without the native module are explicitly unsupported.
  }
  return null;
}

export async function referenceRender(
  _document: PhotoDocument,
  _quality: RenderQuality,
): Promise<RenderResult> {
  throw new Error(
    "Photo preview requires a development build that includes the AVIRAMediaCore native photo pipeline.",
  );
}

export function createPhotoEngine(): PhotoEngine {
  const unavailable = (): PhotoEngineCapabilities => ({
    preview: false,
    fullResolution: false,
    gpu: false,
    rawDecode: false,
    highBitDepth: false,
    displayP3: false,
    selective: false,
    layers: false,
  });

  return {
    async getCapabilities() {
      const native = await getNativePhotoModule();
      if (!native) return unavailable();
      try {
        const c = await native.getPhotoCapabilities();
        return {
          preview: Boolean(c.preview),
          fullResolution: Boolean(c.fullResolution),
          gpu: Boolean(c.gpu),
          rawDecode: Boolean(c.rawDecode),
          highBitDepth: Boolean(c.highBitDepth),
          displayP3: Boolean(c.displayP3),
          selective: Boolean(c.selective),
          layers: Boolean(c.layers),
        };
      } catch {
        return unavailable();
      }
    },

    async renderPreview(request) {
      const key = cacheKey(
        request.document,
        request.quality,
        request.maxDimension,
        request.region ? JSON.stringify(request.region) : undefined,
      );
      const hit = previewCache.get(key);
      if (hit) return hit;
      if (request.signal?.aborted) throw Object.assign(new Error("Preview cancelled"), { code: "cancelled" });
      const native = await getNativePhotoModule();
      if (!native) throw new Error("Photo preview requires a development build that includes AVIRAMediaCore.");
      const started = Date.now();
      const raw = await native.renderPhotoPreview({
        documentJson: serializeDocument(request.document),
        quality: request.quality,
        maxDimension: request.maxDimension ?? 2048,
        region: request.region,
      });
      if (request.signal?.aborted) throw Object.assign(new Error("Preview cancelled"), { code: "cancelled" });
      const result = normalizeRenderResult(raw, "srgb", Date.now() - started);
      putCache(key, result);
      return result;
    },

    async renderFull(request) {
      if (request.signal?.aborted) throw Object.assign(new Error("Render cancelled"), { code: "cancelled" });
      const native = await getNativePhotoModule();
      if (!native) throw new Error("Full-resolution photo render requires a development build that includes AVIRAMediaCore.");
      const started = Date.now();
      const raw = await native.renderPhotoFull({ documentJson: serializeDocument(request.document), quality: "final" });
      if (request.signal?.aborted) throw Object.assign(new Error("Render cancelled"), { code: "cancelled" });
      return normalizeRenderResult(raw, "srgb", Date.now() - started);
    },

    async exportImage(document, options, outputUri, signal, onProgress) {
      if (signal?.aborted) throw Object.assign(new Error("Export cancelled"), { code: "cancelled" });
      const native = await getNativePhotoModule();
      if (!native) throw new Error("Photo export requires a development build that includes AVIRAMediaCore.");
      if (!outputUri.trim()) throw new Error("Photo export requires an output destination.");
      const started = Date.now();
      onProgress?.(0);
      const raw = await native.exportPhoto({
        documentJson: serializeDocument(document),
        format: options.format,
        quality: options.quality,
        colorSpace: options.colorSpace,
        bitDepth: options.bitDepth ?? 8,
        sharpen: options.sharpen ?? 0,
        outputUri,
      });
      if (signal?.aborted) throw Object.assign(new Error("Export cancelled"), { code: "cancelled" });
      const result = normalizeRenderResult({ ...raw, uri: raw.uri ?? outputUri }, options.colorSpace, Date.now() - started);
      onProgress?.(1);
      return result;
    },

    async cancel(operationId) {
      const native = await getNativePhotoModule();
      if (native) await native.cancelPhoto(operationId);
    },
  };
}

let engineInstance: PhotoEngine | null = null;
export function getPhotoEngine(): PhotoEngine {
  if (!engineInstance) engineInstance = createPhotoEngine();
  return engineInstance;
}

export { hasEdits, stagesRequired, documentContentHash };
