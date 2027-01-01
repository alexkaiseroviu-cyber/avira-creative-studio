import { beforeEach, describe, expect, it, vi } from "vitest";

import { isEphemeralOnlyChange, readSyncOutbox, saveLocalProjectIfDurableChanged } from "../features/projects/local-repository";
import { timelineReducer, type TimelineState } from "../features/timeline/model";
import { SAMPLE_VIDEO_PROJECT } from "../features/timeline/sample";
import { appendImportedClip } from "../features/media/import-routing";
import { registerCompletedExport, validateExportResult } from "../features/media/export-completion";
import { applyProbeResults, summarizeCapabilities } from "../features/media/capabilities";
import { unavailableNativeMediaEngine } from "../features/media/native-engine";
import { nativeMediaImportAdapter } from "../features/media/native-import";
import { createPendingAsset } from "../features/media/assets";


const { store, nativeModules } = vi.hoisted(() => ({
  store: new Map<string, string>(),
  nativeModules: {} as Record<string, unknown>,
}));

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

vi.mock("react-native", () => ({ Platform: { OS: "ios" }, NativeModules: nativeModules, NativeEventEmitter: class { addListener() { return { remove: vi.fn() }; } } }));
vi.mock("expo-image-picker", () => ({
  requestMediaLibraryPermissionsAsync: vi.fn(async () => ({ granted: true, accessPrivileges: "all" })),
  launchImageLibraryAsync: vi.fn(async () => ({ canceled: true, assets: [] })),
  requestCameraPermissionsAsync: vi.fn(async () => ({ granted: false })),
  launchCameraAsync: vi.fn(async () => ({ canceled: true, assets: [] })),
}));
vi.mock("expo-document-picker", () => ({
  getDocumentAsync: vi.fn(async () => ({ canceled: true, assets: [] })),
}));

const initialState = (): TimelineState => ({ document: JSON.parse(JSON.stringify(SAMPLE_VIDEO_PROJECT)) as typeof SAMPLE_VIDEO_PROJECT, undo: [], redo: [] });

describe("Phase 0 — B: playback does not trigger persistence", () => {
  beforeEach(() => store.clear());

  it("treats PLAYHEAD_SET and CLIP_SELECTED as ephemeral-only changes", () => {
    let state = initialState();
    state = timelineReducer(state, { type: "PLAYHEAD_SET", timeUs: 9_500_000 });
    state = timelineReducer(state, { type: "CLIP_SELECTED", clipId: "clip-broll" });
    expect(state.document.playheadUs).toBe(9_500_000);
    expect(state.document.revision).toBe(SAMPLE_VIDEO_PROJECT.revision);
    expect(isEphemeralOnlyChange(SAMPLE_VIDEO_PROJECT, state.document)).toBe(true);
  });

  it("performs no storage or sync-outbox writes for a playhead-only change", async () => {
    let state = initialState();
    state = timelineReducer(state, { type: "PLAYHEAD_SET", timeUs: 4_000_000 });
    const saved = await saveLocalProjectIfDurableChanged(SAMPLE_VIDEO_PROJECT, state.document);
    expect(saved).toBe(false);
    expect(store.size).toBe(0);
    expect(await readSyncOutbox()).toEqual([]);
  });

  it("still autosaves when a real edit accompanies the playhead move", async () => {
    let state = initialState();
    state = timelineReducer(state, { type: "PLAYHEAD_SET", timeUs: 4_000_000 });
    state = timelineReducer(state, { type: "TEXT_UPDATED", clipId: "clip-title", text: "NEW TITLE" });
    const saved = await saveLocalProjectIfDurableChanged(SAMPLE_VIDEO_PROJECT, state.document);
    expect(saved).toBe(true);
    expect(store.has(`avira.project.${SAMPLE_VIDEO_PROJECT.id}`)).toBe(true);
    expect(await readSyncOutbox()).toHaveLength(1);
  });
});

