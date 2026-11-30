export type MediaAssetKind = "photo" | "video" | "audio";
export type MediaAssetStatus = "local" | "importing" | "proxying" | "ready" | "failed";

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
};

export type MediaLibraryDocument = {
  assets: MediaAsset[];
  selectedAssetId?: string;
  revision: number;
};

export type MediaLibraryAction =
  | { type: "IMPORT_QUEUED"; asset: MediaAsset }
  | { type: "IMPORT_COMPLETED"; assetId: string; uri: string; metadata?: Pick<MediaAsset, "mimeType" | "durationMs" | "width" | "height"> }
  | { type: "PROXY_READY"; assetId: string; proxyUri: string }
  | { type: "PROXY_FAILED"; assetId: string; error: string }
  | { type: "IMPORT_FAILED"; assetId: string }
  | { type: "ASSET_SELECTED"; assetId?: string };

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
    case "ASSET_SELECTED":
      return { ...state, selectedAssetId: action.assetId, revision: state.revision + 1 };
    default:
      return state;
  }
}

function updateAsset(state: MediaLibraryDocument, assetId: string, update: (asset: MediaAsset) => MediaAsset): MediaLibraryDocument {
  return { ...state, assets: state.assets.map((asset) => asset.id === assetId ? update(asset) : asset), revision: state.revision + 1 };
}

/** Stable boundary for native picker/camera implementations and the future C++ media engine. */
export type NativeMediaImportAdapter = {
  pickMedia(): Promise<Pick<MediaAsset, "kind" | "name" | "uri" | "mimeType" | "durationMs" | "width" | "height">[]>;
  createProxy(asset: MediaAsset, onProgress?: (progress: number) => void): Promise<string>;
};
