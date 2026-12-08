import { Ionicons } from "@expo/vector-icons";
import { router } from "@/lib/navigation/router";
import { useEffect, useMemo, useRef, useReducer, useState } from "react";
import { Pressable, StyleSheet, Text, View } from "react-native";
import { AVIRA_COLORS } from "@/components/avira-brand";
import { AviraMotionIcon } from "@/components/avira-icons";
import { useAviraFeedback } from "@/components/avira-feedback";
import { ScreenContainer } from "@/components/screen-container";
import { AVIRA_TYPE } from "@/constants/typography";
import { createMediaLibraryDocument, createPendingAsset, loadMediaLibrary, mediaLibraryReducer, saveMediaLibrary } from "@/features/media/assets";
import { MediaJobQueue } from "@/features/media/job-queue";
import { getMediaEngine } from "@/features/media/engine";
import { proxyProfileForKind, validateProxyRequest } from "@/features/media/native-engine";
import { captureMedia, expoNativeMediaImportAdapter, pickAudioDocuments } from "@/features/media/native-import";
import { createProxyOutputUri } from "@/features/media/paths";

const items = [["Media Import", "Local photos, video, and audio with proxy-ready metadata", "timeline"], ["Templates", "Layout systems and ready-to-edit designs", "timeline"], ["Stickers", "Expressive marks and illustrations", "ai"], ["Audio", "Music, beats, and sound effects", "timeline"], ["Presets", "Color, effects, and motion recipes", "crop"]] as const;
type PickedMedia = Awaited<ReturnType<typeof expoNativeMediaImportAdapter.pickMedia>>;

