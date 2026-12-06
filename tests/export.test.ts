import { describe, expect, it } from "vitest";
import { buildExportRequest, createExportSettings, exportReducer, getExportLabel } from "../features/media/export";
import { canUseNativeSingleVideoExport, getNativeExportBlockReason, normalizeNativeMediaError, validateExportRequest } from "../features/media/native-engine";
import { SAMPLE_VIDEO_PROJECT } from "../features/timeline/sample";

describe("A.V.I.R.A. production export settings", () => {
  it("creates social and master presets with explicit delivery settings", () => {
    const social = createExportSettings("social1080");
    const master = createExportSettings("master4k");
    expect(getExportLabel(social)).toBe("1080×1920 · up to 30fps · MP4");
    expect(master).toMatchObject({ width: 2160, height: 3840, frameRate: 60, format: "mov", quality: "maximum" });
  });

  it("changes presets and allows audio to be disabled independently", () => {
    let settings = createExportSettings("draft");
    settings = exportReducer(settings, { type: "PRESET_SET", preset: "master4k" });
    settings = exportReducer(settings, { type: "AUDIO_TOGGLED" });
    expect(settings.preset).toBe("master4k");
    expect(settings.includeAudio).toBe(false);
  });

  it("builds an isolated immutable native export snapshot", () => {
    const settings = createExportSettings("social1080");
    const sourceProject = { ...SAMPLE_VIDEO_PROJECT, tracks: SAMPLE_VIDEO_PROJECT.tracks.map((track) => track.id === "track-video" ? { ...track, clips: track.clips.map((clip, index) => index === 0 ? { ...clip, sourceUri: "file://media/intro.mp4" } : clip) } : track) };
    const request = buildExportRequest(sourceProject, settings, "file://exports/demo.mp4");
    expect(request).toMatchObject({ projectId: SAMPLE_VIDEO_PROJECT.id, sourceUri: "file://media/intro.mp4", sourceStartUs: 0, sourceEndUs: 7_200_000, durationUs: SAMPLE_VIDEO_PROJECT.durationUs, outputUri: "file://exports/demo.mp4", width: 1080, height: 1920, format: "mp4", includeAudio: true });
    expect(request.timeline).not.toBe(SAMPLE_VIDEO_PROJECT);
    expect(request.timeline.tracks).not.toBe(SAMPLE_VIDEO_PROJECT.tracks);
    expect(request.timeline.tracks[1].clips[0].id).toBe("clip-intro");
    expect(Object.isFrozen(request)).toBe(true);
  });

  it("rejects invalid native export ranges before platform work", () => {
    const request = buildExportRequest(SAMPLE_VIDEO_PROJECT, createExportSettings("draft"), "file://exports/demo.mp4");
    expect(() => validateExportRequest({ ...request, sourceEndUs: 1, sourceStartUs: 2 })).toThrow("sourceEndUs must be greater");
    expect(() => validateExportRequest({ ...request, width: 0 })).toThrow("width and height must be finite positive numbers");
  });

  it("rejects non-finite native export values before platform work", () => {
    const request = buildExportRequest(SAMPLE_VIDEO_PROJECT, createExportSettings("draft"), "file://exports/demo.mp4");
    expect(() => validateExportRequest({ ...request, width: Number.NaN })).toThrow("finite positive");
    expect(() => validateExportRequest({ ...request, height: Number.POSITIVE_INFINITY })).toThrow("finite positive");
    expect(() => validateExportRequest({ ...request, frameRate: Number.NaN })).toThrow("finite positive");
    expect(() => validateExportRequest({ ...request, sourceStartUs: Number.NaN })).toThrow("finite and non-negative");
    expect(() => validateExportRequest({ ...request, sourceStartUs: 0, sourceEndUs: Number.POSITIVE_INFINITY })).toThrow("sourceEndUs must be finite");
  });

  it("normalizes platform bridge errors into the A.V.I.R.A. envelope", () => {
    expect(normalizeNativeMediaError({ code: "export_failed", message: "Encoder rejected output", nativeCode: 121 }, "export_failed")).toMatchObject({ domain: "AVIRAMediaCore", code: "export_failed", message: "Encoder rejected output", details: { nativeCode: 121 } });
    expect(normalizeNativeMediaError(new Error("Transformer stopped"), "export_failed", true)).toMatchObject({ domain: "AVIRAMediaCore", code: "cancelled", recoverable: true });
  });

  it("blocks simulated exports and reports platform-specific native export limits", () => {
    const capabilities = { decoding: true, proxyGeneration: true, compositing: false, audioMixing: false, productionExport: true };
    const request = buildExportRequest(SAMPLE_VIDEO_PROJECT, createExportSettings("draft"), "file://exports/demo.mp4");
    expect(getNativeExportBlockReason({ ...capabilities, productionExport: false }, request, "ios")).toContain("AVIRAMediaCore");
    expect(getNativeExportBlockReason(capabilities, request, "web")).toContain("native iOS or Android");
    expect(getNativeExportBlockReason(capabilities, { ...request, format: "mov" }, "android")).toContain("MOV export is not supported");
  });

  it("keeps layered timelines on the TypeScript export fallback", () => {
    const request = buildExportRequest(SAMPLE_VIDEO_PROJECT, createExportSettings("draft"), "file://exports/demo.mp4");
    expect(canUseNativeSingleVideoExport(request)).toBe(false);
    const singleVideo = {
      ...request,
      sourceUri: "file://source.mp4",
      timeline: {
        ...request.timeline,
        tracks: [{ ...request.timeline.tracks.find((track) => track.kind === "video")!, clips: [{ ...request.timeline.tracks.find((track) => track.kind === "video")!.clips[0], sourceUri: "file://source.mp4" }] }],
      },
    };
    expect(canUseNativeSingleVideoExport(singleVideo)).toBe(true);
    const silentVideo = { ...singleVideo, includeAudio: false };
    expect(canUseNativeSingleVideoExport(silentVideo)).toBe(true);
    expect(getNativeExportBlockReason({
      decoding: true, proxyGeneration: true, compositing: false, audioMixing: false, productionExport: true,
    }, silentVideo, "ios")).toBeNull();
    expect(getNativeExportBlockReason({
      decoding: true, proxyGeneration: true, compositing: false, audioMixing: false, productionExport: true,
    }, silentVideo, "android")).toBeNull();
  });

  it("rejects a native export when any extra clip would be omitted", () => {
    const request = buildExportRequest(SAMPLE_VIDEO_PROJECT, createExportSettings("draft"), "file://exports/demo.mp4");
    const videoTrack = request.timeline.tracks.find((track) => track.kind === "video")!;
    const primaryClip = { ...videoTrack.clips[0], sourceUri: "file://source.mp4" };
    const extraClip = { ...videoTrack.clips[1], sourceUri: undefined };
    const incompleteTimeline = {
      ...request,
      sourceUri: "file://source.mp4",
      timeline: {
        ...request.timeline,
        tracks: [{ ...videoTrack, clips: [primaryClip, extraClip] }],
      },
    };
    expect(canUseNativeSingleVideoExport(incompleteTimeline)).toBe(false);
    expect(getNativeExportBlockReason({
      decoding: true, proxyGeneration: true, compositing: false, audioMixing: false, productionExport: true,
    }, incompleteTimeline, "ios")).toContain("one source-backed video clip");
  });

  it("rejects still-image assets routed through the video track", () => {
    const request = buildExportRequest(SAMPLE_VIDEO_PROJECT, createExportSettings("draft"), "file://exports/photo.mp4");
    const videoTrack = request.timeline.tracks.find((track) => track.kind === "video")!;
    const photoAsVideo = {
      ...request,
      sourceUri: "file://source-photo.jpg",
      timeline: {
        ...request.timeline,
        tracks: [{ ...videoTrack, clips: [{ ...videoTrack.clips[0], sourceUri: "file://source-photo.jpg", sourceKind: "photo" as const }] }],
      },
    };
    expect(canUseNativeSingleVideoExport(photoAsVideo)).toBe(false);
  });

  it("rejects text clips placed on a video track instead of silently omitting them", () => {
    const request = buildExportRequest(SAMPLE_VIDEO_PROJECT, createExportSettings("draft"), "file://exports/demo.mp4");
    const videoTrack = request.timeline.tracks.find((track) => track.kind === "video")!;
    const mixedTrack = {
      ...request,
      sourceUri: "file://source.mp4",
      timeline: {
        ...request.timeline,
        tracks: [{
          ...videoTrack,
          clips: [{ ...videoTrack.clips[0], sourceUri: "file://source.mp4" }, {
            ...videoTrack.clips[1], id: "text-on-video-track", kind: "text" as const, sourceUri: undefined,
          }],
        }],
      },
    };
    expect(canUseNativeSingleVideoExport(mixedTrack)).toBe(false);
  });
});
