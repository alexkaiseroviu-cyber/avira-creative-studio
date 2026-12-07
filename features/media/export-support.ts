import type { RenderGraph } from "../timeline/compiler";
import type { NativeMediaCapabilities } from "./native-engine";

/**
 * Composition export support matrix.
 *
 * Phase 0's gate was binary: the native exporter renders exactly one
 * clip, everything else is blocked. Composition export generalises that
 * into a per-feature verdict driven by the compiled RenderGraph's
 * requiredFeatures and by what each platform's native composition
 * exporter actually implements:
 *
 * - iOS (AVAssetExportSession + AVMutableComposition/VideoComposition):
 *   multi-clip, layered tracks, static transforms, opacity and volume
 *   keyframe ramps, and cross-dissolve transitions.
 * - Android (Media3 Transformer Composition): sequential clips on one
 *   video track plus mixed audio tracks at unity gain. Layered video,
 *   transitions, colour grades, non-unity gain, and keyframes are not
 *   implemented by that path and stay blocked — never silently dropped.
 * - Clip colour grades are blocked on BOTH platforms for now: the model,
 *   compiler, and preview evaluation carry them, but neither video
 *   composition exporter renders them yet (the still-photo pipeline
 *   does). Blocking beats exporting a file that quietly lost its grade.
 * - Text is blocked on both platforms: neither composition exporter
 *   renders text overlays yet, and dropping titles silently is exactly
 *   what the gate exists to prevent.
 *
 * The legacy single-clip path keeps its own gate
 * (canUseNativeSingleVideoExport); this matrix governs the composition
 * path only.
 */

export type ExportPlatform = "ios" | "android" | "web";

export type FeatureVerdict = {
  feature: string;
  supported: boolean;
  reason?: string;
};

export type CompositionExportSupport = {
  /** True when every required feature is supported on this platform. */
  supported: boolean;
  verdicts: FeatureVerdict[];
  /** Human-readable reasons for every blocked feature. */
  blockReasons: string[];
};

const IOS_SUPPORTED = new Set([
  "singleClip",
  "multipleClips",
  "layers",
  "compositing",
  "audio",
  "keyframes",
  "opacityKeyframes",
  "audioAutomation",
  "transitions",
]);

const ANDROID_SUPPORTED = new Set(["singleClip", "multipleClips", "audio"]);

const FEATURE_REASONS: Record<string, Partial<Record<ExportPlatform, string>>> = {
  text: {
    ios: "Text rendering in composition export is not implemented yet; the timeline's text would be dropped.",
    android: "Text rendering in composition export is not implemented yet; the timeline's text would be dropped.",
  },
  layers: { android: "Layered video tracks are not implemented by the Android composition exporter." },
  compositing: { android: "Overlapping video tracks are not implemented by the Android composition exporter." },
  transitions: { android: "Transitions are not implemented by the Android composition exporter." },
  colorGrade: {
    ios: "Clip colour grades are honoured in preview evaluation but not rendered by the iOS composition exporter yet; graded timelines are blocked rather than exported without their grade.",
    android: "Clip colour grades are not implemented by the Android composition exporter.",
  },
  keyframes: { android: "Keyframed values are not implemented by the Android composition exporter." },
  opacityKeyframes: { android: "Opacity keyframes are not implemented by the Android composition exporter." },
  audioAutomation: { android: "Volume automation is not implemented by the Android composition exporter." },
  transformKeyframes: {
    ios: "Animated transform keyframes (position/scale/rotation) are not implemented by the iOS composition exporter; static transforms are.",
    android: "Animated transform keyframes are not implemented by the Android composition exporter.",
  },
  bezierEasing: {
    ios: "Bézier-eased keyframes are approximated as linear ramps by the iOS composition exporter, so they are blocked rather than mis-rendered.",
    android: "Bézier-eased keyframes are not implemented by the Android composition exporter.",
  },
};

export function getCompositionExportSupport(
  graph: RenderGraph,
  capabilities: NativeMediaCapabilities,
  platform: ExportPlatform,
): CompositionExportSupport {
  if (platform === "web") {
    return {
      supported: false,
      verdicts: [],
      blockReasons: ["Production export requires the native iOS or Android AVIRA media module."],
    };
  }
  if (!capabilities.productionExport) {
    return {
      supported: false,
      verdicts: [],
      blockReasons: ["Native production export is unavailable in this build. Install a development build that includes AVIRAMediaCore."],
    };
  }
  const supportedSet = platform === "ios" ? IOS_SUPPORTED : ANDROID_SUPPORTED;
  const verdicts: FeatureVerdict[] = graph.requiredFeatures.map((feature) => {
    if (supportedSet.has(feature)) return { feature, supported: true };
    const reason = FEATURE_REASONS[feature]?.[platform] ?? `The ${platform} composition exporter does not implement "${feature}" yet.`;
    return { feature, supported: false, reason };
  });
  // Non-unity static gain is audio work Android's composition path cannot
  // do (its sequences mix at unity), even though no keyframes exist.
  if (platform === "android") {
    const nonUnity = graph.tracks.some((track) => track.clips.some((clip) => clip.kind === "audio" && clip.gain !== 1));
    if (nonUnity) {
      verdicts.push({ feature: "staticGain", supported: false, reason: "Per-clip volume is not implemented by the Android composition exporter." });
    }
  }
  // Static per-clip transforms (position/scale/rotation) are rendered by
  // the iOS layer instructions; the Android path only fit-scales.
  if (platform === "android") {
    const transformed = graph.tracks.some((track) => track.clips.some((clip) => clip.kind === "video" && (clip.scale !== 1 || clip.rotation !== 0 || clip.positionX !== 0.5 || clip.positionY !== 0.5)));
    if (transformed) {
      verdicts.push({ feature: "clipTransform", supported: false, reason: "Per-clip position, scale, and rotation are not implemented by the Android composition exporter." });
    }
  }
  const blockReasons = verdicts.filter((verdict) => !verdict.supported).map((verdict) => verdict.reason!).filter(Boolean);
  return { supported: blockReasons.length === 0, verdicts, blockReasons };
}

/** First block reason, for parity with the legacy gate's call sites. */
export function getCompositionExportBlockReason(
  graph: RenderGraph,
  capabilities: NativeMediaCapabilities,
  platform: ExportPlatform,
): string | null {
  const support = getCompositionExportSupport(graph, capabilities, platform);
  return support.supported ? null : support.blockReasons[0] ?? "Composition export is not supported for this timeline.";
}
