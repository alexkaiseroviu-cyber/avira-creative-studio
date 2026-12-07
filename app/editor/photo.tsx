import { Ionicons } from "@expo/vector-icons";
import { Image } from "expo-image";
import * as ImagePicker from "expo-image-picker";
import { router } from "expo-router";
import { useCallback, useEffect, useReducer, useRef, useState } from "react";
import { ActivityIndicator, Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { AVIRA_COLORS, AviraAccentGradient, AviraMicroMark } from "@/components/avira-brand";
import { useAviraFeedback } from "@/components/avira-feedback";
import { VectraProductStamp } from "@/components/vectra-brand";
import { ScreenContainer } from "@/components/screen-container";
import { AVIRA_TYPE } from "@/constants/typography";
import {
  createPhotoDocument,
  photoReducer,
  getPresetAdjustments,
  type PhotoAdjustmentKey,
  type PhotoCropPreset,
  type PhotoPreset,
} from "@/features/photo/model";
import { getPhotoEngine } from "@/features/photo/engine";

type PhotoTool = "light" | "color" | "detail" | "crop" | "history";
type ControlDefinition = { key: PhotoAdjustmentKey; label: string; detail: string };

const tools: { key: PhotoTool; label: string; icon: keyof typeof Ionicons.glyphMap }[] = [
  { key: "light", label: "Light", icon: "sunny-outline" },
  { key: "color", label: "Color", icon: "color-palette-outline" },
  { key: "detail", label: "Detail", icon: "options-outline" },
  { key: "crop", label: "Crop", icon: "crop-outline" },
  { key: "history", label: "History", icon: "time-outline" },
];

const lightControls: ControlDefinition[] = [
  { key: "exposure", label: "Exposure", detail: "Stops" },
  { key: "contrast", label: "Contrast", detail: "Separation" },
  { key: "highlights", label: "Highlights", detail: "Bright recovery" },
  { key: "shadows", label: "Shadows", detail: "Dark lift" },
  { key: "whites", label: "Whites", detail: "White point" },
  { key: "blacks", label: "Blacks", detail: "Black point" },
  { key: "brightness", label: "Brightness", detail: "Midtone bias" },
];

const colorControls: ControlDefinition[] = [
  { key: "temperature", label: "Temp", detail: "Warm / cool" },
  { key: "tint", label: "Tint", detail: "Green / magenta" },
  { key: "vibrance", label: "Vibrance", detail: "Smart saturation" },
  { key: "saturation", label: "Saturation", detail: "Global intensity" },
];

const detailControls: ControlDefinition[] = [
  { key: "clarity", label: "Clarity", detail: "Structure" },
  { key: "texture", label: "Texture", detail: "Fine detail" },
  { key: "dehaze", label: "Dehaze", detail: "Atmosphere" },
  { key: "sharpen", label: "Sharpen", detail: "Edges" },
  { key: "vignette", label: "Vignette", detail: "Edge darken" },
  { key: "grain", label: "Grain", detail: "Film texture" },
];

const presets: { key: PhotoPreset; label: string; description: string }[] = [
  { key: "original", label: "Original", description: "As captured" },
  { key: "cinema", label: "Cinema", description: "Deep contrast" },
  { key: "mono", label: "Mono", description: "Silver tone" },
  { key: "warm", label: "Warm", description: "Golden hour" },
];

const cropPresets: { key: PhotoCropPreset; label: string; ratio: string }[] = [
  { key: "original", label: "Original", ratio: "—" },
  { key: "square", label: "Square", ratio: "1:1" },
  { key: "portrait", label: "Portrait", ratio: "4:5" },
  { key: "landscape", label: "Landscape", ratio: "16:9" },
  { key: "free", label: "Free", ratio: "Custom" },
];

function SectionHeading({ eyebrow, title, action, onAction }: { eyebrow: string; title: string; action?: string; onAction?: () => void }) {
  return (
    <View style={styles.sectionHeading}>
      <View>
        <Text style={styles.sectionEyebrow}>{eyebrow}</Text>
        <Text style={styles.sectionTitle}>{title}</Text>
      </View>
      {action && onAction ? (
        <Pressable onPress={onAction} hitSlop={10}><Text style={styles.sectionAction}>{action}</Text></Pressable>
      ) : null}
    </View>
  );
}

function AdjustmentRow({
  control, value, onChange, onCommit,
}: { control: ControlDefinition; value: number; onChange: (next: number) => void; onCommit: () => void }) {
  const fill = `${Math.max(0, Math.min(100, 50 + value / 2))}%`;
  return (
    <View style={styles.adjustmentRow}>
      <View style={styles.adjustmentCopy}>
        <Text style={styles.adjustmentLabel}>{control.label}</Text>
        <Text style={styles.adjustmentDetail}>{control.detail}</Text>
      </View>
      <View style={styles.adjustmentControls}>
        <Pressable style={styles.stepButton} onPress={() => { onChange(value - 5); onCommit(); }}>
          <Ionicons name="remove" size={16} color={AVIRA_COLORS.ivory} />
        </Pressable>
        <View style={styles.valueTrack}><View style={[styles.valueFill, { width: fill }]} /><View style={styles.valueCenter} /></View>
        <Pressable style={styles.stepButton} onPress={() => { onChange(value + 5); onCommit(); }}>
          <Ionicons name="add" size={16} color={AVIRA_COLORS.ivory} />
        </Pressable>
        <Text style={styles.value}>{value > 0 ? "+" : ""}{value}</Text>
      </View>
    </View>
  );
}

export default function PhotoEditorScreen() {
  const [document, dispatch] = useReducer(photoReducer, undefined, () => createPhotoDocument());
  const [tool, setTool] = useState<PhotoTool>("light");
  const [previewUri, setPreviewUri] = useState<string | null>(null);
  const [showOriginal, setShowOriginal] = useState(false);
  const [rendering, setRendering] = useState(false);
  const [nativeReady, setNativeReady] = useState(false);
  const [status, setStatus] = useState("Import a photo to begin");
  const feedback = useAviraFeedback();
  const renderGen = useRef(0);

  useEffect(() => {
    getPhotoEngine().getCapabilities().then((c) => {
      setNativeReady(c.preview);
      if (!c.preview) setStatus("Native preview unavailable — source shown");
    }).catch(() => setNativeReady(false));
  }, []);

  const refreshPreview = useCallback(async () => {
    if (!document.sourceUri || !nativeReady) {
      setPreviewUri(document.sourceUri ?? null);
      return;
    }
    const gen = ++renderGen.current;
    setRendering(true);
    try {
      const result = await getPhotoEngine().renderPreview({ document, quality: "preview", maxDimension: 1600 });
      if (gen === renderGen.current) {
        setPreviewUri(result.uri);
        setStatus(`Preview ${result.width}×${result.height}`);
      }
    } catch (e) {
      if (gen === renderGen.current) {
        setPreviewUri(document.sourceUri);
        setStatus(e instanceof Error ? e.message : "Preview failed");
      }
    } finally {
      if (gen === renderGen.current) setRendering(false);
    }
  }, [document, nativeReady]);

  useEffect(() => {
    const t = setTimeout(() => { void refreshPreview(); }, 120);
    return () => clearTimeout(t);
  }, [refreshPreview]);

  const setAdjustment = (key: PhotoAdjustmentKey, value: number) => {
    feedback.trigger("select");
    dispatch({ type: "ADJUSTMENT_SET", key, value });
  };
  const commitGroup = (label: string) => dispatch({ type: "GROUPED_COMMIT", label });

  const applyPreset = (preset: PhotoPreset) => {
    feedback.trigger("select");
    dispatch({ type: "PRESET_APPLY", name: preset, adjustments: getPresetAdjustments(preset) });
  };

  const importPhoto = async () => {
    feedback.trigger("tap");
    try {
      const result = await ImagePicker.launchImageLibraryAsync({ mediaTypes: ["images"], allowsEditing: false, quality: 1 });
      if (result.canceled || !result.assets[0]?.uri) return;
      const asset = result.assets[0];
      dispatch({ type: "SOURCE_SELECTED", uri: asset.uri, width: asset.width, height: asset.height });
      setStatus("Source loaded");
      feedback.trigger("success");
    } catch {
      feedback.trigger("error");
      setStatus("Import failed");
    }
  };

  const exportPhoto = async () => {
    if (!document.sourceUri) return;
    feedback.trigger("tap");
    setStatus("Exporting…");
    try {
      const engine = getPhotoEngine();
      const caps = await engine.getCapabilities();
      if (!caps.fullResolution) {
        setStatus("Export requires a development build with native photo module");
        feedback.trigger("error");
        return;
      }
      const out = `${document.sourceUri.replace(/\.[^.]+$/, "")}-avira-edit.jpg`;
      const result = await engine.exportImage(document, { format: "jpeg", quality: 0.92, colorSpace: "srgb" }, out);
      setStatus(`Exported ${result.width}×${result.height} · ${Math.round(result.bytes / 1024)} KB`);
      feedback.trigger("success");
    } catch (e) {
      setStatus(e instanceof Error ? e.message : "Export failed");
      feedback.trigger("error");
    }
  };

  const displayUri = showOriginal ? document.sourceUri : previewUri ?? document.sourceUri;
  const previewRatio =
    document.crop.preset === "square" ? 1
      : document.crop.preset === "portrait" ? 0.8
        : document.crop.preset === "landscape" ? 16 / 9
          : document.sourceWidth && document.sourceHeight
            ? document.sourceWidth / document.sourceHeight
            : 1.5;

  return (
    <ScreenContainer edges={["top", "left", "right", "bottom"]} style={styles.screen}>
      <View style={styles.header}>
        <Pressable accessibilityLabel="Close photo editor" onPress={() => router.back()} hitSlop={12} style={styles.iconButton}>
          <Ionicons name="close" size={22} color={AVIRA_COLORS.ivory} />
        </Pressable>
        <View style={styles.headerTitle}>
          <AviraMicroMark size={22} color={AVIRA_COLORS.platinum} pupil={AVIRA_COLORS.ivory} />
          <View>
            <Text style={styles.headerKicker}>A.V.I.R.A. / PHOTO</Text>
            <Text style={styles.headerDocument}>{document.title}</Text>
          </View>
        </View>
        <Pressable accessibilityLabel="Import photo" style={styles.importButton} onPress={importPhoto}>
          <Ionicons name="image-outline" size={15} color={AVIRA_COLORS.ivory} />
          <Text style={styles.importText}>{document.sourceUri ? "Replace" : "Import"}</Text>
        </Pressable>
        <Pressable accessibilityLabel="Export photo" style={styles.exportButton} onPress={exportPhoto}>
          <AviraAccentGradient />
          <Ionicons name="download-outline" size={15} color={AVIRA_COLORS.obsidian} />
          <Text style={styles.exportText}>Export</Text>
        </Pressable>
      </View>

      <ScrollView contentContainerStyle={styles.content} showsVerticalScrollIndicator={false}>
        <View style={styles.contextRow}>
          <View>
            <Text style={styles.eyebrow}>PHOTO STUDIO / NON-DESTRUCTIVE</Text>
            <Text style={styles.title}>Shape the light.</Text>
          </View>
          <VectraProductStamp compact light />
        </View>

        <View style={styles.canvasShell}>
          <View style={[styles.canvas, { aspectRatio: previewRatio }]}>
            {displayUri ? (
              <Image source={{ uri: displayUri }} contentFit="contain" transition={100} style={styles.sourceImage} />
            ) : (
              <View style={styles.emptyCanvas}>
                <Ionicons name="image-outline" size={36} color={AVIRA_COLORS.mutedOnDark} />
                <Text style={styles.emptyText}>Import a photograph</Text>
              </View>
            )}
            {rendering ? (
              <View style={styles.renderBadge}><ActivityIndicator size="small" color={AVIRA_COLORS.obsidian} /></View>
            ) : null}
            <Pressable style={styles.compareButton} onPressIn={() => setShowOriginal(true)} onPressOut={() => setShowOriginal(false)}>
              <Text style={styles.compareText}>{showOriginal ? "ORIGINAL" : "EDITED"}</Text>
            </Pressable>
          </View>
          <View style={styles.canvasRail}>
            <Text style={styles.railLabel}>{nativeReady ? "NATIVE PREVIEW" : "SOURCE ONLY"}</Text>
            <Text style={styles.railValue}>{status}</Text>
          </View>
        </View>

        <View style={styles.toolRail} accessibilityRole="tablist">
          {tools.map((item) => {
            const active = tool === item.key;
            return (
              <Pressable key={item.key} accessibilityRole="tab" accessibilityState={{ selected: active }}
                style={[styles.toolTab, active && styles.toolTabActive]}
                onPress={() => { feedback.trigger("select"); setTool(item.key); }}>
                <Ionicons name={item.icon} size={16} color={active ? AVIRA_COLORS.obsidian : AVIRA_COLORS.mutedOnDark} />
                <Text style={[styles.toolLabel, active && styles.toolLabelActive]}>{item.label}</Text>
              </Pressable>
            );
          })}
        </View>

        {tool === "light" ? (
          <View style={styles.panel}>
            <SectionHeading eyebrow="TONAL RANGE" title="Light" action="Reset" onAction={() => dispatch({ type: "RESET" })} />
            <View style={styles.controlGroup}>
              {lightControls.map((control) => (
                <AdjustmentRow key={control.key} control={control} value={document.adjustments[control.key]}
                  onChange={(v) => setAdjustment(control.key, v)} onCommit={() => commitGroup(control.label)} />
              ))}
            </View>
          </View>
        ) : null}

        {tool === "color" ? (
          <View style={styles.panel}>
            <SectionHeading eyebrow="COLOUR GRADE" title="Color" />
            <View style={styles.controlGroup}>
              {colorControls.map((control) => (
                <AdjustmentRow key={control.key} control={control} value={document.adjustments[control.key]}
                  onChange={(v) => setAdjustment(control.key, v)} onCommit={() => commitGroup(control.label)} />
              ))}
            </View>
            <SectionHeading eyebrow="LOOKS" title="Presets" />
            <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.filterRow}>
              {presets.map((preset) => (
                <Pressable key={preset.key} style={[styles.filterCard, document.activePreset === preset.key && styles.filterCardActive]} onPress={() => applyPreset(preset.key)}>
                  <Text style={styles.filterLabel}>{preset.label}</Text>
                  <Text style={styles.filterDescription}>{preset.description}</Text>
                </Pressable>
              ))}
            </ScrollView>
          </View>
        ) : null}

        {tool === "detail" ? (
          <View style={styles.panel}>
            <SectionHeading eyebrow="STRUCTURE" title="Detail" />
            <View style={styles.controlGroup}>
              {detailControls.map((control) => (
                <AdjustmentRow key={control.key} control={control} value={document.adjustments[control.key]}
                  onChange={(v) => setAdjustment(control.key, v)} onCommit={() => commitGroup(control.label)} />
              ))}
            </View>
          </View>
        ) : null}

        {tool === "crop" ? (
          <View style={styles.panel}>
            <SectionHeading eyebrow="COMPOSITION" title="Frame" action="Reset" onAction={() => dispatch({ type: "CROP_PRESET", preset: "original" })} />
            <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.cropRow}>
              {cropPresets.map((preset) => (
                <Pressable key={preset.key} style={[styles.cropOption, document.crop.preset === preset.key && styles.cropOptionActive]}
                  onPress={() => { feedback.trigger("select"); dispatch({ type: "CROP_PRESET", preset: preset.key }); commitGroup(`Crop ${preset.label}`); }}>
                  <Text style={styles.cropRatio}>{preset.ratio}</Text>
                  <Text style={styles.cropLabel}>{preset.label}</Text>
                </Pressable>
              ))}
            </ScrollView>
            <View style={styles.cropActions}>
              <Pressable style={styles.cropAction} onPress={() => { dispatch({ type: "ROTATE", degrees: -90 }); commitGroup("Rotate left"); }}>
                <Ionicons name="arrow-undo-outline" size={18} color={AVIRA_COLORS.ivory} /><Text style={styles.cropActionText}>Rotate left</Text>
              </Pressable>
              <Pressable style={styles.cropAction} onPress={() => { dispatch({ type: "FLIP", axis: "horizontal" }); commitGroup("Flip H"); }}>
                <Ionicons name="swap-horizontal-outline" size={18} color={AVIRA_COLORS.ivory} /><Text style={styles.cropActionText}>Flip H</Text>
              </Pressable>
              <Pressable style={styles.cropAction} onPress={() => { dispatch({ type: "ROTATE", degrees: 90 }); commitGroup("Rotate right"); }}>
                <Ionicons name="arrow-redo-outline" size={18} color={AVIRA_COLORS.ivory} /><Text style={styles.cropActionText}>Rotate right</Text>
              </Pressable>
            </View>
          </View>
        ) : null}

        {tool === "history" ? (
          <View style={styles.panel}>
            <SectionHeading eyebrow="SESSION" title="History" />
            <View style={styles.historyActions}>
              <Pressable style={styles.cropAction} onPress={() => dispatch({ type: "HISTORY_UNDO" })}>
                <Ionicons name="arrow-undo" size={18} color={AVIRA_COLORS.ivory} /><Text style={styles.cropActionText}>Undo</Text>
              </Pressable>
              <Pressable style={styles.cropAction} onPress={() => dispatch({ type: "HISTORY_REDO" })}>
                <Ionicons name="arrow-redo" size={18} color={AVIRA_COLORS.ivory} /><Text style={styles.cropActionText}>Redo</Text>
              </Pressable>
              <Pressable style={styles.cropAction} onPress={() => dispatch({ type: "SNAPSHOT_CREATE", name: `Snapshot ${document.snapshots.length + 1}` })}>
                <Ionicons name="bookmark-outline" size={18} color={AVIRA_COLORS.ivory} /><Text style={styles.cropActionText}>Snapshot</Text>
              </Pressable>
            </View>
            {document.history.length === 0 ? (
              <Text style={styles.panelIntro}>No history yet. Adjustments commit when you release a control.</Text>
            ) : (
              document.history.map((entry, index) => (
                <View key={entry.id} style={[styles.historyRow, index === document.historyIndex && styles.historyRowActive]}>
                  <Text style={styles.historyLabel}>{entry.label}</Text>
                  <Text style={styles.historyTime}>{new Date(entry.timestamp).toLocaleTimeString()}</Text>
                </View>
              ))
            )}
          </View>
        ) : null}

        <View style={styles.footerRow}>
          <Text style={styles.footer}>REV {String(document.revision).padStart(3, "0")} · NON-DESTRUCTIVE</Text>
          <Text style={styles.footer}>VECTRA SIGNAL</Text>
        </View>
      </ScrollView>
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  screen: { backgroundColor: AVIRA_COLORS.obsidian },
  header: { minHeight: 68, paddingHorizontal: 16, flexDirection: "row", alignItems: "center", justifyContent: "space-between", borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: AVIRA_COLORS.nightBorder },
  iconButton: { width: 44, height: 44, alignItems: "center", justifyContent: "center" },
  headerTitle: { flexDirection: "row", alignItems: "center", gap: 8, flexGrow: 1, flexShrink: 1, minWidth: 0, marginLeft: 4 },
  headerKicker: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.platinum, letterSpacing: 1.35 },
  headerDocument: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.mutedOnDark, marginTop: 2 },
  importButton: { minHeight: 40, flexShrink: 0, paddingHorizontal: 10, borderRadius: 13, borderWidth: 1, borderColor: AVIRA_COLORS.platinum, flexDirection: "row", alignItems: "center", gap: 5 },
  importText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.ivory, fontSize: 11 },
  exportButton: { minHeight: 42, flexShrink: 0, paddingHorizontal: 13, borderRadius: 14, overflow: "hidden", flexDirection: "row", alignItems: "center", gap: 6 },
  exportText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.obsidian, letterSpacing: 0.4 },
  content: { padding: 16, paddingBottom: 48, gap: 18 },
  contextRow: { flexDirection: "row", justifyContent: "space-between", alignItems: "flex-end", paddingTop: 4 },
  eyebrow: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark, letterSpacing: 1.6 },
  title: { ...AVIRA_TYPE.displayLG, color: AVIRA_COLORS.ivory, fontSize: 31, marginTop: 5 },
  canvasShell: { borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, borderRadius: 22, padding: 8, backgroundColor: AVIRA_COLORS.carbonFiber, overflow: "hidden" },
  canvas: { width: "100%", maxHeight: 380, minHeight: 240, borderRadius: 16, overflow: "hidden", position: "relative", backgroundColor: "#0a0c0e", justifyContent: "center" },
  sourceImage: { ...StyleSheet.absoluteFillObject, width: "100%", height: "100%" },
  emptyCanvas: { flex: 1, alignItems: "center", justifyContent: "center", gap: 10 },
  emptyText: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.mutedOnDark },
  renderBadge: { position: "absolute", top: 12, right: 12, backgroundColor: AVIRA_COLORS.ivory, borderRadius: 12, padding: 6 },
  compareButton: { position: "absolute", bottom: 12, left: 12, paddingHorizontal: 10, paddingVertical: 6, borderRadius: 10, backgroundColor: "rgba(0,0,0,0.55)", borderWidth: 1, borderColor: "rgba(244,240,232,0.25)" },
  compareText: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.ivory, letterSpacing: 1.2 },
  canvasRail: { flexDirection: "row", justifyContent: "space-between", paddingHorizontal: 3, paddingTop: 9 },
  railLabel: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.platinum, letterSpacing: 1.2 },
  railValue: { ...AVIRA_TYPE.monoMD, color: AVIRA_COLORS.mutedOnDark, fontSize: 10, maxWidth: "60%", textAlign: "right" },
  toolRail: { flexDirection: "row", gap: 4, padding: 5, borderRadius: 17, backgroundColor: AVIRA_COLORS.carbonFiber, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder },
  toolTab: { flex: 1, minHeight: 46, borderRadius: 12, alignItems: "center", justifyContent: "center", gap: 2 },
  toolTabActive: { backgroundColor: AVIRA_COLORS.ivory },
  toolLabel: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.mutedOnDark, fontSize: 10 },
  toolLabelActive: { color: AVIRA_COLORS.obsidian },
  panel: { gap: 14 },
  sectionHeading: { flexDirection: "row", justifyContent: "space-between", alignItems: "flex-end" },
  sectionEyebrow: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark, letterSpacing: 1.4 },
  sectionTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.ivory, fontSize: 20, marginTop: 4 },
  sectionAction: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.platinum, letterSpacing: 0.4, paddingVertical: 8 },
  controlGroup: { borderRadius: 18, padding: 14, backgroundColor: AVIRA_COLORS.carbonFiber, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, gap: 17 },
  adjustmentRow: { gap: 9 },
  adjustmentCopy: { flexDirection: "row", justifyContent: "space-between", alignItems: "baseline" },
  adjustmentLabel: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.ivory, fontWeight: "700" },
  adjustmentDetail: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark },
  adjustmentControls: { flexDirection: "row", alignItems: "center", gap: 8 },
  stepButton: { width: 34, height: 34, borderRadius: 10, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, alignItems: "center", justifyContent: "center", backgroundColor: AVIRA_COLORS.obsidian },
  valueTrack: { flex: 1, height: 6, borderRadius: 3, backgroundColor: AVIRA_COLORS.nightBorder, overflow: "hidden", position: "relative" },
  valueFill: { height: "100%", backgroundColor: AVIRA_COLORS.platinum },
  valueCenter: { position: "absolute", left: "50%", top: 0, bottom: 0, width: 1, backgroundColor: AVIRA_COLORS.ivory },
  value: { ...AVIRA_TYPE.monoMD, color: AVIRA_COLORS.ivory, width: 42, textAlign: "right", fontSize: 12 },
  filterRow: { gap: 10, paddingVertical: 4 },
  filterCard: { width: 110, borderRadius: 14, padding: 12, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, backgroundColor: AVIRA_COLORS.carbonFiber, gap: 4 },
  filterCardActive: { borderColor: AVIRA_COLORS.platinum },
  filterLabel: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.ivory },
  filterDescription: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark },
  cropRow: { gap: 10 },
  cropOption: { width: 88, borderRadius: 14, paddingVertical: 12, alignItems: "center", borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, backgroundColor: AVIRA_COLORS.carbonFiber, gap: 4 },
  cropOptionActive: { borderColor: AVIRA_COLORS.platinum },
  cropRatio: { ...AVIRA_TYPE.monoMD, color: AVIRA_COLORS.platinum, fontSize: 12 },
  cropLabel: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.ivory, fontSize: 11 },
  cropActions: { flexDirection: "row", gap: 10 },
  historyActions: { flexDirection: "row", gap: 10 },
  cropAction: { flex: 1, minHeight: 48, borderRadius: 14, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, backgroundColor: AVIRA_COLORS.carbonFiber, alignItems: "center", justifyContent: "center", flexDirection: "row", gap: 8 },
  cropActionText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.ivory },
  panelIntro: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.mutedOnDark },
  historyRow: { flexDirection: "row", justifyContent: "space-between", paddingVertical: 10, paddingHorizontal: 12, borderRadius: 12, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder },
  historyRowActive: { borderColor: AVIRA_COLORS.platinum },
  historyLabel: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.ivory },
  historyTime: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark },
  footerRow: { flexDirection: "row", justifyContent: "space-between", paddingTop: 8 },
  footer: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark, letterSpacing: 1.1 },
});
