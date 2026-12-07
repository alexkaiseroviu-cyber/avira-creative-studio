import { Directory, File, Paths } from "expo-file-system";
import type { ExportFileInspection } from "./export-completion";

/**
 * Durable app-owned media storage, backed by expo-file-system (first-party
 * Expo, SDK 58). Generated media lives under the documents directory, which
 * the OS does not purge, instead of the cache directory used before Phase 0.
 */
export function durableMediaDirectory(): Directory {
  return new Directory(Paths.document, "avira-media");
}

export function ensureDurableMediaDirectories(): void {
  for (const name of ["export", "batch", "proxies"]) {
    const directory = new Directory(durableMediaDirectory(), name);
    if (!directory.exists) directory.create({ intermediates: true, idempotent: true });
  }
}

/**
 * Inspect a finished export on disk. Virtual `local://avira/...` URIs are
 * resolved by the native adapters before a result reaches TypeScript, so the
 * URI inspected here is the actual file URI returned by the native module.
 * Missing media is reported, never thrown, so callers can surface a
 * meaningful relink/storage error.
 */
export async function inspectDurableMediaFile(uri: string): Promise<ExportFileInspection> {
  try {
    const file = new File(uri);
    if (!file.exists) return { exists: false, sizeBytes: 0 };
    return { exists: true, sizeBytes: typeof file.size === "number" ? file.size : 0 };
  } catch {
    return { exists: false, sizeBytes: 0 };
  }
}

export async function removeDurableMediaFile(uri: string): Promise<void> {
  const file = new File(uri);
  if (file.exists) file.delete();
}

export type CopyInResult = {
  /** URI the asset should reference after the copy attempt. */
  uri: string;
  /** True when `uri` is an app-owned durable copy. */
  durable: boolean;
  /** Meaningful warning when the source could not be made durable. */
  warning?: string;
};

function extensionForUri(uri: string, fallback: string): string {
  const match = /\.([a-zA-Z0-9]{2,5})(?:\?.*)?$/.exec(uri);
  return match ? match[1].toLowerCase() : fallback;
}

/**
 * Phase 1 copy-in (closes the Phase 0 partial): copy a picked file into
 * durable app-owned storage and reference the copy. Sources that
 * expo-file-system cannot read — notably `ph://` photo-library and some
 * `content://` provider URIs — keep their original reference and return a
 * warning; the caller must surface it, never pretend the asset is durable.
 */
export async function copyPickedMediaIntoDurableStorage(sourceUri: string, assetId: string, kind: "photo" | "video" | "audio"): Promise<CopyInResult> {
  const scheme = /^([a-z][a-z0-9+.-]*):/i.exec(sourceUri)?.[1]?.toLowerCase();
  if (scheme === "ph" || scheme === "content") {
    return {
      uri: sourceUri,
      durable: false,
      warning: `The original ${kind} is referenced from the system library and could not be copied into AVIRA storage. It stays available while the system reference remains valid.`,
    };
  }
  try {
    ensureDurableMediaDirectories();
    const directory = new Directory(durableMediaDirectory(), "imports");
    if (!directory.exists) directory.create({ intermediates: true, idempotent: true });
    const fallbackExt = kind === "photo" ? "jpg" : kind === "audio" ? "m4a" : "mp4";
    const destination = new File(directory, `${assetId}.${extensionForUri(sourceUri, fallbackExt)}`);
    if (destination.exists) destination.delete();
    new File(sourceUri).copy(destination);
    if (!destination.exists) throw new Error("copy produced no file");
    return { uri: destination.uri, durable: true };
  } catch {
    return {
      uri: sourceUri,
      durable: false,
      warning: `The original ${kind} could not be copied into AVIRA storage and is referenced in place.`,
    };
  }
}

/**
 * Waveform peaks sidecar: compact JSON ({min,max} bucket pairs) stored next
 * to the durable media and referenced from the asset record as waveformUri.
 */
export async function saveWaveformPeaksSidecar(assetId: string, peaks: { min: number; max: number }[]): Promise<string> {
  ensureDurableMediaDirectories();
  const directory = new Directory(durableMediaDirectory(), "waveforms");
  if (!directory.exists) directory.create({ intermediates: true, idempotent: true });
  const file = new File(directory, `${assetId}.peaks.json`);
  if (file.exists) file.delete();
  file.create();
  file.write(JSON.stringify({ version: 1, buckets: peaks }));
  return file.uri;
}
