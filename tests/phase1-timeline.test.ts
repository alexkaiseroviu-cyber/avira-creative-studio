import { describe, expect, it } from "vitest";
import { SAMPLE_VIDEO_PROJECT } from "../features/timeline/sample";
import {
  frameDurationUs,
  frameIndexToUs,
  getActiveClip,
  getProjectTimebase,
  recomputeDurationUs,
  snapToFrameUs,
  timelineReducer,
  usToFrameIndex,
  type TimelineDocument,
  type TimelineState,
} from "../features/timeline/model";

const TB_29_97 = { num: 30000, den: 1001 };
const TB_23_976 = { num: 24000, den: 1001 };

const initial: TimelineState = { document: SAMPLE_VIDEO_PROJECT, undo: [], redo: [] };

function docWithTimebase(timebase = TB_29_97): TimelineDocument {
  return { ...SAMPLE_VIDEO_PROJECT, settings: { canvas: { width: 1920, height: 1080 }, frameRate: 30, timebase } };
}

describe("Phase 1 rational timebase helpers", () => {
  it("matches the C++ conformance vectors exactly (frame_time_us_rational twin)", () => {
    const vectors: [number, { num: number; den: number }, number][] = [
      [0, TB_29_97, 0], [1, TB_29_97, 33367], [2, TB_29_97, 66734], [3, TB_29_97, 100100],
      [10, TB_29_97, 333667], [100, TB_29_97, 3336667], [1000, TB_29_97, 33366667],
      [30000, TB_29_97, 1001000000], [107892, TB_29_97, 3599996400], [1000000, TB_29_97, 33366666667],
      [0, TB_23_976, 0], [1, TB_23_976, 41709], [24, TB_23_976, 1001000],
      [1000, TB_23_976, 41708334], [86386, TB_23_976, 3603016084],
      [1, { num: 60000, den: 1001 }, 16684], [60, { num: 60000, den: 1001 }, 1001000],
      [1, { num: 30, den: 1 }, 33334], [90000, { num: 30, den: 1 }, 3000000000],
      [1, { num: 24, den: 1 }, 41667], [86400, { num: 24, den: 1 }, 3600000000],
    ];
    for (const [index, timebase, expected] of vectors) {
      expect(frameIndexToUs(index, timebase)).toBe(expected);
    }
  });

  it("has no float drift at long durations for 30000/1001", () => {
    // One hour of 29.97 is exactly frame 107892 at 3_599_996_400us; the frame
    // containing that time, and the next frame boundary, are exact.
    expect(usToFrameIndex(3_599_996_400, TB_29_97)).toBe(107892);
    expect(frameDurationUs(TB_29_97)).toBeCloseTo(33366.6667, 3);
    for (let index = 0; index <= 200000; index += 9973) {
      expect(usToFrameIndex(frameIndexToUs(index, TB_29_97), TB_29_97)).toBe(index);
      expect(snapToFrameUs(frameIndexToUs(index, TB_29_97), TB_29_97)).toBe(frameIndexToUs(index, TB_29_97));
    }
  });

  it("snaps to the nearest project frame boundary", () => {
    expect(snapToFrameUs(51_000, TB_29_97)).toBe(66734); // frame 2
    expect(snapToFrameUs(49_000, TB_29_97)).toBe(33367); // frame 1
    expect(getProjectTimebase(docWithTimebase())).toEqual(TB_29_97);
    expect(getProjectTimebase(SAMPLE_VIDEO_PROJECT)).toEqual({ num: 30, den: 1 });
  });
});

describe("Phase 1 reducer: timebase snapping and derived duration", () => {
  it("snaps clip moves to the 29.97 project timebase, not the legacy 30fps constant", () => {
    const state: TimelineState = { document: docWithTimebase(), undo: [], redo: [] };
    const moved = timelineReducer(state, { type: "CLIP_MOVED", clipId: "clip-broll", deltaUs: 1 });
    expect(moved.document.tracks[1].clips.find((clip) => clip.id === "clip-broll")?.startUs).toBe(7_207_200);
  });

  it("snaps split points to frame boundaries", () => {
    const state: TimelineState = { document: docWithTimebase(), undo: [], redo: [] };
    const split = timelineReducer(state, { type: "CLIP_SPLIT", clipId: "clip-intro", atUs: 2_000_001 });
    const clips = split.document.tracks[1].clips;
    expect(clips[0].durationUs).toBe(2_002_000);
    expect(clips[1].startUs).toBe(2_002_000);
  });

  it("extends the project when media is added beyond the initial duration", () => {
    const added = timelineReducer(initial, { type: "CLIP_ADDED", trackId: "track-video", clip: { id: "clip-late", kind: "video", name: "Late", startUs: 20_000_000, durationUs: 5_000_000, color: "#000", positionX: 0.5, positionY: 0.5, opacity: 1, keyframes: [] } });
    expect(added.document.durationUs).toBe(25_000_000);
  });

  it("recomputes duration from clip extents after removal, with a one-second floor", () => {
    const doc: TimelineDocument = {
      ...SAMPLE_VIDEO_PROJECT,
      durationUs: 10_000_000,
      tracks: [{ id: "track-video", name: "V1", kind: "video", clips: [
        { id: "a", kind: "video", name: "A", startUs: 0, durationUs: 4_000_000, color: "#000", positionX: 0.5, positionY: 0.5, opacity: 1, keyframes: [] },
        { id: "b", kind: "video", name: "B", startUs: 4_000_000, durationUs: 6_000_000, color: "#000", positionX: 0.5, positionY: 0.5, opacity: 1, keyframes: [] },
      ] }],
    };
    expect(recomputeDurationUs(doc)).toBe(10_000_000);
    const removed = timelineReducer({ document: doc, undo: [], redo: [] }, { type: "CLIP_REMOVED", clipId: "b" });
    expect(removed.document.durationUs).toBe(4_000_000);
    const emptied = timelineReducer(removed, { type: "CLIP_REMOVED", clipId: "a" });
    expect(emptied.document.durationUs).toBe(1_000_000);
  });
});

