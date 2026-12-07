import { Ionicons } from "@expo/vector-icons";
import { router } from "expo-router";
import { useEffect, useReducer, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { AVIRA_COLORS, AviraMicroMark } from "@/components/avira-brand";
import { useAviraFeedback } from "@/components/avira-feedback";
import { VectraProductStamp } from "@/components/vectra-brand";
import { ScreenContainer } from "@/components/screen-container";
import { AVIRA_TYPE } from "@/constants/typography";
import { createWallpaperDocument, wallpaperDevices, wallpaperReducer, type WallpaperDevice } from "@/features/wallpaper/model";
import { loadWallpaperDocument, saveWallpaperDocument } from "@/features/wallpaper/repository";

const devices: WallpaperDevice[] = ["iphone", "android", "tablet"];

export default function WallpaperEditorScreen() {
  const [document, dispatch] = useReducer(wallpaperReducer, undefined, createWallpaperDocument);
  const [restoreStatus, setRestoreStatus] = useState<"loading" | "ready" | "error">("loading");
  const [saveState, setSaveState] = useState<"loading" | "saving" | "saved" | "error">("loading");
  const feedback = useAviraFeedback();
  const device = wallpaperDevices[document.device];

  useEffect(() => {
    let active = true;
    void loadWallpaperDocument().then((result) => {
      if (!active) return;
      if (result.status === "error") {
        setRestoreStatus("error");
        setSaveState("error");
        return;
      }
      if (result.status === "loaded") dispatch({ type: "DOCUMENT_RESTORED", document: result.document });
      setRestoreStatus("ready");
    });
    return () => { active = false; };
  }, []);

  useEffect(() => {
    if (restoreStatus !== "ready") return;
    let active = true;
    void Promise.resolve().then(() => {
      if (!active) return;
      setSaveState("saving");
      return saveWallpaperDocument(document);
    }).then(
      () => { if (active) setSaveState("saved"); },
      () => { if (active) setSaveState("error"); },
    );
    return () => { active = false; };
  }, [document, restoreStatus]);

  return (
    <ScreenContainer>
      <ScrollView contentContainerStyle={styles.content} showsVerticalScrollIndicator={false}>
        <View style={styles.header}>
          <Pressable accessibilityLabel="Back" onPress={() => router.back()} style={styles.iconButton}>
            <Ionicons color={AVIRA_COLORS.porcelain} name="chevron-back" size={22} />
          </Pressable>
          <View style={styles.titleGroup}>
            <Text style={styles.kicker}>CREATE / WALLPAPER</Text>
            <Text style={styles.title}>Wallpaper Studio</Text>
          </View>
          <AviraMicroMark size={24} />
        </View>

        <View style={styles.previewShell}>
          <View style={[styles.wallpaper, { aspectRatio: device.width / device.height }]}>
            <View style={styles.glow} />
            <View style={styles.orbitLarge} />
            <View style={styles.orbitSmall} />
            <View style={styles.previewText}><Text style={styles.time}>09:41</Text><Text style={styles.date}>FRIDAY · NOV 27</Text></View>
            {document.showSafeZones ? <View pointerEvents="none" style={styles.safeZone}><Text style={styles.safeLabel}>SAFE ZONE</Text></View> : null}
            {document.parallaxEnabled ? <View style={styles.parallaxBadge}><Ionicons color={AVIRA_COLORS.platinum} name="move-outline" size={13} /><Text style={styles.badgeText}>PARALLAX READY</Text></View> : null}
          </View>
          <View style={styles.previewMeta}><Text style={styles.metaText}>{device.label} · {device.ratio}</Text><Text style={styles.revision}>REV {document.revision}</Text></View>
        </View>

        <Text style={styles.sectionTitle}>CANVAS PRESET</Text>
        <View style={styles.deviceRow}>
          {devices.map((key) => <Pressable key={key} disabled={restoreStatus !== "ready"} onPress={() => { feedback.trigger("select"); dispatch({ type: "DEVICE_SET", device: key }); }} style={[styles.deviceChip, document.device === key && styles.deviceChipActive]}><Text style={[styles.deviceLabel, document.device === key && styles.deviceLabelActive]}>{wallpaperDevices[key].label}</Text><Text style={styles.deviceRatio}>{wallpaperDevices[key].ratio}</Text></Pressable>)}
        </View>

        <Text style={styles.sectionTitle}>DESIGN TOOLS</Text>
        <View style={styles.toolGrid}>
          <ToolButton icon="scan-outline" label="Safe zones" active={document.showSafeZones} disabled={restoreStatus !== "ready"} onPress={() => dispatch({ type: "SAFE_ZONES_TOGGLED" })} />
          <ToolButton icon="move-outline" label="Parallax" active={document.parallaxEnabled} disabled={restoreStatus !== "ready"} onPress={() => dispatch({ type: "PARALLAX_TOGGLED" })} />
          <ToolButton icon="layers-outline" label={`Layers ${document.layers}`} disabled={restoreStatus !== "ready"} onPress={() => dispatch({ type: "LAYER_ADDED" })} />
          <ToolButton icon="sparkles-outline" label="Live ready" active={document.liveWallpaperEnabled} disabled={restoreStatus !== "ready"} onPress={() => dispatch({ type: "LIVE_WALLPAPER_TOGGLED" })} />
        </View>

        <View style={styles.statusCard}><View style={styles.statusIcon}><Ionicons color={saveState === "error" ? AVIRA_COLORS.error : AVIRA_COLORS.success} name={saveState === "error" ? "alert-circle-outline" : "cloud-done-outline"} size={18} /></View><View style={styles.statusCopy}><Text style={styles.statusTitle}>{restoreStatus === "loading" ? "Restoring local project" : restoreStatus === "error" ? "Could not read saved project" : saveState === "loading" ? "Preparing local project" : saveState === "saving" ? "Saving on this device" : saveState === "error" ? "Local save failed" : "Project saved on this device"}</Text><Text style={styles.statusBody}>{restoreStatus === "error" ? "Local storage could not be read. Editing and autosave are paused to protect the previously saved project. Reopen the studio to retry." : "Wallpaper settings are stored locally and restored when you reopen the studio. Image composition and device-ready export remain separate implementation stages."}</Text></View></View>
        <VectraProductStamp compact />
      </ScrollView>
    </ScreenContainer>
  );
}

function ToolButton({ icon, label, active, disabled, onPress }: { icon: keyof typeof Ionicons.glyphMap; label: string; active?: boolean; disabled?: boolean; onPress: () => void }) {
  const feedback = useAviraFeedback();
  return <Pressable disabled={disabled} onPress={() => { feedback.trigger("select"); onPress(); }} style={[styles.toolButton, active && styles.toolButtonActive, disabled && styles.toolButtonDisabled]}><Ionicons color={active ? AVIRA_COLORS.platinum : AVIRA_COLORS.pearl} name={icon} size={21} /><Text style={styles.toolLabel}>{label}</Text>{active ? <View style={styles.activeDot} /> : null}</Pressable>;
}

const styles = StyleSheet.create({
  content: { padding: 20, paddingBottom: 44, gap: 18 },
  header: { alignItems: "center", flexDirection: "row", gap: 12, paddingTop: 8 },
  iconButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.graphite, borderRadius: 14, height: 42, justifyContent: "center", width: 42 },
  titleGroup: { flex: 1 },
  kicker: { color: AVIRA_COLORS.platinum, ...AVIRA_TYPE.monoMD, fontSize: 10, letterSpacing: 1.4 },
  title: { color: AVIRA_COLORS.porcelain, ...AVIRA_TYPE.displayLG, fontSize: 25, marginTop: 3 },
  previewShell: { backgroundColor: AVIRA_COLORS.carbonFiber, borderColor: AVIRA_COLORS.graphite, borderRadius: 24, borderWidth: 1, padding: 12 },
  wallpaper: { alignSelf: "center", backgroundColor: "#171B2B", borderRadius: 18, maxHeight: 500, maxWidth: 285, overflow: "hidden", width: "100%" },
  glow: { backgroundColor: "#694B8F", borderRadius: 180, height: 260, opacity: 0.55, position: "absolute", right: -80, top: 80, width: 260 },
  orbitLarge: { borderColor: "#B4A5D8", borderRadius: 180, borderWidth: 1, height: 290, left: -100, opacity: 0.4, position: "absolute", top: 190, width: 290 },
  orbitSmall: { borderColor: AVIRA_COLORS.platinum, borderRadius: 100, borderWidth: 1, height: 170, opacity: 0.3, position: "absolute", right: -50, top: 300, width: 170 },
  previewText: { alignItems: "center", marginTop: 42 },
  time: { color: AVIRA_COLORS.porcelain, ...AVIRA_TYPE.displayLG, fontSize: 52, letterSpacing: -2 },
  date: { color: AVIRA_COLORS.pearl, ...AVIRA_TYPE.monoMD, fontSize: 9, letterSpacing: 1.4, marginTop: 5 },
  safeZone: { borderColor: AVIRA_COLORS.platinum, borderRadius: 12, borderStyle: "dashed", borderWidth: 1, bottom: 20, left: 16, position: "absolute", right: 16, top: 20 },
  safeLabel: { color: AVIRA_COLORS.platinum, ...AVIRA_TYPE.monoMD, fontSize: 8, letterSpacing: 1, position: "absolute", right: 8, top: 8 },
  parallaxBadge: { alignItems: "center", backgroundColor: "#171B2BDD", borderRadius: 10, bottom: 12, flexDirection: "row", gap: 5, paddingHorizontal: 9, paddingVertical: 6, position: "absolute", right: 12 },
  badgeText: { color: AVIRA_COLORS.platinum, ...AVIRA_TYPE.monoMD, fontSize: 8, letterSpacing: 0.8 },
  previewMeta: { flexDirection: "row", justifyContent: "space-between", paddingHorizontal: 4, paddingTop: 10 },
  metaText: { color: AVIRA_COLORS.pearl, ...AVIRA_TYPE.monoMD, fontSize: 10 },
  revision: { color: AVIRA_COLORS.platinum, ...AVIRA_TYPE.monoMD, fontSize: 10 },
  sectionTitle: { color: AVIRA_COLORS.platinum, ...AVIRA_TYPE.monoMD, fontSize: 10, letterSpacing: 1.4, marginTop: 2 },
  deviceRow: { flexDirection: "row", gap: 8 },
  deviceChip: { backgroundColor: AVIRA_COLORS.carbonFiber, borderColor: AVIRA_COLORS.graphite, borderRadius: 14, borderWidth: 1, flex: 1, padding: 12 },
  deviceChipActive: { backgroundColor: AVIRA_COLORS.graphite, borderColor: AVIRA_COLORS.platinum },
  deviceLabel: { color: AVIRA_COLORS.pearl, ...AVIRA_TYPE.bodyMD, fontSize: 13 },
  deviceLabelActive: { color: AVIRA_COLORS.porcelain },
  deviceRatio: { color: AVIRA_COLORS.muted, ...AVIRA_TYPE.monoMD, fontSize: 9, marginTop: 4 },
  toolGrid: { flexDirection: "row", flexWrap: "wrap", gap: 9 },
  toolButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.carbonFiber, borderColor: AVIRA_COLORS.graphite, borderRadius: 16, borderWidth: 1, gap: 8, minHeight: 78, padding: 12, width: "48%" },
  toolButtonActive: { borderColor: AVIRA_COLORS.platinum },
  toolButtonDisabled: { opacity: 0.5 },
  toolLabel: { color: AVIRA_COLORS.pearl, ...AVIRA_TYPE.bodyMD, fontSize: 12 },
  activeDot: { backgroundColor: AVIRA_COLORS.success, borderRadius: 3, height: 5, position: "absolute", right: 10, top: 10, width: 5 },
  statusCard: { backgroundColor: AVIRA_COLORS.carbonFiber, borderColor: AVIRA_COLORS.graphite, borderRadius: 18, borderWidth: 1, flexDirection: "row", gap: 11, padding: 14 },
  statusIcon: { alignItems: "center", backgroundColor: "#1A3028", borderRadius: 11, height: 34, justifyContent: "center", width: 34 },
  statusCopy: { flex: 1, gap: 4 },
  statusTitle: { color: AVIRA_COLORS.porcelain, ...AVIRA_TYPE.bodyMD, fontSize: 13 },
  statusBody: { color: AVIRA_COLORS.muted, ...AVIRA_TYPE.bodyMD, fontSize: 11, lineHeight: 16 },
});
