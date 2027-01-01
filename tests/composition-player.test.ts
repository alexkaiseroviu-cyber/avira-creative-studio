import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  COMPOSITION_PLAYBACK_RATES,
  isCompositionPlayerModuleAvailable,
  loadCompositionPlayer,
  seekCompositionPlayer,
  setCompositionPlayerMuted,
  setCompositionPlayerPlaying,
  setCompositionPlayerRate,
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

  it("forwards mute state to the native player for the given player id", () => {
    const compositionPlayerSetMuted = vi.fn();
    getAviraMediaCore.mockReturnValue({ compositionPlayerSetMuted });

    setCompositionPlayerMuted("preview-1", true);
    setCompositionPlayerMuted("preview-1", false);

    expect(compositionPlayerSetMuted).toHaveBeenCalledTimes(2);
    expect(compositionPlayerSetMuted).toHaveBeenNthCalledWith(1, "preview-1", true);
    expect(compositionPlayerSetMuted).toHaveBeenNthCalledWith(2, "preview-1", false);
  });

  it("mute is a no-op when the module or method is absent", () => {
    getAviraMediaCore.mockReturnValue(null);
    expect(() => setCompositionPlayerMuted("preview-1", true)).not.toThrow();

    getAviraMediaCore.mockReturnValue({});
    expect(() => setCompositionPlayerMuted("preview-1", true)).not.toThrow();
  });

  it("mute swallows a throwing native module instead of crashing the editor", () => {
    getAviraMediaCore.mockReturnValue({
      compositionPlayerSetMuted: vi.fn(() => { throw new Error("view gone"); }),
    });
    expect(() => setCompositionPlayerMuted("preview-1", true)).not.toThrow();
  });

  it("forwards playback rate to the native player for the given player id", () => {
    const compositionPlayerSetRate = vi.fn();
    getAviraMediaCore.mockReturnValue({ compositionPlayerSetRate });

    setCompositionPlayerRate("preview-1", 0.5);
    setCompositionPlayerRate("preview-1", 2);

    expect(compositionPlayerSetRate).toHaveBeenCalledTimes(2);
    expect(compositionPlayerSetRate).toHaveBeenNthCalledWith(1, "preview-1", 0.5);
    expect(compositionPlayerSetRate).toHaveBeenNthCalledWith(2, "preview-1", 2);
  });

  it("rate rejects invalid values before they reach the bridge", () => {
    const compositionPlayerSetRate = vi.fn();
    getAviraMediaCore.mockReturnValue({ compositionPlayerSetRate });

    setCompositionPlayerRate("preview-1", 0);
    setCompositionPlayerRate("preview-1", -1);
    setCompositionPlayerRate("preview-1", Number.NaN);
    setCompositionPlayerRate("preview-1", Number.POSITIVE_INFINITY);

    expect(compositionPlayerSetRate).not.toHaveBeenCalled();
  });

  it("rate is a no-op when the module or method is absent, and swallows throws", () => {
    getAviraMediaCore.mockReturnValue(null);
    expect(() => setCompositionPlayerRate("preview-1", 1.5)).not.toThrow();

    getAviraMediaCore.mockReturnValue({});
    expect(() => setCompositionPlayerRate("preview-1", 1.5)).not.toThrow();

    getAviraMediaCore.mockReturnValue({
      compositionPlayerSetRate: vi.fn(() => { throw new Error("view gone"); }),
    });
    expect(() => setCompositionPlayerRate("preview-1", 1.5)).not.toThrow();
  });

  it("offers the expected playback rate steps ending back at 1x", () => {
    expect(COMPOSITION_PLAYBACK_RATES).toEqual([0.5, 1, 1.5, 2]);
  });
});
