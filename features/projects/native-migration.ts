/**
 * Non-iOS fallback for the native project mirror.
 *
 * React Native resolves native-migration.ios.ts for iOS. Keeping this
 * platform-neutral implementation free of React Native imports also allows
 * repository/domain tests and server tooling to load without parsing
 * React Native's Flow-typed package entry point.
 */
export type NativeProjectImportReport = {
  importedProjects: number;
  preservedFutureProjects: number;
  preservedExistingProjects: number;
  importedOutboxEntries: number;
  preservedOutbox: boolean;
  skippedRecords: number;
  alreadyCompleted: boolean;
};

const emptyReport: NativeProjectImportReport = {
  importedProjects: 0,
  preservedFutureProjects: 0,
  preservedExistingProjects: 0,
  importedOutboxEntries: 0,
  preservedOutbox: false,
  skippedRecords: 0,
  alreadyCompleted: false,
};

export async function migrateLocalProjectsToNativeStore(): Promise<NativeProjectImportReport> {
  return { ...emptyReport };
}

export async function mirrorLocalProjectToNativeStore(
  _projectId: string,
  _serializedProject: string,
  _syncOutboxJSON: string | null,
): Promise<NativeProjectImportReport | null> {
  return null;
}

export async function mirrorSyncOutboxToNativeStore(
  _syncOutboxJSON: string,
): Promise<NativeProjectImportReport | null> {
  return null;
}
