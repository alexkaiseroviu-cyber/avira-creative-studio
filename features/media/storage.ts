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
