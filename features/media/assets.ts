import AsyncStorage from "@react-native-async-storage/async-storage";

import type { MediaProbe } from "@/features/media/probe";

export type MediaAssetKind = "photo" | "video" | "audio";
export type MediaAssetStatus = "local" | "importing" | "proxying" | "ready" | "failed" | "missing";

export type MediaAsset = {
  id: string;
  kind: MediaAssetKind;
  name: string;
  uri: string;
  mimeType?: string;
  durationMs?: number;
  width?: number;
  height?: number;
  status: MediaAssetStatus;
  proxyUri?: string;
  proxyError?: string;
  createdAt: string;
  revision: number;
  /**
   * Phase 1 unified asset fields (merged timeline/library record).
   * `uri` remains the canonical reference for existing callers.
   */
  originalUri?: string;
  /** App-owned durable copy of the original, when copy-in succeeded. */
  durableUri?: string;
  /** Set when the source could not be copied into durable storage. */
  durabilityWarning?: string;
  waveformUri?: string;
  probe?: MediaProbe | null;
  sizeBytes?: number;
  hash?: string;
  lastSeenAt?: string;
};

/**
 * Normalise a stored/legacy asset into the unified Phase 1 shape. Pure and
 * idempotent; applied to every asset when the library loads so old records
 * gain the merged fields without a storage migration.
 */
export function normalizeMediaAsset(asset: MediaAsset): MediaAsset {
  return {
    ...asset,
    originalUri: asset.originalUri ?? asset.uri,
    probe: asset.probe ?? null,
  };
}

/**
 * Phase 1 missing-media detection: given an existence check, return a new
 * library document where assets whose file is gone are marked `missing`
 * (their records and any clips referencing them are preserved for relink),
 * and assets that exist again are restored from `missing` to `ready`.
 */
export async function markMissingAssets(document: MediaLibraryDocument, fileExists: (uri: string) => Promise<boolean>): Promise<MediaLibraryDocument> {
  let changed = false;
  const assets: MediaAsset[] = [];
  for (const asset of document.assets) {
    const target = asset.durableUri ?? asset.uri;
    const exists = target.startsWith("local://") ? true : await fileExists(target);
    if (!exists && asset.status !== "missing" && asset.status !== "importing") {
      changed = true;
      assets.push({ ...asset, status: "missing", revision: asset.revision + 1 });
    } else if (exists && asset.status === "missing") {
      changed = true;
      assets.push({ ...asset, status: "ready", lastSeenAt: new Date().toISOString(), revision: asset.revision + 1 });
    } else {
      assets.push(asset);
    }
  }
  return changed ? { ...document, assets, revision: document.revision + 1 } : document;
}

export type MediaLibraryDocument = {
  assets: MediaAsset[];
  selectedAssetId?: string;
  revision: number;
};

export type MediaLibraryAction =
  | { type: "LIBRARY_RESTORED"; document: MediaLibraryDocument }
  | { type: "IMPORT_QUEUED"; asset: MediaAsset }
  | { type: "IMPORT_COMPLETED"; assetId: string; uri: string; metadata?: Pick<MediaAsset, "mimeType" | "durationMs" | "width" | "height"> }
  | { type: "PROXY_READY"; assetId: string; proxyUri: string }
  | { type: "PROXY_FAILED"; assetId: string; error: string }
  | { type: "IMPORT_FAILED"; assetId: string }
  | { type: "ASSET_REGISTERED"; asset: MediaAsset }
  | { type: "ASSET_SELECTED"; assetId?: string };

const LIBRARY_KEY = "avira.media-library";

export function createMediaLibraryDocument(): MediaLibraryDocument {
  return { assets: [], revision: 0 };
}

