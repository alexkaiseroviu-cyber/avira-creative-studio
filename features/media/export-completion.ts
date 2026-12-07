import { createExportedVideoAsset, type MediaAsset } from "./assets";
import { isCacheMediaUri } from "./paths";

export type NativeExportResult = {
  outputUri: string;
  durationUs: number;
};

export type ExportFileInspection = {
  exists: boolean;
  sizeBytes: number;
};

export type ExportCompletionDependencies = {
  /** Inspect the finished output on durable storage (expo-file-system in the app). */
  inspectFile: (uri: string) => Promise<ExportFileInspection>;
  /** Persist the asset in the media library. Called only after validation succeeds. */
  registerAsset: (asset: MediaAsset) => Promise<void>;
  /** Best-effort removal of a rejected/partial output. */
  removeFile?: (uri: string) => Promise<void>;
};

/**
 * Validate a native export result before it may become a media asset.
 *
 * A result is registrable only when it names an output on durable (non-cache)
 * storage, reports a positive duration, and — when a file inspection is
 * available — the file exists with a plausible non-zero size. This is the
 * TypeScript half of the atomic-export contract: native adapters render to a
 * temporary file and rename it into place on success, and a failed, cancelled,
 * or partial export must never appear as a completed asset.
 */
export function validateExportResult(result: NativeExportResult): NativeExportResult {
  if (!result || typeof result.outputUri !== "string" || !result.outputUri.trim()) {
    throw new Error("Export finished without an output file. The export was not registered.");
  }
  if (!Number.isFinite(result.durationUs) || result.durationUs <= 0) {
    throw new Error("Export output has no valid duration. The export was not registered.");
  }
  if (isCacheMediaUri(result.outputUri)) {
    throw new Error("Export output landed in purgeable cache storage. The export was not registered.");
  }
  return result;
}

export async function registerCompletedExport(
  result: NativeExportResult,
  name: string,
  dependencies: ExportCompletionDependencies,
): Promise<MediaAsset> {
  const validated = validateExportResult(result);
  let inspection: ExportFileInspection;
  try {
    inspection = await dependencies.inspectFile(validated.outputUri);
  } catch {
    throw new Error("Export output could not be verified on disk. The export was not registered.");
  }
  if (!inspection.exists || inspection.sizeBytes <= 0) {
    if (dependencies.removeFile) await dependencies.removeFile(validated.outputUri).catch(() => undefined);
    throw new Error("Export output is missing or empty. The export was not registered.");
  }
  const asset = createExportedVideoAsset(validated.outputUri, validated.durationUs, name);
  await dependencies.registerAsset(asset);
  return asset;
}
