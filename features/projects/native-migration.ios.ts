import AsyncStorage from "@react-native-async-storage/async-storage";
import { NativeModules, Platform } from "react-native";
import { getStorageEntries } from "@/features/projects/storage";

const PROJECT_STORAGE_PREFIX = "avira.project.";

export type NativeProjectImportReport = {
  importedProjects: number;
  preservedFutureProjects: number;
  preservedExistingProjects: number;
  importedOutboxEntries: number;
  preservedOutbox: boolean;
  skippedRecords: number;
  alreadyCompleted: boolean;
};

type AVIRAMediaCoreMigrationBridge = {
  importLegacyProjects(records: Record<string, string>): Promise<unknown>;
};

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null;
}

function parseReport(value: unknown): NativeProjectImportReport {
  if (!isRecord(value)) throw new Error("The native project migration returned an invalid response.");
  const numberFields = [
    "importedProjects",
    "preservedFutureProjects",
    "preservedExistingProjects",
    "importedOutboxEntries",
    "skippedRecords",
  ] as const;
  for (const field of numberFields) {
    if (typeof value[field] !== "number" || !Number.isSafeInteger(value[field]) || value[field] < 0) {
      throw new Error(`The native project migration returned an invalid ${field} value.`);
    }
  }
  if (typeof value.preservedOutbox !== "boolean" || typeof value.alreadyCompleted !== "boolean") {
    throw new Error("The native project migration returned invalid status flags.");
  }
  return {
    importedProjects: value.importedProjects as number,
    preservedFutureProjects: value.preservedFutureProjects as number,
    preservedExistingProjects: value.preservedExistingProjects as number,
    importedOutboxEntries: value.importedOutboxEntries as number,
    preservedOutbox: value.preservedOutbox,
    skippedRecords: value.skippedRecords as number,
    alreadyCompleted: value.alreadyCompleted,
  };
}

/**
 * Mirrors the current AsyncStorage project snapshot into the native Swift
 * project store. It never removes or mutates AsyncStorage records. The native
 * importer compares schema/revision/timestamps and replaces the complete
 * sync-outbox snapshot, so repeated launches are safe while React Native
 * remains active.
 */
export async function migrateLocalProjectsToNativeStore(): Promise<NativeProjectImportReport> {
  if (Platform.OS !== "ios") {
    return {
      importedProjects: 0,
      preservedFutureProjects: 0,
      preservedExistingProjects: 0,
      importedOutboxEntries: 0,
      preservedOutbox: false,
      skippedRecords: 0,
      alreadyCompleted: false,
    };
  }

  const bridge = nativeMigrationBridge();
  const keys = (await AsyncStorage.getAllKeys()).filter((key) => key.startsWith(PROJECT_STORAGE_PREFIX));
  const records: Record<string, string> = {};
  if (keys.length > 0) {
    const entries = await getStorageEntries(keys);
    for (const [key, value] of entries) {
      if (value !== null) records[key] = value;
    }
  }

  const outboxSnapshot = await AsyncStorage.getItem(OUTBOX_STORAGE_KEY);
  records[OUTBOX_STORAGE_KEY] = outboxSnapshot ?? "[]";
  return parseReport(await bridge.importLegacyProjects(records));
}

const OUTBOX_STORAGE_KEY = PROJECT_STORAGE_PREFIX + "sync-outbox";

function nativeMigrationBridge(): AVIRAMediaCoreMigrationBridge {
  const bridge = NativeModules.AVIRAMediaCore as AVIRAMediaCoreMigrationBridge | undefined;
  if (!bridge || typeof bridge.importLegacyProjects !== "function") {
    throw new Error("The AVIRA native project migration bridge is not available in this iOS build.");
  }
  return bridge;
}

/** Mirrors one durable project save and the current complete sync-outbox snapshot. */
export async function mirrorLocalProjectToNativeStore(
  projectId: string,
  serializedProject: string,
  syncOutboxJSON: string | null,
): Promise<NativeProjectImportReport | null> {
  if (Platform.OS !== "ios") return null;
  if (!/^[A-Za-z0-9][A-Za-z0-9_-]{0,127}$/.test(projectId)) {
    throw new Error("The project identifier is not safe for native storage.");
  }
  const records: Record<string, string> = {
    [PROJECT_STORAGE_PREFIX + projectId]: serializedProject,
  };
  records[OUTBOX_STORAGE_KEY] = syncOutboxJSON ?? "[]";
  return parseReport(await nativeMigrationBridge().importLegacyProjects(records));
}

/** Mirrors a complete outbox snapshot after successful/failed sync processing. */
export async function mirrorSyncOutboxToNativeStore(syncOutboxJSON: string): Promise<NativeProjectImportReport | null> {
  if (Platform.OS !== "ios") return null;
  return parseReport(await nativeMigrationBridge().importLegacyProjects({
    [OUTBOX_STORAGE_KEY]: syncOutboxJSON,
  }));
}
