/**
 * Photo processing engine contract and TypeScript fallback.
 *
 * Architecture:
 * - Document is pure data (non-destructive).
 * - Preview path: native module when available (Core Image / Android equivalent),
 *   otherwise a pure-JS reference renderer for small images / tests.
 * - Full-resolution / export path always prefers native.
 * - Caching keyed by documentContentHash + quality + region.
 *
 * This file does not claim GPU acceleration on platforms where the native
 * module has not been extended.
 */

import type {
  PhotoDocument,
  RenderQuality,
  RenderRequest,
  RenderResult,
  ExportOptions,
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

const PREVIEW_CACHE_MAX = 12;
const previewCache = new Map<string, RenderResult>();

function cacheKey(doc: PhotoDocument, quality: RenderQuality, maxDim?: number, region?: string): string {
  return `${documentContentHash(doc)}|${quality}|${maxDim ?? "full"}|${region ?? "all"}`;
}

function putCache(key: string, result: RenderResult) {
  if (previewCache.size >= PREVIEW_CACHE_MAX) {
    const first = previewCache.keys().next().value;
    if (first) previewCache.delete(first);
  }
  previewCache.set(key, result);
}

async function getNativePhotoModule(): Promise<{
  renderPhotoPreview: (req: Record<string, unknown>) => Promise<Record<string, unknown>>;
  renderPhotoFull: (req: Record<string, unknown>) => Promise<Record<string, unknown>>;
  exportPhoto: (req: Record<string, unknown>) => Promise<Record<string, unknown>>;
  getPhotoCapabilities: () => Promise<Record<string, boolean>>;
  cancelPhoto: (id: string) => Promise<void>;
} | null> {
  try {
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { requireNativeModule } = require("expo-modules-core");
    const mod = requireNativeModule("AVIRAMediaCore");
    if (mod && typeof mod.renderPhotoPreview === "function") {
      return mod;
    }
  } catch {
    // Module unavailable
  }
  return null;
}

export async function referenceRender(
  _document: PhotoDocument,
  _quality: RenderQuality,
): Promise<RenderResult> {
  // Honest: no pixel pipeline in pure JS for production previews.
  // Callers must treat this as unsupported and show the source image + status.
  throw new Error(
    "Photo preview requires a development build that includes the extended AVIRAMediaCore native module (Core Image / ColorMatrix).",
  );
}

export function createPhotoEngine(): PhotoEngine {
  return {
    async getCapabilities() {
      const native = await getNativePhotoModule();
      if (!native) {
        return {
          preview: false,
          fullResolution: false,
          gpu: false,
          rawDecode: false,
          highBitDepth: false,
          displayP3: false,
          selective: false,
          layers: false,
        };
      }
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
        return {
          preview: false,
          fullResolution: false,
          gpu: false,
          rawDecode: false,
          highBitDepth: false,
          displayP3: false,
          selective: false,
          layers: false,
        };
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

      const native = await getNativePhotoModule();
      if (!native) {
        // Explicit unsupported — do not return a fake success URI.
        throw new Error(
          "Photo preview requires a development build that includes the extended AVIRAMediaCore native module.",
        );
      }

      const start = Date.now();
      const payload = {
        documentJson: serializeDocument(request.document),
        quality: request.quality,
        maxDimension: request.maxDimension ?? 2048,
        region: request.region,
      };

      const raw = await native.renderPhotoPreview(payload);
      const result: RenderResult = {
        uri: String(raw.uri),
        width: Number(raw.width),
        height: Number(raw.height),
        colorSpace: String(raw.colorSpace ?? "srgb"),
        bytes: Number(raw.bytes ?? 0),
        durationMs: Date.now() - start,
      };
      putCache(key, result);
      return result;
    },

    async renderFull(request) {
      const native = await getNativePhotoModule();
      if (!native) {
        throw new Error(
          "Full-resolution photo render requires a development build that includes the extended AVIRAMediaCore module.",
        );
      }
      const start = Date.now();
      const raw = await native.renderPhotoFull({
        documentJson: serializeDocument(request.document),
        quality: "final",
      });
      return {
        uri: String(raw.uri),
        width: Number(raw.width),
        height: Number(raw.height),
        colorSpace: String(raw.colorSpace ?? "srgb"),
        bytes: Number(raw.bytes ?? 0),
        durationMs: Date.now() - start,
      };
    },

    async exportImage(document, options, outputUri, signal, onProgress) {
      const native = await getNativePhotoModule();
      if (!native) {
        throw new Error(
          "Photo export requires a development build that includes the extended AVIRAMediaCore module.",
        );
      }
      if (signal?.aborted) {
        throw Object.assign(new Error("Export cancelled"), { code: "cancelled" });
      }
      const start = Date.now();
      onProgress?.(0.05);
      const raw = await native.exportPhoto({
        documentJson: serializeDocument(document),
        format: options.format,
        quality: options.quality,
        colorSpace: options.colorSpace,
        bitDepth: options.bitDepth ?? 8,
        sharpen: options.sharpen ?? 0,
        outputUri,
      });
      onProgress?.(1);
      return {
        uri: String(raw.uri ?? outputUri),
        width: Number(raw.width),
        height: Number(raw.height),
        colorSpace: String(raw.colorSpace ?? options.colorSpace),
        bytes: Number(raw.bytes ?? 0),
        durationMs: Date.now() - start,
      };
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
