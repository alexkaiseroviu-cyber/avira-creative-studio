import { describe, expect, it } from "vitest";
import { createMediaLibraryDocument, markMissingAssets, normalizeMediaAsset, type MediaAsset } from "../features/media/assets";
import { getMissingMediaExportBlockReason } from "../features/media/native-engine";
import { validateProbeResult } from "../features/media/probe";
import { migrateV3ToV4, toStoredV4Document } from "../features/projects/migrations";
import { buildCompositionSpec, compileTimeline, resolveGraphAt } from "../features/timeline/compiler";
import { SAMPLE_VIDEO_PROJECT } from "../features/timeline/sample";
import type { TimelineDocument } from "../features/timeline/model";

describe("Phase 1 schema v4 migration", () => {
  it("migrates a v3 sample project: timebase, sequences, settings, track flags", () => {
    const v4 = migrateV3ToV4(JSON.parse(JSON.stringify(SAMPLE_VIDEO_PROJECT)) as TimelineDocument);
    expect(v4.settings?.timebase).toEqual({ num: 30, den: 1 });
    expect(v4.settings?.workingColorSpace).toBe("rec709");
    expect(v4.settings?.audioSampleRate).toBe(48000);
    expect(v4.settings?.audioChannels).toBe(2);
    expect(v4.sequences).toHaveLength(1);
    expect(v4.sequences?.[0].id).toBe("seq-main");
    expect(v4.sequences?.[0].tracks.map((track) => track.id)).toEqual(v4.tracks.map((track) => track.id));
    expect(v4.tracks.every((track) => track.muted === false && track.locked === false && track.hidden === false)).toBe(true);
    expect(v4.durationUs).toBe(SAMPLE_VIDEO_PROJECT.durationUs);
  });

  it("merges imported-media assets into the unified shape", () => {
    const v3: TimelineDocument = {
      ...SAMPLE_VIDEO_PROJECT,
      assets: [
        { id: "asset-1", kind: "video", uri: "file:///documents/avira-media/imports/asset-1.mp4", name: "Clip.mp4", durationUs: 5_000_000 },
        { id: "asset-2", kind: "audio", uri: "ph://library/song", name: "Song" },
      ],
    };
    const v4 = migrateV3ToV4(v3);
    expect(v4.assets[0]).toMatchObject({ originalUri: "file:///documents/avira-media/imports/asset-1.mp4", durableUri: "file:///documents/avira-media/imports/asset-1.mp4", status: "ready", probe: null });
    expect(v4.assets[1].originalUri).toBe("ph://library/song");
    expect(v4.assets[1].durableUri).toBeUndefined();
  });

  it("re-derives the stored sequence from the in-memory tracks (idempotent)", () => {
    const v4 = migrateV3ToV4(JSON.parse(JSON.stringify(SAMPLE_VIDEO_PROJECT)) as TimelineDocument);
    const stored = toStoredV4Document(v4);
    expect(stored.sequences?.[0].tracks).toEqual(stored.tracks);
    expect(toStoredV4Document(stored)).toEqual(stored);
  });
});