describe("Phase 1 track controls", () => {
  it("sets flags through the reducer and respects them in playback resolution", () => {
    const flagged = timelineReducer(initial, { type: "TRACK_FLAGS_SET", trackId: "track-audio", flags: { muted: true } });
    const audioTrack = flagged.document.tracks.find((track) => track.kind === "audio");
    expect(audioTrack?.muted).toBe(true);
    expect(getActiveClip(audioTrack, 1_000_000)).toBeDefined();
    expect(getActiveClip(audioTrack, 1_000_000, { respectTrackControls: true, allTracks: flagged.document.tracks })).toBeUndefined();

    const hidden = timelineReducer(initial, { type: "TRACK_FLAGS_SET", trackId: "track-video", flags: { hidden: true } });
    const videoTrack = hidden.document.tracks.find((track) => track.kind === "video");
    expect(getActiveClip(videoTrack, 1_000_000, { respectTrackControls: true, allTracks: hidden.document.tracks })).toBeUndefined();
  });

  it("solo isolates audio tracks", () => {
    const twoAudio: TimelineDocument = {
      ...SAMPLE_VIDEO_PROJECT,
      tracks: [
        { id: "a1", name: "A1", kind: "audio", clips: [{ id: "ac1", kind: "audio", name: "One", startUs: 0, durationUs: 5_000_000, color: "#000", positionX: 0.5, positionY: 0.5, opacity: 1, keyframes: [] }] },
        { id: "a2", name: "A2", kind: "audio", solo: true, clips: [{ id: "ac2", kind: "audio", name: "Two", startUs: 0, durationUs: 5_000_000, color: "#000", positionX: 0.5, positionY: 0.5, opacity: 1, keyframes: [] }] },
      ],
    };
    const [first, second] = twoAudio.tracks;
    expect(getActiveClip(first, 100, { respectTrackControls: true, allTracks: twoAudio.tracks })).toBeUndefined();
    expect(getActiveClip(second, 100, { respectTrackControls: true, allTracks: twoAudio.tracks })?.id).toBe("ac2");
  });

  it("locked tracks reject clip edits", () => {
    const locked = timelineReducer(initial, { type: "TRACK_FLAGS_SET", trackId: "track-video", flags: { locked: true } });
    const moved = timelineReducer(locked, { type: "CLIP_MOVED", clipId: "clip-intro", deltaUs: 1_000_000 });
    expect(moved).toBe(locked);
    const removed = timelineReducer(locked, { type: "CLIP_REMOVED", clipId: "clip-intro" });
    expect(removed).toBe(locked);
  });
});

describe("Phase 1 text undo coalescing", () => {
  it("collapses consecutive typing into a single undo entry", () => {
    let state = initial;
    state = timelineReducer(state, { type: "TEXT_UPDATED", clipId: "clip-title", text: "C" });
    state = timelineReducer(state, { type: "TEXT_UPDATED", clipId: "clip-title", text: "CR" });
    state = timelineReducer(state, { type: "TEXT_UPDATED", clipId: "clip-title", text: "CREATE" });
    expect(state.undo).toHaveLength(1);
    expect(state.document.tracks[0].clips[0].text).toBe("CREATE");
    const undone = timelineReducer(state, { type: "UNDO" });
    expect(undone.document.tracks[0].clips[0].text).toBe("CREATE BEYOND THE FRAME");
  });

  it("does not coalesce across a different edit", () => {
    let state = initial;
    state = timelineReducer(state, { type: "TEXT_UPDATED", clipId: "clip-title", text: "A" });
    state = timelineReducer(state, { type: "CLIP_MOVED", clipId: "clip-intro", deltaUs: 1_000_000 });
    state = timelineReducer(state, { type: "TEXT_UPDATED", clipId: "clip-title", text: "AB" });
    expect(state.undo).toHaveLength(3);
  });
});
