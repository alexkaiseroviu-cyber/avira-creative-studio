import type { TimelineDocument } from "../timeline/model";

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
  if (request.width <= 0 || request.height <= 0) throw new Error("Invalid export request: width and height must be positive");
  if (request.frameRate <= 0) throw new Error("Invalid export request: frameRate must be positive");
  if (request.durationUs !== undefined && request.durationUs <= 0) throw new Error("Invalid export request: durationUs must be positive");
  if (request.sourceStartUs !== undefined && request.sourceStartUs < 0) throw new Error("Invalid export request: sourceStartUs cannot be negative");
  if (request.sourceEndUs !== undefined && request.sourceStartUs === undefined) throw new Error("Invalid export request: sourceStartUs is required when sourceEndUs is provided");
  if (request.sourceStartUs !== undefined && request.sourceEndUs !== undefined && request.sourceEndUs <= request.sourceStartUs) throw new Error("Invalid export request: sourceEndUs must be greater than sourceStartUs");
  return Object.freeze({ ...request });
}

export function proxyProfileForKind(kind: ProxyRequest["kind"]): Pick<ProxyRequest, "maxWidth" | "maxHeight" | "audioBitrateKbps"> {
  if (kind === "audio") return { audioBitrateKbps: 160 };
  if (kind === "photo") return { maxWidth: 2048, maxHeight: 2048 };
  return { maxWidth: 1280, maxHeight: 720 };
}

export function canUseNativeSingleVideoExport(request: ExportRequest): boolean {
  const videoTracks = request.timeline.tracks.filter((track) => track.kind === "video");
  const videoClips = videoTracks.flatMap((track) => track.clips).filter((clip) => clip.kind === "video" && Boolean(clip.sourceUri));
  const hasUnsupportedLayers = request.timeline.tracks.some((track) => track.kind === "text" || track.kind === "audio");
  return videoTracks.length === 1 && videoClips.length === 1 && Boolean(request.sourceUri) && !hasUnsupportedLayers && request.includeAudio !== false;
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

export type NativeMediaEngine = {
  capabilities: NativeMediaCapabilities;
  renderPreview: (request: PreviewRequest) => Promise<{ frameUri: string; timeUs: number }>;
  prepareProxy: (request: ProxyRequest, options?: NativeMediaJobOptions) => Promise<{ proxyUri: string }>;
  exportProject: (request: ExportRequest, options?: NativeMediaJobOptions) => Promise<{ outputUri: string; durationUs: number }>;
};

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
};
