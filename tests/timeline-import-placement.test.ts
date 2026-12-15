import { describe, expect, it } from "vitest";
import { SAMPLE_VIDEO_PROJECT } from "../features/timeline/sample";
import { appendTimelineClip, nextTimelineAppendUs } from "../features/timeline/import-placement";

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

  it("does not insert into a locked track and selects a new unlocked track", () => {
    const original = SAMPLE_VIDEO_PROJECT.tracks.find((track) => track.id === "track-video")!;
    const locked = { ...original, locked: true };
    const document = { ...SAMPLE_VIDEO_PROJECT, tracks: [locked] };
    const clip = {
      ...original.clips[0],
      id: "imported-video",
      assetId: "asset-imported-video",
      sourceUri: "file:///imports/scene.mov",
      name: "Scene",
      startUs: 12_000_000,
      durationUs: 2_000_000,
    };

    const result = appendTimelineClip(document, clip, "video");
    const insertedTrack = result.tracks.find((track) => track.clips.some((item) => item.id === clip.id))!;

    expect(result.tracks[0]).toEqual(locked);
    expect(insertedTrack).not.toBe(locked);
    expect(insertedTrack.locked).not.toBe(true);
    expect(result.selection).toEqual({ clipIds: [clip.id], trackIds: [insertedTrack.id] });
    expect(result.assets.at(-1)).toMatchObject({ id: clip.assetId, uri: clip.sourceUri, originalUri: clip.sourceUri });
    expect(result.durationUs).toBe(14_000_000);
  });

  it("uses the first unlocked same-kind track after locked tracks", () => {
    const videoTrack = SAMPLE_VIDEO_PROJECT.tracks.find((track) => track.id === "track-video")!;
    const locked = { ...videoTrack, id: "video-locked", locked: true };
    const unlocked = { ...videoTrack, id: "video-unlocked", clips: [] };
    const document = { ...SAMPLE_VIDEO_PROJECT, tracks: [locked, unlocked] };
    const clip = { ...videoTrack.clips[0], id: "new-clip", assetId: "new-asset", sourceUri: "file:///new.mov" };

    const result = appendTimelineClip(document, clip, "video");

    expect(result.tracks[0]).toEqual(locked);
    expect(result.tracks[1].clips.map((item) => item.id)).toEqual([clip.id]);
    expect(result.selection.trackIds).toEqual([unlocked.id]);
  });
});
