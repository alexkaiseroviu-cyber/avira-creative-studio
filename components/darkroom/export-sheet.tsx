import { useState } from "react";
import { Pressable, StyleSheet, Text, View } from "react-native";
import { Darkroom, darkroomFont } from "@/constants/darkroom";
import { DarkroomSheet } from "./editor-shell";
import { useAviraFeedback } from "@/components/avira-feedback";

export type ExportFormat = "JPEG" | "HEIC" | "PNG";

/**
 * Native-style export sheet. The native renderer (AVIRAMediaCore
 * renderPhoto) currently encodes JPEG only, so the format picker is
 * honest: JPEG is selectable, HEIC/PNG are shown disabled with a note
 * rather than silently producing a JPEG labelled as something else.
 */
export function ExportSheet({
  visible,
  onClose,
  title,
  subtitle,
  resolutions,
  busy,
  onSave,
  onShare,
}: {
  visible: boolean;
  onClose: () => void;
  title: string;
  subtitle: string;
  resolutions: readonly string[];
  busy?: boolean;
  onSave: (resolution: string, format: ExportFormat) => void;
  onShare?: () => void;
}) {
  const feedback = useAviraFeedback();
  const [resolution, setResolution] = useState(resolutions[0] ?? "");
  const [format, setFormat] = useState<ExportFormat>("JPEG");

  return (
    <DarkroomSheet visible={visible} onClose={onClose} title="Export">
      <Text style={styles.title} numberOfLines={1}>{title}</Text>
      <Text style={styles.subtitle}>{subtitle}</Text>

      <Text style={styles.sectionLabel}>RESOLUTION</Text>
      <View style={styles.segmentRow}>
        {resolutions.map((r) => {
          const active = r === resolution;
          return (
            <Pressable
              key={r}
              accessibilityRole="button"
              accessibilityState={{ selected: active }}
              accessibilityLabel={`Resolution ${r}`}
              style={[styles.segment, active && styles.segmentActive]}
              onPress={() => { feedback.trigger("select"); setResolution(r); }}
            >
              <Text style={[styles.segmentText, active && styles.segmentTextActive]}>{r}</Text>
            </Pressable>
          );
        })}
      </View>

      <Text style={styles.sectionLabel}>FORMAT</Text>
      <View style={styles.segmentRow}>
        {(["JPEG", "HEIC", "PNG"] as const).map((f) => {
          const active = f === format;
          const supported = f === "JPEG";
          return (
            <Pressable
              key={f}
              accessibilityRole="button"
              accessibilityState={{ selected: active, disabled: !supported }}
              accessibilityLabel={supported ? `Format ${f}` : `Format ${f} is not supported by the current renderer`}
              disabled={!supported}
              style={[styles.segment, active && styles.segmentActive, !supported && styles.segmentDisabled]}
              onPress={() => { feedback.trigger("select"); setFormat(f); }}
            >
              <Text style={[styles.segmentText, active && styles.segmentTextActive, !supported && styles.segmentTextDisabled]}>{f}</Text>
            </Pressable>
          );
        })}
      </View>
      <Text style={styles.note}>The native renderer writes JPEG today. HEIC/PNG options unlock when the encoder supports them.</Text>

      <Pressable
        accessibilityRole="button"
        accessibilityLabel="Save to Photos"
        accessibilityState={{ disabled: !!busy }}
        disabled={busy}
        style={[styles.primaryButton, busy && styles.segmentDisabled]}
        onPress={() => { feedback.trigger("commit"); onSave(resolution, format); }}
      >
        <Text style={styles.primaryButtonText}>{busy ? "Rendering…" : "Save to Photos"}</Text>
      </Pressable>
      {onShare ? (
        <Pressable accessibilityRole="button" accessibilityLabel="Share export" style={styles.secondaryButton} onPress={() => { feedback.trigger("commit"); onShare(); }}>
          <Text style={styles.secondaryButtonText}>Share…</Text>
        </Pressable>
      ) : null}
      <Text style={styles.footnote}>Non-destructive original preserved in your library.</Text>
    </DarkroomSheet>
  );
}

const styles = StyleSheet.create({
  title: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 15, fontWeight: "600" },
  subtitle: { color: Darkroom.inkMuted, fontFamily: darkroomFont.mono, fontSize: 11, marginTop: 3, fontVariant: ["tabular-nums"] },
  sectionLabel: { color: Darkroom.inkMuted, fontFamily: darkroomFont.sans, fontSize: 11, fontWeight: "600", letterSpacing: 1.2, marginTop: 18, marginBottom: 8 },
  segmentRow: { flexDirection: "row", gap: 8 },
  segment: { flex: 1, height: 40, borderRadius: 10, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairlineStrong, backgroundColor: Darkroom.surface2, alignItems: "center", justifyContent: "center" },
  segmentActive: { backgroundColor: Darkroom.ink, borderColor: Darkroom.ink },
  segmentDisabled: { opacity: 0.45 },
  segmentText: { color: Darkroom.ink, fontFamily: darkroomFont.mono, fontSize: 12, fontVariant: ["tabular-nums"] },
  segmentTextActive: { color: Darkroom.onInk, fontWeight: "600" },
  segmentTextDisabled: { color: Darkroom.inkMuted },
  note: { color: Darkroom.inkFaint, fontFamily: darkroomFont.sans, fontSize: 11, lineHeight: 15, marginTop: 8 },
  primaryButton: { marginTop: 22, height: 50, borderRadius: 999, backgroundColor: Darkroom.ink, alignItems: "center", justifyContent: "center" },
  primaryButtonText: { color: Darkroom.onInk, fontFamily: darkroomFont.sans, fontSize: 15, fontWeight: "600" },
  secondaryButton: { marginTop: 10, height: 50, borderRadius: 999, backgroundColor: "#232326", borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline, alignItems: "center", justifyContent: "center" },
  secondaryButtonText: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 15, fontWeight: "500" },
  footnote: { color: Darkroom.inkFaint, fontFamily: darkroomFont.sans, fontSize: 11, textAlign: "center", marginTop: 10 },
});