describe("Phase 0 — C: routed imports append instead of overwriting", () => {
  it("appends consecutive video imports and preserves every existing clip", () => {
    const originalFirstClip = SAMPLE_VIDEO_PROJECT.tracks.find((track) => track.kind === "video")!.clips[0];
    let document = appendImportedClip(SAMPLE_VIDEO_PROJECT, { uri: "file:///media/a.mp4", kind: "video", name: "A", assetId: "asset-a", clipId: "clip-a", durationUs: 2_000_000 });
    document = appendImportedClip(document, { uri: "file:///media/b.mp4", kind: "video", name: "B", assetId: "asset-b", clipId: "clip-b", durationUs: 2_000_000 });

    const videoTrack = document.tracks.find((track) => track.kind === "video")!;
    expect(videoTrack.clips).toHaveLength(4);
    expect(videoTrack.clips[0]).toEqual(originalFirstClip);
    expect(videoTrack.clips.map((clip) => clip.id)).toEqual(["clip-intro", "clip-broll", "clip-a", "clip-b"]);
    expect(videoTrack.clips[2].startUs).toBe(12_000_000);
    expect(videoTrack.clips[3].startUs).toBe(14_000_000);
    expect(document.durationUs).toBe(16_000_000);
    expect(document.assets.map((asset) => asset.id)).toEqual(["asset-a", "asset-b"]);
    expect(document.selection.clipIds).toEqual(["clip-b"]);
  });

  it("routes audio imports to the audio track and photos to the video track", () => {
    let document = appendImportedClip(SAMPLE_VIDEO_PROJECT, { uri: "file:///media/song.m4a", kind: "audio", name: "Song", assetId: "asset-song", clipId: "clip-song", durationUs: 3_000_000 });
    const audioTrack = document.tracks.find((track) => track.kind === "audio")!;
    expect(audioTrack.clips.map((clip) => clip.id)).toEqual(["clip-audio", "clip-song"]);
    expect(document.tracks.find((track) => track.kind === "video")!.clips).toHaveLength(2);

    document = appendImportedClip(document, { uri: "file:///media/still.jpg", kind: "photo", name: "Still", assetId: "asset-still", clipId: "clip-still" });
    const still = document.tracks.find((track) => track.kind === "video")!.clips.find((clip) => clip.id === "clip-still")!;
    expect(still.sourceKind).toBe("photo");
    expect(document.assets.find((asset) => asset.id === "asset-still")?.kind).toBe("image");
  });

  it("never duplicates a clip when the same import is replayed", () => {
    const once = appendImportedClip(SAMPLE_VIDEO_PROJECT, { uri: "file:///media/a.mp4", kind: "video", name: "A", assetId: "asset-a", clipId: "clip-a" });
    const twice = appendImportedClip(once, { uri: "file:///media/a.mp4", kind: "video", name: "A", assetId: "asset-a", clipId: "clip-a" });
    expect(twice).toBe(once);
  });
});

describe("Phase 0 — atomic export registration", () => {
  const okInspect = async () => ({ exists: true, sizeBytes: 2048 });

  it("registers the asset only after the output validates", async () => {
    const registered: string[] = [];
    const asset = await registerCompletedExport(
      { outputUri: "file:///documents/avira/export/project.mp4", durationUs: 5_000_000 },
      "Project · Export",
      { inspectFile: okInspect, registerAsset: async (candidate) => { registered.push(candidate.id); } },
    );
    expect(asset.uri).toContain("export/project.mp4");
    expect(registered).toEqual([asset.id]);
  });

  it("does not register when the output file is missing or empty, and cleans it up", async () => {
    const registered: string[] = [];
    const removed: string[] = [];
    await expect(registerCompletedExport(
      { outputUri: "file:///documents/avira/export/project.mp4", durationUs: 5_000_000 },
      "Project · Export",
      {
        inspectFile: async () => ({ exists: true, sizeBytes: 0 }),
        registerAsset: async (candidate) => { registered.push(candidate.id); },
        removeFile: async (uri) => { removed.push(uri); },
      },
    )).rejects.toThrow("missing or empty");
    expect(registered).toEqual([]);
    expect(removed).toEqual(["file:///documents/avira/export/project.mp4"]);
  });

  it("rejects cache-storage outputs and non-positive durations before registration", () => {
    expect(() => validateExportResult({ outputUri: "file:///var/mobile/Containers/Data/Caches/avira/export/x.mp4", durationUs: 1000 })).toThrow("purgeable cache");
    expect(() => validateExportResult({ outputUri: "file:///documents/x.mp4", durationUs: 0 })).toThrow("no valid duration");
    expect(() => validateExportResult({ outputUri: "", durationUs: 1000 })).toThrow("without an output file");
  });
});

