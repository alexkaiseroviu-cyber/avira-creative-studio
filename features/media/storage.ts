import { Platform } from "react-native";
import { getAviraMediaCore } from "@/modules/avira-media-core/native-bridge";
import type { ExportFileInspection } from "./export-completion";

type NativeStorageModule = {
  ensureMediaDirectories?: () => Promise<boolean>;
  inspectMediaFile?: (request: { uri: string }) => Promise<{ exists: boolean; sizeBytes: number }>;
  deleteMediaFile?: (request: { uri: string }) => Promise<{ deleted: boolean }>;
  copyMediaFile?: (request: { sourceUri: string; assetId: string; kind: "photo" | "video" | "audio" }) => Promise<{ uri: string; sizeBytes: number; durable: boolean }>;
  writeTextFile?: (request: { uri: string; contents: string }) => Promise<{ uri: string; sizeBytes: number }>;
};

function storageModule(): NativeStorageModule | null {
  if (Platform.OS === "web") return null;
  return getAviraMediaCore<NativeStorageModule>();
}

/** Virtual root resolved to the app's durable documents/files directory by AVIRAMediaCore. */
export function durableMediaDirectory(): string {
  return "local://avira-media/";
}

export async function ensureDurableMediaDirectories(): Promise<void> {
  const module = storageModule();
  if (!module?.ensureMediaDirectories) throw new Error("Native durable media storage is unavailable in this build.");
  await module.ensureMediaDirectories();
}

/** Missing files are reported as data, not thrown, so callers can offer relinking. */
export async function inspectDurableMediaFile(uri: string): Promise<ExportFileInspection> {
  try {
    const module = storageModule();
    if (!module?.inspectMediaFile) return { exists: false, sizeBytes: 0 };
    return await module.inspectMediaFile({ uri });
  } catch {
    return { exists: false, sizeBytes: 0 };
  }
}

export async function removeDurableMediaFile(uri: string): Promise<void> {
  const module = storageModule();
  if (!module?.deleteMediaFile) throw new Error("Native durable media deletion is unavailable in this build.");
  await module.deleteMediaFile({ uri });
}

export type CopyInResult = {
  uri: string;
  durable: boolean;
  warning?: string;
};

/** Copy picked media into the durable app-owned imports directory. */
export async function copyPickedMediaIntoDurableStorage(
  sourceUri: string,
  assetId: string,
  kind: "photo" | "video" | "audio",
): Promise<CopyInResult> {
  const scheme = /^([a-z][a-z0-9+.-]*):/i.exec(sourceUri)?.[1]?.toLowerCase();
  if (scheme === "ph" || scheme === "content") {
    return {
      uri: sourceUri,
      durable: false,
      warning: `The original ${kind} is referenced from the system library and could not be copied into AVIRA storage. It stays available while the system reference remains valid.`,
    };
  }
  try {
    await ensureDurableMediaDirectories();
    const module = storageModule();
    if (!module?.copyMediaFile) throw new Error("Native media copy is unavailable.");
    const result = await module.copyMediaFile({ sourceUri, assetId, kind });
    return { uri: result.uri, durable: result.durable };
  } catch {
    return {
      uri: sourceUri,
      durable: false,
      warning: `The original ${kind} could not be copied into AVIRA storage and is referenced in place.`,
    };
  }
}

/** Store compact waveform peak pairs as a durable JSON sidecar. */
export async function saveWaveformPeaksSidecar(assetId: string, peaks: { min: number; max: number }[]): Promise<string> {
  const module = storageModule();
  if (!module?.writeTextFile) throw new Error("Native durable file writing is unavailable in this build.");
  await ensureDurableMediaDirectories();
  const uri = `local://avira-media/waveforms/${assetId}.peaks.json`;
  const result = await module.writeTextFile({ uri, contents: JSON.stringify({ version: 1, buckets: peaks }) });
  return result.uri;
}
