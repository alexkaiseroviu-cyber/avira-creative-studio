import { Ionicons } from "@expo/vector-icons";
import { router } from "expo-router";
import { useEffect, useMemo, useRef, useReducer, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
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

const items = [["Media Import", "Local photos, video, and audio with proxy-ready metadata", "timeline"], ["Templates", "Layout systems and ready-to-edit designs", "timeline"], ["Stickers", "Expressive marks and illustrations", "ai"], ["Audio", "Music, beats, and sound effects", "timeline"], ["Presets", "Color, effects, and motion recipes", "crop"]] as const;
type PickedMedia = Awaited<ReturnType<typeof expoNativeMediaImportAdapter.pickMedia>>;

export default function AssetsScreen() {
  const feedback = useAviraFeedback();
  const [library, dispatch] = useReducer(mediaLibraryReducer, undefined, createMediaLibraryDocument);
  const [importing, setImporting] = useState(false);
  const [proxying, setProxying] = useState(false);
  const [libraryRestored, setLibraryRestored] = useState(false);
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
            outputUri: proxyOutputUri(pending.id, pending.kind),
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
          outputUri: proxyOutputUri(asset.id, asset.kind),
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
    } finally {
      setImporting(false);
    }
  };
  const openInEditor = (asset: (typeof library.assets)[number]) => router.push({ pathname: "/editor/video", params: { projectId: `import-${asset.id}`, assetUri: asset.proxyUri ?? asset.uri, assetKind: asset.kind, assetName: asset.name } });
  return <ScreenContainer style={styles.screen}><ScrollView contentContainerStyle={styles.content} showsVerticalScrollIndicator={false}><Text style={styles.eyebrow}>CREATIVE LIBRARY</Text><View style={styles.titleRow}><View style={styles.titleCopy}><Text style={styles.title}>Assets</Text><Text style={styles.subtitle}>Everything you need to make the next idea feel finished.</Text></View><View style={styles.assetCount}><Text style={styles.assetCountValue}>{library.assets.length}</Text><Text style={styles.assetCountLabel}>LOCAL</Text></View></View><View style={styles.importPanel}><View style={styles.importIcon}><Ionicons color={AVIRA_COLORS.platinum} name="cloud-upload-outline" size={22} /></View><View style={styles.importCopy}><Text style={styles.importTitle}>{proxying ? "Preparing edit-ready proxies…" : importing ? "Importing locally…" : "Bring in media"}</Text><Text style={styles.importDetail}>Sequential processing keeps editing responsive offline.</Text></View><Pressable accessibilityRole="button" accessibilityLabel="Open camera" disabled={importing || proxying} onPress={() => runImport(captureMedia)} style={styles.cameraButton}><Ionicons color={AVIRA_COLORS.platinum} name="camera-outline" size={20} /></Pressable><Pressable accessibilityRole="button" accessibilityLabel="Import photos and videos" disabled={importing || proxying} onPress={() => runImport(() => expoNativeMediaImportAdapter.pickMedia())} style={styles.importButton}><Ionicons color={AVIRA_COLORS.obsidian} name="add" size={22} /></Pressable></View><Pressable disabled={importing || proxying} onPress={() => runImport(pickAudioDocuments)} style={styles.audioButton}><Ionicons color={AVIRA_COLORS.obsidian} name="musical-notes-outline" size={17} /><Text style={styles.audioButtonText}>Import audio files</Text></Pressable><View style={styles.grid}>{items.map(([title, detail, icon]) => <View key={title} style={styles.card}><AviraMotionIcon kind={icon} size={48} /><Text style={styles.cardTitle}>{title}</Text><Text style={styles.cardDetail}>{detail}</Text></View>)}</View>{library.assets.length > 0 ? <View style={styles.assetList}>{library.assets.map((asset) => <View key={asset.id} style={styles.assetRow}><View style={styles.assetRowCopy}><Text style={styles.assetName} numberOfLines={1}>{asset.name}</Text><Text style={styles.assetMeta}>{asset.kind.toUpperCase()} · {asset.proxyError ? "PROXY FAILED" : asset.proxyUri ? "PROXY READY" : asset.status.toUpperCase()}</Text></View>{asset.proxyError ? <Pressable disabled={proxying} onPress={() => retryProxy(asset)} style={styles.retryAssetButton}><Ionicons name="refresh-outline" size={15} color={AVIRA_COLORS.obsidian} /><Text style={styles.retryAssetText}>Retry</Text></Pressable> : null}{asset.kind === "photo" || asset.kind === "video" || asset.kind === "audio" ? <Pressable onPress={() => openInEditor(asset)} style={styles.editAssetButton}><Ionicons name="play-outline" size={16} color={AVIRA_COLORS.surface} /><Text style={styles.editAssetText}>Edit</Text></Pressable> : null}</View>)}</View> : null}<View style={styles.status}><Ionicons color={AVIRA_COLORS.success} name="checkmark-circle-outline" size={18} /><Text style={styles.statusText}>{library.assets.some((asset) => asset.proxyError) ? "Some proxies could not be prepared. Original local media remains available." : library.assets.length > 0 ? `${library.assets.length} media item${library.assets.length === 1 ? "" : "s"} ready for editing.` : "Native import boundary ready for camera, picker, and proxy generation."}</Text></View></ScrollView></ScreenContainer>;
}

