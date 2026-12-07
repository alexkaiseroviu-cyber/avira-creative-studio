import type { MediaAssetKind } from "./assets";

const PROXY_EXTENSIONS: Record<MediaAssetKind, string> = {
  photo: "jpg",
  video: "mp4",
  audio: "m4a",
};

function assertSafeSegment(value: string, label: string): void {
  if (!/^[a-zA-Z0-9][a-zA-Z0-9_-]*$/.test(value)) {
    throw new Error(`Invalid ${label}`);
  }
}

/**
 * Phase 0 durable-storage contract.
 *
 * `local://avira/...` is a virtual, app-owned media path. Native adapters must
 * resolve it into durable app-owned storage — the iOS documents directory and
 * the Android internal files directory — never the OS cache directory, which
 * the system may purge under storage pressure. Exports and proxies written to
 * these destinations survive until the app or the user removes them.
 */
export function createProxyOutputUri(assetId: string, kind: MediaAssetKind): string {
  assertSafeSegment(assetId, "proxy asset id");
  return `local://avira/proxies/${assetId}.${PROXY_EXTENSIONS[kind]}`;
}

export function createExportOutputUri(projectId: string, format: "mp4" | "mov"): string {
  assertSafeSegment(projectId, "export project id");
  return `local://avira/export/${projectId}.${format}`;
}

/** Durable destination for a rendered photo-editor output (full-resolution JPEG). */
export function createPhotoRenderOutputUri(documentId: string): string {
  assertSafeSegment(documentId, "photo document id");
  return `local://avira/photos/${documentId}.jpg`;
}

/** Durable destination for a rendered wallpaper output (device-resolution JPEG). */
export function createWallpaperOutputUri(documentId: string, device: string): string {
  assertSafeSegment(documentId, "wallpaper document id");
  assertSafeSegment(device, "wallpaper device");
  return `local://avira/wallpapers/${documentId}-${device}.jpg`;
}

export function createBatchExportOutputUri(projectId: string, preset: string, format: "mp4" | "mov"): string {
  assertSafeSegment(projectId, "export project id");
  assertSafeSegment(preset, "export preset id");
  return `local://avira/batch/${projectId}-${preset}.${format}`;
}

/** True when a URI names durable app-owned media (virtual local:// or a file). */
export function isDurableMediaUri(uri: string): boolean {
  return uri.startsWith("local://avira/") || uri.startsWith("file://");
}

/** True when a URI points at purgeable cache/temp storage and must not be registered as a finished asset. */
export function isCacheMediaUri(uri: string): boolean {
  return uri.includes("/Caches/") || uri.includes("/cache/") || uri.includes("/tmp/") || uri.includes("/TemporaryItems/");
}
