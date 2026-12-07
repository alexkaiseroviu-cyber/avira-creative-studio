import { requireNativeModule } from "expo-modules-core";
import { Platform } from "react-native";
import { validateProbeResult } from "@/features/media/probe";
import type { CompositionSpec } from "@/features/timeline/compiler";
import {
  unavailableNativeMediaEngine,
  type ExportRequest,
  type NativeMediaCapabilities,
  type NativeMediaEngine,
  type NativeMediaJobOptions,
  type CompositionBuildResult,
  type CompositionExportRequest,
  type NativeCompositionExportOperation,
  type NativeExportOperation,
  type NativeProxyOperation,
  type WaveformPeaksResult,
  type PreviewRequest,
  type ProxyRequest,
  normalizeNativeMediaError,
  validateCompositionExportRequest,
  validateExportRequest,
} from "@/features/media/native-engine";

type NativeEventSubscription = { remove: () => void };
type NativeMediaProgressEvent = { operationId: string; progress: number };

type NativeMediaModule = {
  getCapabilities?: () => NativeMediaCapabilities;
  renderPreview?: (request: PreviewRequest) => Promise<{ frameUri: string; timeUs: number }>;
  prepareProxy?: (request: NativeProxyOperation) => Promise<{ proxyUri: string }>;
  cancelProxy?: (operationId: string) => Promise<void>;
  exportProject?: (request: NativeExportOperation) => Promise<{ outputUri: string; durationUs: number }>;
  exportComposition?: (request: NativeCompositionExportOperation) => Promise<{ outputUri: string; durationUs: number }>;
  cancelExport?: (operationId: string) => Promise<void>;
  probeMedia?: (request: { uri: string }) => Promise<unknown>;
  extractWaveformPeaks?: (request: { uri: string; bucketCount: number }) => Promise<unknown>;
  buildComposition?: (request: unknown) => Promise<unknown>;
  addListener?: (eventName: "onProxyProgress" | "onExportProgress", listener: (event: NativeMediaProgressEvent) => void) => NativeEventSubscription;
};

function nativeModule(): NativeMediaModule | null {
  if (Platform.OS === "web") return null;
  try {
    return requireNativeModule<NativeMediaModule>("AVIRAMediaCore");
  } catch {
    return null;
  }
}

