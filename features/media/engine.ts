import { Platform } from "react-native";
import { requireNativeModule } from "expo-modules-core";
import { unavailableNativeMediaEngine, type ExportRequest, type NativeMediaCapabilities, type NativeMediaEngine, type NativeMediaJobOptions, type PreviewRequest, type ProxyRequest } from "@/features/media/native-engine";

type NativeMediaModule = {
  getCapabilities?: () => NativeMediaCapabilities;
  renderPreview?: (request: PreviewRequest) => Promise<{ frameUri: string; timeUs: number }>;
  prepareProxy?: (request: ProxyRequest, options?: NativeMediaJobOptions) => Promise<{ proxyUri: string }>;
  exportProject?: (request: ExportRequest) => Promise<{ outputUri: string; durationUs: number }>;
};

function nativeModule(): NativeMediaModule | null {
  if (Platform.OS === "web") return null;
  try {
    return requireNativeModule<NativeMediaModule>("AVIRAMediaCore");
  } catch {
    return null;
  }
}

export function getMediaEngine(): NativeMediaEngine {
  const module = nativeModule();
  if (!module?.renderPreview || !module.exportProject) return unavailableNativeMediaEngine;
  const reportedCapabilities = module.getCapabilities?.() ?? { decoding: true, proxyGeneration: false, compositing: false, audioMixing: false, productionExport: false };
  return {
    capabilities: { ...reportedCapabilities, proxyGeneration: reportedCapabilities.proxyGeneration && Boolean(module.prepareProxy) },
    renderPreview: module.renderPreview,
    prepareProxy: module.prepareProxy ?? unavailableNativeMediaEngine.prepareProxy,
    exportProject: module.exportProject,
  };
}

export function isNativeMediaEngineAvailable(): boolean {
  return getMediaEngine() !== unavailableNativeMediaEngine;
}
