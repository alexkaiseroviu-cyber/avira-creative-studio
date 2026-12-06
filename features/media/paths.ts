import type { MediaAssetKind } from "./assets";

const PROXY_EXTENSIONS: Record<MediaAssetKind, string> = {
  photo: "jpg",
  video: "mp4",
  audio: "m4a",
};

/**
 * Resolve proxy output inside the app-owned cache directory on both platforms.
 * Native adapters map local://avira/... to their sandbox cache directories.
 */
export function createProxyOutputUri(assetId: string, kind: MediaAssetKind): string {
  if (!/^[a-zA-Z0-9][a-zA-Z0-9_-]*$/.test(assetId)) {
    throw new Error("Invalid proxy asset id");
  }
  return `local://avira/proxies/${assetId}.${PROXY_EXTENSIONS[kind]}`;
}
