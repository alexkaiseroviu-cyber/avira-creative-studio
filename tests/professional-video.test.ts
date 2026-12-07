import { describe, expect, it } from "vitest";
import {
  cubicBezierEasing,
  evaluateKeyframes,
  timelineReducer,
  type TimelineClip,
  type TimelineDocument,
  type TimelineState,
} from "../features/timeline/model";
import { buildCompositionSpec, buildKeyframeRamp, compileTimeline, resolveGraphAt } from "../features/timeline/compiler";
import { createVideoProject } from "../features/timeline/project-factory";
import { getCompositionExportSupport } from "../features/media/export-support";
import { validateCompositionExportRequest } from "../features/media/native-engine";
import type { NativeMediaCapabilities } from "../features/media/native-engine";

function clip(partial: Partial<TimelineClip> & { id: string }): TimelineClip {
  return {
    kind: "video",
    name: partial.id,
    startUs: 0,
    durationUs: 4_000_000,
    color: "#000000",
    positionX: 0.5,
    positionY: 0.5,
    opacity: 1,
    keyframes: [],
    ...partial,
  };
}

function documentWith(clips: TimelineClip[], kind: TimelineClip["kind"] = "video"): TimelineDocument {
  const document = createVideoProject({ title: "Gate test", canvas: { width: 1080, height: 1920 }, frameRate: 30, durationSeconds: 8 });
  return {
    ...document,
    tracks: [{ id: `track-${kind}`, name: "T1", kind, clips }],
    durationUs: 8_000_000,
  };
}

const CAPS: NativeMediaCapabilities = { decoding: true, proxyGeneration: true, compositing: true, audioMixing: true, productionExport: true };

describe("keyframe easing and new parameters", () => {
  it("evaluates cubic Bézier easing with the standard ease curve", () => {
    // CSS "ease" curve (0.25, 0.1, 0.25, 1): midpoint is ≈ 0.8024.
    expect(cubicBezierEasing(0.5, [0.25, 0.1, 0.25, 1])).toBeCloseTo(0.8024, 3);
    expect(cubicBezierEasing(0, [0.25, 0.1, 0.25, 1])).toBe(0);
    expect(cubicBezierEasing(1, [0.25, 0.1, 0.25, 1])).toBe(1);
    // Linear control points reproduce identity.
    expect(cubicBezierEasing(0.3, [0, 0, 1, 1])).toBeCloseTo(0.3, 5);
  });

  it("holds values on hold segments and eases Bézier segments", () => {
    const held = clip({
      id: "held",
      keyframes: [
        { id: "a", parameter: "opacity", timeUs: 0, value: 0.2, interpolation: "hold" },
        { id: "b", parameter: "opacity", timeUs: 2_000_000, value: 0.9 },
      ],
    });
    expect(evaluateKeyframes(held, "opacity", 1_999_999)).toBe(0.2);
    expect(evaluateKeyframes(held, "opacity", 2_000_000)).toBe(0.9);

    const eased = clip({
      id: "eased",
      keyframes: [
        { id: "a", parameter: "scale", timeUs: 0, value: 1, interpolation: "bezier", controlPoints: [0.25, 0.1, 0.25, 1] },
        { id: "b", parameter: "scale", timeUs: 2_000_000, value: 2 },
      ],
    });
    // Half-way in time, the eased fraction is ≈0.8024 of the way 1 → 2.
    expect(evaluateKeyframes(eased, "scale", 1_000_000)).toBeCloseTo(1.8024, 3);
  });

  it("uses clip statics as the base for scale, rotation, and volume", () => {
    const c = clip({ id: "base", scale: 1.5, rotation: 45, volume: 0.4, kind: "audio" });
    expect(evaluateKeyframes(c, "scale", 0)).toBe(1.5);
    expect(evaluateKeyframes(c, "rotation", 0)).toBe(45);
    expect(evaluateKeyframes(c, "volume", 0)).toBe(0.4);
    const plain = clip({ id: "plain" });
    expect(evaluateKeyframes(plain, "scale", 0)).toBe(1);
    expect(evaluateKeyframes(plain, "volume", 0)).toBe(1);
  });

  it("sets properties, grade, and transitions through the reducer with bounds", () => {
    const document = documentWith([clip({ id: "c1" })]);
    let state: TimelineState = { document, undo: [], redo: [] };
    state = timelineReducer(state, { type: "CLIP_PROPERTIES_SET", clipId: "c1", scale: 99, volume: -1 });
    const updated = state.document.tracks[0].clips[0];
    expect(updated.scale).toBe(8);
    expect(updated.volume).toBe(0);
    state = timelineReducer(state, { type: "CLIP_GRADE_SET", clipId: "c1", grade: { saturation: -140 } });
    expect(state.document.tracks[0].clips[0].colorGrade?.saturation).toBe(-100);
    state = timelineReducer(state, { type: "CLIP_TRANSITION_SET", clipId: "c1", edge: "in", transition: { type: "crossDissolve", durationUs: 99_000_000 } });
    // Transition clamps to the clip duration (4s).
    expect(state.document.tracks[0].clips[0].transitionIn?.durationUs).toBe(4_000_000);
    state = timelineReducer(state, { type: "CLIP_TRANSITION_SET", clipId: "c1", edge: "in", transition: null });
    expect(state.document.tracks[0].clips[0].transitionIn).toBeUndefined();
  });
});

