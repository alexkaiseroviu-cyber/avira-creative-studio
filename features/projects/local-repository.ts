import AsyncStorage from "@react-native-async-storage/async-storage";
import type { TimelineDocument } from "@/features/timeline/model";

const SCHEMA_VERSION = 1;
const PREFIX = "avira.project";

type StoredProject = {
  schemaVersion: number;
  savedAt: string;
  document: TimelineDocument;
};

type OutboxEntry = {
  id: string;
  projectId: string;
  revision: number;
  queuedAt: string;
};

const projectKey = (projectId: string) => `${PREFIX}.${projectId}`;
const recoveryKey = (projectId: string) => `${PREFIX}.${projectId}.recovery`;
const tempKey = (projectId: string) => `${PREFIX}.${projectId}.pending`;
const outboxKey = `${PREFIX}.sync-outbox`;

function parseStored(value: string | null): StoredProject | null {
  if (!value) return null;
  try {
    const parsed = JSON.parse(value) as StoredProject;
    if (!parsed?.document || parsed.schemaVersion !== SCHEMA_VERSION) return null;
    return parsed;
  } catch {
    return null;
  }
}

export async function loadLocalProject(projectId: string): Promise<TimelineDocument | null> {
  const [primary, recovery, pending] = await AsyncStorage.multiGet([projectKey(projectId), recoveryKey(projectId), tempKey(projectId)]);
  const candidates = [parseStored(primary[1]), parseStored(pending[1]), parseStored(recovery[1])].filter(Boolean) as StoredProject[];
  candidates.sort((a, b) => b.document.revision - a.document.revision || b.savedAt.localeCompare(a.savedAt));
  return candidates[0]?.document ?? null;
}

export async function saveLocalProject(document: TimelineDocument): Promise<void> {
  const now = new Date().toISOString();
  const stored: StoredProject = { schemaVersion: SCHEMA_VERSION, savedAt: now, document };
  const serialized = JSON.stringify(stored);
  await AsyncStorage.setItem(tempKey(document.id), serialized);
  await AsyncStorage.setItem(recoveryKey(document.id), serialized);
  await AsyncStorage.setItem(projectKey(document.id), serialized);
  await AsyncStorage.removeItem(tempKey(document.id));
  await enqueueSync(document);
}

async function enqueueSync(document: TimelineDocument): Promise<void> {
  const current = await AsyncStorage.getItem(outboxKey);
  let entries: OutboxEntry[] = [];
  try { entries = current ? JSON.parse(current) as OutboxEntry[] : []; } catch { entries = []; }
  const next: OutboxEntry = { id: `${document.id}:${document.revision}`, projectId: document.id, revision: document.revision, queuedAt: new Date().toISOString() };
  const deduped = [...entries.filter((entry) => entry.id !== next.id), next].slice(-50);
  await AsyncStorage.setItem(outboxKey, JSON.stringify(deduped));
}

export async function readSyncOutbox(): Promise<OutboxEntry[]> {
  const value = await AsyncStorage.getItem(outboxKey);
  try { return value ? JSON.parse(value) as OutboxEntry[] : []; } catch { return []; }
}
