import { Ionicons } from "@expo/vector-icons";
import { Image } from "expo-image";
import * as ImagePicker from "expo-image-picker";
import { router } from "@/lib/navigation/router";
import { useReducer, useState } from "react";
import { Pressable, StyleSheet, Text, View, useWindowDimensions } from "react-native";
import { AVIRA_OLED_COLORS as AVIRA_COLORS, AviraOledAccentGradient, AviraSectorMark } from "@/components/avira-brand";
import { useAviraFeedback } from "@/components/avira-feedback";
import { VectraProductStamp } from "@/components/vectra-brand";
import { ScreenContainer } from "@/components/screen-container";
import { AVIRA_TYPE } from "@/constants/typography";
import {
  createPhotoDocument,
  photoReducer,
  type PhotoAdjustmentKey,
  type PhotoCropPreset,
  type PhotoPreset,
} from "@/features/photo/model";
import { buildPhotoRenderRequest, renderPhotoToFile } from "@/features/photo/render";
import { createPhotoRenderOutputUri } from "@/features/media/paths";
import { saveImageToPhotoLibrary } from "@/features/media/photo-library";

type PhotoTool = "adjust" | "filters" | "crop";

type ControlDefinition = {
  key: PhotoAdjustmentKey;
  label: string;
  detail: string;
};

const tools: { key: PhotoTool; label: string; icon: keyof typeof Ionicons.glyphMap }[] = [
  { key: "adjust", label: "Adjust", icon: "options-outline" },
  { key: "filters", label: "Filters", icon: "color-filter-outline" },
  { key: "crop", label: "Crop", icon: "crop-outline" },
];

const lightControls: ControlDefinition[] = [
  { key: "exposure", label: "Exposure", detail: "Overall light" },
  { key: "brightness", label: "Brightness", detail: "Midtone lift" },
  { key: "contrast", label: "Contrast", detail: "Depth & separation" },
];

const colourControls: ControlDefinition[] = [
  { key: "saturation", label: "Saturation", detail: "Colour intensity" },
  { key: "warmth", label: "Warmth", detail: "Temperature shift" },
];

const presets: { key: PhotoPreset; label: string; description: string }[] = [
  { key: "original", label: "Original", description: "As captured" },
  { key: "cinema", label: "Cinema", description: "Deep contrast" },
  { key: "mono", label: "Mono", description: "Silver tone" },
  { key: "warm", label: "Warm", description: "Golden hour" },
];

const cropPresets: { key: PhotoCropPreset; label: string; ratio: string }[] = [
  { key: "original", label: "Original", ratio: "3:2" },
  { key: "square", label: "Square", ratio: "1:1" },
  { key: "portrait", label: "Portrait", ratio: "4:5" },
  { key: "landscape", label: "Landscape", ratio: "16:9" },
  { key: "free", label: "Free", ratio: "—" },
];

function SectionHeading({ eyebrow, title, action, onAction }: { eyebrow: string; title: string; action?: string; onAction?: () => void }) {
  return (
    <View style={styles.sectionHeading}>
      <View>
        <Text style={styles.sectionEyebrow}>{eyebrow}</Text>
        <Text style={styles.sectionTitle}>{title}</Text>
      </View>
      {action && onAction ? <Pressable onPress={onAction} hitSlop={10}><Text style={styles.sectionAction}>{action}</Text></Pressable> : null}
    </View>
  );
}

function AdjustmentRow({ control, value, onChange }: { control: ControlDefinition; value: number; onChange: (delta: number) => void }) {
  const fill = `${Math.max(0, Math.min(100, 50 + value / 2))}%`;
  return (
    <View style={styles.adjustmentRow}>
      <View style={styles.adjustmentCopy}>
        <Text style={styles.adjustmentLabel}>{control.label}</Text>
        <Text style={styles.adjustmentDetail}>{control.detail}</Text>
      </View>
      <View style={styles.adjustmentControls}>
        <Pressable accessibilityLabel={`Decrease ${control.label}`} style={styles.stepButton} onPress={() => onChange(-10)}><Ionicons name="remove" size={16} color={AVIRA_COLORS.ivory} /></Pressable>
        <View style={styles.valueTrack}><View style={[styles.valueFill, { width: fill }]} /><View style={styles.valueCenter} /></View>
        <Pressable accessibilityLabel={`Increase ${control.label}`} style={styles.stepButton} onPress={() => onChange(10)}><Ionicons name="add" size={16} color={AVIRA_COLORS.ivory} /></Pressable>
        <Text style={styles.value}>{value > 0 ? "+" : ""}{value}</Text>
      </View>
    </View>
  );
}

