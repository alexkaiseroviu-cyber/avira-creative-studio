import { requireNativeModule } from "expo-modules-core";
import { Platform } from "react-native";
import {
  unavailableNativeMediaEngine,
  type ExportRequest,
  type NativeMediaCapabilities,
  type NativeMediaEngine,
  type NativeMediaJobOptions,
  type NativeExportOperation,
  type NativeProxyOperation,
  type PreviewRequest,
  type ProxyRequest,
  normalizeNativeMediaError,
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
  cancelExport?: (operationId: string) => Promise<void>;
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

function nativeOperation<T extends ProxyRequest | ExportRequest, R>(module: NativeMediaModule, request: T, options: NativeMediaJobOptions | undefined, method: (operation: T & { operationId: string }) => Promise<R>, cancel?: (operationId: string) => Promise<void>, eventName?: "onProxyProgress" | "onExportProgress"): Promise<R> {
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

export function getMediaEngine(): NativeMediaEngine {
  const module = nativeModule();
  if (!module?.renderPreview || !module.exportProject) return unavailableNativeMediaEngine;
  const reportedCapabilities = module.getCapabilities?.() ?? { decoding: true, proxyGeneration: false, compositing: false, audioMixing: false, productionExport: false };
  return {
    capabilities: { ...reportedCapabilities, proxyGeneration: reportedCapabilities.proxyGeneration && Boolean(module.prepareProxy) },
    renderPreview: module.renderPreview,
    prepareProxy: (request, options) => nativeProxy(module, request, options),
    exportProject: (request, options) => nativeExport(module, request, options),
  };
}

export function isNativeMediaEngineAvailable(): boolean {
  return getMediaEngine() !== unavailableNativeMediaEngine;
}
