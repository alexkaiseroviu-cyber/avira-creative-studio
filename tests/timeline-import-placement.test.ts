import { describe, expect, it } from "vitest";
import { SAMPLE_VIDEO_PROJECT } from "../features/timeline/sample";
import { nextTimelineAppendUs } from "../features/timeline/import-placement";

describe("timeline media-import placement", () => {
  it("appends media after the latest clip of the same kind", () => {
    const videoTrack = SAMPLE_VIDEO_PROJECT.tracks.find((track) => track.kind === "video")!;
    const audioTrack = SAMPLE_VIDEO_PROJECT.tracks.find((track) => track.kind === "audio")!;
    const video = videoTrack.clips[0];
    const audio = audioTrack.clips[0];
    const document = {
      ...SAMPLE_VIDEO_PROJECT,
      tracks: [
        { ...videoTrack, clips: [
          { ...video, id: "v1", startUs: 0, durationUs: 2_000_000 },
          { ...video, id: "v2", startUs: 5_000_000, durationUs: 3_000_000 },
        ] },
        { ...audioTrack, clips: [{ ...audio, id: "a1", startUs: 1_000_000, durationUs: 4_000_000 }] },
      ],
    };

    expect(nextTimelineAppendUs(document, "video")).toBe(8_000_000);
    expect(nextTimelineAppendUs(document, "audio")).toBe(5_000_000);
  });

  it("starts at zero when the requested track kind has no clips", () => {
    const document = { ...SAMPLE_VIDEO_PROJECT, tracks: [] };
    expect(nextTimelineAppendUs(document, "video")).toBe(0);
    expect(nextTimelineAppendUs(document, "audio")).toBe(0);
  });
});
