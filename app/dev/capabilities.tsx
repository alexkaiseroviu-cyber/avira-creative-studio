import { useMemo, useState } from "react";
import { Pressable, StyleSheet, Text, TextInput, View } from "react-native";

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
  const [page, setPage] = useState(0);
  const [logPage, setLogPage] = useState(0);
  const pageSize = 3;
  const logPageSize = 2;
  const pageCount = Math.max(1, Math.ceil(checks.length / pageSize));
  const logPageCount = Math.max(1, Math.ceil(log.length / logPageSize));
  const visibleChecks = checks.slice(page * pageSize, (page + 1) * pageSize);
  const visibleLog = log.slice(logPage * logPageSize, (logPage + 1) * logPageSize);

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
      setLogPage(0);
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
    setPage(0);
    setLog(lines);
    setLogPage(0);
  };

  return (
    <ScreenContainer style={styles.screen}>
      <View style={styles.content}>
        <Text style={styles.title}>AVIRAMediaCore — Capability Harness</Text>
        <Text style={styles.note}>Implemented-in-source ≠ compiled ≠ device-tested. Only a successful on-device probe earns device-tested status.</Text>
        <View style={styles.checkList}>
          {visibleChecks.map((check) => <View key={check.id} style={styles.row}><Text style={styles.label}>{check.label}</Text><Text style={styles.state}>{check.state}</Text><Text style={styles.detail}>{check.detail}</Text></View>)}
        </View>
        <View style={styles.pager}>
          <Pressable disabled={page===0} onPress={()=>setPage(value=>Math.max(0,value-1))} style={[styles.pageButton,page===0&&styles.disabled]}><Text style={styles.pageButtonText}>PREVIOUS</Text></Pressable>
          <Text style={styles.pageCount}>{page+1} / {pageCount}</Text>
          <Pressable disabled={page>=pageCount-1} onPress={()=>setPage(value=>Math.min(pageCount-1,value+1))} style={[styles.pageButton,page>=pageCount-1&&styles.disabled]}><Text style={styles.pageButtonText}>NEXT</Text></Pressable>
        </View>
        <View style={styles.probeControls}>
          <Text style={styles.label}>Local sample video URI</Text>
          <TextInput style={styles.uriBox} value={sampleUri} onChangeText={setSampleUri} placeholder="file:///…/sample.mp4" autoCapitalize="none" autoCorrect={false} />
          <Pressable style={styles.button} onPress={() => void runProbes()}><Text style={styles.buttonText}>Run available probes</Text></Pressable>
        </View>
        {log.length>0?<View style={styles.logPanel}>
          <View style={styles.pager}><Text style={styles.label}>Probe log</Text><Text style={styles.pageCount}>{logPage+1} / {logPageCount}</Text></View>
          {visibleLog.map((line,index)=><Text key={index} style={styles.detail}>{line}</Text>)}
          <View style={styles.pager}>
            <Pressable disabled={logPage===0} onPress={()=>setLogPage(value=>Math.max(0,value-1))} style={[styles.pageButton,logPage===0&&styles.disabled]}><Text style={styles.pageButtonText}>OLDER</Text></Pressable>
            <Pressable disabled={logPage>=logPageCount-1} onPress={()=>setLogPage(value=>Math.min(logPageCount-1,value+1))} style={[styles.pageButton,logPage>=logPageCount-1&&styles.disabled]}><Text style={styles.pageButtonText}>NEWER</Text></Pressable>
          </View>
        </View>:null}
      </View>
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, padding: 16 },
  content: { flex: 1, minHeight: 0, justifyContent: "space-between", gap: 8 },
  title: { fontSize: 18, fontWeight: "800" },
  note: { fontSize: 11, lineHeight: 15 },
  checkList: { flex: 1, minHeight: 0, justifyContent: "center", gap: 6 },
  row: { borderWidth: 1, borderColor: "#C8CDD4", borderRadius: 10, padding: 9, gap: 3 },
  label: { fontSize: 12, fontWeight: "700" },
  state: { fontSize: 11, fontWeight: "800", letterSpacing: 0.5 },
  detail: { fontSize: 10, lineHeight: 14 },
  pager: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: 8 },
  pageButton: { minHeight: 34, paddingHorizontal: 12, justifyContent: "center", borderRadius: 9, backgroundColor: "#E7E9EC" },
  pageButtonText: { color: "#0B0F14", fontSize: 9, fontWeight: "900" },
  pageCount: { fontSize: 10, fontWeight: "800" },
  disabled: { opacity: 0.35 },
  probeControls: { gap: 6 },
  uriBox: { borderWidth: 1, borderColor: "#C8CDD4", borderRadius: 10, padding: 10, fontSize: 12 },
  button: { backgroundColor: "#0B0F14", borderRadius: 10, paddingVertical: 11, alignItems: "center" },
  buttonText: { color: "#FFFFFF", fontSize: 12, fontWeight: "800" },
  logPanel: { gap: 5, borderTopWidth: 1, borderColor: "#C8CDD4", paddingTop: 8 },
});
