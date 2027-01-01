/**
 * Expo Go stand-in for features/media/engine: there is no render, proxy or export
 * engine, but probing works so clips can be placed on a timeline.
 */
import { unavailableNativeMediaEngine, type NativeMediaEngine } from "@/features/media/native-engine";
import { validateProbeResult } from "@/features/media/probe";

import { probeMedia } from "./native-bridge";

const engine: NativeMediaEngine = {
  ...unavailableNativeMediaEngine,
  probeMedia: async (uri) => validateProbeResult(await probeMedia(uri)),
};

export function getMediaEngine(): NativeMediaEngine {
  return engine;
}

export function isNativeMediaEngineAvailable(): boolean {
  return false;
}
