import { router } from "@/lib/navigation/router";
import { useEffect, useReducer, useState } from "react";
import { Image, Pressable, Share, StyleSheet, Text, View, useWindowDimensions } from "react-native";
import { useAviraFeedback } from "@/components/avira-feedback";
import { ScreenContainer } from "@/components/screen-container";
import { Darkroom, darkroomFont, darkroomRadius } from "@/constants/darkroom";
import { DarkroomTopBar, ModeSwitcher } from "@/components/darkroom/editor-shell";
import { EditorCanvas, LockScreenChrome } from "@/components/darkroom/editor-canvas";
import { ExportSheet } from "@/components/darkroom/export-sheet";
import { IconSymbol } from "@/components/ui/icon-symbol";
import { createWallpaperDocument, getWallpaperExportSize, wallpaperDevices, wallpaperReducer, type WallpaperDevice } from "@/features/wallpaper/model";
import { loadWallpaperDocument, saveWallpaperDocument } from "@/features/wallpaper/repository";
import { buildWallpaperRenderRequest } from "@/features/wallpaper/render";
import { renderPhotoToFile } from "@/features/photo/render";
import { saveImageToPhotoLibrary } from "@/features/media/photo-library";
import { pickNativeMedia } from "@/features/media/native-picker";

const DEVICES: WallpaperDevice[] = ["iphone", "tablet"];

const MODES = [
  { value: "wallpaper", label: "Wallpaper" },
  { value: "photo", label: "Photo" },
  { value: "video", label: "Video" },
] as const;

