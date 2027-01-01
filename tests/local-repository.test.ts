import { beforeEach, describe, expect, it, vi } from "vitest";

const { store } = vi.hoisted(() => ({ store: new Map<string, string>() }));

vi.mock("@react-native-async-storage/async-storage", () => ({
  default: {
    getItem: async (key: string) => store.get(key) ?? null,
    setItem: async (key: string, value: string) => { store.set(key, value); },
    removeItem: async (key: string) => { store.delete(key); },
    getAllKeys: async () => [...store.keys()],
    multiGet: async (keys: string[]) => keys.map((key) => [key, store.get(key) ?? null] as [string, string | null]),
    getMany: async (keys: string[]) => Object.fromEntries(keys.map((key) => [key, store.get(key) ?? null])),
  },
}));

import { drainSyncOutbox, listLocalProjects, migrateStoredProject, readSyncOutbox, saveLocalProject, saveLocalProjectIfDurableChanged, ReadOnlyProjectSaveError } from "../features/projects/local-repository";
import { SAMPLE_VIDEO_PROJECT } from "../features/timeline/sample";

describe("A.V.I.R.A. local repository", () => {
  beforeEach(() => store.clear());

  it("migrates schema 1 documents and fills defaults without changing their identity", () => {
    const legacy = JSON.parse(JSON.stringify({ schemaVersion: 1, savedAt: "2026-01-01T00:00:00.000Z", document: SAMPLE_VIDEO_PROJECT })) as Record<string, unknown>;
    const firstClip = (legacy.document as { tracks: Array<{ clips: Array<Record<string, unknown>> }> }).tracks[0].clips[0];
    delete firstClip.positionX;
    delete firstClip.positionY;
    delete firstClip.opacity;
    delete firstClip.keyframes;

    const migrated = migrateStoredProject(legacy);

    expect(migrated?.schemaVersion).toBe(4);
    expect(migrated?.document.id).toBe(SAMPLE_VIDEO_PROJECT.id);
    expect(migrated?.document.tracks[0].clips[0]).toMatchObject({ positionX: 0.5, positionY: 0.5, opacity: 1, keyframes: [] });
    expect(migrated?.document.assets).toEqual([]);
    expect(migrated?.document.markers).toEqual([]);
    // Phase 1: schema v4 adds the rational timebase, sequences, audio defaults.
    expect(migrated?.document.settings?.timebase).toEqual({ num: 30, den: 1 });
    expect(migrated?.document.settings?.workingColorSpace).toBe("rec709");
    expect(migrated?.document.sequences?.[0]?.tracks).toHaveLength(3);
    expect(migrated?.document.activeSequenceId).toBe("seq-main");
  });

  it("surfaces future schema versions as read-only recovery instead of dropping the project", () => {
    const recovered = migrateStoredProject({ schemaVersion: 99, document: SAMPLE_VIDEO_PROJECT });
    expect(recovered).not.toBeNull();
    expect(recovered?.readOnly).toBe(true);
    expect(recovered?.document.readOnly).toBe(true);
    expect(recovered?.document.id).toBe(SAMPLE_VIDEO_PROJECT.id);
    expect(migrateStoredProject({ schemaVersion: "99", document: SAMPLE_VIDEO_PROJECT })).toBeNull();
    expect(migrateStoredProject({ document: SAMPLE_VIDEO_PROJECT })).toBeNull();
  });

  it("drains outbox entries sequentially and preserves entries after a sync failure", async () => {
    await saveLocalProject({ ...SAMPLE_VIDEO_PROJECT, revision: 1 });
    await saveLocalProject({ ...SAMPLE_VIDEO_PROJECT, revision: 2 });
    const attempted: number[] = [];

    const result = await drainSyncOutbox(async (entry) => {
      attempted.push(entry.revision);
      if (entry.revision === 2) throw new Error("offline");
    });

    expect(attempted).toEqual([1, 2]);
    expect(result).toEqual({ synced: 1, remaining: 1, failed: 1 });
    expect((await readSyncOutbox()).map((entry) => entry.revision)).toEqual([2]);
  });

  it("rejects read-only project saves instead of reporting a successful no-op", async () => {
    const readOnly = { ...SAMPLE_VIDEO_PROJECT, readOnly: true };

    await expect(saveLocalProject(readOnly)).rejects.toBeInstanceOf(ReadOnlyProjectSaveError);
    await expect(saveLocalProjectIfDurableChanged(null, readOnly)).rejects.toBeInstanceOf(ReadOnlyProjectSaveError);
    expect(store.size).toBe(0);
  });

  it("preserves a save enqueued while the outbox is draining", async () => {
    await saveLocalProject({ ...SAMPLE_VIDEO_PROJECT, revision: 1 });
    let signalSyncStarted!: () => void;
    let releaseSync!: () => void;
    const syncStarted = new Promise<void>((resolve) => { signalSyncStarted = resolve; });
    const syncGate = new Promise<void>((resolve) => { releaseSync = resolve; });

    const draining = drainSyncOutbox(async () => {
      signalSyncStarted();
      await syncGate;
    });
    await syncStarted;
    await saveLocalProject({ ...SAMPLE_VIDEO_PROJECT, revision: 2 });
    releaseSync();
    await draining;

    expect((await readSyncOutbox()).map((entry) => entry.revision)).toEqual([2]);
  });

  it("lists persisted projects by recency without exposing recovery or outbox keys", async () => {
    await saveLocalProject({ ...SAMPLE_VIDEO_PROJECT, id: "older", title: "Older project", revision: 1 });
    await new Promise((resolve) => setTimeout(resolve, 2));
    await saveLocalProject({ ...SAMPLE_VIDEO_PROJECT, id: "newer", title: "Newer project", revision: 1 });

    expect((await listLocalProjects()).map((project) => project.document.title)).toEqual(["Newer project", "Older project"]);
    expect((await listLocalProjects()).every((project) => !project.document.id.includes("recovery"))).toBe(true);
  });
});