export default function AssetsScreen() {
  const feedback = useAviraFeedback();
  const [library, dispatch] = useReducer(mediaLibraryReducer, undefined, createMediaLibraryDocument);
  const [importing, setImporting] = useState(false);
  const [proxying, setProxying] = useState(false);
  const [libraryRestored, setLibraryRestored] = useState(false);
  const [assetPage, setAssetPage] = useState(0);
  const assetPageSize = 2;
  const assetPageCount = Math.max(1, Math.ceil(library.assets.length / assetPageSize));
  const visibleAssets = library.assets.slice(assetPage * assetPageSize, (assetPage + 1) * assetPageSize);
  const queue = useRef(new MediaJobQueue()).current;
  const mediaEngine = useMemo(() => getMediaEngine(), []);
  useEffect(() => {
    let active = true;
    loadMediaLibrary().then((document) => {
      if (!active) return;
      dispatch({ type: "LIBRARY_RESTORED", document });
      setLibraryRestored(true);
    });
    return () => { active = false; };
  }, []);
  useEffect(() => {
    if (libraryRestored) void saveMediaLibrary(library);
  }, [library, libraryRestored]);
  const commitPicked = async (picked: PickedMedia) => {
    const jobs = picked.map((item) => {
      const pending = createPendingAsset(item);
      dispatch({ type: "IMPORT_QUEUED", asset: pending });
      dispatch({ type: "IMPORT_COMPLETED", assetId: pending.id, uri: item.uri, metadata: item });
      const job = queue.enqueue("proxy", async (signal, report) => {
        if (signal.aborted) throw new Error("Proxy preparation cancelled");
        if (mediaEngine.capabilities.proxyGeneration) {
          report(0.1);
          const result = await mediaEngine.prepareProxy(validateProxyRequest({
            assetId: pending.id,
            inputUri: item.uri,
            outputUri: createProxyOutputUri(pending.id, pending.kind),
            kind: pending.kind,
            width: pending.width,
            height: pending.height,
            ...proxyProfileForKind(pending.kind),
            quality: "preview",
          }), { signal, onProgress: report });
          if (signal.aborted) throw new Error("Proxy preparation cancelled");
          report(1);
          return result.proxyUri;
        }
        return expoNativeMediaImportAdapter.createProxy(pending, report);
      });
      return job.promise.then((proxyUri) => {
        dispatch({ type: "PROXY_READY", assetId: pending.id, proxyUri });
      }).catch((error: unknown) => {
        dispatch({ type: "PROXY_FAILED", assetId: pending.id, error: error instanceof Error ? error.message : "Proxy preparation failed" });
      });
    });
    if (!jobs.length) return;
    setProxying(true);
    try {
      await Promise.all(jobs);
    } finally {
      setProxying(false);
    }
  };
  const retryProxy = async (asset: (typeof library.assets)[number]) => {
    if (proxying) return;
    setProxying(true);
    const job = queue.enqueue("proxy", async (signal, report) => {
      if (signal.aborted) throw new Error("Proxy preparation cancelled");
      if (mediaEngine.capabilities.proxyGeneration) {
        report(0.1);
        const result = await mediaEngine.prepareProxy(validateProxyRequest({
          assetId: asset.id,
          inputUri: asset.uri,
          outputUri: createProxyOutputUri(asset.id, asset.kind),
          kind: asset.kind,
          width: asset.width,
          height: asset.height,
          ...proxyProfileForKind(asset.kind),
          quality: "preview",
        }), { signal, onProgress: report });
        if (signal.aborted) throw new Error("Proxy preparation cancelled");
        report(1);
        return result.proxyUri;
      }
      return expoNativeMediaImportAdapter.createProxy(asset, report);
    });
    try {
      const proxyUri = await job.promise;
      dispatch({ type: "PROXY_READY", assetId: asset.id, proxyUri });
    } catch (error) {
      dispatch({ type: "PROXY_FAILED", assetId: asset.id, error: error instanceof Error ? error.message : "Proxy preparation failed" });
    } finally {
      setProxying(false);
    }
  };
  const runImport = async (pick: () => Promise<PickedMedia>) => {
    if (importing) return;
    setImporting(true);
    feedback.trigger("tap");
    try {
      const picked = await pick();
      await commitPicked(picked);
      if (picked.length) feedback.trigger("success");
    } catch {
      feedback.trigger("error");
    } finally {
      setImporting(false);
    }
  };
  const openInEditor = (asset: (typeof library.assets)[number]) => router.push({ pathname: "/editor/video", params: { projectId: `import-${asset.id}`, assetUri: asset.proxyUri ?? asset.uri, assetKind: asset.kind, assetName: asset.name } });
  return <ScreenContainer style={styles.screen}>
    <View style={styles.content}>
      <View style={styles.heading}>
        <View><Text style={styles.eyebrow}>CREATIVE LIBRARY</Text><Text style={styles.title}>Assets</Text></View>
        <View style={styles.assetCount}><Text style={styles.assetCountValue}>{library.assets.length}</Text><Text style={styles.assetCountLabel}>LOCAL</Text></View>
      </View>
      <View style={styles.importPanel}>
        <View style={styles.importIcon}><Ionicons color={AVIRA_COLORS.platinum} name="cloud-upload-outline" size={20} /></View>
        <View style={styles.importCopy}><Text style={styles.importTitle}>{proxying ? "Preparing proxies…" : importing ? "Importing locally…" : "Bring in media"}</Text><Text style={styles.importDetail}>Photos, video, and audio stay on this device.</Text></View>
        <Pressable accessibilityRole="button" accessibilityLabel="Open camera" disabled={importing || proxying} onPress={() => runImport(captureMedia)} style={styles.cameraButton}><Ionicons color={AVIRA_COLORS.platinum} name="camera-outline" size={20} /></Pressable>
        <Pressable accessibilityRole="button" accessibilityLabel="Import photos and videos" disabled={importing || proxying} onPress={() => runImport(() => expoNativeMediaImportAdapter.pickMedia())} style={styles.importButton}><Ionicons color={AVIRA_COLORS.obsidian} name="add" size={22} /></Pressable>
      </View>
      <Pressable disabled={importing || proxying} onPress={() => runImport(pickAudioDocuments)} style={styles.audioButton}><Ionicons color={AVIRA_COLORS.obsidian} name="musical-notes-outline" size={17} /><Text style={styles.audioButtonText}>Import audio files</Text></Pressable>
      <View style={styles.grid}>{items.map(([title, detail, icon]) => <View key={title} style={styles.card}><AviraMotionIcon kind={icon} size={30} /><View style={styles.cardCopy}><Text style={styles.cardTitle}>{title}</Text><Text numberOfLines={2} style={styles.cardDetail}>{detail}</Text></View></View>)}</View>
      <View style={styles.libraryArea}>
        <View style={styles.libraryHeading}><Text style={styles.libraryTitle}>LOCAL MEDIA</Text><Text style={styles.libraryPage}>{library.assets.length ? `${assetPage + 1} / ${assetPageCount}` : "EMPTY"}</Text></View>
        {visibleAssets.length ? <View style={styles.assetList}>{visibleAssets.map((asset) => <View key={asset.id} style={styles.assetRow}><View style={styles.assetRowCopy}><Text numberOfLines={1} style={styles.assetName}>{asset.name}</Text><Text style={styles.assetMeta}>{asset.kind.toUpperCase()} · {asset.proxyError ? "PROXY FAILED" : asset.proxyUri ? "PROXY READY" : asset.status.toUpperCase()}</Text></View>{asset.proxyError ? <Pressable accessibilityLabel={`Retry ${asset.name} proxy`} disabled={proxying} onPress={() => retryProxy(asset)} style={styles.retryAssetButton}><Ionicons name="refresh-outline" size={15} color={AVIRA_COLORS.obsidian} /></Pressable> : null}{asset.kind === "photo" || asset.kind === "video" || asset.kind === "audio" ? <Pressable accessibilityLabel={`Edit ${asset.name}`} onPress={() => openInEditor(asset)} style={styles.editAssetButton}><Ionicons name="play-outline" size={16} color={AVIRA_COLORS.surface} /><Text style={styles.editAssetText}>Edit</Text></Pressable> : null}</View>)}</View> : <Text style={styles.emptyLibrary}>Imported media will appear here. Use the camera or import controls above.</Text>}
      </View>
      <View style={styles.bottomRow}>
        <View style={styles.pager}>
          <Pressable accessibilityRole="button" accessibilityLabel="Previous asset page" disabled={assetPage===0} onPress={()=>setAssetPage(value=>Math.max(0,value-1))} style={[styles.pageButton,assetPage===0&&styles.pageButtonDisabled]}><Ionicons name="chevron-back" size={16} color={AVIRA_COLORS.obsidian}/></Pressable>
          <Text style={styles.pageCount}>{library.assets.length ? `SHOWING ${assetPage*assetPageSize+1}–${Math.min((assetPage+1)*assetPageSize,library.assets.length)} OF ${library.assets.length}` : "NO IMPORTED MEDIA"}</Text>
          <Pressable accessibilityRole="button" accessibilityLabel="Next asset page" disabled={assetPage>=assetPageCount-1} onPress={()=>setAssetPage(value=>Math.min(assetPageCount-1,value+1))} style={[styles.pageButton,assetPage>=assetPageCount-1&&styles.pageButtonDisabled]}><Ionicons name="chevron-forward" size={16} color={AVIRA_COLORS.obsidian}/></Pressable>
        </View>
        <View style={styles.status}><Ionicons color={AVIRA_COLORS.success} name="checkmark-circle-outline" size={17} /><Text numberOfLines={2} style={styles.statusText}>{library.assets.some((asset) => asset.proxyError) ? "Some proxies need retry." : library.assets.length ? `${library.assets.length} local media items ready.` : "Local media library ready."}</Text></View>
      </View>
    </View>
  </ScreenContainer>;
}