export default function WallpaperEditorScreen() {
  const { height: viewportHeight, width: viewportWidth } = useWindowDimensions();
  const [document, dispatch] = useReducer(wallpaperReducer, undefined, createWallpaperDocument);
  const [restoreStatus, setRestoreStatus] = useState<"loading" | "ready" | "error">("loading");
  const [saveState, setSaveState] = useState<"loading" | "saving" | "saved" | "error">("loading");
  const [sourceSize, setSourceSize] = useState<{ width: number; height: number } | null>(null);
  const [exportState, setExportState] = useState<"idle" | "rendering" | "done" | "error">("idle");
  const [exportMessage, setExportMessage] = useState<string | null>(null);
  const [exportedUri, setExportedUri] = useState<string | null>(null);
  const [exportVisible, setExportVisible] = useState(false);
  const [previewAppearance, setPreviewAppearance] = useState<"dark" | "light">("dark");
  const feedback = useAviraFeedback();
  const device = wallpaperDevices[document.device];
  const exportSize = getWallpaperExportSize(document);

  // Lock Screen frame height follows the device aspect, capped so the
  // tool panels stay reachable in the thumb zone.
  const frameHeight = Math.min(Math.round(viewportHeight * 0.52), Math.round(viewportWidth * 0.92) * (device.height / device.width));
  const frameWidth = frameHeight * (device.width / device.height);

  const importImage = async () => {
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
      setExportState("idle");
      setExportMessage(null);
      setExportedUri(null);
      feedback.trigger("success");
    } catch {
      feedback.trigger("error");
    }
  };

  /**
   * Export renders the imported image at the device panel's exact pixel
   * size into durable storage and saves a copy to the photo library.
   * Neither platform lets a third-party app set the system wallpaper
   * directly (iOS has no such API at all), so the flow ends in Photos —
   * the copy says exactly that instead of faking an "applied" state.
   */
  const exportWallpaper = async () => {
    if (!document.sourceUri || !sourceSize) {
      setExportState("error");
      setExportMessage("Import an image first — export renders your image at the panel size below.");
      feedback.trigger("error");
      return;
    }
    setExportState("rendering");
    try {
      const plan = buildWallpaperRenderRequest(document, sourceSize);
      const rendered = await renderPhotoToFile(plan.request);
      const library = await saveImageToPhotoLibrary(rendered.outputUri);
      setExportedUri(rendered.outputUri);
      setExportState("done");
      const sizeNote = plan.belowPanelResolution
        ? `Rendered at ${rendered.width}×${rendered.height} — your source is below the ${plan.targetWidth}×${plan.targetHeight} panel size, and AVIRA does not upscale.`
        : `Rendered at ${rendered.width}×${rendered.height}, the ${device.label} panel size.`;
      setExportMessage(
        library.status === "saved"
          ? `${sizeNote} Saved to your photo library — set it as wallpaper from Photos. Apps cannot set the system wallpaper directly.`
          : `${sizeNote} The file is in app storage; photo library: ${library.reason}`,
      );
      feedback.trigger("success");
    } catch (error) {
      setExportState("error");
      setExportMessage(error instanceof Error ? error.message : "Wallpaper export failed.");
      feedback.trigger("error");
    }
  };

  const shareExport = async () => {
    if (!exportedUri) {
      await exportWallpaper();
      return;
    }
    try {
      await Share.share({ url: exportedUri, message: "Wallpaper made in Avira" });
    } catch {
      feedback.trigger("error");
    }
  };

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

  const switchMode = (mode: string) => {
    if (mode === "wallpaper") return;
    if (mode === "photo") router.replace("/editor/photo");
    if (mode === "video") router.replace("/(tabs)/create");
  };

  const saveLabel =
    restoreStatus === "loading" ? "RESTORING LOCAL PROJECT"
    : restoreStatus === "error" ? "COULD NOT READ SAVED PROJECT"
    : saveState === "saving" ? "SAVING ON THIS DEVICE"
    : saveState === "error" ? "LOCAL SAVE FAILED"
    : "PROJECT SAVED ON THIS DEVICE";

  const ready = restoreStatus === "ready";

  return (
    <ScreenContainer edges={["top", "left", "right", "bottom"]} style={styles.screen}>
      <DarkroomTopBar
        title="Avira"
        onClose={() => router.back()}
        onLockPreview={() => { setPreviewAppearance((a) => (a === "dark" ? "light" : "dark")); }}
        lockPreview={previewAppearance === "light"}
        exportLabel={exportState === "rendering" ? "Rendering" : "Export"}
        exportDisabled={!ready || exportState === "rendering"}
        onExport={() => setExportVisible(true)}
      />

      <View style={styles.content}>
        <View style={styles.heroRow}>
          <View style={[styles.frameWrap, { width: frameWidth }]}>
            <EditorCanvas height={frameHeight} radius={darkroomRadius.lockScreen} lockFrame guides={<LockScreenChrome showGuides={document.showSafeZones} />}>
              {document.sourceUri ? (
                <Image source={{ uri: document.sourceUri }} resizeMode="cover" style={StyleSheet.absoluteFill} />
              ) : (
                <View style={styles.emptyCanvas}>
                  <IconSymbol name="photo.on.rectangle.angled" size={30} color={Darkroom.inkMuted} weight="regular" />
                  <Text style={styles.emptyText}>Import an image</Text>
                </View>
              )}
              {document.parallaxEnabled ? (
                <View style={styles.parallaxBadge}>
                  <IconSymbol name="viewfinder" size={12} color={Darkroom.ink} weight="regular" />
                  <Text style={styles.badgeText}>PARALLAX OVERSCAN</Text>
                </View>
              ) : null}
            </EditorCanvas>
          </View>
          <View style={styles.heroSide}>
            <Text style={styles.heroLabel}>LOCK SCREEN</Text>
            <Text style={styles.heroMeta}>{device.label} · {device.ratio}</Text>
            <Text style={styles.heroMeta}>EXPORT {exportSize.width}×{exportSize.height}</Text>
            <Text style={styles.heroMeta}>REV {document.revision}</Text>
            <View style={styles.previewToggle}>
              {(["dark", "light"] as const).map((mode) => (
                <Pressable
                  key={mode}
                  accessibilityRole="button"
                  accessibilityState={{ selected: previewAppearance === mode }}
                  accessibilityLabel={`${mode} Lock Screen preview`}
                  onPress={() => { feedback.trigger("select"); setPreviewAppearance(mode); }}
                  style={[styles.previewToggleButton, previewAppearance === mode && styles.previewToggleButtonActive]}
                >
                  <IconSymbol name={mode === "dark" ? "circle.lefthalf.filled" : "sun.max"} size={13} color={previewAppearance === mode ? Darkroom.onInk : Darkroom.inkMuted} weight="regular" />
                  <Text style={[styles.previewToggleText, previewAppearance === mode && styles.previewToggleTextActive]}>{mode === "dark" ? "Dark" : "Light"}</Text>
                </Pressable>
              ))}
            </View>
          </View>
        </View>

        <Text style={styles.sectionTitle}>CANVAS PRESET</Text>
        <View style={styles.deviceRow}>
          {DEVICES.map((key) => {
            const active = document.device === key;
            return (
              <Pressable
                key={key}
                accessibilityRole="button"
                accessibilityState={{ selected: active }}
                disabled={!ready}
                accessibilityLabel={`${wallpaperDevices[key].label} canvas, ratio ${wallpaperDevices[key].ratio}`}
                onPress={() => { feedback.trigger("select"); dispatch({ type: "DEVICE_SET", device: key }); }}
                style={[styles.deviceChip, active && styles.deviceChipActive, !ready && styles.disabled]}
              >
                <Text style={styles.deviceLabel}>{wallpaperDevices[key].label}</Text>
                <Text style={styles.deviceRatio}>{wallpaperDevices[key].ratio} · {wallpaperDevices[key].pixelWidth}×{wallpaperDevices[key].pixelHeight}</Text>
              </Pressable>
            );
          })}
        </View>

        <Text style={styles.sectionTitle}>DESIGN TOOLS</Text>
        <View style={styles.toolGrid}>
          <Pressable accessibilityRole="button" accessibilityState={{ selected: document.showSafeZones }} disabled={!ready} onPress={() => { feedback.trigger("select"); dispatch({ type: "SAFE_ZONES_TOGGLED" }); }} style={[styles.toolButton, document.showSafeZones && styles.toolButtonActive, !ready && styles.disabled]}>
            <IconSymbol name="viewfinder" size={20} color={document.showSafeZones ? Darkroom.ink : Darkroom.inkMuted} weight={document.showSafeZones ? "semibold" : "regular"} />
            <Text style={styles.toolLabel}>Safe zones</Text>
          </Pressable>
          <Pressable accessibilityRole="button" accessibilityState={{ selected: document.parallaxEnabled }} disabled={!ready} onPress={() => { feedback.trigger("select"); dispatch({ type: "PARALLAX_TOGGLED" }); }} style={[styles.toolButton, document.parallaxEnabled && styles.toolButtonActive, !ready && styles.disabled]}>
            <IconSymbol name="crop" size={20} color={document.parallaxEnabled ? Darkroom.ink : Darkroom.inkMuted} weight={document.parallaxEnabled ? "semibold" : "regular"} />
            <Text style={styles.toolLabel}>Parallax overscan</Text>
          </Pressable>
          <Pressable accessibilityRole="button" disabled={!ready} onPress={() => { void importImage(); }} style={[styles.toolButton, !ready && styles.disabled]}>
            <IconSymbol name="photo.on.rectangle.angled" size={20} color={Darkroom.inkMuted} weight="regular" />
            <Text style={styles.toolLabel}>{document.sourceUri ? "Replace image" : "Import image"}</Text>
          </Pressable>
          <Pressable accessibilityRole="button" disabled={!ready || exportState === "rendering"} onPress={() => setExportVisible(true)} style={[styles.toolButton, (!ready || exportState === "rendering") && styles.disabled]}>
            <IconSymbol name="square.and.arrow.down" size={20} color={Darkroom.inkMuted} weight="regular" />
            <Text style={styles.toolLabel}>{exportState === "rendering" ? "Rendering…" : "Export wallpaper"}</Text>
          </Pressable>
        </View>

        {exportMessage ? <Text style={styles.exportMessage}>{exportMessage}</Text> : null}

        <View style={styles.statusCard}>
          <Text style={styles.statusTitle}>{saveLabel}</Text>
          <Text style={styles.statusBody}>
            {restoreStatus === "error"
              ? "Local storage could not be read. Editing and autosave are paused to protect the previously saved project. Reopen the studio to retry."
              : "Wallpaper settings are stored locally and restored when you reopen the studio. Export renders your imported image at the exact panel size above and saves it to your photo library. Live wallpaper is not offered: iOS has no public live-wallpaper API, so Avira does not present a control for it."}
          </Text>
        </View>
      </View>

      <ModeSwitcher options={MODES} value="wallpaper" onChange={switchMode} label="Editor mode" />

      <ExportSheet
        visible={exportVisible}
        onClose={() => setExportVisible(false)}
        title={`${device.label} wallpaper`}
        subtitle={`${exportSize.width}×${exportSize.height} · ${device.ratio} · JPEG`}
        resolutions={[`${exportSize.width}×${exportSize.height} · panel size`]}
        busy={exportState === "rendering"}
        onSave={() => { setExportVisible(false); void exportWallpaper(); }}
        onShare={() => { void shareExport(); }}
      />
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  screen: { backgroundColor: Darkroom.canvas },
  content: { flex: 1, minHeight: 0, paddingHorizontal: 16, paddingTop: 10, gap: 12 },
  heroRow: { flexDirection: "row", gap: 16, alignItems: "flex-start" },
  frameWrap: { alignSelf: "center" },
  emptyCanvas: { flex: 1, backgroundColor: Darkroom.surface1, alignItems: "center", justifyContent: "center", gap: 10 },
  emptyText: { color: Darkroom.inkMuted, fontFamily: darkroomFont.sans, fontSize: 13, fontWeight: "600" },
  parallaxBadge: { position: "absolute", bottom: 24, right: 12, flexDirection: "row", alignItems: "center", gap: 5, backgroundColor: "rgba(0,0,0,0.6)", borderRadius: 999, paddingHorizontal: 9, paddingVertical: 5 },
  badgeText: { color: Darkroom.ink, fontFamily: darkroomFont.mono, fontSize: 8, letterSpacing: 0.8 },
  heroSide: { flex: 1, gap: 6, paddingTop: 8 },
  heroLabel: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 13, fontWeight: "700", letterSpacing: 1.2 },
  heroMeta: { color: Darkroom.inkMuted, fontFamily: darkroomFont.mono, fontSize: 10, fontVariant: ["tabular-nums"], letterSpacing: 0.6 },
  previewToggle: { flexDirection: "row", gap: 6, marginTop: 12 },
  previewToggleButton: { flexDirection: "row", alignItems: "center", gap: 5, minHeight: 44, paddingHorizontal: 12, borderRadius: 999, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairlineStrong, backgroundColor: Darkroom.surface1 },
  previewToggleButtonActive: { backgroundColor: Darkroom.ink, borderColor: Darkroom.ink },
  previewToggleText: { color: Darkroom.inkMuted, fontFamily: darkroomFont.sans, fontSize: 12, fontWeight: "600" },
  previewToggleTextActive: { color: Darkroom.onInk },
  sectionTitle: { color: Darkroom.inkMuted, fontFamily: darkroomFont.mono, fontSize: 10, letterSpacing: 1.4 },
  deviceRow: { flexDirection: "row", gap: 8 },
  deviceChip: { flex: 1, minHeight: 58, padding: 12, borderRadius: darkroomRadius.card, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline, backgroundColor: Darkroom.surface1, justifyContent: "center" },
  deviceChipActive: { borderColor: Darkroom.ink },
  deviceLabel: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 14, fontWeight: "600" },
  deviceRatio: { color: Darkroom.inkMuted, fontFamily: darkroomFont.mono, fontSize: 10, marginTop: 4, fontVariant: ["tabular-nums"] },
  toolGrid: { flexDirection: "row", flexWrap: "wrap", gap: 8 },
  toolButton: { width: "48.7%", flexGrow: 1, minHeight: 64, borderRadius: darkroomRadius.card, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline, backgroundColor: Darkroom.surface1, alignItems: "center", justifyContent: "center", gap: 7, padding: 10 },
  toolButtonActive: { borderColor: Darkroom.ink },
  toolLabel: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 13, fontWeight: "600" },
  disabled: { opacity: 0.45 },
  exportMessage: { color: Darkroom.inkMuted, fontFamily: darkroomFont.sans, fontSize: 13, lineHeight: 18 },
  statusCard: { padding: 14, borderRadius: darkroomRadius.card, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline, backgroundColor: Darkroom.surface1, gap: 5 },
  statusTitle: { color: Darkroom.ink, fontFamily: darkroomFont.mono, fontSize: 10, letterSpacing: 1.2 },
  statusBody: { color: Darkroom.inkMuted, fontFamily: darkroomFont.sans, fontSize: 12, lineHeight: 17 },
});
