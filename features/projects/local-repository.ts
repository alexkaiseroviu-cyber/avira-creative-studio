import AsyncStorage from "@react-native-async-storage/async-storage";
import type { TimelineDocument } from "@/features/timeline/model";
import { migrateV3ToV4, toStoredV4Document } from "@/features/projects/migrations";
import { mirrorLocalProjectToNativeStore, mirrorSyncOutboxToNativeStore } from "@/features/projects/native-migration";

export const CURRENT_SCHEMA_VERSION = 4;
const LEGACY_SCHEMA_VERSION = 1;
const PREVIOUS_SCHEMA_VERSION = 2;
const V3_SCHEMA_VERSION = 3;
const PREFIX = "avira.project";

export type StoredProject = {
  schemaVersion: number;
  savedAt: string;
  document: TimelineDocument;
  /**
   * Phase 1: projects stored by a NEWER schema version than this build
   * understands are surfaced read-only instead of being dropped, so the
   * project never silently vanishes from the library.
   */
  readOnly?: boolean;
};

export type SyncOutboxEntry = {
  id: string;
  projectId: string;
  revision: number;
  queuedAt: string;
};

export type SyncOutboxResult = {
  synced: number;
  remaining: number;
  failed: number;
};

const projectKey = (projectId: string) => `${PREFIX}.${projectId}`;
const recoveryKey = (projectId: string) => `${PREFIX}.${projectId}.recovery`;
const tempKey = (projectId: string) => `${PREFIX}.${projectId}.pending`;
const outboxKey = `${PREFIX}.sync-outbox`;
let outboxMutationQueue: Promise<void> = Promise.resolve();

export class ReadOnlyProjectSaveError extends Error {
  constructor(projectId: string) {
    super(`Project ${projectId} uses a newer format and cannot be saved by this version of AVIRA.`);
    this.name = "ReadOnlyProjectSaveError";
  }
}

function serializeOutboxMutation<T>(operation: () => Promise<T>): Promise<T> {
  const result = outboxMutationQueue.then(operation, operation);
  outboxMutationQueue = result.then(() => undefined, () => undefined);
  return result;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null;
}

function migrateDocument(value: unknown): TimelineDocument | null {
  // Schema v4 stores the track list inside sequences[0]; v1–v3 store it at
  // the top level. Accept either so the chained migration can proceed.
  const sequenceTracks = isRecord(value) && Array.isArray(value.sequences) && isRecord(value.sequences[0]) && Array.isArray(value.sequences[0].tracks) ? value.sequences[0].tracks : undefined;
  if (!isRecord(value) || typeof value.id !== "string" || (!Array.isArray(value.tracks) && !sequenceTracks)) return null;
  const rawTracks = Array.isArray(value.tracks) ? value.tracks : sequenceTracks!;
  const tracks = rawTracks.filter(isRecord).map((track) => ({
    ...track,
    clips: Array.isArray(track.clips) ? track.clips.filter(isRecord).map((clip) => ({
      ...clip,
      positionX: typeof clip.positionX === "number" ? clip.positionX : 0.5,
      positionY: typeof clip.positionY === "number" ? clip.positionY : 0.5,
      opacity: typeof clip.opacity === "number" ? clip.opacity : 1,
      keyframes: Array.isArray(clip.keyframes) ? clip.keyframes : [],
    })) : [],
  }));
  const legacySelectedClipId = typeof value.selectedClipId === "string" ? value.selectedClipId : undefined;
  const selection = isRecord(value.selection) ? {
    clipIds: Array.isArray(value.selection.clipIds) ? value.selection.clipIds.filter((id): id is string => typeof id === "string") : legacySelectedClipId ? [legacySelectedClipId] : [],
    trackIds: Array.isArray(value.selection.trackIds) ? value.selection.trackIds.filter((id): id is string => typeof id === "string") : [],
    ...(isRecord(value.selection.range) && typeof value.selection.range.startUs === "number" && typeof value.selection.range.endUs === "number" ? { range: { startUs: value.selection.range.startUs, endUs: value.selection.range.endUs } } : {}),
  } : { clipIds: legacySelectedClipId ? [legacySelectedClipId] : [], trackIds: [] };
  return {
    ...value,
    title: typeof value.title === "string" ? value.title : "Untitled project",
    durationUs: typeof value.durationUs === "number" ? value.durationUs : 0,
    playheadUs: typeof value.playheadUs === "number" ? value.playheadUs : 0,
    revision: typeof value.revision === "number" ? value.revision : 0,
    assets: Array.isArray(value.assets) ? value.assets.filter(isRecord) : [],
    markers: Array.isArray(value.markers) ? value.markers.filter(isRecord) : [],
    selection,
    tracks,
  } as TimelineDocument;
}

