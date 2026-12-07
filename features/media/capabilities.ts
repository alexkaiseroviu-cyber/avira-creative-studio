import type { NativeMediaCapabilities, NativeMediaEngine } from "./native-engine";

export type CapabilityVerificationState = "implemented-in-source" | "compiled" | "device-tested";

export type CapabilityCheckResult = {
  id: string;
  label: string;
  /** Highest verification state actually earned. Never upgraded without a probe run. */
  state: CapabilityVerificationState;
  detail: string;
};

export type CapabilityProbe = {
  id: string;
  label: string;
  run: (engine: NativeMediaEngine) => Promise<string>;
};

/**
 * Capability reporting for the Phase 0 dev harness.
 *
 * Three states are kept strictly separate:
 * - "implemented-in-source": the TS/native source contains the feature.
 * - "compiled": the native module is present in this build (requireNativeModule
 *   resolved and reported capabilities).
 * - "device-tested": a probe actually ran on this device and succeeded.
 *
 * A framework being importable, or getCapabilities() returning true, earns at
 * most "compiled". Nothing here hardcodes a device-tested result.
 */
export function summarizeCapabilities(engine: NativeMediaEngine, modulePresent: boolean): CapabilityCheckResult[] {
  const base: CapabilityCheckResult[] = [
    { id: "module", label: "AVIRAMediaCore module present in build", state: modulePresent ? "compiled" : "implemented-in-source", detail: modulePresent ? "requireNativeModule resolved AVIRAMediaCore." : "Module not present (Expo Go / web / missing dev build). Source exists in modules/avira-media-core." },
  ];
  const flags: Array<[keyof NativeMediaCapabilities, string]> = [
    ["decoding", "Video decoding / preview frames"],
    ["proxyGeneration", "Proxy generation"],
    ["compositing", "Multilayer compositing"],
    ["audioMixing", "Audio mixing"],
    ["productionExport", "Single-clip production export"],
  ];
  for (const [key, label] of flags) {
    const reported = engine.capabilities[key];
    base.push({
      id: key,
      label,
      state: reported && modulePresent ? "compiled" : "implemented-in-source",
      detail: reported
        ? "Reported by getCapabilities() in this build. Code-reported only — not device-tested until a probe runs."
        : "Not reported as available by this build.",
    });
  }
  base.push({
    id: "hdr",
    label: "HDR detection / export",
    state: "implemented-in-source",
    detail: "HDR is not implemented in the native adapters. It must be reported as unsupported, never inferred from framework availability.",
  });
  return base;
}

/** Mark a check device-tested only after its probe actually succeeded. */
export function applyProbeResults(checks: CapabilityCheckResult[], results: Map<string, string>): CapabilityCheckResult[] {
  return checks.map((check) => {
    const detail = results.get(check.id);
    return detail ? { ...check, state: "device-tested" as const, detail } : check;
  });
}
