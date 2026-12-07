import type { TimelineDocument } from "../timeline/model";
import type { MediaProbe } from "./probe";
import type { CompositionSpec } from "../timeline/compiler";

export type NativeMediaCapabilities = {
  decoding: boolean;
  proxyGeneration: boolean;
  compositing: boolean;
  audioMixing: boolean;
  productionExport: boolean;
};

export type PreviewRequest = {
  projectId: string;
  sourceUri?: string;
  timeUs: number;
  width: number;
  height: number;
  quality: "draft" | "preview" | "final";
};

export type ProxyRequest = {
  assetId: string;
  inputUri: string;
  outputUri: string;
  kind: "photo" | "video" | "audio";
  width?: number;
  height?: number;
  maxWidth?: number;
  maxHeight?: number;
  audioBitrateKbps?: number;
  quality: "draft" | "preview";
};

export type NativeMediaJobOptions = {
  signal?: AbortSignal;
  onProgress?: (progress: number) => void;
};

/**
 * Runtime-only controls are deliberately kept out of the durable ProxyRequest.
 * Native adapters use the identifier to route progress and cancellation for
 * one in-flight operation.
 */
export type NativeProxyOperation = ProxyRequest & { operationId: string };
export type NativeExportOperation = ExportRequest & { operationId: string };

export type NativeMediaErrorCode = "cancelled" | "unavailable" | "proxy_failed" | "preview_failed" | "export_failed" | "storage" | "unknown";

export type NativeMediaErrorEnvelope = {
  domain: "AVIRAMediaCore";
  code: NativeMediaErrorCode;
  message: string;
  recoverable: boolean;
  details?: Record<string, string | number | boolean>;
};

export function normalizeNativeMediaError(error: unknown, fallbackCode: NativeMediaErrorCode, cancelled = false): NativeMediaErrorEnvelope {
  if (isNativeMediaErrorEnvelope(error)) return error;
  const candidate = error && typeof error === "object" ? error as Record<string, unknown> : undefined;
  const rawCode = typeof candidate?.code === "string" ? candidate.code : typeof candidate?.aviraCode === "string" ? candidate.aviraCode : undefined;
  const code = cancelled || rawCode === "cancelled" ? "cancelled" : rawCode === "unavailable" || rawCode === "proxy_failed" || rawCode === "preview_failed" || rawCode === "export_failed" || rawCode === "storage" || rawCode === "unknown" ? rawCode : fallbackCode;
  const message = typeof candidate?.message === "string" ? candidate.message : error instanceof Error ? error.message : "Native media operation failed";
  const recoverable = typeof candidate?.recoverable === "boolean" ? candidate.recoverable : true;
  const details: Record<string, string | number | boolean> = {};
  if (typeof candidate?.nativeCode === "number") details.nativeCode = candidate.nativeCode;
  if (typeof candidate?.code === "number") details.bridgeCode = candidate.code;
  return { domain: "AVIRAMediaCore", code, message, recoverable, ...(Object.keys(details).length ? { details } : {}) };
}

function isNativeMediaErrorEnvelope(error: unknown): error is NativeMediaErrorEnvelope {
  if (!error || typeof error !== "object") return false;
  const candidate = error as Record<string, unknown>;
  return candidate.domain === "AVIRAMediaCore" && typeof candidate.code === "string" && typeof candidate.message === "string" && typeof candidate.recoverable === "boolean";
}

export function validateProxyRequest(request: ProxyRequest): ProxyRequest {
  if (!request.assetId.trim()) throw new Error("Invalid proxy request: assetId is required");
  if (!request.inputUri.trim()) throw new Error("Invalid proxy request: inputUri is required");
  if (!request.outputUri.trim() || request.outputUri === request.inputUri) throw new Error("Invalid proxy request: outputUri must differ from inputUri");
  if (request.width !== undefined && request.width <= 0) throw new Error("Invalid proxy request: width must be positive");
  if (request.height !== undefined && request.height <= 0) throw new Error("Invalid proxy request: height must be positive");
  if (request.maxWidth !== undefined && request.maxWidth <= 0) throw new Error("Invalid proxy request: maxWidth must be positive");
  if (request.maxHeight !== undefined && request.maxHeight <= 0) throw new Error("Invalid proxy request: maxHeight must be positive");
  if (request.audioBitrateKbps !== undefined && request.audioBitrateKbps <= 0) throw new Error("Invalid proxy request: audioBitrateKbps must be positive");
  return Object.freeze({ ...request });
}