function proxyOutputUri(assetId: string, kind: PickedMedia[number]["kind"]): string {
  const extension = kind === "photo" ? "jpg" : kind === "audio" ? "m4a" : "mp4";
  return `file:///avira/proxies/${assetId}.${extension}`;
}

const styles = StyleSheet.create({ screen: { backgroundColor: AVIRA_COLORS.paper }, content: { padding: 22, paddingBottom: 38, paddingTop: 30 }, eyebrow: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.muted }, titleRow: { alignItems: "flex-end", flexDirection: "row", justifyContent: "space-between", marginTop: 8 }, titleCopy: { flex: 1 }, title: { ...AVIRA_TYPE.displayXL, color: AVIRA_COLORS.obsidian }, subtitle: { ...AVIRA_TYPE.bodyLG, color: AVIRA_COLORS.muted, marginTop: 10 }, assetCount: { alignItems: "flex-end", paddingBottom: 3 }, assetCountValue: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian, fontSize: 22 }, assetCountLabel: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, marginTop: 2 }, importPanel: { alignItems: "center", backgroundColor: AVIRA_COLORS.obsidian, borderRadius: 20, flexDirection: "row", gap: 10, marginTop: 24, padding: 14 }, importIcon: { alignItems: "center", backgroundColor: AVIRA_COLORS.graphite, borderRadius: 13, height: 42, justifyContent: "center", width: 42 }, importCopy: { flex: 1 }, importTitle: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.pearl, fontWeight: "700" }, importDetail: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.platinum, letterSpacing: 0.2, marginTop: 3 }, cameraButton: { alignItems: "center", borderColor: AVIRA_COLORS.platinum, borderRadius: 15, borderWidth: 1, height: 44, justifyContent: "center", width: 44 }, importButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.platinum, borderRadius: 15, height: 44, justifyContent: "center", width: 44 }, audioButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.platinum, borderRadius: 14, flexDirection: "row", gap: 7, marginTop: 10, paddingHorizontal: 13, paddingVertical: 10 }, audioButtonText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.obsidian, letterSpacing: 0.4 }, grid: { flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 24 }, card: { backgroundColor: AVIRA_COLORS.surface, borderColor: AVIRA_COLORS.border, borderRadius: 20, borderWidth: 1, minHeight: 155, padding: 17, width: "48%" }, assetList: { gap: 8, marginTop: 20 }, assetRow: { alignItems: "center", backgroundColor: AVIRA_COLORS.surface, borderColor: AVIRA_COLORS.border, borderRadius: 16, borderWidth: 1, flexDirection: "row", gap: 10, padding: 12 }, assetRowCopy: { flex: 1 }, assetName: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.obsidian, fontWeight: "700" }, assetMeta: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, marginTop: 3 }, retryAssetButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.platinum, borderRadius: 12, flexDirection: "row", gap: 4, paddingHorizontal: 10, paddingVertical: 8 }, retryAssetText: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.obsidian }, editAssetButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.obsidian, borderRadius: 12, flexDirection: "row", gap: 4, paddingHorizontal: 10, paddingVertical: 8 }, editAssetText: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.surface }, cardTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian, fontSize: 16, marginTop: 22 }, cardDetail: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, marginTop: 6 }, status: { alignItems: "center", backgroundColor: AVIRA_COLORS.surface, borderColor: AVIRA_COLORS.border, borderRadius: 16, borderWidth: 1, flexDirection: "row", gap: 8, marginTop: 20, padding: 13 }, statusText: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, flex: 1, fontSize: 12 } });
