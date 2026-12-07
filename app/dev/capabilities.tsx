import { useMemo, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, TextInput, View } from "react-native";

import { ScreenContainer } from "@/components/screen-container";
import { applyProbeResults, summarizeCapabilities, type CapabilityCheckResult } from "@/features/media/capabilities";
import { getMediaEngine, isNativeMediaEngineAvailable } from "@/features/media/engine";
import { createProxyOutputUri } from "@/features/media/paths";

/**
 * Phase 0 development-only native capability harness.
 *
 * Verification states are kept distinct:
 * - implemented-in-source: code exists in this repo.
 * - compiled: AVIRAMediaCore is present in this build and reports the flag.
 * - device-tested: a probe actually ran on this device and succeeded.
 *
 * Nothing is marked device-tested from getCapabilities() alone. Probes only
 * run when the tester supplies a local sample file URI, because this repo
 * ships no bundled test media and the harness must not fabricate results.
 */
export default function CapabilityHarnessScreen() {
  const engine = useMemo(() => getMediaEngine(), []);
  const modulePresent = isNativeMediaEngineAvailable();
  const [checks, setChecks] = useState<CapabilityCheckResult[]>(() => summarizeCapabilities(engine, modulePresent));
  const [sampleUri, setSampleUri] = useState("");
  const [log, setLog] = useState<string[]>([]);

  if (!__DEV__) {
    return (
      <ScreenContainer style={styles.screen}>
        <Text style={styles.title}>Capability harness is development-only.</Text>
      </ScreenContainer>
    );
  }

  const runProbes = async () => {
    const results = new Map<string, string>();
    const lines: string[] = [];
    if (!modulePresent) {
      lines.push("Native module absent — probes skipped. Build a development build with AVIRAMediaCore to run probes.");
      setLog(lines);
      return;
    }
    results.set("module", "Module present and getCapabilities() responded on this device.");
    if (engine.capabilities.decoding && sampleUri) {
      try {
        const frame = await engine.renderPreview({ projectId: "capability-harness", sourceUri: sampleUri, timeUs: 0, width: 320, height: 568, quality: "draft" });
        results.set("decoding", `Preview frame extracted on this device: ${frame.frameUri}`);
        lines.push(`decoding probe OK: ${frame.frameUri}`);
      } catch (error) {
        lines.push(`decoding probe FAILED: ${error instanceof Error ? error.message : String(error)}`);
      }
    } else {
      lines.push("decoding probe skipped — paste a local sample video URI first.");
    }
    if (engine.capabilities.proxyGeneration && sampleUri) {
      try {
        const proxy = await engine.prepareProxy({
          assetId: "capability-harness",
          inputUri: sampleUri,
          outputUri: createProxyOutputUri("capability-harness", "video"),
          kind: "video",
          maxWidth: 1280,
          maxHeight: 720,
          quality: "preview",
        });
        results.set("proxyGeneration", `Proxy generated on this device: ${proxy.proxyUri}`);
        lines.push(`proxy probe OK: ${proxy.proxyUri}`);
      } catch (error) {
        lines.push(`proxy probe FAILED: ${error instanceof Error ? error.message : String(error)}`);
      }
    } else {
      lines.push("proxy probe skipped — paste a local sample video URI first.");
    }
    lines.push("export probe not automated: run a single-clip export from the editor on device and record the result in docs/PHASE0.md.");
    lines.push("HDR: not implemented natively — reported as unsupported by design.");
    setChecks(applyProbeResults(summarizeCapabilities(engine, modulePresent), results));
    setLog(lines);
  };

  return (
    <ScreenContainer style={styles.screen}>
      <ScrollView contentContainerStyle={styles.content}>
        <Text style={styles.title}>AVIRAMediaCore — Capability Harness</Text>
        <Text style={styles.note}>States: implemented-in-source ≠ compiled ≠ device-tested. A capability is device-tested only after a probe below actually succeeds on this device.</Text>
        {checks.map((check) => (
          <View key={check.id} style={styles.row}>
            <Text style={styles.label}>{check.label}</Text>
            <Text style={styles.state}>{check.state}</Text>
            <Text style={styles.detail}>{check.detail}</Text>
          </View>
        ))}
        <Text style={styles.label}>Local sample video URI (for probes — no sample media ships with the repo)</Text>
        <TextInput style={styles.uriBox} value={sampleUri} onChangeText={setSampleUri} placeholder="file:///…/sample.mp4" autoCapitalize="none" autoCorrect={false} />
        <Pressable style={styles.button} onPress={() => void runProbes()}>
          <Text style={styles.buttonText}>Run available probes</Text>
        </Pressable>
        {log.map((line, index) => (
          <Text key={index} style={styles.detail}>{line}</Text>
        ))}
      </ScrollView>
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  screen: { padding: 20 },
  content: { gap: 12, paddingBottom: 40 },
  title: { fontSize: 18, fontWeight: "800" },
  note: { fontSize: 12, lineHeight: 17 },
  row: { borderWidth: 1, borderColor: "#C8CDD4", borderRadius: 12, padding: 12, gap: 4 },
  label: { fontSize: 13, fontWeight: "700" },
  state: { fontSize: 12, fontWeight: "800", letterSpacing: 0.6 },
  detail: { fontSize: 12, lineHeight: 16 },
  uriBox: { borderWidth: 1, borderColor: "#C8CDD4", borderRadius: 12, padding: 12, fontSize: 12 },
  button: { backgroundColor: "#0B0F14", borderRadius: 12, paddingVertical: 12, alignItems: "center" },
  buttonText: { color: "#FFFFFF", fontSize: 13, fontWeight: "800" },
});