export default function PhotoEditorScreen() {
  const { height: viewportHeight } = useWindowDimensions();
  const compactViewport = viewportHeight < 760;
  const canvasHeight = Math.max(176, Math.min(250, Math.round(viewportHeight * 0.27)));
  const [document, dispatch] = useReducer(photoReducer, undefined, () => createPhotoDocument());
  const [tool, setTool] = useState<PhotoTool>("adjust");
  const [applied, setApplied] = useState(false);
  const [sourceSize, setSourceSize] = useState<{ width: number; height: number } | null>(null);
  const [renderState, setRenderState] = useState<"idle" | "rendering" | "done" | "error">("idle");
  const [renderMessage, setRenderMessage] = useState<string | null>(null);
  const feedback = useAviraFeedback();

  const adjust = (key: PhotoAdjustmentKey, delta: number) => {
    feedback.trigger("select");
    setApplied(false);
    dispatch({ type: "ADJUSTMENT_SET", key, value: document.adjustments[key] + delta });
  };

  const setPreset = (preset: PhotoPreset) => {
    feedback.trigger("select");
    setApplied(false);
    dispatch({ type: "PRESET_APPLIED", preset });
  };

  const reset = () => {
    feedback.trigger("commit");
    setApplied(false);
    dispatch({ type: "RESET" });
  };

  const importPhoto = async () => {
    feedback.trigger("tap");
    try {
      const result = await ImagePicker.launchImageLibraryAsync({ mediaTypes: ["images"], allowsEditing: false, quality: 1 });
      if (result.canceled || !result.assets[0]?.uri) return;
      const asset = result.assets[0];
      dispatch({ type: "SOURCE_SELECTED", uri: asset.uri });
      setSourceSize(asset.width && asset.height ? { width: asset.width, height: asset.height } : null);
      setApplied(false);
      setRenderState("idle");
      setRenderMessage(null);
      feedback.trigger("success");
    } catch {
      feedback.trigger("error");
    }
  };

  /**
   * Apply is a real render: the document's non-destructive edits are baked
   * into a full-resolution JPEG in durable app storage by the native
   * renderer, then offered to the system photo library. Any failure is
   * reported as-is — the button never claims success without a file.
   */
  const apply = async () => {
    if (!document.sourceUri || !sourceSize) {
      setRenderState("error");
      setRenderMessage("Import a photo first — there is nothing to render yet.");
      feedback.trigger("error");
      return;
    }
    setRenderState("rendering");
    setRenderMessage(null);
    try {
      const request = buildPhotoRenderRequest(document, sourceSize, createPhotoRenderOutputUri(document.id));
      const rendered = await renderPhotoToFile(request);
      dispatch({ type: "APPLY" });
      const library = await saveImageToPhotoLibrary(rendered.outputUri);
      setApplied(true);
      setRenderState("done");
      setRenderMessage(
        library.status === "saved"
          ? `Rendered ${rendered.width}×${rendered.height} JPEG to app storage and saved a copy to your photo library. The original is untouched.`
          : `Rendered ${rendered.width}×${rendered.height} JPEG to app storage. Photo library: ${library.reason}`,
      );
      feedback.trigger("success");
    } catch (error) {
      setRenderState("error");
      setRenderMessage(error instanceof Error ? error.message : "Photo rendering failed.");
      feedback.trigger("error");
    }
  };

  const previewTone = document.activePreset === "mono" ? "#7D8185" : document.activePreset === "warm" ? "#C39A70" : document.activePreset === "cinema" ? "#415467" : "#8EA3B7";
  const previewRatio = document.crop.preset === "square" ? 1 : document.crop.preset === "portrait" ? 0.8 : document.crop.preset === "landscape" ? 1.78 : 1.5;

  return (
    <ScreenContainer edges={["top", "left", "right", "bottom"]} style={styles.screen}>
      <View style={styles.header}>
        <Pressable accessibilityLabel="Close photo editor" onPress={() => router.back()} hitSlop={12} style={styles.iconButton}><Ionicons name="close" size={22} color={AVIRA_COLORS.ivory} /></Pressable>
        <View style={styles.headerTitle}><AviraSectorMark sector="photo" size={30} color={AVIRA_COLORS.platinum} accent={AVIRA_COLORS.ivory} /><View><Text style={styles.headerKicker}>A.V.I.R.A. / PHOTO</Text><Text style={styles.headerDocument}>{document.title}</Text></View></View>
        <Pressable accessibilityLabel="Import photo" style={styles.importButton} onPress={importPhoto}><Ionicons name="image-outline" size={15} color={AVIRA_COLORS.ivory} /><Text style={styles.importText}>{document.sourceUri ? "Replace" : "Import"}</Text></Pressable>
        <Pressable accessibilityLabel="Apply photo adjustments" disabled={renderState === "rendering"} style={styles.exportButton} onPress={() => { void apply(); }}><AviraOledAccentGradient /><Ionicons name={applied ? "checkmark" : "checkmark-circle-outline"} size={15} color={AVIRA_COLORS.obsidian} /><Text style={styles.exportText}>{renderState === "rendering" ? "Rendering" : applied ? "Rendered" : "Apply"}</Text></Pressable>
      </View>

      <View style={[styles.content, compactViewport && styles.contentCompact]}>
        <View style={styles.contextRow}><View><Text style={styles.eyebrow}>PHOTO STUDIO / LOCAL</Text><Text style={styles.title}>Shape the light.</Text></View><VectraProductStamp compact light /></View>

        <View style={styles.canvasShell}>
          <View style={[styles.canvas, { backgroundColor: document.sourceUri ? AVIRA_COLORS.mediaCanvas : previewTone, height: canvasHeight }]}>
            {document.sourceUri ? <Image source={{ uri: document.sourceUri }} contentFit="cover" transition={120} style={[styles.sourceImage, { transform: [{ rotate: `${document.crop.rotation}deg` }, { scale: document.crop.zoom }] }]} /> : <>
              <View style={[styles.sun, { opacity: 0.38 + Math.max(0, document.adjustments.brightness) / 180 }]} />
              <View style={[styles.mountainBack, { opacity: 0.64 + document.adjustments.saturation / 400 }]} />
              <View style={[styles.mountainFront, { opacity: 0.74 + document.adjustments.contrast / 420 }]} />
            </>}
            <View style={styles.focusFrame}><View style={styles.focusCornerTL} /><View style={styles.focusCornerTR} /><View style={styles.focusCornerBL} /><View style={styles.focusCornerBR} /></View>
            <View style={styles.canvasMeta}><Text style={styles.canvasTitle}>A.V.I.R.A.</Text><Text style={styles.canvasSub}>{applied ? "RENDERED / FULL-RESOLUTION JPEG SAVED" : "PREVIEW / IMPORT A PHOTO"}</Text></View>
          </View>
          <View style={styles.canvasRail}><Text style={styles.railLabel}>{document.crop.preset.toUpperCase()}</Text><Text style={styles.railValue}>{document.crop.rotation}° · {document.crop.zoom.toFixed(1)}×</Text></View>
        </View>

        <View style={styles.toolRail} accessibilityRole="tablist">
          {tools.map((item) => {
            const active = tool === item.key;
            return <Pressable key={item.key} accessibilityRole="tab" accessibilityState={{ selected: active }} accessibilityLabel={`${item.label} tools`} style={[styles.toolTab, active && styles.toolTabActive]} onPress={() => { feedback.trigger("select"); setTool(item.key); }}><Ionicons name={item.icon} size={17} color={active ? AVIRA_COLORS.obsidian : AVIRA_COLORS.mutedOnDark} /><Text style={[styles.toolLabel, active && styles.toolLabelActive]}>{item.label}</Text></Pressable>;
          })}
        </View>

        {tool === "adjust" ? <View style={styles.panel}>
          <SectionHeading eyebrow="TONAL RANGE" title="Light" action="Reset" onAction={reset} />
          <View style={styles.controlGroup}>{lightControls.map((control) => <AdjustmentRow key={control.key} control={control} value={document.adjustments[control.key]} onChange={(delta) => adjust(control.key, delta)} />)}</View>
          <SectionHeading eyebrow="COLOUR GRADE" title="Colour" />
          <View style={styles.controlGroup}>{colourControls.map((control) => <AdjustmentRow key={control.key} control={control} value={document.adjustments[control.key]} onChange={(delta) => adjust(control.key, delta)} />)}</View>
        </View> : null}

        {tool === "filters" ? <View style={styles.panel}>
          <SectionHeading eyebrow="LOOKS / NON-DESTRUCTIVE" title="Choose a direction" action="Reset" onAction={reset} />
          <View style={styles.filterRow}>{presets.map((preset) => <Pressable key={preset.key} accessibilityLabel={`Apply ${preset.label} filter`} style={[styles.filterCard, document.activePreset === preset.key && styles.filterCardActive]} onPress={() => setPreset(preset.key)}><View style={[styles.filterSwatch, preset.key === "mono" && styles.monoSwatch, preset.key === "warm" && styles.warmSwatch, preset.key === "cinema" && styles.cinemaSwatch]}><Text style={styles.filterMark}>{preset.key === "original" ? "A" : preset.key.slice(0, 1).toUpperCase()}</Text></View><Text style={styles.filterLabel}>{preset.label}</Text><Text style={styles.filterDescription}>{preset.description}</Text></Pressable>)}</View>
          <View style={styles.note}><Ionicons name="sparkles-outline" size={16} color={AVIRA_COLORS.platinum} /><Text style={styles.noteText}>Looks are non-destructive settings until you Apply — Apply renders them into a full-resolution JPEG in app storage and offers it to your photo library. The original photo is never modified.</Text></View>
        </View> : null}

        {tool === "crop" ? <View style={styles.panel}>
          <SectionHeading eyebrow="COMPOSITION" title="Frame your image" action="Reset" onAction={reset} />
          <Text style={styles.panelIntro}>Crop, rotation and zoom are framed here and baked into the rendered JPEG when you Apply. The imported original stays untouched.</Text>
          <View style={styles.cropRow}>{cropPresets.map((preset) => <Pressable key={preset.key} accessibilityLabel={`Use ${preset.label} crop`} style={[styles.cropOption, document.crop.preset === preset.key && styles.cropOptionActive]} onPress={() => { feedback.trigger("select"); dispatch({ type: "CROP_PRESET_SET", preset: preset.key }); }}><Text style={styles.cropRatio}>{preset.ratio}</Text><Text style={styles.cropLabel}>{preset.label}</Text></Pressable>)}</View>
          <View style={styles.cropActions}><Pressable style={styles.cropAction} onPress={() => { feedback.trigger("tap"); dispatch({ type: "CROP_ROTATE", direction: "counterclockwise" }); }}><Ionicons name="arrow-undo-outline" size={18} color={AVIRA_COLORS.ivory} /><Text style={styles.cropActionText}>Rotate left</Text></Pressable><Pressable style={styles.cropAction} onPress={() => { feedback.trigger("tap"); dispatch({ type: "CROP_ROTATE", direction: "clockwise" }); }}><Ionicons name="arrow-redo-outline" size={18} color={AVIRA_COLORS.ivory} /><Text style={styles.cropActionText}>Rotate right</Text></Pressable></View>
          <View style={styles.zoomControl}><View><Text style={styles.adjustmentLabel}>Zoom</Text><Text style={styles.adjustmentDetail}>Pinch-ready crop boundary</Text></View><View style={styles.zoomButtons}><Pressable style={styles.stepButton} onPress={() => { feedback.trigger("select"); dispatch({ type: "CROP_ZOOM_SET", value: document.crop.zoom - 0.1 }); }}><Ionicons name="remove" size={16} color={AVIRA_COLORS.ivory} /></Pressable><Text style={styles.zoomValue}>{document.crop.zoom.toFixed(1)}×</Text><Pressable style={styles.stepButton} onPress={() => { feedback.trigger("select"); dispatch({ type: "CROP_ZOOM_SET", value: document.crop.zoom + 0.1 }); }}><Ionicons name="add" size={16} color={AVIRA_COLORS.ivory} /></Pressable></View></View>
        </View> : null}

        {renderMessage ? <View style={styles.note}><Ionicons name={renderState === "error" ? "alert-circle-outline" : "checkmark-circle-outline"} size={16} color={renderState === "error" ? AVIRA_COLORS.error : AVIRA_COLORS.success} /><Text style={styles.noteText}>{renderMessage}</Text></View> : null}

        <View style={styles.footerRow}><Text style={styles.footer}>REVISION {String(document.revision).padStart(2, "0")} · OFFLINE-FIRST PHOTO EDITING</Text><Text style={styles.footer}>VECTRA SIGNAL</Text></View>
      </View>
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
  importButton: { minHeight: 40, flexShrink: 0, paddingHorizontal: 10, borderRadius: 13, borderWidth: 1, borderColor: AVIRA_COLORS.platinum, flexDirection: "row", alignItems: "center", justifyContent: "center", gap: 5 },
  importText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.ivory, fontSize: 11 },
  exportButton: { minHeight: 42, flexShrink: 0, paddingHorizontal: 13, borderRadius: 14, overflow: "hidden", flexDirection: "row", alignItems: "center", gap: 6 },
  exportText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.obsidian, letterSpacing: 0.4 },
  content: { flex: 1, minHeight: 0, paddingHorizontal: 16, paddingVertical: 10, gap: 10, justifyContent: "space-between" },
  contentCompact: { paddingVertical: 6, gap: 6 },
  contextRow: { flexDirection: "row", justifyContent: "space-between", alignItems: "flex-end", paddingTop: 4 },
  eyebrow: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark, letterSpacing: 1.6 },
  title: { ...AVIRA_TYPE.displayLG, color: AVIRA_COLORS.ivory, fontSize: 31, marginTop: 5 },
  canvasShell: { borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, borderRadius: 22, padding: 8, backgroundColor: AVIRA_COLORS.carbonFiber, overflow: "hidden" },
  sourceImage: { ...StyleSheet.absoluteFill, width: "100%", height: "100%" },
  canvas: { width: "100%", borderRadius: 16, overflow: "hidden", position: "relative", justifyContent: "flex-end" },
  sun: { position: "absolute", width: 112, height: 112, borderRadius: 56, right: 28, top: 30, backgroundColor: "#F4D29B" },
  mountainBack: { position: "absolute", left: -50, right: -20, bottom: 75, height: 170, backgroundColor: "#526878", transform: [{ rotate: "-8deg" }] },
  mountainFront: { position: "absolute", left: -70, right: -40, bottom: 8, height: 150, backgroundColor: AVIRA_COLORS.obsidian, transform: [{ rotate: "7deg" }] },
  focusFrame: { position: "absolute", top: 22, right: 22, bottom: 22, left: 22, borderWidth: StyleSheet.hairlineWidth, borderColor: "rgba(244,240,232,0.26)" },
  focusCornerTL: { position: "absolute", left: -1, top: -1, width: 20, height: 20, borderLeftWidth: 2, borderTopWidth: 2, borderColor: AVIRA_COLORS.platinum },
  focusCornerTR: { position: "absolute", right: -1, top: -1, width: 20, height: 20, borderRightWidth: 2, borderTopWidth: 2, borderColor: AVIRA_COLORS.platinum },
  focusCornerBL: { position: "absolute", left: -1, bottom: -1, width: 20, height: 20, borderLeftWidth: 2, borderBottomWidth: 2, borderColor: AVIRA_COLORS.platinum },
  focusCornerBR: { position: "absolute", right: -1, bottom: -1, width: 20, height: 20, borderRightWidth: 2, borderBottomWidth: 2, borderColor: AVIRA_COLORS.platinum },
  canvasMeta: { padding: 16, zIndex: 2 },
  canvasTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.ivory, letterSpacing: 3 },
  canvasSub: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.platinum, marginTop: 5, letterSpacing: 1.1 },
  canvasRail: { flexDirection: "row", justifyContent: "space-between", paddingHorizontal: 3, paddingTop: 9 },
  railLabel: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.platinum, letterSpacing: 1.2 },
  railValue: { ...AVIRA_TYPE.monoMD, color: AVIRA_COLORS.mutedOnDark, fontSize: 10 },
  toolRail: { flexDirection: "row", gap: 8, padding: 5, borderRadius: 17, backgroundColor: AVIRA_COLORS.carbonFiber, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder },
  toolTab: { flex: 1, minHeight: 48, borderRadius: 12, alignItems: "center", justifyContent: "center", flexDirection: "row", gap: 6 },
  toolTabActive: { backgroundColor: AVIRA_COLORS.ivory },
  toolLabel: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.mutedOnDark, letterSpacing: 0.3 },
  toolLabelActive: { color: AVIRA_COLORS.obsidian },
  panel: { gap: 14 },
  sectionHeading: { flexDirection: "row", justifyContent: "space-between", alignItems: "flex-end", marginTop: 2 },
  sectionEyebrow: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark, letterSpacing: 1.4 },
  sectionTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.ivory, fontSize: 20, marginTop: 4 },
  sectionAction: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.platinum, letterSpacing: 0.4, paddingVertical: 8 },
  controlGroup: { borderRadius: 18, padding: 14, backgroundColor: AVIRA_COLORS.carbonFiber, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, gap: 17 },
  adjustmentRow: { gap: 9 },
  adjustmentCopy: { flexDirection: "row", justifyContent: "space-between", alignItems: "baseline" },
  adjustmentLabel: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.ivory, fontWeight: "700" },
  adjustmentDetail: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark, letterSpacing: 0.3 },
  adjustmentControls: { flexDirection: "row", alignItems: "center", gap: 8 },
  stepButton: { width: 34, height: 34, borderRadius: 17, alignItems: "center", justifyContent: "center", backgroundColor: AVIRA_COLORS.graphite },
  valueTrack: { flex: 1, height: 6, borderRadius: 3, backgroundColor: AVIRA_COLORS.graphite, overflow: "hidden", position: "relative" },
  valueFill: { height: 6, backgroundColor: AVIRA_COLORS.platinum },
  valueCenter: { position: "absolute", left: "50%", top: 0, bottom: 0, width: 1, backgroundColor: AVIRA_COLORS.ivory },
  value: { ...AVIRA_TYPE.monoMD, color: AVIRA_COLORS.ivory, width: 36, textAlign: "right" },
  filterRow: { flexDirection: "row", flexWrap: "wrap", gap: 8, paddingVertical: 2 },
  filterCard: { width: "23%", minWidth: 64, flexGrow: 1, padding: 7, borderRadius: 16, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, backgroundColor: AVIRA_COLORS.carbonFiber },
  filterCardActive: { borderColor: AVIRA_COLORS.platinum, backgroundColor: AVIRA_COLORS.graphite },
  filterSwatch: { height: 82, borderRadius: 11, alignItems: "center", justifyContent: "center", backgroundColor: "#8EA3B7" },
  monoSwatch: { backgroundColor: "#7A7D7F" },
  warmSwatch: { backgroundColor: "#C59B6C" },
  cinemaSwatch: { backgroundColor: "#37495A" },
  filterMark: { ...AVIRA_TYPE.displayLG, color: "rgba(244,240,232,0.78)", fontSize: 30 },
  filterLabel: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.ivory, marginTop: 9, letterSpacing: 0.4 },
  filterDescription: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark, marginTop: 2, letterSpacing: 0.2 },
  note: { flexDirection: "row", gap: 9, alignItems: "flex-start", padding: 13, borderRadius: 14, backgroundColor: AVIRA_COLORS.carbonFiber },
  noteText: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.mutedOnDark, flex: 1, lineHeight: 18 },
  panelIntro: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.mutedOnDark, lineHeight: 19, marginTop: -4 },
  cropRow: { flexDirection: "row", flexWrap: "wrap", gap: 8, paddingVertical: 2 },
  cropOption: { flex: 1, minWidth: 58, minHeight: 58, borderRadius: 15, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, backgroundColor: AVIRA_COLORS.carbonFiber, padding: 10, justifyContent: "space-between" },
  cropOptionActive: { borderColor: AVIRA_COLORS.platinum, backgroundColor: AVIRA_COLORS.graphite },
  cropRatio: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.ivory, fontSize: 17 },
  cropLabel: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark, letterSpacing: 0.3 },
  cropActions: { flexDirection: "row", gap: 9 },
  cropAction: { flex: 1, minHeight: 52, borderRadius: 14, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, backgroundColor: AVIRA_COLORS.carbonFiber, flexDirection: "row", gap: 7, alignItems: "center", justifyContent: "center" },
  cropActionText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.ivory, letterSpacing: 0.2 },
  zoomControl: { flexDirection: "row", justifyContent: "space-between", alignItems: "center", padding: 14, borderRadius: 16, backgroundColor: AVIRA_COLORS.carbonFiber, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder },
  zoomButtons: { flexDirection: "row", gap: 10, alignItems: "center" },
  zoomValue: { ...AVIRA_TYPE.monoMD, color: AVIRA_COLORS.ivory, minWidth: 42, textAlign: "center" },
  footerRow: { flexDirection: "row", justifyContent: "space-between", gap: 10, paddingTop: 4 },
  footer: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark, letterSpacing: 0.8, flexShrink: 1 },
});