describe("Phase 1 RenderGraph compiler", () => {
  it("compiles the sample project deterministically with a feature list", () => {
    const first = compileTimeline(SAMPLE_VIDEO_PROJECT);
    const second = compileTimeline(SAMPLE_VIDEO_PROJECT);
    expect(JSON.stringify(first)).toBe(JSON.stringify(second));
    expect(first.timebase).toEqual({ num: 30, den: 1 });
    expect(first.requiredFeatures).toEqual(expect.arrayContaining(["multipleClips", "text", "audio", "keyframes"]));
    const videoTrack = first.tracks.find((track) => track.kind === "video");
    expect(videoTrack?.clips[0]).toMatchObject({ clipId: "clip-intro", sourceInUs: 0, sourceOutUs: 7_200_000, gain: 1 });
  });

  it("resolves the active stack and keyframed opacity at sampled times", () => {
    const graph = compileTimeline(SAMPLE_VIDEO_PROJECT);
    const at1s = resolveGraphAt(graph, 1_000_000);
    expect(at1s.videoStack.map((entry) => entry.clip.clipId)).toEqual(["clip-intro"]);
    expect(at1s.audio.map((entry) => entry.clip.clipId)).toEqual(["clip-audio"]);
    const at450ms = resolveGraphAt(graph, 450_000);
    expect(at450ms.textStack[0]?.clip.clipId).toBe("clip-title");
    expect(at450ms.textStack[0]?.opacity).toBeCloseTo(0.5, 5);
    const at8s = resolveGraphAt(graph, 8_000_000);
    expect(at8s.videoStack.map((entry) => entry.clip.clipId)).toEqual(["clip-broll"]);
    expect(at8s.textStack).toHaveLength(0);
    const position = resolveGraphAt(graph, 3_600_000);
    expect(position.videoStack[0]?.positionX).toBeCloseTo(0.5, 5);
  });

  it("builds preview specs from proxies and export specs from originals", () => {
    const document: TimelineDocument = {
      ...SAMPLE_VIDEO_PROJECT,
      assets: [{ id: "asset-intro", kind: "video", uri: "file:///originals/intro.mp4", name: "Intro", proxyUri: "file:///proxies/intro.mp4", status: "ready" }],
      tracks: SAMPLE_VIDEO_PROJECT.tracks.map((track) => track.id === "track-video" ? { ...track, clips: track.clips.map((clip, index) => index === 0 ? { ...clip, assetId: "asset-intro", sourceUri: "file:///originals/intro.mp4" } : clip) } : track),
    };
    const graph = compileTimeline(document);
    const preview = buildCompositionSpec(graph, document, "preview");
    const introPreview = preview.videoClips.find((clip) => clip.clipId === "clip-intro");
    expect(introPreview?.uri).toBe("file:///proxies/intro.mp4");
    expect(introPreview?.usingProxy).toBe(true);
    const exported = buildCompositionSpec(graph, document, "export");
    const introExport = exported.videoClips.find((clip) => clip.clipId === "clip-intro");
    expect(introExport?.uri).toBe("file:///originals/intro.mp4");
    expect(introExport?.usingProxy).toBe(false);
  });
});

describe("Phase 1 unified assets, probe, and missing media", () => {
  const baseAsset: MediaAsset = { id: "a1", kind: "video", name: "Clip", uri: "file:///media/clip.mp4", status: "ready", createdAt: "2026-01-01T00:00:00.000Z", revision: 0 };

  it("normalises legacy library assets on load", () => {
    const normalized = normalizeMediaAsset(baseAsset);
    expect(normalized.originalUri).toBe("file:///media/clip.mp4");
    expect(normalized.probe).toBeNull();
  });

  it("marks missing assets without dropping their records, and restores them on relink", async () => {
    const document = { ...createMediaLibraryDocument(), assets: [baseAsset] };
    const missing = await markMissingAssets(document, async () => false);
    expect(missing.assets[0].status).toBe("missing");
    expect(missing.assets[0].id).toBe("a1");
    const restored = await markMissingAssets(missing, async () => true);
    expect(restored.assets[0].status).toBe("ready");
  });

  it("normalises probe results and never fabricates absent fields", () => {
    const probe = validateProbeResult({ durationUs: 5_000_000, width: 3840, height: 2160, frameRate: { num: 30000, den: 1001 }, codec: "hvc1", colorTransfer: "SMPTE ST 2084 (PQ)", hdrFormat: "pq", audioChannels: 2, audioSampleRate: 48000, rotation: 90, bogus: "x" });
    expect(probe).toMatchObject({ durationUs: 5_000_000, frameRate: { num: 30000, den: 1001 }, hdrFormat: "pq", rotation: 90 });
    const empty = validateProbeResult({ width: -1, codec: 42 });
    expect(empty.width).toBeNull();
    expect(empty.codec).toBeNull();
    expect(empty.hdrFormat).toBeNull();
    expect(validateProbeResult(null).durationUs).toBeNull();
  });

  it("blocks exports only when a missing asset is actually referenced", () => {
    const document: TimelineDocument = {
      ...SAMPLE_VIDEO_PROJECT,
      assets: [
        { id: "used", kind: "video", uri: "file:///gone.mp4", name: "Gone", status: "missing" },
        { id: "unused", kind: "video", uri: "file:///alsogone.mp4", name: "Unused", status: "missing" },
      ],
      tracks: SAMPLE_VIDEO_PROJECT.tracks.map((track) => track.id === "track-video" ? { ...track, clips: track.clips.map((clip, index) => index === 0 ? { ...clip, assetId: "used", sourceUri: "file:///gone.mp4" } : clip) } : track),
    };
    expect(getMissingMediaExportBlockReason(document, new Set(["unused"]))).toBeNull();
    expect(getMissingMediaExportBlockReason(document, new Set(["used"]))).toContain("missing");
    expect(getMissingMediaExportBlockReason(document, new Set())).toBeNull();
  });
});
