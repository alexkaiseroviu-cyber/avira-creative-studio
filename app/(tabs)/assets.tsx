import { Ionicons } from "@expo/vector-icons";
import { useReducer, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { AVIRA_COLORS } from "@/components/avira-brand";
import { AviraMotionIcon } from "@/components/avira-icons";
import { useAviraFeedback } from "@/components/avira-feedback";
import { ScreenContainer } from "@/components/screen-container";
import { AVIRA_TYPE } from "@/constants/typography";
import { createMediaLibraryDocument, createPendingAsset, mediaLibraryReducer } from "@/features/media/assets";
import { captureMedia, expoNativeMediaImportAdapter, pickAudioDocuments } from "@/features/media/native-import";

const items = [
  ["Media Import", "Local photos, video, and audio with proxy-ready metadata", "timeline"],
  ["Templates", "Layout systems and ready-to-edit designs", "timeline"],
  ["Stickers", "Expressive marks and illustrations", "ai"],
  ["Audio", "Music, beats, and sound effects", "timeline"],
  ["Presets", "Color, effects, and motion recipes", "crop"],
] as const;

export default function AssetsScreen() {
  const feedback = useAviraFeedback();
  const [library, dispatch] = useReducer(mediaLibraryReducer, undefined, createMediaLibraryDocument);
  const [importing, setImporting] = useState(false);

  const importMedia = async () => {
    if (importing) return;
    setImporting(true);
    feedback.trigger("tap");
    try {
      const picked = await expoNativeMediaImportAdapter.pickMedia();
      for (const item of picked) {
        const pending = createPendingAsset(item);
        dispatch({ type: "IMPORT_QUEUED", asset: pending });
        dispatch({ type: "IMPORT_COMPLETED", assetId: pending.id, uri: item.uri, metadata: item });
      }
      if (picked.length > 0) feedback.trigger("success");
    } finally {
      setImporting(false);
    }
  };

  const importAudio = async () => {
    if (importing) return;
    setImporting(true);
    feedback.trigger("tap");
    try {
      const picked = await pickAudioDocuments();
      for (const item of picked) {
        const pending = createPendingAsset(item);
        dispatch({ type: "IMPORT_QUEUED", asset: pending });
        dispatch({ type: "IMPORT_COMPLETED", assetId: pending.id, uri: item.uri, metadata: item });
      }
      if (picked.length > 0) feedback.trigger("success");
    } finally {
      setImporting(false);
    }
  };

  const capture = async () => {
    if (importing) return;
    setImporting(true);
    feedback.trigger("tap");
    try {
      const picked = await captureMedia();
      for (const item of picked) {
        const pending = createPendingAsset(item);
        dispatch({ type: "IMPORT_QUEUED", asset: pending });
        dispatch({ type: "IMPORT_COMPLETED", assetId: pending.id, uri: item.uri, metadata: item });
      }
      if (picked.length > 0) feedback.trigger("success");
    } finally {
      setImporting(false);
    }
  };

  return <ScreenContainer style={styles.screen}><ScrollView contentContainerStyle={styles.content} showsVerticalScrollIndicator={false}><Text style={styles.eyebrow}>CREATIVE LIBRARY</Text><View style={styles.titleRow}><View style={styles.titleCopy}><Text style={styles.title}>Assets</Text><Text style={styles.subtitle}>Everything you need to make the next idea feel finished.</Text></View><View style={styles.assetCount}><Text style={styles.assetCountValue}>{library.assets.length}</Text><Text style={styles.assetCountLabel}>LOCAL</Text></View></View><View style={styles.importPanel}><View style={styles.importIcon}><Ionicons color={AVIRA_COLORS.platinum} name="cloud-upload-outline" size={22} /></View><View style={styles.importCopy}><Text style={styles.importTitle}>{importing ? "Importing locally…" : "Bring in media"}</Text><Text style={styles.importDetail}>Photos, video, and audio stay available offline.</Text></View><Pressable accessibilityRole="button" accessibilityLabel="Open camera" disabled={importing} onPress={capture} style={styles.cameraButton}><Ionicons color={AVIRA_COLORS.platinum} name="camera-outline" size={20} /></Pressable><Pressable accessibilityRole="button" accessibilityLabel="Import photos and videos" disabled={importing} onPress={importMedia} style={styles.importButton}><Ionicons color={AVIRA_COLORS.obsidian} name="add" size={22} /></Pressable></View><Pressable disabled={importing} onPress={importAudio} style={styles.audioButton}><Ionicons color={AVIRA_COLORS.obsidian} name="musical-notes-outline" size={17} /><Text style={styles.audioButtonText}>Import audio files</Text></Pressable><View style={styles.grid}>{items.map(([title, detail, icon]) => <View key={title} style={styles.card}><AviraMotionIcon kind={icon} size={48} /><Text style={styles.cardTitle}>{title}</Text><Text style={styles.cardDetail}>{detail}</Text></View>)}</View><View style={styles.status}><Ionicons color={AVIRA_COLORS.success} name="checkmark-circle-outline" size={18} /><Text style={styles.statusText}>{library.assets.length > 0 ? `${library.assets.length} media item${library.assets.length === 1 ? "" : "s"} ready for editing.` : "Native import boundary ready for camera, picker, and proxy generation."}</Text></View></ScrollView></ScreenContainer>;
}

const styles = StyleSheet.create({ screen: { backgroundColor: AVIRA_COLORS.paper }, content: { padding: 22, paddingBottom: 38, paddingTop: 30 }, eyebrow: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.muted }, titleRow: { alignItems: "flex-end", flexDirection: "row", justifyContent: "space-between", marginTop: 8 }, titleCopy: { flex: 1 }, title: { ...AVIRA_TYPE.displayXL, color: AVIRA_COLORS.obsidian }, subtitle: { ...AVIRA_TYPE.bodyLG, color: AVIRA_COLORS.muted, marginTop: 10 }, assetCount: { alignItems: "flex-end", paddingBottom: 3 }, assetCountValue: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian, fontSize: 22 }, assetCountLabel: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, marginTop: 2 }, importPanel: { alignItems: "center", backgroundColor: AVIRA_COLORS.obsidian, borderRadius: 20, flexDirection: "row", gap: 10, marginTop: 24, padding: 14 }, importIcon: { alignItems: "center", backgroundColor: AVIRA_COLORS.graphite, borderRadius: 13, height: 42, justifyContent: "center", width: 42 }, importCopy: { flex: 1 }, importTitle: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.pearl, fontWeight: "700" }, importDetail: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.platinum, letterSpacing: 0.2, marginTop: 3 }, cameraButton: { alignItems: "center", borderColor: AVIRA_COLORS.platinum, borderRadius: 15, borderWidth: 1, height: 44, justifyContent: "center", width: 44 }, importButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.platinum, borderRadius: 15, height: 44, justifyContent: "center", width: 44 }, audioButton: { alignItems: "center", alignSelf: "flex-start", backgroundColor: AVIRA_COLORS.platinum, borderRadius: 14, flexDirection: "row", gap: 7, marginTop: 10, paddingHorizontal: 13, paddingVertical: 10 }, audioButtonText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.obsidian, letterSpacing: 0.4 }, grid: { flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 24 }, card: { backgroundColor: AVIRA_COLORS.surface, borderColor: AVIRA_COLORS.border, borderRadius: 20, borderWidth: 1, minHeight: 155, padding: 17, width: "48%" }, cardTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian, fontSize: 16, marginTop: 22 }, cardDetail: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, marginTop: 6 }, status: { alignItems: "center", backgroundColor: AVIRA_COLORS.surface, borderColor: AVIRA_COLORS.border, borderRadius: 16, borderWidth: 1, flexDirection: "row", gap: 8, marginTop: 20, padding: 13 }, statusText: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, flex: 1, fontSize: 12 }, });
