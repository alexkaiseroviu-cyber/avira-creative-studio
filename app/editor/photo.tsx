import { Ionicons } from "@expo/vector-icons";
import { router } from "expo-router";
import { useReducer, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { AVIRA_COLORS, AviraMicroMark } from "@/components/avira-brand";
import { VectraProductStamp } from "@/components/vectra-brand";
import { ScreenContainer } from "@/components/screen-container";
import { AVIRA_TYPE } from "@/constants/typography";
import { createPhotoDocument, photoReducer, type PhotoAdjustmentKey, type PhotoPreset } from "@/features/photo/model";

const adjustments: { key: PhotoAdjustmentKey; label: string }[] = [
  { key: "exposure", label: "Exposure" },
  { key: "brightness", label: "Brightness" },
  { key: "contrast", label: "Contrast" },
  { key: "saturation", label: "Saturation" },
  { key: "warmth", label: "Warmth" },
];
const presets: { key: PhotoPreset; label: string }[] = [
  { key: "original", label: "Original" },
  { key: "cinema", label: "Cinema" },
  { key: "mono", label: "Mono" },
  { key: "warm", label: "Warm" },
];

export default function PhotoEditorScreen() {
  const [document, dispatch] = useReducer(photoReducer, undefined, () => createPhotoDocument());
  const [applied, setApplied] = useState(false);
  const adjust = (key: PhotoAdjustmentKey, delta: number) => {
    setApplied(false);
    dispatch({ type: "ADJUSTMENT_SET", key, value: document.adjustments[key] + delta });
  };
  const setPreset = (preset: PhotoPreset) => {
    setApplied(false);
    dispatch({ type: "PRESET_APPLIED", preset });
  };
  return <ScreenContainer style={styles.screen}>
    <View style={styles.header}><Pressable onPress={() => router.back()} hitSlop={12}><Ionicons name="close" size={24} color={AVIRA_COLORS.obsidian} /></Pressable><View style={styles.headerTitle}><AviraMicroMark size={24} /><Text style={styles.headerText}>A.V.I.R.A. / PHOTO</Text></View><Pressable style={styles.applyButton} onPress={() => { dispatch({ type: "APPLY" }); setApplied(true); }}><Text style={styles.applyText}>{applied ? "Applied" : "Apply"}</Text></Pressable></View>
    <ScrollView contentContainerStyle={styles.content} showsVerticalScrollIndicator={false}>
      <View style={styles.heroRow}><View><Text style={styles.eyebrow}>PHOTO STUDIO</Text><Text style={styles.title}>Shape the light.</Text></View><VectraProductStamp compact /></View>
      <View style={[styles.canvas, { opacity: 0.82 + document.adjustments.exposure / 500 }]}><View style={[styles.sun, { opacity: 0.45 + Math.max(0, document.adjustments.brightness) / 200 }]} /><View style={styles.mountainBack} /><View style={[styles.mountainFront, { opacity: 0.8 + document.adjustments.contrast / 500 }]} /><View style={styles.photoCaption}><Text style={styles.photoTitle}>A.V.I.R.A.</Text><Text style={styles.photoMeta}>{applied ? "ADJUSTMENTS APPLIED" : "NON-DESTRUCTIVE PREVIEW"}</Text></View></View>
      <View style={styles.sectionHeader}><Text style={styles.sectionTitle}>Presets</Text><Text style={styles.revision}>Revision {document.revision}</Text></View>
      <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.presetRow}>{presets.map((preset) => <Pressable key={preset.key} style={[styles.preset, document.adjustments === undefined && null]} onPress={() => setPreset(preset.key)}><View style={[styles.presetSwatch, preset.key === "mono" && styles.monoSwatch, preset.key === "warm" && styles.warmSwatch, preset.key === "cinema" && styles.cinemaSwatch]} /><Text style={styles.presetLabel}>{preset.label}</Text></Pressable>)}</ScrollView>
      <View style={styles.sectionHeader}><Text style={styles.sectionTitle}>Adjustments</Text><Pressable onPress={() => { dispatch({ type: "RESET" }); setApplied(false); }}><Text style={styles.reset}>Reset</Text></Pressable></View>
      <View style={styles.adjustmentCard}>{adjustments.map((item) => <View key={item.key} style={styles.adjustmentRow}><Text style={styles.adjustmentLabel}>{item.label}</Text><View style={styles.adjustmentControls}><Pressable style={styles.stepButton} onPress={() => adjust(item.key, -10)}><Ionicons name="remove" size={16} color={AVIRA_COLORS.obsidian} /></Pressable><View style={styles.valueTrack}><View style={[styles.valueFill, { width: `${Math.max(0, Math.min(100, 50 + document.adjustments[item.key] / 2))}%` }]} /><View style={styles.valueCenter} /></View><Pressable style={styles.stepButton} onPress={() => adjust(item.key, 10)}><Ionicons name="add" size={16} color={AVIRA_COLORS.obsidian} /></Pressable><Text style={styles.value}>{document.adjustments[item.key] > 0 ? "+" : ""}{document.adjustments[item.key]}</Text></View></View>)}</View>
      <Text style={styles.footer}>Offline-first photo adjustments · Local preview · VECTRA SIGNAL parent imprint</Text>
    </ScrollView>
  </ScreenContainer>;
}