function nativeOperation<T extends ProxyRequest | ExportRequest | CompositionExportRequest, R>(module: NativeMediaModule, request: T, options: NativeMediaJobOptions | undefined, method: (operation: T & { operationId: string }) => Promise<R>, cancel?: (operationId: string) => Promise<void>, eventName?: "onProxyProgress" | "onExportProgress"): Promise<R> {
  // A job can be cancelled after leaving the queue but before this bridge call.
  // Never start native work for a signal that is already aborted.
  if (options?.signal?.aborted) {
    const fallbackCode = eventName === "onProxyProgress" ? "proxy_failed" : "export_failed";
    return Promise.reject(
      normalizeNativeMediaError(
        new Error("Native media operation was cancelled before it started."),
        fallbackCode,
        true,
      ),
    );
  }

  const baseId = "projectId" in request ? request.projectId : request.assetId;
  const operationId = `${baseId}-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
  const operation = Object.freeze({ ...request, operationId }) as unknown as T & { operationId: string };
  let subscription: NativeEventSubscription | undefined;
  let abortHandler: (() => void) | undefined;
  const cleanup = () => {
    subscription?.remove();
    if (abortHandler && options?.signal) options.signal.removeEventListener("abort", abortHandler);
  };
  if (options?.onProgress && eventName && module.addListener) {
    subscription = module.addListener(eventName, (event) => {
      if (event.operationId === operationId) options.onProgress?.(Math.max(0, Math.min(1, event.progress)));
    });
  }
  if (options?.signal) {
    abortHandler = () => { void cancel?.(operationId); };
    options.signal.addEventListener("abort", abortHandler, { once: true });
    if (options.signal.aborted) abortHandler();
  }
  return method(operation).catch((error) => {
    throw normalizeNativeMediaError(error, eventName === "onProxyProgress" ? "proxy_failed" : "export_failed", options?.signal?.aborted);
  }).finally(cleanup);
}

function nativeProxy(module: NativeMediaModule, request: ProxyRequest, options?: NativeMediaJobOptions): Promise<{ proxyUri: string }> {
  if (!module.prepareProxy) return unavailableNativeMediaEngine.prepareProxy(request, options);
  return nativeOperation<ProxyRequest, { proxyUri: string }>(module, request, options, (operation) => module.prepareProxy!(operation) as Promise<{ proxyUri: string }>, module.cancelProxy, "onProxyProgress");
}

function nativeExport(module: NativeMediaModule, request: ExportRequest, options?: NativeMediaJobOptions): Promise<{ outputUri: string; durationUs: number }> {
  if (!module.exportProject) return unavailableNativeMediaEngine.exportProject(request, options);
  const validatedRequest = validateExportRequest(request);
  return nativeOperation<ExportRequest, { outputUri: string; durationUs: number }>(module, validatedRequest, options, (operation) => module.exportProject!(operation) as Promise<{ outputUri: string; durationUs: number }>, module.cancelExport, "onExportProgress");
}

function nativeCompositionExport(module: NativeMediaModule, request: CompositionExportRequest, options?: NativeMediaJobOptions): Promise<{ outputUri: string; durationUs: number }> {
  if (!module.exportComposition) return unavailableNativeMediaEngine.exportComposition(request, options);
  const validatedRequest = validateCompositionExportRequest(request);
  // Composition exports share the export operation domain: progress
  // events and cancellation route through onExportProgress/cancelExport,
  // and the native registries keep them apart from proxy operations.
  return nativeOperation<CompositionExportRequest, { outputUri: string; durationUs: number }>(module, validatedRequest, options, (operation) => module.exportComposition!(operation) as Promise<{ outputUri: string; durationUs: number }>, module.cancelExport, "onExportProgress");
}

export function getMediaEngine(): NativeMediaEngine {
  const module = nativeModule();
  if (!module?.renderPreview || !module.exportProject) return unavailableNativeMediaEngine;
  const reportedCapabilities = module.getCapabilities?.() ?? { decoding: true, proxyGeneration: false, compositing: false, audioMixing: false, productionExport: false };
  return {
    capabilities: { ...reportedCapabilities, proxyGeneration: reportedCapabilities.proxyGeneration && Boolean(module.prepareProxy) },
    renderPreview: module.renderPreview,
    prepareProxy: (request, options) => nativeProxy(module, request, options),
    exportProject: (request, options) => nativeExport(module, request, options),
    exportComposition: (request, options) => nativeCompositionExport(module, request, options),
    probeMedia: async (uri) => {
      if (!module.probeMedia) return unavailableNativeMediaEngine.probeMedia(uri);
      return validateProbeResult(await module.probeMedia({ uri }));
    },
    extractWaveformPeaks: async (uri, bucketCount): Promise<WaveformPeaksResult> => {
      if (!module.extractWaveformPeaks) return unavailableNativeMediaEngine.extractWaveformPeaks(uri, bucketCount);
      const raw = await module.extractWaveformPeaks({ uri, bucketCount }) as { supported?: boolean; sampleRate?: number; buckets?: { min: number; max: number }[]; reason?: string } | null;
      if (!raw?.supported || !Array.isArray(raw.buckets)) return { supported: false, reason: raw?.reason ?? "Waveform extraction is unsupported on this platform." };
      return { supported: true, sampleRate: typeof raw.sampleRate === "number" ? raw.sampleRate : 0, buckets: raw.buckets };
    },
    buildComposition: async (spec: CompositionSpec): Promise<CompositionBuildResult> => {
      if (!module.buildComposition) return unavailableNativeMediaEngine.buildComposition(spec);
      const raw = await module.buildComposition(spec) as Partial<CompositionBuildResult> | null;
      return {
        supported: Boolean(raw?.supported),
        durationUs: typeof raw?.durationUs === "number" ? raw.durationUs : 0,
        videoTrackCount: typeof raw?.videoTrackCount === "number" ? raw.videoTrackCount : 0,
        audioTrackCount: typeof raw?.audioTrackCount === "number" ? raw.audioTrackCount : 0,
        reason: typeof raw?.reason === "string" ? raw.reason : undefined,
      };
    },
  };
}

export function isNativeMediaEngineAvailable(): boolean {
  return getMediaEngine() !== unavailableNativeMediaEngine;
}
