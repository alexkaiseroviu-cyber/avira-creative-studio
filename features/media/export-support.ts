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
 * - Clip colour grades are blocked on iOS for now: the model, compiler,
 *   and preview evaluation carry them, but the video composition
 *   exporter does not render them yet (the still-photo pipeline does).
 *   Blocking beats exporting a file that quietly lost its grade.
 * - Text is blocked on iOS: the composition exporter does not render
 *   text overlays yet, and dropping titles silently is exactly what the
 *   gate exists to prevent.
 *
 * The legacy single-clip path keeps its own gate
 * (canUseNativeSingleVideoExport); this matrix governs the composition
 * path only.
 */

export type ExportPlatform = "ios" | "web";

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

const FEATURE_REASONS: Record<string, Partial<Record<ExportPlatform, string>>> = {
  text: {
    ios: "Text rendering in composition export is not implemented yet; the timeline's text would be dropped.",
  },
  colorGrade: {
    ios: "Clip colour grades are honoured in preview evaluation but not rendered by the iOS composition exporter yet; graded timelines are blocked rather than exported without their grade.",
  },
  transformKeyframes: {
    ios: "Animated transform keyframes (position/scale/rotation) are not implemented by the iOS composition exporter; static transforms are.",
  },
  bezierEasing: {
    ios: "Bézier-eased keyframes are approximated as linear ramps by the iOS composition exporter, so they are blocked rather than mis-rendered.",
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
      blockReasons: ["Production export requires the native iOS AVIRA media module."],
    };
  }
  if (!capabilities.productionExport) {
    return {
      supported: false,
      verdicts: [],
      blockReasons: ["Native production export is unavailable in this build. Install a development build that includes AVIRAMediaCore."],
    };
  }
  const supportedSet = IOS_SUPPORTED;
  const verdicts: FeatureVerdict[] = graph.requiredFeatures.map((feature) => {
    if (supportedSet.has(feature)) return { feature, supported: true };
    const reason = FEATURE_REASONS[feature]?.[platform] ?? `The ${platform} composition exporter does not implement "${feature}" yet.`;
    return { feature, supported: false, reason };
  });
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
