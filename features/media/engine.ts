import { requireNativeModule } from "expo-modules-core";
import { Platform } from "react-native";
import {
  unavailableNativeMediaEngine,
  type ExportRequest,
  type NativeMediaCapabilities,
  type NativeMediaEngine,
  type NativeMediaJobOptions,
  type NativeProxyOperation,
  type PreviewRequest,
  type ProxyRequest,
} from "@/features/media/native-engine";

type NativeEventSubscription = { remove: () => void };
type NativeProxyProgressEvent = { operationId: string; progress: number };

type NativeMediaModule = {
  getCapabilities?: () => NativeMediaCapabilities;
  renderPreview?: (request: PreviewRequest) => Promise<{ frameUri: string; timeUs: number }>;
  prepareProxy?: (request: NativeProxyOperation) => Promise<{ proxyUri: string }>;
  cancelProxy?: (operationId: string) => Promise<void>;
  exportProject?: (request: ExportRequest) => Promise<{ outputUri: string; durationUs: number }>;
  addListener?: (eventName: "onProxyProgress", listener: (event: NativeProxyProgressEvent) => void) => NativeEventSubscription;
};

function nativeModule(): NativeMediaModule | null {
  if (Platform.OS === "web") return null;
  try {
    return requireNativeModule<NativeMediaModule>("AVIRAMediaCore");
  } catch {
    return null;
  }
}

function nativeProxy(module: NativeMediaModule, request: ProxyRequest, options?: NativeMediaJobOptions): Promise<{ proxyUri: string }> {
  if (!module.prepareProxy) return unavailableNativeMediaEngine.prepareProxy(request, options);
  const operationId = `${request.assetId}-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
  const operation: NativeProxyOperation = Object.freeze({ ...request, operationId });
  let subscription: NativeEventSubscription | undefined;
  let abortHandler: (() => void) | undefined;
  const cleanup = () => {
    subscription?.remove();
    if (abortHandler && options?.signal) options.signal.removeEventListener("abort", abortHandler);
  };
  if (options?.onProgress && module.addListener) {
    subscription = module.addListener("onProxyProgress", (event) => {
      if (event.operationId === operationId) options.onProgress?.(Math.max(0, Math.min(1, event.progress)));
    });
  }
  if (options?.signal) {
    abortHandler = () => { void module.cancelProxy?.(operationId); };
    options.signal.addEventListener("abort", abortHandler, { once: true });
    if (options.signal.aborted) abortHandler();
  }
  return module.prepareProxy(operation).finally(cleanup);
}

export function getMediaEngine(): NativeMediaEngine {
  const module = nativeModule();
  if (!module?.renderPreview || !module.exportProject) return unavailableNativeMediaEngine;
  const reportedCapabilities = module.getCapabilities?.() ?? { decoding: true, proxyGeneration: false, compositing: false, audioMixing: false, productionExport: false };
  return {
    capabilities: { ...reportedCapabilities, proxyGeneration: reportedCapabilities.proxyGeneration && Boolean(module.prepareProxy) },
    renderPreview: module.renderPreview,
    prepareProxy: (request, options) => nativeProxy(module, request, options),
    exportProject: module.exportProject,
  };
}

export function isNativeMediaEngineAvailable(): boolean {
  return getMediaEngine() !== unavailableNativeMediaEngine;
}