export function migrateStoredProject(value: unknown): StoredProject | null {
  if (!isRecord(value) || typeof value.schemaVersion !== "number") return null;
  const document = migrateDocument(value.document);
  if (!document) return null;
  const savedAt = typeof value.savedAt === "string" ? value.savedAt : new Date(0).toISOString();
  if (value.schemaVersion > CURRENT_SCHEMA_VERSION) {
    // Read-only recovery: a future-version project is preserved and flagged
    // instead of returning null (the v3 behaviour, which made the project
    // vanish from the library). The editor is not required to edit it.
    return { schemaVersion: value.schemaVersion, savedAt, document: { ...document, readOnly: true }, readOnly: true };
  }
  if (value.schemaVersion !== LEGACY_SCHEMA_VERSION && value.schemaVersion !== PREVIOUS_SCHEMA_VERSION && value.schemaVersion !== V3_SCHEMA_VERSION && value.schemaVersion !== CURRENT_SCHEMA_VERSION) return null;
  // Chained migration: legacy structural normalisation happened in
  // migrateDocument (v1/v2 → v3 shape); the v3 → v4 step adds the rational
  // timebase, sequences, and merged asset records.
  const v4 = value.schemaVersion === CURRENT_SCHEMA_VERSION ? toStoredV4Document(document) : migrateV3ToV4(document);
  return { schemaVersion: CURRENT_SCHEMA_VERSION, savedAt, document: v4 };
}

function parseStored(value: string | null): StoredProject | null {
  if (!value) return null;
  try {
    return migrateStoredProject(JSON.parse(value));
  } catch {
    return null;
  }
}

export async function loadStoredProject(projectId: string): Promise<StoredProject | null> {
  // AsyncStorage v3 replaced the legacy multiGet tuple API with getMany,
  // which resolves to a key -> value record.
  const values = await AsyncStorage.getMany([projectKey(projectId), recoveryKey(projectId), tempKey(projectId)]);
  const candidates = [parseStored(values[projectKey(projectId)] ?? null), parseStored(values[tempKey(projectId)] ?? null), parseStored(values[recoveryKey(projectId)] ?? null)].filter(Boolean) as StoredProject[];
  candidates.sort((a, b) => b.document.revision - a.document.revision || b.savedAt.localeCompare(a.savedAt));
  return candidates[0] ?? null;
}

export async function loadLocalProject(projectId: string): Promise<TimelineDocument | null> {
  return (await loadStoredProject(projectId))?.document ?? null;
}

export async function listLocalProjects(): Promise<StoredProject[]> {
  const keys = (await AsyncStorage.getAllKeys()).filter((key) => key.startsWith(`${PREFIX}.`) && !key.endsWith(".recovery") && !key.endsWith(".pending") && key !== outboxKey);
  if (!keys.length) return [];
  const stored = await AsyncStorage.getMany(keys);
  return keys.map((key) => parseStored(stored[key] ?? null)).filter(Boolean).sort((a, b) => b!.savedAt.localeCompare(a!.savedAt)) as StoredProject[];
}

/**
 * Phase 0: playhead position and selection are ephemeral playback/UI state,
 * not durable document content. They live on TimelineDocument for the
 * reducer's convenience, but they must never decide whether a project is
 * persisted or queued for sync — during playback the playhead changes many
 * times per second.
 */
export function stripEphemeralState(document: TimelineDocument): TimelineDocument {
  return { ...document, playheadUs: 0, selection: { clipIds: [], trackIds: [] } };
}

export function durableFingerprint(document: TimelineDocument): string {
  return JSON.stringify(stripEphemeralState(document));
}

