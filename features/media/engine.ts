import { NativeModules, Platform } from "react-native";
import { unavailableNativeMediaEngine, type ExportRequest, type NativeMediaCapabilities, type NativeMediaEngine, type PreviewRequest } from "@/features/media/native-engine";

type NativeMediaModule = {
  getCapabilities?: () => NativeMediaCapabilities;
  renderPreview?: (request: PreviewRequest) => Promise<{ frameUri: string; timeUs: number }>;
  exportProject?: (request: ExportRequest) => Promise<{ outputUri: string; durationUs: number }>;
};

function nativeModule(): NativeMediaModule | null {
  if (Platform.OS === "web") return null;
  return (NativeModules.AVIRAMediaCore as NativeMediaModule | undefined) ?? null;
}

export function getMediaEngine(): NativeMediaEngine {
  const module = nativeModule();
  if (!module?.renderPreview || !module.exportProject) return unavailableNativeMediaEngine;
  return {
    capabilities: module.getCapabilities?.() ?? { decoding: true, proxyGeneration: false, compositing: false, audioMixing: false, productionExport: false },
    renderPreview: module.renderPreview,
    exportProject: module.exportProject,
  };
}

export function isNativeMediaEngineAvailable(): boolean {
  return getMediaEngine() !== unavailableNativeMediaEngine;
}
