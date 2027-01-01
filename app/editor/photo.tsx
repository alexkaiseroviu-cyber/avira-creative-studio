import { router } from "@/lib/navigation/router";
import { useReducer, useRef, useState } from "react";
import { Image, Pressable, ScrollView, Share, StyleSheet, Text, View, useWindowDimensions } from "react-native";
import { useAviraFeedback } from "@/components/avira-feedback";
import { ScreenContainer } from "@/components/screen-container";
import { Darkroom, darkroomFont, darkroomRadius } from "@/constants/darkroom";
import { DarkroomTopBar, ModeSwitcher, ToolStrip } from "@/components/darkroom/editor-shell";
import { EditorCanvas } from "@/components/darkroom/editor-canvas";
import { PrecisionRuler } from "@/components/darkroom/precision-ruler";
import { ExportSheet } from "@/components/darkroom/export-sheet";
import { IconSymbol } from "@/components/ui/icon-symbol";
import {
  createPhotoDocument,
  photoReducer,
  type PhotoAdjustmentKey,
  type PhotoAdjustments,
  type PhotoCrop,
  type PhotoCropPreset,
  type PhotoPreset,
} from "@/features/photo/model";
import { buildPhotoRenderRequest, renderPhotoToFile } from "@/features/photo/render";
import { createPhotoRenderOutputUri } from "@/features/media/paths";
import { saveImageToPhotoLibrary } from "@/features/media/photo-library";
import { pickNativeMedia } from "@/features/media/native-picker";

type PhotoTool = "adjust" | "filters" | "crop";
type Snapshot = { adjustments: PhotoAdjustments; crop: PhotoCrop; activePreset: PhotoPreset };

const ATTRIBUTES: { key: PhotoAdjustmentKey; label: string }[] = [
  { key: "exposure", label: "EXPOSURE" },
  { key: "brightness", label: "LIGHT" },
  { key: "contrast", label: "CONTRAST" },
  { key: "saturation", label: "SATURATION" },
  { key: "warmth", label: "WARMTH" },
];

const PRESETS: { key: PhotoPreset; label: string; description: string }[] = [
  { key: "original", label: "Original", description: "As captured" },
  { key: "cinema", label: "Cinema", description: "Deep contrast" },
  { key: "mono", label: "Mono", description: "Silver tone" },
  { key: "warm", label: "Warm", description: "Golden hour" },
];

const CROP_PRESETS: { key: PhotoCropPreset; label: string; ratio: string }[] = [
  { key: "original", label: "Original", ratio: "3:2" },
  { key: "square", label: "Square", ratio: "1:1" },
  { key: "portrait", label: "Portrait", ratio: "4:5" },
  { key: "landscape", label: "Landscape", ratio: "16:9" },
  { key: "free", label: "Free", ratio: "—" },
];

const MODES = [
  { value: "wallpaper", label: "Wallpaper" },
  { value: "photo", label: "Photo" },
  { value: "video", label: "Video" },
] as const;