export function createPendingAsset(input: Pick<MediaAsset, "kind" | "name"> & Partial<Pick<MediaAsset, "mimeType" | "durationMs" | "width" | "height">>): MediaAsset {
  return {
    id: `asset-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
    kind: input.kind,
    name: input.name,
    uri: "local://pending",
    mimeType: input.mimeType,
    durationMs: input.durationMs,
    width: input.width,
    height: input.height,
    status: "importing",
    createdAt: new Date().toISOString(),
    revision: 0,
  };
}

export function mediaLibraryReducer(state: MediaLibraryDocument, action: MediaLibraryAction): MediaLibraryDocument {
  switch (action.type) {
    case "LIBRARY_RESTORED":
      return { ...action.document, revision: Math.max(state.revision, action.document.revision) };
    case "IMPORT_QUEUED":
      return { ...state, assets: [action.asset, ...state.assets], revision: state.revision + 1 };
    case "IMPORT_COMPLETED":
      return updateAsset(state, action.assetId, (asset) => ({ ...asset, ...action.metadata, uri: action.uri, status: "ready", revision: asset.revision + 1 }));
    case "PROXY_READY":
      return updateAsset(state, action.assetId, (asset) => ({ ...asset, proxyUri: action.proxyUri, proxyError: undefined, status: "ready", revision: asset.revision + 1 }));
    case "PROXY_FAILED":
      return updateAsset(state, action.assetId, (asset) => ({ ...asset, proxyError: action.error, status: "ready", revision: asset.revision + 1 }));
    case "IMPORT_FAILED":
      return updateAsset(state, action.assetId, (asset) => ({ ...asset, status: "failed", revision: asset.revision + 1 }));
    case "ASSET_REGISTERED":
      return { ...state, assets: [action.asset, ...state.assets.filter((asset) => asset.id !== action.asset.id)], revision: state.revision + 1 };
    case "ASSET_SELECTED":
      return { ...state, selectedAssetId: action.assetId, revision: state.revision + 1 };
    default:
      return state;
  }
}

function updateAsset(state: MediaLibraryDocument, assetId: string, update: (asset: MediaAsset) => MediaAsset): MediaLibraryDocument {
  return { ...state, assets: state.assets.map((asset) => asset.id === assetId ? update(asset) : asset), revision: state.revision + 1 };
}

export async function loadMediaLibrary(): Promise<MediaLibraryDocument> {
  try {
    const value = await AsyncStorage.getItem(LIBRARY_KEY);
    if (!value) return createMediaLibraryDocument();
    const parsed = JSON.parse(value) as Partial<MediaLibraryDocument>;
    if (!Array.isArray(parsed.assets)) return createMediaLibraryDocument();
    return {
      assets: parsed.assets.filter((asset): asset is MediaAsset => Boolean(asset && typeof asset.id === "string" && typeof asset.uri === "string" && (asset.kind === "photo" || asset.kind === "video" || asset.kind === "audio"))).map(normalizeMediaAsset),
      selectedAssetId: typeof parsed.selectedAssetId === "string" ? parsed.selectedAssetId : undefined,
      revision: typeof parsed.revision === "number" ? parsed.revision : 0,
    };
  } catch {
    return createMediaLibraryDocument();
  }
}

export async function saveMediaLibrary(document: MediaLibraryDocument): Promise<void> {
  await AsyncStorage.setItem(LIBRARY_KEY, JSON.stringify(document));
}

export function createExportedVideoAsset(outputUri: string, durationUs: number, name = "A.V.I.R.A. Export"): MediaAsset {
  return {
    id: `export-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
    kind: "video",
    name,
    uri: outputUri,
    mimeType: "video/mp4",
    durationMs: Math.max(0, Math.round(durationUs / 1_000)),
    status: "ready",
    createdAt: new Date().toISOString(),
    revision: 0,
  };
}

export async function registerMediaAsset(asset: MediaAsset): Promise<void> {
  const document = await loadMediaLibrary();
  await saveMediaLibrary(mediaLibraryReducer(document, { type: "ASSET_REGISTERED", asset }));
}

/** Stable boundary for native picker/camera implementations and the future C++ media engine. */
export type NativeMediaImportAdapter = {
  pickMedia(): Promise<Pick<MediaAsset, "kind" | "name" | "uri" | "mimeType" | "durationMs" | "width" | "height">[]>;
  createProxy(asset: MediaAsset, onProgress?: (progress: number) => void): Promise<string>;
};
