import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  isCompositionPlayerModuleAvailable,
  loadCompositionPlayer,
  seekCompositionPlayer,
  setCompositionPlayerPlaying,
} from "../features/media/composition-player";
import { buildCompositionSpec, compileTimeline, type CompositionSpec } from "../features/timeline/compiler";
import { SAMPLE_VIDEO_PROJECT } from "../features/timeline/sample";
import type { TimelineDocument } from "../features/timeline/model";

const { getAviraMediaCore } = vi.hoisted(() => ({ getAviraMediaCore: vi.fn() }));

vi.mock("../modules/avira-media-core/native-bridge", () => ({ getAviraMediaCore }));

const spec: CompositionSpec = {
  version: 1,
  mode: "preview",
  projectId: "player-test",
  timebase: { num: 30, den: 1 },
  durationUs: 1_000_000,
  canvas: { width: 1920, height: 1080 },
  videoClips: [],
  audioClips: [],
  textClips: [],
};

describe("composition player bridge wrapper", () => {
  beforeEach(() => getAviraMediaCore.mockReset());

  it("preserves shared multi-track clip IDs and microsecond timing in the native spec", () => {
    const videoTrack = SAMPLE_VIDEO_PROJECT.tracks.find((track) => track.id === "track-video")!;
    const audioTrack = SAMPLE_VIDEO_PROJECT.tracks.find((track) => track.id === "track-audio")!;
    const video = videoTrack.clips[0];
    const audio = audioTrack.clips[0];
    const document: TimelineDocument = {
      ...SAMPLE_VIDEO_PROJECT,
      durationUs: 6_000_000,
      tracks: [
        {
          ...videoTrack,
          clips: [
            { ...video, id: "video-a", sourceUri: "file:///video-a.mov", sourceStartUs: 125_000, startUs: 0, durationUs: 4_000_000 },
            { ...video, id: "video-b", sourceUri: "file:///video-b.mov", sourceStartUs: 50_000, startUs: 4_000_000, durationUs: 2_000_000 },
          ],
        },
        {
          ...videoTrack,
          id: "video-overlay",
          clips: [{ ...video, id: "video-c", sourceUri: "file:///video-c.mov", startUs: 1_000_000, durationUs: 3_000_000 }],
        },
        {
          ...audioTrack,
          id: "audio-one",
          clips: [{ ...audio, id: "audio-a", sourceUri: "file:///audio-a.m4a", startUs: 0, durationUs: 6_000_000 }],
        },
        {
          ...audioTrack,
          id: "audio-two",
          clips: [{ ...audio, id: "audio-b", sourceUri: "file:///audio-b.m4a", startUs: 250_000, durationUs: 3_000_000 }],
        },
      ],
    };
    const graph = compileTimeline(document);
    const compiled = buildCompositionSpec(graph, document, "preview");

    expect(compiled.durationUs).toBe(6_000_000);
    expect(compiled.videoClips.map(({ clipId, trackId, startUs, durationUs, sourceInUs }) => ({ clipId, trackId, startUs, durationUs, sourceInUs }))).toEqual([
      { clipId: "video-a", trackId: "track-video", startUs: 0, durationUs: 4_000_000, sourceInUs: 125_000 },
      { clipId: "video-b", trackId: "track-video", startUs: 4_000_000, durationUs: 2_000_000, sourceInUs: 50_000 },
      { clipId: "video-c", trackId: "video-overlay", startUs: 1_000_000, durationUs: 3_000_000, sourceInUs: 0 },
    ]);
    expect(compiled.audioClips.map(({ clipId, trackId, startUs, durationUs }) => ({ clipId, trackId, startUs, durationUs }))).toEqual([
      { clipId: "audio-a", trackId: "audio-one", startUs: 0, durationUs: 6_000_000 },
      { clipId: "audio-b", trackId: "audio-two", startUs: 250_000, durationUs: 3_000_000 },
    ]);
  });

  it("reports unavailable when the native module is absent", () => {
    getAviraMediaCore.mockReturnValue(null);

    expect(isCompositionPlayerModuleAvailable()).toBe(false);
  });

  it("awaits the native load Promise and returns its boolean result", async () => {
    const compositionPlayerLoad = vi.fn().mockResolvedValue(true);
    getAviraMediaCore.mockReturnValue({ compositionPlayerLoad });

    await expect(loadCompositionPlayer("preview-1", spec)).resolves.toBe(true);
    expect(compositionPlayerLoad).toHaveBeenCalledWith("preview-1", spec);
  });

  it("returns false for a rejected or unsuccessful native load", async () => {
    getAviraMediaCore.mockReturnValue({
      compositionPlayerLoad: vi.fn().mockRejectedValue(new Error("missing media")),
    });
    await expect(loadCompositionPlayer("preview-1", spec)).resolves.toBe(false);

    getAviraMediaCore.mockReturnValue({ compositionPlayerLoad: vi.fn().mockResolvedValue(false) });
    await expect(loadCompositionPlayer("preview-1", spec)).resolves.toBe(false);
  });

  it("normalizes seek time and forwards playback controls", () => {
    const compositionPlayerSetPlaying = vi.fn();
    const compositionPlayerSeek = vi.fn();
    getAviraMediaCore.mockReturnValue({ compositionPlayerSetPlaying, compositionPlayerSeek });

    setCompositionPlayerPlaying("preview-1", true);
    seekCompositionPlayer("preview-1", -42.4);

    expect(compositionPlayerSetPlaying).toHaveBeenCalledWith("preview-1", true);
    expect(compositionPlayerSeek).toHaveBeenCalledWith("preview-1", 0);
  });
});