const styles = StyleSheet.create({
  screen: { backgroundColor: AVIRA_COLORS.paper },
  content: { flex: 1, paddingHorizontal: 14, paddingTop: 8, paddingBottom: 8, justifyContent: "space-between", gap: 7 },
  heading: { alignItems: "flex-end", flexDirection: "row", justifyContent: "space-between", minHeight: 48 },
  eyebrow: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.muted, fontSize: 9 },
  title: { ...AVIRA_TYPE.displayLG, color: AVIRA_COLORS.obsidian, fontSize: 27, lineHeight: 31 },
  assetCount: { alignItems: "flex-end", paddingBottom: 3 },
  assetCountValue: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian, fontSize: 20 },
  assetCountLabel: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, marginTop: 1 },
  importPanel: { alignItems: "center", backgroundColor: AVIRA_COLORS.obsidian, borderRadius: 15, flexDirection: "row", gap: 8, padding: 10 },
  importIcon: { alignItems: "center", backgroundColor: AVIRA_COLORS.graphite, borderRadius: 11, height: 38, justifyContent: "center", width: 38 },
  importCopy: { flex: 1, minWidth: 0 },
  importTitle: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.pearl, fontWeight: "700", fontSize: 12 },
  importDetail: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.platinum, letterSpacing: 0.1, marginTop: 2, fontSize: 9 },
  cameraButton: { alignItems: "center", borderColor: AVIRA_COLORS.platinum, borderRadius: 12, borderWidth: 1, height: 40, justifyContent: "center", width: 40 },
  importButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.platinum, borderRadius: 12, height: 40, justifyContent: "center", width: 40 },
  audioButton: { alignItems: "center", alignSelf: "flex-start", backgroundColor: AVIRA_COLORS.platinum, borderRadius: 11, flexDirection: "row", gap: 6, paddingHorizontal: 11, paddingVertical: 8 },
  audioButtonText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.obsidian, letterSpacing: 0.2, fontSize: 10 },
  grid: { flexDirection: "row", flexWrap: "wrap", gap: 7 },
  card: { alignItems: "center", backgroundColor: AVIRA_COLORS.surface, borderColor: AVIRA_COLORS.border, borderRadius: 13, borderWidth: 1, flexDirection: "row", gap: 8, minHeight: 55, padding: 8, width: "48.5%" },
  cardCopy: { flex: 1, minWidth: 0 },
  cardTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian, fontSize: 11 },
  cardDetail: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, fontSize: 9, lineHeight: 12, marginTop: 2 },
  libraryArea: { flex: 1, minHeight: 0, justifyContent: "center" },
  libraryHeading: { alignItems: "center", flexDirection: "row", justifyContent: "space-between", marginBottom: 6 },
  libraryTitle: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.obsidian, letterSpacing: 1.2, fontSize: 10 },
  libraryPage: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, fontSize: 9 },
  assetList: { gap: 6 },
  assetRow: { alignItems: "center", backgroundColor: AVIRA_COLORS.surface, borderColor: AVIRA_COLORS.border, borderRadius: 12, borderWidth: 1, flexDirection: "row", gap: 8, minHeight: 49, padding: 8 },
  assetRowCopy: { flex: 1, minWidth: 0 },
  assetName: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.obsidian, fontWeight: "700", fontSize: 11 },
  assetMeta: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, marginTop: 2, fontSize: 8 },
  retryAssetButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.platinum, borderRadius: 9, height: 32, justifyContent: "center", width: 32 },
  editAssetButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.obsidian, borderRadius: 9, flexDirection: "row", gap: 3, paddingHorizontal: 8, paddingVertical: 7 },
  editAssetText: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.surface, fontSize: 9 },
  emptyLibrary: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, fontSize: 11, lineHeight: 16, paddingVertical: 8 },
  bottomRow: { gap: 5 },
  pager: { alignItems: "center", flexDirection: "row", justifyContent: "space-between", minHeight: 34 },
  pageButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.surface, borderColor: AVIRA_COLORS.border, borderRadius: 9, borderWidth: 1, height: 30, justifyContent: "center", width: 36 },
  pageButtonDisabled: { opacity: 0.3 },
  pageCount: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, fontSize: 8, letterSpacing: 0.5 },
  status: { alignItems: "center", backgroundColor: AVIRA_COLORS.surface, borderColor: AVIRA_COLORS.border, borderRadius: 11, borderWidth: 1, flexDirection: "row", gap: 7, padding: 8 },
  statusText: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, flex: 1, fontSize: 9, lineHeight: 12 },
});
