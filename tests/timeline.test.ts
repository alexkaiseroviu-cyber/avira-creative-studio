import { describe, expect, it } from "vitest";
import { SAMPLE_VIDEO_PROJECT } from "../features/timeline/sample";
import { evaluateKeyframes, timelineReducer, type TimelineState } from "../features/timeline/model";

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

  it("creates an undo entry and restores the previous document", () => {
    const changed = timelineReducer(initial, { type: "KEYFRAME_ADDED", clipId: "clip-intro", keyframe: { id: "kf-test", parameter: "opacity", timeUs: 2_000_000, value: 0.8 } });
    expect(changed.document.revision).toBe(1);
    expect(changed.undo).toHaveLength(1);
    const undone = timelineReducer(changed, { type: "UNDO" });
    expect(undone.document.revision).toBe(0);
    expect(undone.redo).toHaveLength(1);
  });
});