/** True when two documents differ only in playhead/selection state. */
export function isEphemeralOnlyChange(previous: TimelineDocument, next: TimelineDocument): boolean {
  return previous.id === next.id && durableFingerprint(previous) === durableFingerprint(next);
}

/**
 * Persist `document` only when its durable content changed relative to
 * `previous`. Returns true when a save (and its sync-outbox write) happened.
 * Playback-driven updates — PLAYHEAD_SET / CLIP_SELECTED only — return false
 * and perform no storage writes at all.
 */
export async function saveLocalProjectIfDurableChanged(previous: TimelineDocument | null, document: TimelineDocument): Promise<boolean> {
  if (previous && isEphemeralOnlyChange(previous, document)) return false;
  await saveLocalProject(document);
  return true;
}

export async function saveLocalProject(document: TimelineDocument): Promise<void> {
  // Read-only recovery documents (future schema versions) must never be
  // written back. Reject instead of reporting an apparent successful save.
  if (document.readOnly) throw new ReadOnlyProjectSaveError(document.id);
  const now = new Date().toISOString();
  const stored: StoredProject = { schemaVersion: CURRENT_SCHEMA_VERSION, savedAt: now, document: toStoredV4Document(document) };
  const serialized = JSON.stringify(stored);
  await AsyncStorage.setItem(tempKey(document.id), serialized);
  await AsyncStorage.setItem(recoveryKey(document.id), serialized);
  await AsyncStorage.setItem(projectKey(document.id), serialized);
  await AsyncStorage.removeItem(tempKey(document.id));
  await enqueueSync(document);

  // Keep the native Swift store current while AsyncStorage remains authoritative.
  // A native mirror failure must not invalidate the durable AsyncStorage save.
  try {
    const outboxSnapshot = await AsyncStorage.getItem(outboxKey);
    await mirrorLocalProjectToNativeStore(document.id, serialized, outboxSnapshot);
  } catch (error) {
    console.warn("AVIRA native project mirror failed; the AsyncStorage save remains durable.", error);
  }
}

async function enqueueSync(document: TimelineDocument): Promise<void> {
  await serializeOutboxMutation(async () => {
    const current = await AsyncStorage.getItem(outboxKey);
    let entries: SyncOutboxEntry[] = [];
    try { entries = current ? JSON.parse(current) as SyncOutboxEntry[] : []; } catch { entries = []; }
    const next: SyncOutboxEntry = { id: `${document.id}:${document.revision}`, projectId: document.id, revision: document.revision, queuedAt: new Date().toISOString() };
    const deduped = [...entries.filter((entry) => entry.id !== next.id), next].slice(-50);
    await AsyncStorage.setItem(outboxKey, JSON.stringify(deduped));
  });
}

export async function readSyncOutbox(): Promise<SyncOutboxEntry[]> {
  const value = await AsyncStorage.getItem(outboxKey);
  try { return value ? JSON.parse(value) as SyncOutboxEntry[] : []; } catch { return []; }
}

export async function drainSyncOutbox(sync: (entry: SyncOutboxEntry, document: TimelineDocument) => Promise<void>): Promise<SyncOutboxResult> {
  const entries = await readSyncOutbox();
  const syncedIds = new Set<string>();
  let failed = 0;

  for (const entry of entries) {
    const document = await loadLocalProject(entry.projectId);
    if (!document || document.revision < entry.revision) {
      failed += 1;
      break;
    }
    try {
      await sync(entry, document);
      syncedIds.add(entry.id);
    } catch {
      failed += 1;
      break;
    }
  }

  const remaining = await serializeOutboxMutation(async () => {
    const latestEntries = await readSyncOutbox();
    const latestRemaining = latestEntries.filter((entry) => !syncedIds.has(entry.id));
    const serializedOutbox = JSON.stringify(latestRemaining);
    await AsyncStorage.setItem(outboxKey, serializedOutbox);
    try {
      await mirrorSyncOutboxToNativeStore(serializedOutbox);
    } catch (error) {
      console.warn("AVIRA native sync-outbox mirror failed; the AsyncStorage outbox remains durable.", error);
    }
    return latestRemaining;
  });
  return { synced: syncedIds.size, remaining: remaining.length, failed };
}