describe("compiler: features, ramps, and resolution", () => {
  it("flags transitions, colour grade, and automation as required features", () => {
    const document = documentWith([
      clip({ id: "a", transitionIn: { type: "crossDissolve", durationUs: 500_000 }, colorGrade: { exposure: 10, contrast: 0, saturation: 0, temperature: 0 } }),
      clip({ id: "b", kind: "audio", startUs: 0, keyframes: [{ id: "v", parameter: "volume", timeUs: 0, value: 0.5 }] }),
    ]);
    const graph = compileTimeline(document);
    expect(graph.requiredFeatures).toContain("transitions");
    expect(graph.requiredFeatures).toContain("colorGrade");
    expect(graph.requiredFeatures).toContain("audioAutomation");
  });

  it("ramps opacity during a cross-dissolve-in when resolving", () => {
    const document = documentWith([clip({ id: "a", startUs: 1_000_000, transitionIn: { type: "crossDissolve", durationUs: 1_000_000 } })]);
    const graph = compileTimeline(document);
    const mid = resolveGraphAt(graph, 1_500_000);
    expect(mid.videoStack[0]?.opacity).toBeCloseTo(0.5);
    const after = resolveGraphAt(graph, 2_500_000);
    expect(after.videoStack[0]?.opacity).toBe(1);
  });

  it("builds keyframe ramps in timeline time with hold steps", () => {
    const graphClip = compileTimeline(documentWith([clip({
      id: "a",
      startUs: 2_000_000,
      keyframes: [
        { id: "a", parameter: "opacity", timeUs: 0, value: 0, interpolation: "hold" },
        { id: "b", parameter: "opacity", timeUs: 2_000_000, value: 1 },
      ],
    })])).tracks[0].clips[0];
    const ramp = buildKeyframeRamp(graphClip, "opacity");
    expect(ramp[0]).toEqual({ timeUs: 2_000_000, value: 0 });
    // Hold produces a step point one microsecond before the next keyframe.
    expect(ramp.some((point) => point.timeUs === 3_999_999 && point.value === 0)).toBe(true);
    expect(ramp[ramp.length - 1]).toEqual({ timeUs: 6_000_000, value: 1 });
  });

  it("carries grade, transform, and ramps into the composition spec", () => {
    const document = documentWith([clip({ id: "a", scale: 2, rotation: 15, colorGrade: { exposure: 5, contrast: 5, saturation: 5, temperature: 5 } })]);
    const spec = buildCompositionSpec(compileTimeline(document), document, "export");
    expect(spec.videoClips[0].scale).toBe(2);
    expect(spec.videoClips[0].rotation).toBe(15);
    expect(spec.videoClips[0].colorGrade.exposure).toBe(5);
    expect(spec.videoClips[0].opacityRamp).toEqual([]);
  });
});