const styles = StyleSheet.create({ screen: { backgroundColor: AVIRA_COLORS.paper }, header: { height: 62, paddingHorizontal: 18, flexDirection: "row", alignItems: "center", justifyContent: "space-between", borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: AVIRA_COLORS.border }, headerTitle: { flexDirection: "row", alignItems: "center", gap: 8 }, headerText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.obsidian, letterSpacing: 1 }, applyButton: { backgroundColor: AVIRA_COLORS.obsidian, borderRadius: 999, paddingHorizontal: 14, paddingVertical: 9 }, applyText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.surface, letterSpacing: 0.3 }, content: { padding: 18, paddingBottom: 90, gap: 18 }, heroRow: { flexDirection: "row", justifyContent: "space-between", alignItems: "flex-end" }, eyebrow: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, letterSpacing: 1.6 }, title: { ...AVIRA_TYPE.displayLG, color: AVIRA_COLORS.obsidian, fontSize: 32, marginTop: 6 }, canvas: { height: 350, borderRadius: 24, overflow: "hidden", backgroundColor: "#8EA3B7", position: "relative", justifyContent: "flex-end" }, sun: { position: "absolute", width: 120, height: 120, borderRadius: 60, right: 30, top: 32, backgroundColor: "#F4D29B" }, mountainBack: { position: "absolute", left: -50, right: -20, bottom: 92, height: 180, backgroundColor: "#526878", transform: [{ rotate: "-8deg" }] }, mountainFront: { position: "absolute", left: -70, right: -40, bottom: 20, height: 160, backgroundColor: AVIRA_COLORS.obsidian, transform: [{ rotate: "7deg" }] }, photoCaption: { padding: 18, zIndex: 2 }, photoTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.surface, letterSpacing: 3 }, photoMeta: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.platinum, marginTop: 5, letterSpacing: 1.2 }, sectionHeader: { flexDirection: "row", justifyContent: "space-between", alignItems: "center", marginTop: 2 }, sectionTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian, fontSize: 18 }, revision: { ...AVIRA_TYPE.monoMD, color: AVIRA_COLORS.muted, fontSize: 10 }, presetRow: { gap: 12, paddingVertical: 2 }, preset: { width: 78, gap: 7 }, presetSwatch: { width: 78, height: 58, borderRadius: 12, backgroundColor: "#8EA3B7", borderWidth: 2, borderColor: AVIRA_COLORS.platinum }, monoSwatch: { backgroundColor: "#7A7D7F" }, warmSwatch: { backgroundColor: "#C59B6C" }, cinemaSwatch: { backgroundColor: "#37495A" }, presetLabel: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.obsidian, textAlign: "center", letterSpacing: 0.5 }, reset: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.muted, letterSpacing: 0.4 }, adjustmentCard: { padding: 16, borderRadius: 20, borderWidth: 1, borderColor: AVIRA_COLORS.border, backgroundColor: AVIRA_COLORS.surface, gap: 16 }, adjustmentRow: { gap: 8 }, adjustmentLabel: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.obsidian, fontWeight: "700" }, adjustmentControls: { flexDirection: "row", alignItems: "center", gap: 8 }, stepButton: { width: 32, height: 32, borderRadius: 16, alignItems: "center", justifyContent: "center", backgroundColor: AVIRA_COLORS.arctic }, valueTrack: { flex: 1, height: 6, borderRadius: 3, backgroundColor: AVIRA_COLORS.arctic, overflow: "hidden", position: "relative" }, valueFill: { height: 6, backgroundColor: AVIRA_COLORS.obsidian }, valueCenter: { position: "absolute", left: "50%", top: 0, bottom: 0, width: 1, backgroundColor: AVIRA_COLORS.platinum }, value: { ...AVIRA_TYPE.monoMD, color: AVIRA_COLORS.obsidian, width: 34, textAlign: "right" }, footer: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, textAlign: "center", lineHeight: 18, paddingHorizontal: 18, marginTop: 4 } });