export default function PhotoEditorScreen() {
  const { height: viewportHeight } = useWindowDimensions();
  const canvasHeight = Math.max(260, Math.min(400, Math.round(viewportHeight * 0.42)));
  const [document, dispatch] = useReducer(photoReducer, undefined, () => createPhotoDocument());
  const [tool, setTool] = useState<PhotoTool>("adjust");
  const [attribute, setAttribute] = useState<PhotoAdjustmentKey>("exposure");
  const [lockPreview, setLockPreview] = useState(false);
  const [exportVisible, setExportVisible] = useState(false);
  const [applied, setApplied] = useState(false);
  const [sourceSize, setSourceSize] = useState<{ width: number; height: number } | null>(null);
  const [renderState, setRenderState] = useState<"idle" | "rendering" | "done" | "error">("idle");
  const [renderMessage, setRenderMessage] = useState<string | null>(null);
  const [renderedUri, setRenderedUri] = useState<string | null>(null);
  const feedback = useAviraFeedback();

  // Local undo/redo history over document snapshots. The photo reducer has
  // no built-in history, so the screen keeps past/future stacks and
  // restores by replaying the existing actions — model logic untouched.
  const pastRef = useRef<Snapshot[]>([]);
  const futureRef = useRef<Snapshot[]>([]);
  const [canUndo, setCanUndo] = useState(false);
  const [canRedo, setCanRedo] = useState(false);
  const syncHistoryFlags = () => {
    setCanUndo(pastRef.current.length > 0);
    setCanRedo(futureRef.current.length > 0);
  };
  const snapshot = (): Snapshot => ({
    adjustments: { ...document.adjustments },
    crop: { ...document.crop },
    activePreset: document.activePreset,
  });
  const restore = (snap: Snapshot) => {
    (Object.keys(snap.adjustments) as PhotoAdjustmentKey[]).forEach((key) =>
      dispatch({ type: "ADJUSTMENT_SET", key, value: snap.adjustments[key] }),
    );
    dispatch({ type: "CROP_PRESET_SET", preset: snap.crop.preset });
    dispatch({ type: "CROP_ZOOM_SET", value: snap.crop.zoom });
    const diff = ((snap.crop.rotation - document.crop.rotation) % 360 + 360) % 360;
    const steps = Math.round(diff / 90);
    for (let i = 0; i < steps; i += 1) dispatch({ type: "CROP_ROTATE", direction: "clockwise" });
    if (snap.activePreset !== "original") dispatch({ type: "PRESET_APPLIED", preset: snap.activePreset });
  };
  const commit = (snap: Snapshot) => {
    pastRef.current = [...pastRef.current.slice(-49), snap];
    futureRef.current = [];
    syncHistoryFlags();
  };
  const undo = () => {
    const prev = pastRef.current.pop();
    if (!prev) return;
    futureRef.current = [...futureRef.current, snapshot()];
    restore(prev);
    setApplied(false);
    syncHistoryFlags();
  };
  const redo = () => {
    const next = futureRef.current.pop();
    if (!next) return;
    pastRef.current = [...pastRef.current, snapshot()];
    restore(next);
    setApplied(false);
    syncHistoryFlags();
  };

  const setAdjustment = (key: PhotoAdjustmentKey, value: number) => {
    setApplied(false);
    dispatch({ type: "ADJUSTMENT_SET", key, value });
  };

  const setPreset = (preset: PhotoPreset) => {
    feedback.trigger("select");
    commit(snapshot());
    setApplied(false);
    dispatch({ type: "PRESET_APPLIED", preset });
  };

  const reset = () => {
    feedback.trigger("commit");
    commit(snapshot());
    setApplied(false);
    dispatch({ type: "RESET" });
  };

  const importPhoto = async () => {
    feedback.trigger("tap");
    try {
      const asset = (await pickNativeMedia("photo", false))[0];
      if (!asset?.uri) return;
      dispatch({ type: "SOURCE_SELECTED", uri: asset.uri });
      try {
        const size = await Image.getSize(asset.uri);
        setSourceSize({ width: size.width, height: size.height });
      } catch {
        setSourceSize(null);
      }
      setApplied(false);
      setRenderState("idle");
      setRenderMessage(null);
      setRenderedUri(null);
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
      setRenderedUri(rendered.outputUri);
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

  const shareExport = async () => {
    if (!renderedUri) {
      await apply();
      return;
    }
    try {
      await Share.share({ url: renderedUri, message: "Edited in Avira" });
    } catch {
      feedback.trigger("error");
    }
  };

  const switchMode = (mode: string) => {
    if (mode === "photo") return;
    if (mode === "wallpaper") router.replace("/editor/wallpaper");
    // The video editor needs a project; without one, go to Create.
    if (mode === "video") router.replace("/(tabs)/create");
  };

  const activeAttribute = ATTRIBUTES.find((a) => a.key === attribute) ?? ATTRIBUTES[0];
  const resolutions = sourceSize ? [`Full resolution · ${sourceSize.width}×${sourceSize.height}`] : ["Full resolution"];

  return (
    <ScreenContainer edges={["top", "left", "right", "bottom"]} style={styles.screen}>
      <DarkroomTopBar
        title="Avira"
        onClose={() => router.back()}
        onUndo={undo}
        onRedo={redo}
        canUndo={canUndo}
        canRedo={canRedo}
        onLockPreview={() => setLockPreview((v) => !v)}
        lockPreview={lockPreview}
        exportLabel={renderState === "rendering" ? "Rendering" : applied ? "Rendered" : "Export"}
        exportDisabled={renderState === "rendering"}
        onExport={() => setExportVisible(true)}
      />

      <View style={styles.content}>
        <EditorCanvas
          height={canvasHeight}
          radius={lockPreview ? darkroomRadius.lockScreen : darkroomRadius.card}
          lockFrame={lockPreview}
          onDoubleTapReset={() => {
            setApplied(false);
            dispatch({ type: "CROP_ZOOM_SET", value: 1 });
          }}
          before={
            document.sourceUri ? (
              <Image source={{ uri: document.sourceUri }} resizeMode="cover" style={StyleSheet.absoluteFill} />
            ) : undefined
          }
          guides={
            tool === "crop" ? (
              <View pointerEvents="none" style={styles.thirds}>
                <View style={[styles.thirdLine, styles.thirdV1]} />
                <View style={[styles.thirdLine, styles.thirdV2]} />
                <View style={[styles.thirdLine, styles.thirdH1]} />
                <View style={[styles.thirdLine, styles.thirdH2]} />
              </View>
            ) : undefined
          }
        >
          {document.sourceUri ? (
            <Image
              source={{ uri: document.sourceUri }}
              resizeMode="cover"
              style={[StyleSheet.absoluteFill, { transform: [{ rotate: `${document.crop.rotation}deg` }, { scale: document.crop.zoom }] }]}
            />
          ) : (
            <View style={styles.emptyCanvas}>
              <IconSymbol name="photo.on.rectangle.angled" size={34} color={Darkroom.inkMuted} weight="regular" />
              <Text style={styles.emptyText}>Import a photo to begin</Text>
              <Text style={styles.emptyMeta}>{applied ? "RENDERED · FULL-RESOLUTION JPEG SAVED" : "PREVIEW · PRESS AND HOLD FOR BEFORE/AFTER"}</Text>
            </View>
          )}
        </EditorCanvas>

        <View style={styles.metaRow}>
          <Pressable accessibilityRole="button" accessibilityLabel={document.sourceUri ? "Replace photo" : "Import photo"} onPress={() => { void importPhoto(); }} style={styles.importButton}>
            <IconSymbol name="plus.circle" size={15} color={Darkroom.ink} weight="regular" />
            <Text style={styles.importText}>{document.sourceUri ? "Replace" : "Import"}</Text>
          </Pressable>
          <Text style={styles.metaText}>{document.crop.preset.toUpperCase()} · {document.crop.rotation}° · {document.crop.zoom.toFixed(1)}×</Text>
          <Text style={styles.metaText}>REV {String(document.revision).padStart(2, "0")}</Text>
        </View>

        <ToolStrip
          value={tool}
          onChange={(next) => setTool(next)}
          tools={[
            { value: "adjust", label: "Adjust", symbol: "slider.horizontal.3" },
            { value: "filters", label: "Filter", symbol: "sparkles" },
            { value: "crop", label: "Crop", symbol: "crop" },
          ]}
        />

        {tool === "adjust" ? (
          <View style={styles.panel}>
            <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.attributeRow}>
              {ATTRIBUTES.map((attr) => {
                const active = attr.key === attribute;
                return (
                  <Pressable
                    key={attr.key}
                    accessibilityRole="button"
                    accessibilityState={{ selected: active }}
                    accessibilityLabel={`${attr.label} adjustment. Long press to reset to zero.`}
                    accessibilityHint="Long press resets this adjustment to zero"
                    onPress={() => { feedback.trigger("select"); setAttribute(attr.key); }}
                    onLongPress={() => {
                      // Long-press a dial attribute to reset just that
                      // adjustment to zero. Committed to undo history so
                      // the reset is itself undoable.
                      commit(snapshot());
                      setAttribute(attr.key);
                      setAdjustment(attr.key, 0);
                      feedback.trigger("commit");
                    }}
                    style={styles.attributeButton}
                  >
                    <Text style={[styles.attributeLabel, active && styles.attributeLabelActive]}>{attr.label}</Text>
                  </Pressable>
                );
              })}
            </ScrollView>
            <PrecisionRuler
              label={activeAttribute.label}
              value={document.adjustments[attribute]}
              onChange={(value) => setAdjustment(attribute, value)}
              onCommit={() => commit(snapshot())}
            />
            <Pressable accessibilityRole="button" accessibilityLabel="Reset all adjustments" hitSlop={8} onPress={reset} style={styles.resetRow}>
              <Text style={styles.resetText}>Reset</Text>
            </Pressable>
          </View>
        ) : null}

        {tool === "filters" ? (
          <View style={styles.panel}>
            <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.presetRow}>
              {PRESETS.map((preset) => {
                const active = document.activePreset === preset.key;
                return (
                  <Pressable
                    key={preset.key}
                    accessibilityRole="button"
                    accessibilityState={{ selected: active }}
                    accessibilityLabel={`Apply ${preset.label} filter`}
                    onPress={() => setPreset(preset.key)}
                    style={[styles.presetCard, active && styles.presetCardActive]}
                  >
                    <View style={[styles.presetSwatch, preset.key === "mono" && styles.monoSwatch, preset.key === "warm" && styles.warmSwatch, preset.key === "cinema" && styles.cinemaSwatch]}>
                      <Text style={styles.presetMark}>{preset.key === "original" ? "A" : preset.key.slice(0, 1).toUpperCase()}</Text>
                    </View>
                    <Text style={styles.presetLabel}>{preset.label}</Text>
                    <Text style={styles.presetDescription}>{preset.description}</Text>
                  </Pressable>
                );
              })}
            </ScrollView>
            <Text style={styles.noteText}>Looks are non-destructive until Export renders a full-resolution JPEG. The original photo is never modified.</Text>
          </View>
        ) : null}

        {tool === "crop" ? (
          <View style={styles.panel}>
            <View style={styles.cropRow}>
              {CROP_PRESETS.map((preset) => {
                const active = document.crop.preset === preset.key;
                return (
                  <Pressable
                    key={preset.key}
                    accessibilityRole="button"
                    accessibilityState={{ selected: active }}
                    accessibilityLabel={`Use ${preset.label} crop`}
                    onPress={() => { feedback.trigger("select"); commit(snapshot()); dispatch({ type: "CROP_PRESET_SET", preset: preset.key }); }}
                    style={[styles.cropOption, active && styles.cropOptionActive]}
                  >
                    <Text style={styles.cropRatio}>{preset.ratio}</Text>
                    <Text style={styles.cropLabel}>{preset.label}</Text>
                  </Pressable>
                );
              })}
            </View>
            <View style={styles.cropActions}>
              <Pressable accessibilityRole="button" accessibilityLabel="Rotate left" style={styles.cropAction} onPress={() => { feedback.trigger("tap"); commit(snapshot()); dispatch({ type: "CROP_ROTATE", direction: "counterclockwise" }); }}>
                <IconSymbol name="arrow.uturn.backward" size={17} color={Darkroom.ink} weight="regular" />
                <Text style={styles.cropActionText}>Rotate left</Text>
              </Pressable>
              <Pressable accessibilityRole="button" accessibilityLabel="Rotate right" style={styles.cropAction} onPress={() => { feedback.trigger("tap"); commit(snapshot()); dispatch({ type: "CROP_ROTATE", direction: "clockwise" }); }}>
                <IconSymbol name="arrow.uturn.forward" size={17} color={Darkroom.ink} weight="regular" />
                <Text style={styles.cropActionText}>Rotate right</Text>
              </Pressable>
              <View style={styles.zoomControl}>
                <Pressable accessibilityRole="button" accessibilityLabel="Decrease zoom" style={styles.stepButton} onPress={() => { feedback.trigger("select"); dispatch({ type: "CROP_ZOOM_SET", value: document.crop.zoom - 0.1 }); }}>
                  <Text style={styles.stepGlyph}>−</Text>
                </Pressable>
                <Text style={styles.zoomValue}>{document.crop.zoom.toFixed(1)}×</Text>
                <Pressable accessibilityRole="button" accessibilityLabel="Increase zoom" style={styles.stepButton} onPress={() => { feedback.trigger("select"); dispatch({ type: "CROP_ZOOM_SET", value: document.crop.zoom + 0.1 }); }}>
                  <Text style={styles.stepGlyph}>+</Text>
                </Pressable>
              </View>
            </View>
            <Text style={styles.noteText}>Crop, rotation and zoom bake into the rendered JPEG on Export. The imported original stays untouched.</Text>
          </View>
        ) : null}

        {renderMessage ? (
          <View style={styles.note}>
            <IconSymbol name={renderState === "error" ? "xmark" : "lock.open"} size={13} color={renderState === "error" ? "#FF6B6B" : Darkroom.inkMuted} weight="regular" />
            <Text style={styles.noteText}>{renderMessage}</Text>
          </View>
        ) : null}
      </View>

      <ModeSwitcher options={MODES} value="photo" onChange={switchMode} label="Editor mode" />

      <ExportSheet
        visible={exportVisible}
        onClose={() => setExportVisible(false)}
        title={document.title}
        subtitle={sourceSize ? `${sourceSize.width}×${sourceSize.height} · JPEG` : "Full resolution · JPEG"}
        resolutions={resolutions}
        busy={renderState === "rendering"}
        onSave={() => { setExportVisible(false); void apply(); }}
        onShare={() => { void shareExport(); }}
      />
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  screen: { backgroundColor: Darkroom.canvas },
  content: { flex: 1, minHeight: 0, paddingHorizontal: 16, paddingTop: 10, gap: 12 },
  emptyCanvas: { flex: 1, backgroundColor: Darkroom.surface1, alignItems: "center", justifyContent: "center", gap: 10 },
  emptyText: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 15, fontWeight: "600" },
  emptyMeta: { color: Darkroom.inkMuted, fontFamily: darkroomFont.mono, fontSize: 9, letterSpacing: 1.2 },
  thirds: { ...StyleSheet.absoluteFill },
  thirdLine: { position: "absolute", backgroundColor: "rgba(255,255,255,0.35)" },
  thirdV1: { left: "33.33%", top: 0, bottom: 0, width: StyleSheet.hairlineWidth },
  thirdV2: { left: "66.66%", top: 0, bottom: 0, width: StyleSheet.hairlineWidth },
  thirdH1: { top: "33.33%", left: 0, right: 0, height: StyleSheet.hairlineWidth },
  thirdH2: { top: "66.66%", left: 0, right: 0, height: StyleSheet.hairlineWidth },
  metaRow: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: 10 },
  importButton: { minHeight: 44, paddingHorizontal: 14, borderRadius: 999, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairlineStrong, backgroundColor: Darkroom.surface1, flexDirection: "row", alignItems: "center", gap: 6 },
  importText: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 13, fontWeight: "600" },
  metaText: { color: Darkroom.inkMuted, fontFamily: darkroomFont.mono, fontSize: 10, fontVariant: ["tabular-nums"], letterSpacing: 0.8 },
  panel: { gap: 10 },
  attributeRow: { gap: 4, paddingRight: 8 },
  attributeButton: { minHeight: 44, paddingHorizontal: 12, alignItems: "center", justifyContent: "center" },
  attributeLabel: { color: Darkroom.inkFaint, fontFamily: darkroomFont.sans, fontSize: 11, fontWeight: "600", letterSpacing: 1.2 },
  attributeLabelActive: { color: Darkroom.ink },
  resetRow: { alignSelf: "flex-end", minHeight: 44, justifyContent: "center" },
  resetText: { color: Darkroom.inkMuted, fontFamily: darkroomFont.sans, fontSize: 13, fontWeight: "600" },
  presetRow: { gap: 8, paddingRight: 8 },
  presetCard: { width: 92, padding: 7, borderRadius: darkroomRadius.card, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline, backgroundColor: Darkroom.surface1 },
  presetCardActive: { borderColor: Darkroom.ink },
  presetSwatch: { height: 72, borderRadius: 10, alignItems: "center", justifyContent: "center", backgroundColor: "#3A3A3C" },
  monoSwatch: { backgroundColor: "#5A5A5E" },
  warmSwatch: { backgroundColor: "#6E5A44" },
  cinemaSwatch: { backgroundColor: "#2E3B47" },
  presetMark: { color: "rgba(255,255,255,0.85)", fontFamily: darkroomFont.sans, fontSize: 26, fontWeight: "700" },
  presetLabel: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 13, fontWeight: "600", marginTop: 8 },
  presetDescription: { color: Darkroom.inkMuted, fontFamily: darkroomFont.sans, fontSize: 11, marginTop: 2 },
  note: { flexDirection: "row", gap: 9, alignItems: "flex-start", padding: 13, borderRadius: darkroomRadius.card, backgroundColor: Darkroom.surface1, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline },
  noteText: { color: Darkroom.inkMuted, fontFamily: darkroomFont.sans, fontSize: 13, lineHeight: 18, flex: 1 },
  cropRow: { flexDirection: "row", flexWrap: "wrap", gap: 8 },
  cropOption: { flex: 1, minWidth: 58, minHeight: 58, borderRadius: darkroomRadius.card, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline, backgroundColor: Darkroom.surface1, padding: 10, justifyContent: "space-between" },
  cropOptionActive: { borderColor: Darkroom.ink },
  cropRatio: { color: Darkroom.ink, fontFamily: darkroomFont.mono, fontSize: 15, fontVariant: ["tabular-nums"] },
  cropLabel: { color: Darkroom.inkMuted, fontFamily: darkroomFont.sans, fontSize: 11, marginTop: 4 },
  cropActions: { flexDirection: "row", gap: 8, alignItems: "stretch" },
  cropAction: { flex: 1, minHeight: 52, borderRadius: darkroomRadius.card, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline, backgroundColor: Darkroom.surface1, flexDirection: "row", gap: 7, alignItems: "center", justifyContent: "center" },
  cropActionText: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 13, fontWeight: "600" },
  zoomControl: { flexDirection: "row", alignItems: "center", gap: 6, paddingHorizontal: 8, borderRadius: darkroomRadius.card, backgroundColor: Darkroom.surface1, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline },
  stepButton: { width: 44, height: 44, alignItems: "center", justifyContent: "center" },
  stepGlyph: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 20, fontWeight: "500" },
  zoomValue: { color: Darkroom.ink, fontFamily: darkroomFont.mono, fontSize: 13, minWidth: 40, textAlign: "center", fontVariant: ["tabular-nums"] },
});