describe("composition export support matrix", () => {
  it("supports multi-clip with audio on both platforms", () => {
    const document = documentWith([clip({ id: "a", sourceUri: "file://a.mp4" }), clip({ id: "b", sourceUri: "file://b.mp4", startUs: 4_000_000 })]);
    const graph = compileTimeline(document);
    expect(getCompositionExportSupport(graph, CAPS, "ios").supported).toBe(true);
    expect(getCompositionExportSupport(graph, CAPS, "android").supported).toBe(true);
  });

  it("blocks text on both platforms instead of dropping it", () => {
    const document = documentWith([clip({ id: "t", kind: "text", text: "Title" })], "text");
    const graph = compileTimeline(document);
    expect(getCompositionExportSupport(graph, CAPS, "ios").supported).toBe(false);
    expect(getCompositionExportSupport(graph, CAPS, "android").blockReasons.join(" ")).toMatch(/Text/);
  });

  it("supports transitions on iOS but blocks them on Android, and blocks grades on both", () => {
    const document = documentWith([
      clip({ id: "a", sourceUri: "file://a.mp4" }),
      clip({ id: "b", sourceUri: "file://b.mp4", startUs: 4_000_000, transitionIn: { type: "crossDissolve", durationUs: 500_000 } }),
    ]);
    const graph = compileTimeline(document);
    expect(getCompositionExportSupport(graph, CAPS, "ios").supported).toBe(true);
    const android = getCompositionExportSupport(graph, CAPS, "android");
    expect(android.supported).toBe(false);
    expect(android.blockReasons.join(" ")).toMatch(/Transitions/);

    const graded = documentWith([clip({ id: "a", sourceUri: "file://a.mp4", colorGrade: { exposure: 20, contrast: 0, saturation: 0, temperature: 0 } })]);
    const gradedGraph = compileTimeline(graded);
    // Grades are carried by the model/preview but not rendered by either
    // video exporter yet — blocked, never silently dropped.
    expect(getCompositionExportSupport(gradedGraph, CAPS, "ios").supported).toBe(false);
    expect(getCompositionExportSupport(gradedGraph, CAPS, "ios").blockReasons.join(" ")).toMatch(/grade/);
    expect(getCompositionExportSupport(gradedGraph, CAPS, "android").supported).toBe(false);
  });

  it("blocks animated transform keyframes on iOS with a precise reason", () => {
    const document = documentWith([clip({ id: "a", sourceUri: "file://a.mp4", keyframes: [{ id: "k", parameter: "positionX", timeUs: 0, value: 0.4 }] })]);
    const support = getCompositionExportSupport(compileTimeline(document), CAPS, "ios");
    expect(support.supported).toBe(false);
    expect(support.blockReasons[0]).toMatch(/transform keyframes/);
  });

  it("blocks non-unity audio gain on Android", () => {
    const document = documentWith([clip({ id: "a", kind: "audio", sourceUri: "file://a.m4a", volume: 0.5 })], "audio");
    const support = getCompositionExportSupport(compileTimeline(document), CAPS, "android");
    expect(support.supported).toBe(false);
    expect(support.blockReasons.join(" ")).toMatch(/volume/);
  });

  it("validates composition export requests", () => {
    const document = documentWith([clip({ id: "a", sourceUri: "file://a.mp4" })]);
    const spec = buildCompositionSpec(compileTimeline(document), document, "export");
    expect(() => validateCompositionExportRequest({ projectId: "p", spec, outputUri: "local://avira/export/p.mp4", width: 1080, height: 1920, frameRate: 30, format: "mp4", quality: "high", includeAudio: true })).not.toThrow();
    const noUri = { ...spec, videoClips: spec.videoClips.map((c) => ({ ...c, uri: undefined })) };
    expect(() => validateCompositionExportRequest({ projectId: "p", spec: noUri, outputUri: "local://avira/export/p.mp4", width: 1080, height: 1920, frameRate: 30, format: "mp4", quality: "high", includeAudio: true })).toThrow(/no source media/);
  });
});