describe("Phase 0 — proxy adapter is real, not a throwing stub", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    nativeModules.AVIRAMediaCore = {
      getCapabilities: () => ({ decoding: true, proxyGeneration: true, compositing: false, audioMixing: false, productionExport: true }),
      renderPreview: vi.fn(),
      prepareProxy: vi.fn().mockResolvedValue({ proxyUri: "file:///documents/avira/proxies/asset-1.mp4" }),
      cancelProxy: vi.fn().mockResolvedValue(undefined),
      exportProject: vi.fn().mockResolvedValue({ outputUri: "file://export.mp4", durationUs: 1_000_000 }),
      cancelExport: vi.fn().mockResolvedValue(undefined),
    };
  });

  it("generates a proxy through the native engine and the job queue", async () => {
    const asset = { ...createPendingAsset({ kind: "video", name: "Source" }), id: "asset-1", uri: "file:///media/source.mp4", status: "ready" as const };
    const progress: number[] = [];
    await expect(nativeMediaImportAdapter.createProxy(asset, (value) => progress.push(value))).resolves.toBe("file:///documents/avira/proxies/asset-1.mp4");
    const native = nativeModules.AVIRAMediaCore as { prepareProxy: ReturnType<typeof vi.fn> };
    expect(native.prepareProxy).toHaveBeenCalledOnce();
    expect(native.prepareProxy.mock.calls[0][0]).toMatchObject({ assetId: "asset-1", outputUri: "local://avira/proxies/asset-1.mp4", maxWidth: 1280, maxHeight: 720 });
  });

  it("surfaces native proxy failures instead of inventing a proxy", async () => {
    nativeModules.AVIRAMediaCore = {
      getCapabilities: () => ({ decoding: true, proxyGeneration: true, compositing: false, audioMixing: false, productionExport: true }),
      renderPreview: vi.fn(),
      prepareProxy: vi.fn().mockRejectedValue(new Error("encoder unavailable")),
      cancelProxy: vi.fn().mockResolvedValue(undefined),
      exportProject: vi.fn(),
      cancelExport: vi.fn().mockResolvedValue(undefined),
    };
    const asset = { ...createPendingAsset({ kind: "video", name: "Source" }), id: "asset-2", uri: "file:///media/source.mp4", status: "ready" as const };
    await expect(nativeMediaImportAdapter.createProxy(asset)).rejects.toThrow("encoder unavailable");
  });
});

describe("Phase 0 — capability reporting honesty", () => {
  it("never reports device-tested from capability flags alone", () => {
    const checks = summarizeCapabilities(unavailableNativeMediaEngine, false);
    expect(checks.every((check) => check.state !== "device-tested")).toBe(true);
    expect(checks.find((check) => check.id === "hdr")?.state).toBe("implemented-in-source");
    const upgraded = applyProbeResults(checks, new Map([["decoding", "probe ran"]]));
    expect(upgraded.find((check) => check.id === "decoding")?.state).toBe("device-tested");
    expect(upgraded.find((check) => check.id === "productionExport")?.state).not.toBe("device-tested");
  });
});