export function validateExportRequest(request: ExportRequest): ExportRequest {
  if (!request.projectId.trim()) throw new Error("Invalid export request: projectId is required");
  if (!request.outputUri.trim()) throw new Error("Invalid export request: outputUri is required");
  if (request.sourceUri !== undefined && !request.sourceUri.trim()) throw new Error("Invalid export request: sourceUri cannot be empty");
  if (request.sourceUri !== undefined && request.sourceUri === request.outputUri) throw new Error("Invalid export request: outputUri must differ from sourceUri");
  if (!Number.isFinite(request.width) || request.width <= 0 || !Number.isFinite(request.height) || request.height <= 0) throw new Error("Invalid export request: width and height must be finite positive numbers");
  if (!Number.isFinite(request.frameRate) || request.frameRate <= 0) throw new Error("Invalid export request: frameRate must be a finite positive number");
  if (request.durationUs !== undefined && (!Number.isFinite(request.durationUs) || request.durationUs <= 0)) throw new Error("Invalid export request: durationUs must be a finite positive number");
  if (request.sourceStartUs !== undefined && (!Number.isFinite(request.sourceStartUs) || request.sourceStartUs < 0)) throw new Error("Invalid export request: sourceStartUs must be finite and non-negative");
  if (request.sourceEndUs !== undefined && request.sourceStartUs === undefined) throw new Error("Invalid export request: sourceStartUs is required when sourceEndUs is provided");
  if (request.sourceEndUs !== undefined && !Number.isFinite(request.sourceEndUs)) throw new Error("Invalid export request: sourceEndUs must be finite");
  if (request.sourceStartUs !== undefined && request.sourceEndUs !== undefined && request.sourceEndUs <= request.sourceStartUs) throw new Error("Invalid export request: sourceEndUs must be greater than sourceStartUs");
  return Object.freeze({ ...request });
}

export function proxyProfileForKind(kind: ProxyRequest["kind"]): Pick<ProxyRequest, "maxWidth" | "maxHeight" | "audioBitrateKbps"> {
  if (kind === "audio") return { audioBitrateKbps: 160 };
  if (kind === "photo") return { maxWidth: 2048, maxHeight: 2048 };
  return { maxWidth: 1280, maxHeight: 720 };
}

export function canUseNativeSingleVideoExport(request: ExportRequest): boolean {
  const allClips = request.timeline.tracks.flatMap((track) => track.clips);
  const videoTracks = request.timeline.tracks.filter((track) => track.kind === "video");
  const [onlyClip] = allClips;
  // The current native adapters export one source-backed video only. Requiring
  // exactly one clip prevents extra, unrendered clips from being silently lost.
  return (
    videoTracks.length === 1 &&
    videoTracks[0].clips.length === 1 &&
    videoTracks[0].clips[0].id === onlyClip?.id &&
    allClips.length === 1 &&
    onlyClip?.kind === "video" &&
    (onlyClip.sourceKind === undefined || onlyClip.sourceKind === "video") &&
    Boolean(onlyClip.sourceUri) &&
    onlyClip.sourceUri === request.sourceUri
  );
}

export type NativeExportPlatform = "ios" | "android" | "web";

export function getNativeExportBlockReason(
  capabilities: NativeMediaCapabilities,
  request: ExportRequest,
  platform: NativeExportPlatform,
): string | null {
  if (platform === "web") return "Production export requires the native iOS or Android AVIRA media module.";
  if (!capabilities.productionExport) return "Native production export is unavailable in this build. Install a development build that includes AVIRAMediaCore.";
  if (platform === "android" && request.format === "mov") {
    return "MOV export is not supported by the current Android encoder. Choose an MP4 delivery profile.";
  }
  if (!canUseNativeSingleVideoExport(request)) {
    return "This timeline is not yet supported by the native exporter. Current support requires one source-backed video clip and no additional layers. Audio can be included or exported silent.";
  }
  return null;
}

export type ExportRequest = {
  projectId: string;
  sourceUri?: string;
  sourceStartUs?: number;
  sourceEndUs?: number;
  durationUs?: number;
  outputUri: string;
  width: number;
  height: number;
  frameRate: number;
  format?: "mp4" | "mov";
  quality?: "balanced" | "high" | "maximum";
  includeAudio?: boolean;
  timeline: Readonly<TimelineDocument>;
};

export type WaveformPeaksResult =
  | { supported: true; sampleRate: number; buckets: { min: number; max: number }[] }
  | { supported: false; reason: string };

export type CompositionBuildResult = {
  supported: boolean;
  durationUs: number;
  videoTrackCount: number;
  audioTrackCount: number;
  reason?: string;
};

/**
 * Composition export: render a compiled CompositionSpec (mode: "export",
 * original media only) through the platform composition exporter. The
 * feature-support matrix in export-support.ts decides whether a given
 * timeline may use this path; the legacy exportProject path remains for
 * the single-clip case it already serves.
 */
