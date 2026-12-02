import { describe, expect, it } from "vitest";
import { SAMPLE_VIDEO_PROJECT } from "../features/timeline/sample";
import { evaluateKeyframes, getActiveClip, getClipSourceTimeUs, timelineReducer, type TimelineState } from "../features/timeline/model";

const initial: TimelineState = { document: SAMPLE_VIDEO_PROJECT, undo: [], redo: [] };

describe("A.V.I.R.A. timeline reducer", () => {
  it("evaluates a numeric keyframe between two points", () => {
    const clip = SAMPLE_VIDEO_PROJECT.tracks[1].clips[0];
    expect(evaluateKeyframes(clip, "positionX", 3_600_000)).toBe(0.5);
  });

  it("splits a clip into two local-time segments", () => {
    const state = timelineReducer(initial, { type: "CLIP_SPLIT", clipId: "clip-intro", atUs: 2_000_000 });
    const clips = state.document.tracks[1].clips;
    expect(clips.map((clip) => clip.id)).toEqual(["clip-intro-a", "clip-intro-b", "clip-broll"]);
    expect(clips[0].durationUs).toBe(2_000_000);
    expect(clips[1].startUs).toBe(2_000_000);
    expect(clips[1].durationUs).toBe(5_200_000);
  });

  it("advances source ranges when a source-backed clip is trimmed or split", () => {
    const sourceDocument = { ...SAMPLE_VIDEO_PROJECT, tracks: SAMPLE_VIDEO_PROJECT.tracks.map((track) => track.id === "track-video" ? { ...track, clips: track.clips.map((clip, index) => index === 0 ? { ...clip, sourceStartUs: 1_000_000 } : clip) } : track) };
    const sourceState: TimelineState = { document: sourceDocument, undo: [], redo: [] };
    const trimmed = timelineReducer(sourceState, { type: "CLIP_TRIMMED", clipId: "clip-intro", edge: "start", deltaUs: 500_000 });
    expect(trimmed.document.tracks[1].clips[0].sourceStartUs).toBe(1_500_000);
    const split = timelineReducer(sourceState, { type: "CLIP_SPLIT", clipId: "clip-intro", atUs: 2_000_000 });
    expect(split.document.tracks[1].clips[1].sourceStartUs).toBe(3_000_000);
  });

  it("resolves the clip under the playhead for multi-clip playback", () => {
    const track = SAMPLE_VIDEO_PROJECT.tracks[1];
    expect(getActiveClip(track, 2_000_000)?.id).toBe("clip-intro");
    expect(getActiveClip(track, 7_200_000)?.id).toBe("clip-broll");
    expect(getActiveClip(track, 12_000_000)).toBeUndefined();
  });

  it("maps timeline time into a clip source range", () => {
    const clip = { ...SAMPLE_VIDEO_PROJECT.tracks[1].clips[0], startUs: 4_000_000, sourceStartUs: 1_500_000 };
    expect(getClipSourceTimeUs(clip, 4_250_000)).toBe(1_750_000);
    expect(getClipSourceTimeUs(clip, 3_000_000)).toBe(500_000);
  });

  it("creates an undo entry and restores the previous document", () => {
    const changed = timelineReducer(initial, { type: "KEYFRAME_ADDED", clipId: "clip-intro", keyframe: { id: "kf-test", parameter: "opacity", timeUs: 2_000_000, value: 0.8 } });
    expect(changed.document.revision).toBe(1);
    expect(changed.undo).toHaveLength(1);
    const undone = timelineReducer(changed, { type: "UNDO" });
    expect(undone.document.revision).toBe(0);
    expect(undone.redo).toHaveLength(1);
  });

  it("adds, moves, removes, and undoes a clip through timeline commands", () => {
    const added = timelineReducer(initial, { type: "CLIP_ADDED", trackId: "track-video", clip: { id: "clip-new", kind: "video", name: "New clip", startUs: 4_000_000, durationUs: 2_000_000, color: "#151A20", positionX: 0.5, positionY: 0.5, opacity: 1, keyframes: [] } });
    expect(added.document.tracks[1].clips.some((clip) => clip.id === "clip-new")).toBe(true);
    expect(added.document.selection.clipIds).toEqual(["clip-new"]);

    const moved = timelineReducer(added, { type: "CLIP_MOVED", clipId: "clip-new", deltaUs: 1_000_000 });
    expect(moved.document.tracks[1].clips.find((clip) => clip.id === "clip-new")?.startUs).toBe(5_000_000);

    const removed = timelineReducer(moved, { type: "CLIP_REMOVED", clipId: "clip-new" });
    expect(removed.document.tracks[1].clips.some((clip) => clip.id === "clip-new")).toBe(false);
    expect(timelineReducer(removed, { type: "UNDO" }).document.tracks[1].clips.some((clip) => clip.id === "clip-new")).toBe(true);
  });
});