export type CompositionExportRequest = {
  projectId: string;
  spec: CompositionSpec;
  outputUri: string;
  width: number;
  height: number;
  frameRate: number;
  format: "mp4" | "mov";
  quality: "balanced" | "high" | "maximum";
  includeAudio: boolean;
};

export type NativeCompositionExportOperation = CompositionExportRequest & { operationId: string };

export function validateCompositionExportRequest(request: CompositionExportRequest): CompositionExportRequest {
  if (!request.projectId.trim()) throw new Error("Invalid composition export request: projectId is required");
  if (!request.outputUri.trim()) throw new Error("Invalid composition export request: outputUri is required");
  if (!Number.isFinite(request.width) || request.width <= 0 || !Number.isFinite(request.height) || request.height <= 0) {
    throw new Error("Invalid composition export request: width and height must be finite positive numbers");
  }
  if (!Number.isFinite(request.frameRate) || request.frameRate <= 0) throw new Error("Invalid composition export request: frameRate must be a finite positive number");
  const clips = [...request.spec.videoClips, ...request.spec.audioClips];
  if (clips.length === 0) throw new Error("Invalid composition export request: the timeline has no media clips to export");
  const missing = clips.find((clip) => !clip.uri);
  if (missing) throw new Error(`Invalid composition export request: clip ${missing.clipId} has no source media`);
  return Object.freeze({ ...request });
}

export type NativeMediaEngine = {
  capabilities: NativeMediaCapabilities;
  renderPreview: (request: PreviewRequest) => Promise<{ frameUri: string; timeUs: number }>;
  prepareProxy: (request: ProxyRequest, options?: NativeMediaJobOptions) => Promise<{ proxyUri: string }>;
  exportProject: (request: ExportRequest, options?: NativeMediaJobOptions) => Promise<{ outputUri: string; durationUs: number }>;
  /** Phase 1: native media probe (fields the platform cannot determine are null). */
  probeMedia: (uri: string) => Promise<MediaProbe>;
  /** Phase 1: native waveform peak extraction; unsupported platforms return a typed result. */
  extractWaveformPeaks: (uri: string, bucketCount: number) => Promise<WaveformPeaksResult>;
  /**
   * Phase 1: build (and thereby validate) a native composition from the
   * compiled spec. This does NOT drive a player yet — composition *playback*
   * remains unavailable until a native player view ships, and the
   * `compositing` capability flag stays false until it does.
   */
  buildComposition: (spec: CompositionSpec) => Promise<CompositionBuildResult>;
  /** Composition export through the platform composition exporter (see export-support.ts for the gate). */
  exportComposition: (request: CompositionExportRequest, options?: NativeMediaJobOptions) => Promise<{ outputUri: string; durationUs: number }>;
};

/**
 * Phase 1 missing-media gate extension: an export is blocked only when a
 * clip in the timeline actually references a missing asset — a missing
 * asset sitting unused in the library does not block exports.
 */
export function getMissingMediaExportBlockReason(document: TimelineDocument, missingAssetIds: ReadonlySet<string>): string | null {
  if (missingAssetIds.size === 0) return null;
  const missingUris = new Set(document.assets.filter((asset) => missingAssetIds.has(asset.id)).map((asset) => asset.uri));
  for (const track of document.tracks) {
    for (const clip of track.clips) {
      if (clip.assetId && missingAssetIds.has(clip.assetId)) return `Media for "${clip.name}" is missing. Relink it before exporting.`;
      if (clip.sourceUri && missingUris.has(clip.sourceUri)) return `Media for "${clip.name}" is missing. Relink it before exporting.`;
    }
  }
  return null;
}

/**
 * Phase 1 fallback. The TypeScript editor remains fully usable while the
 * Swift/Kotlin adapters and C++ media core are added in the native phases.
 */
export const unavailableNativeMediaEngine: NativeMediaEngine = {
  capabilities: { decoding: false, proxyGeneration: false, compositing: false, audioMixing: false, productionExport: false },
  async renderPreview(request) {
    throw new Error(`Native preview engine unavailable for ${request.projectId}`);
  },
  async prepareProxy(request) {
    throw new Error(`Native proxy engine unavailable for ${request.assetId}`);
  },
  async exportProject(request) {
    throw new Error(`Native export engine unavailable for ${request.projectId}`);
  },
  async probeMedia() {
    throw new Error("Native media probe unavailable in this build");
  },
  async extractWaveformPeaks() {
    return { supported: false, reason: "Waveform extraction is unavailable in this build." };
  },
  async buildComposition() {
    return { supported: false, durationUs: 0, videoTrackCount: 0, audioTrackCount: 0, reason: "Native composition building is unavailable in this build." };
  },
  async exportComposition(request) {
    throw new Error(`Native composition export unavailable for ${request.projectId}`);
  },
};
