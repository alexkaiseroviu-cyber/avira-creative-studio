import { Ionicons } from "@expo/vector-icons";
import * as DocumentPicker from "expo-document-picker";
import { Image } from "expo-image";
import { useAudioPlayer } from "expo-audio";
import { router, useLocalSearchParams } from "@/lib/navigation/router";
import { useCallback, useEffect, useMemo, useReducer, useRef, useState } from "react";
import { PanResponder, Platform, Pressable, StyleSheet, Text, TextInput, View, useWindowDimensions } from "react-native";
import { useVideoPlayer, VideoView } from "expo-video";
import { AVIRA_OLED_COLORS as AVIRA_COLORS, AviraSectorMark } from "@/components/avira-brand";
import { useAviraFeedback } from "@/components/avira-feedback";
import { ScreenContainer } from "@/components/screen-container";
import { SAMPLE_VIDEO_PROJECT } from "@/features/timeline/sample";
import { loadLocalProject, saveLocalProjectIfDurableChanged } from "@/features/projects/local-repository";
import { registerMediaAsset } from "@/features/media/assets";
import { registerCompletedExport } from "@/features/media/export-completion";
import { appendImportedClip } from "@/features/media/import-routing";
import { createBatchExportOutputUri, createExportOutputUri } from "@/features/media/paths";
import { copyPickedMediaIntoDurableStorage, inspectDurableMediaFile, removeDurableMediaFile } from "@/features/media/storage";
import { getMediaEngine } from "@/features/media/engine";
import { buildExportRequest, createExportSettings, exportReducer, getExportLabel, type ExportPreset } from "@/features/media/export";
import { batchExportReducer, createBatchExportId, getBatchSummary, type BatchExportItem, type BatchExportQueue } from "@/features/media/batch-export";
import { MediaJobQueue, type MediaJobSnapshot } from "@/features/media/job-queue";
import { createJobPersister, loadPersistedJobs, restorableJobs } from "@/features/media/job-persistence";
import { getCompositionExportSupport } from "@/features/media/export-support";
import { matchRelinkCandidates, type RelinkCandidate } from "@/features/media/relink";
import { getMissingMediaExportBlockReason, getNativeExportBlockReason } from "@/features/media/native-engine";
import { loadCompositionPlayer, seekCompositionPlayer, type CompositionPlaybackStatus } from "@/features/media/composition-player";
import { CompositionPlayerView, compositionPlayerViewAvailable } from "@/components/composition-player-view";
import { buildCompositionSpec, compileTimeline, resolveGraphAt } from "@/features/timeline/compiler";
import { DEFAULT_PX_PER_SECOND, dragDeltaToTimeUs, isTapDrag, rulerMarks, zoomTimeline } from "@/features/timeline/drag";
import { clampTime, getActiveClip, getClipSourceTimeUs, timelineReducer, type TimelineState } from "@/features/timeline/model";

const COMPOSITION_PLAYER_ID = "editor-main";
const formatTime = (timeUs: number) => `${String(Math.floor(timeUs / 1_000_000 / 60)).padStart(2, "0")}:${String(Math.floor((timeUs / 1_000_000) % 60)).padStart(2, "0")}.${String(Math.floor((timeUs / 10_000) % 100)).padStart(2, "0")}`;

export default function VideoEditorScreen() {
  const { projectId, assetUri, assetKind, assetName } = useLocalSearchParams<{ projectId?: string; assetUri?: string; assetKind?: string; assetName?: string }>();
  const requestedProjectId = typeof projectId === "string" ? projectId : undefined;
  const importedUri = typeof assetUri === "string" ? assetUri : undefined;
  const importedKind = assetKind === "photo" || assetKind === "video" || assetKind === "audio" ? assetKind : undefined;
  const [state, dispatch] = useReducer(timelineReducer, { document: SAMPLE_VIDEO_PROJECT, undo: [], redo: [] } satisfies TimelineState);
  const [playing, setPlaying] = useState(false);
  const [exported, setExported] = useState(false);
  const [exportSnapshot, setExportSnapshot] = useState<MediaJobSnapshot | null>(null);
  const [previewSnapshot, setPreviewSnapshot] = useState<MediaJobSnapshot | null>(null);
  const [previewFrameTimeUs, setPreviewFrameTimeUs] = useState<number | null>(null);
  const [previewFrameUri, setPreviewFrameUri] = useState<string | null>(null);
  const [restored, setRestored] = useState(false);
  const [missingAssetIds, setMissingAssetIds] = useState<ReadonlySet<string>>(new Set());
  const feedback = useAviraFeedback();
  const mediaEngine = useMemo(() => getMediaEngine(), []);
  // The editor's job queue persists export/proxy job descriptors and
  // restores unfinished work on launch: interrupted jobs reappear as
  // failed (retryable), never as silently resumed.
  const mediaJobs = useMemo(() => {
    const queue = new MediaJobQueue();
    queue.setPersister(createJobPersister());
    void loadPersistedJobs().then((jobs) => queue.restoreJobs(restorableJobs(jobs))).catch(() => undefined);
    return queue;
  }, []);
  const [pxPerSecond, setPxPerSecond] = useState(DEFAULT_PX_PER_SECOND);
  const [editorPanel, setEditorPanel] = useState<"preview" | "timeline" | "edit" | "export">("timeline");
  const [timelinePage, setTimelinePage] = useState(0);
  const { width: viewportWidth } = useWindowDimensions();
  const timelineViewportWidth = Math.max(220, viewportWidth - 56);
  const timelineWindowDurationUs = Math.max(4_000_000, Math.floor(((timelineViewportWidth - 82) / pxPerSecond) * 1_000_000));
  const timelinePageStartUs = timelinePage * timelineWindowDurationUs;
  const timelinePageEndUs = Math.min(state.document.durationUs, timelinePageStartUs + timelineWindowDurationUs);
  const [compositionPlayerReady, setCompositionPlayerReady] = useState<{ key: string; ok: boolean } | null>(null);
  const [exportSettings, dispatchExport] = useReducer(exportReducer, undefined, () => createExportSettings("social1080"));
  const [batchQueue, dispatchBatch] = useReducer(batchExportReducer, undefined, () => ({ items: [], revision: 0 } satisfies BatchExportQueue));
  const batchJobMap = useRef(new Map<string, string>());
  const exporting = exportSnapshot?.state === "queued" || exportSnapshot?.state === "running";
  const [text, setText] = useState("CREATE BEYOND THE FRAME");
  const selectedClipId = state.document.selection.clipIds[0];
  const selected = useMemo(() => state.document.tracks.flatMap((track) => track.clips).find((clip) => clip.id === selectedClipId), [selectedClipId, state.document.tracks]);

  const updatePlayheadFromPlayback = useCallback((timeUs: number) => {
    const boundedTimeUs = clampTime(timeUs, state.document.durationUs);
    dispatch({ type: "PLAYHEAD_SET", timeUs: boundedTimeUs });
    if (boundedTimeUs >= state.document.durationUs) setPlaying(false);
  }, [state.document.durationUs]);
  const stopPlayback = useCallback(() => setPlaying(false), []);

  const selectAt = (timeUs: number) => {
    dispatch({ type: "PLAYHEAD_SET", timeUs });
    if (compositionPlayerEligible) seekCompositionPlayer(COMPOSITION_PLAYER_ID, timeUs);
  };
  const videoTrack = state.document.tracks.find((track) => track.kind === "video");
  const audioTrack = state.document.tracks.find((track) => track.kind === "audio");
  const activeAudio = getActiveClip(audioTrack, state.document.playheadUs);
  const activeAudioSourceTimeUs = activeAudio ? getClipSourceTimeUs(activeAudio, state.document.playheadUs) : 0;
  const activeVideo = getActiveClip(videoTrack, state.document.playheadUs);
  const selectedVideo = activeVideo ?? (selected?.kind === "video" ? selected : videoTrack?.clips[0]);
  const activeVideoSourceTimeUs = selectedVideo ? getClipSourceTimeUs(selectedVideo, state.document.playheadUs) : 0;
  const localSelectedTime = selectedVideo ? Math.max(0, state.document.playheadUs - selectedVideo.startUs) : 0;
  // Phase 1: the RenderGraph compiler is the single evaluator for preview
  // resolution — the scrub preview reads the topmost active video clip and
  // its keyframe-evaluated source time from the graph, not from ad-hoc
  // first-track lookups.
  const graph = useMemo(() => compileTimeline(state.document), [state.document]);
  const resolution = useMemo(() => resolveGraphAt(graph, state.document.playheadUs), [graph, state.document.playheadUs]);
  const previewResolved = resolution.videoStack[0];
  const previewClip = useMemo(() => previewResolved ? state.document.tracks.flatMap((track) => track.clips).find((clip) => clip.id === previewResolved.clip.clipId) : undefined, [previewResolved, state.document.tracks]);
  const previewAsset = previewClip?.assetId ? state.document.assets.find((asset) => asset.id === previewClip.assetId) : undefined;
  const previewSourceUri = previewAsset?.proxyUri ?? previewClip?.sourceUri;
  const previewSourceTimeUs = previewResolved?.sourceTimeUs ?? activeVideoSourceTimeUs;
  const compositionSpec = useMemo(() => buildCompositionSpec(graph, state.document, "preview"), [graph, state.document]);
  // Composition playback (iOS): the native AVIRACompositionPlayerView
  // plays the compiled spec from one clock when the timeline fits what
  // the player genuinely supports — a single populated video track
  // (sequential clips), any audio tracks, no overlapping (layered)
  // video. Android and layered timelines keep the Phase 1 preview paths
  // and the honest unavailable labelling below.
  const populatedVideoTracks = state.document.tracks.filter((track) => track.kind === "video" && track.clips.length > 0).length;
  const compositionPlayerEligible = Platform.OS === "ios" && compositionPlayerViewAvailable && restored && populatedVideoTracks <= 1 && !graph.requiredFeatures.includes("layers");
  const compositionLoadKey = useMemo(() => JSON.stringify(compositionSpec), [compositionSpec]);
  useEffect(() => {
    if (!compositionPlayerEligible) return;
    let cancelled = false;
    const timers: ReturnType<typeof setTimeout>[] = [];
    // The native view registers itself on mount, so the first attempt
    // runs a tick after render; one retry covers slow registration
    // before the player is declared unavailable for this spec.
    timers.push(setTimeout(() => {
      if (cancelled) return;
      if (loadCompositionPlayer(COMPOSITION_PLAYER_ID, compositionSpec)) {
        setCompositionPlayerReady({ key: compositionLoadKey, ok: true });
        return;
      }
      timers.push(setTimeout(() => {
        if (!cancelled) setCompositionPlayerReady({ key: compositionLoadKey, ok: loadCompositionPlayer(COMPOSITION_PLAYER_ID, compositionSpec) });
      }, 350));
    }, 0));
    return () => {
      cancelled = true;
      timers.forEach(clearTimeout);
    };
    // compositionLoadKey captures spec *content* changes (clip edits);
    // playhead-only document changes must not reload the player item.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [compositionPlayerEligible, compositionLoadKey]);
  const compositionActive = compositionPlayerEligible && compositionPlayerReady?.key === compositionLoadKey && compositionPlayerReady.ok;
  const compositionPreviewUnavailable = !compositionActive && (graph.requiredFeatures.includes("multipleClips") || graph.requiredFeatures.includes("layers"));
  const onCompositionStatus = useCallback((event: { nativeEvent: CompositionPlaybackStatus }) => {
    const status = event.nativeEvent;
    if (status.didJustFinish) {
      dispatch({ type: "PLAYHEAD_SET", timeUs: state.document.durationUs });
      setPlaying(false);
      return;
    }
    updatePlayheadFromPlayback(status.positionUs);
  }, [state.document.durationUs, updatePlayheadFromPlayback]);

  useEffect(() => {
    let active = true;
    loadLocalProject(requestedProjectId ?? SAMPLE_VIDEO_PROJECT.id).then(async (document) => {
      if (!active) return;
      if (document) {
        // Phase 1 missing-media detection: assets whose durable file is gone
        // are flagged `missing`; their clips still load and remain editable,
        // and only exports referencing them are blocked.
        const missing = new Set<string>();
        for (const asset of document.assets) {
          const target = asset.durableUri ?? asset.uri;
          if (target.startsWith("file://")) {
            const inspection = await inspectDurableMediaFile(target);
            if (!inspection.exists) missing.add(asset.id);
          }
        }
        if (!active) return;
        setMissingAssetIds(missing);
        const withMissing = missing.size ? { ...document, assets: document.assets.map((asset) => missing.has(asset.id) ? { ...asset, status: "missing" as const } : asset) } : document;
        // Phase 0: routed media APPENDS a new clip to the correct-kind track.
        // It must never overwrite the existing first clip (the old behaviour).
        // Phase 1: the picked file is first copied into durable app-owned
        // storage; ph:// / content:// sources that cannot be copied keep
        // their original reference (never silently claimed durable).
        let imported = withMissing;
        if (importedUri && importedKind) {
          const assetId = `asset-routed-${Date.now()}`;
          const copy = await copyPickedMediaIntoDurableStorage(importedUri, assetId, importedKind);
          if (!active) return;
          imported = appendImportedClip(withMissing, {
            uri: copy.uri,
            kind: importedKind,
            name: typeof assetName === "string" ? assetName : "Imported media",
            assetId,
          });
          const probe = await mediaEngine.probeMedia(copy.uri).catch(() => null);
          if (!active) return;
          if (probe) {
            imported = { ...imported, assets: imported.assets.map((asset) => asset.id === assetId ? { ...asset, probe, originalUri: importedUri, durableUri: copy.durable ? copy.uri : undefined, status: "ready" as const, lastSeenAt: new Date().toISOString() } : asset) };
          }
        }
        dispatch({ type: "DOCUMENT_RESTORED", document: imported });
      }
      setRestored(true);
    });
    return () => { active = false; };
  }, [assetName, importedKind, importedUri, mediaEngine, requestedProjectId]);

  const lastSavedDocument = useRef<typeof state.document | null>(null);
  useEffect(() => {
    if (!restored) return;
    const previous = lastSavedDocument.current;
    lastSavedDocument.current = state.document;
    // Playhead/selection-only updates (playback, scrubbing, selecting) are
    // ephemeral: they perform no persistence or sync-outbox writes.
    saveLocalProjectIfDurableChanged(previous, state.document).catch(() => undefined);
  }, [restored, state.document]);

  useEffect(() => mediaJobs.subscribe((snapshot) => {
    if (snapshot.kind === "export") {
      setExportSnapshot(snapshot);
      const itemId = [...batchJobMap.current.entries()].find(([, jobId]) => jobId === snapshot.id)?.[0];
      if (itemId) dispatchBatch({ type: "JOB_UPDATED", itemId, snapshot });
    }
    if (snapshot.kind === "preview" || snapshot.kind === "proxy") setPreviewSnapshot(snapshot);
  }), [mediaJobs]);

  useEffect(() => {
    if (!restored || playing) return;
    // The composition player owns the preview surface when eligible;
    // the still-frame scrub job would only fight it for the same pixels.
    if (compositionPlayerEligible) return;
    let active = true;
    const job = mediaJobs.enqueue("preview", async (_signal, report) => {
      report(0.2);
      await new Promise((resolve) => setTimeout(resolve, 45));
      if (mediaEngine.capabilities.decoding && previewSourceUri && previewClip?.sourceKind !== "photo") {
        const frame = await mediaEngine.renderPreview({
          projectId: state.document.id,
          sourceUri: previewSourceUri,
          // Preview decoders operate in source-media time, not timeline time.
          // The compiler resolution already accounts for the clip's in-point
          // and timeline offset when scrubbing.
          timeUs: previewSourceTimeUs,
          width: 720,
          height: 1280,
          quality: "preview",
        });
        report(1);
        return frame;
      }
      report(1);
      return { frameUri: null, timeUs: state.document.playheadUs };
    });
    job.promise.then((frame) => {
      if (active) {
        setPreviewFrameTimeUs(frame.timeUs);
        setPreviewFrameUri(frame.frameUri);
      }
    }).catch(() => undefined);
    return () => {
      active = false;
      job.cancel();
    };
  }, [compositionPlayerEligible, mediaEngine, mediaJobs, playing, restored, previewClip?.sourceKind, previewSourceUri, state.document.id, state.document.playheadUs, previewSourceTimeUs]);

  const startExport = () => {
    if (exporting) {
      if (exportSnapshot) mediaJobs.cancel(exportSnapshot.id);
      feedback.trigger("tap");
      return;
    }
    feedback.trigger("commit");
    setExported(false);
    const job = mediaJobs.enqueue("export", async (signal, report) => {
      const outputUri = createExportOutputUri(state.document.id, exportSettings.format);
      const exportRequest = buildExportRequest(state.document, exportSettings, outputUri);
      const platform = Platform.OS as "ios" | "android" | "web";
      const missingReason = getMissingMediaExportBlockReason(state.document, missingAssetIds);
      if (missingReason) throw new Error(missingReason);
      const legacyBlock = getNativeExportBlockReason(mediaEngine.capabilities, exportRequest, platform);
      if (!legacyBlock) {
        report(0.1);
        const result = await mediaEngine.exportProject(exportRequest, { signal, onProgress: report });
        report(1);
        return { ...result, settings: exportSettings };
      }
      // Composition path: timelines the legacy single-clip exporter
      // cannot represent render through the native composition
      // exporter — but only when the support matrix confirms every
      // feature the graph requires is implemented on this platform.
      // Otherwise the legacy block reason stands; nothing is dropped
      // silently.
      const support = getCompositionExportSupport(graph, mediaEngine.capabilities, platform);
      if (!support.supported) {
        const compositional = graph.requiredFeatures.includes("multipleClips") || graph.requiredFeatures.includes("layers");
        throw new Error(compositional ? (support.blockReasons[0] ?? legacyBlock) : legacyBlock);
      }
      if (platform === "android" && exportSettings.format === "mov") throw new Error("MOV composition export is not available on Android; switch the delivery format to MP4.");
      report(0.1);
      const result = await mediaEngine.exportComposition({
        projectId: state.document.id,
        spec: buildCompositionSpec(graph, state.document, "export"),
        outputUri,
        format: exportSettings.format,
        quality: exportSettings.quality,
        width: exportSettings.width,
        height: exportSettings.height,
        frameRate: exportSettings.frameRate,
        includeAudio: exportSettings.includeAudio,
      }, { signal, onProgress: report });
      report(1);
      return { ...result, settings: exportSettings };
    }, { descriptor: { projectId: state.document.id, settings: exportSettings } });
    job.promise.then(async (result) => {
      // Atomic-export contract: register only after the output is validated
      // (durable URI, positive duration, file exists with non-zero size).
      await registerCompletedExport(result, `${state.document.title} · Export`, {
        inspectFile: inspectDurableMediaFile,
        registerAsset: registerMediaAsset,
        removeFile: removeDurableMediaFile,
      });
      setExported(true);
      feedback.trigger("success");
    }).catch(() => feedback.trigger("error"));
  };

  const enqueueBatch = () => {
    const presets: ExportPreset[] = ["draft", "social1080", "master4k"];
    const batchId = `${Date.now()}`;
    dispatchBatch({ type: "BATCH_ENQUEUED", batchId, projectId: state.document.id, projectTitle: state.document.title, presets });
    presets.forEach((preset) => {
      const itemId = createBatchExportId(state.document.id, preset, batchId);
      const settings = createExportSettings(preset);
      const job = mediaJobs.enqueue("export", async (signal, report) => {
        const outputUri = createBatchExportOutputUri(state.document.id, preset, settings.format);
        const request = buildExportRequest(state.document, settings, outputUri);
        const blockReason = getNativeExportBlockReason(mediaEngine.capabilities, request, Platform.OS as "ios" | "android" | "web");
        if (blockReason) throw new Error(blockReason);
        const missingReason = getMissingMediaExportBlockReason(state.document, missingAssetIds);
        if (missingReason) throw new Error(missingReason);
        return mediaEngine.exportProject(request, { signal, onProgress: report });
      }, { descriptor: { projectId: state.document.id, preset } });
      batchJobMap.current.set(itemId, job.id);
      dispatchBatch({ type: "JOB_LINKED", itemId, jobId: job.id });
      job.promise.then(async (result) => {
        await registerCompletedExport(result, `${state.document.title} · ${preset}`, {
          inspectFile: inspectDurableMediaFile,
          registerAsset: registerMediaAsset,
          removeFile: removeDurableMediaFile,
        });
        dispatchBatch({ type: "JOB_UPDATED", itemId, snapshot: { id: job.id, kind: "export", state: "completed", progress: 1 }, outputUri: result.outputUri });
      }).catch(() => undefined);
    });
    setBatchOpen(true);
    feedback.trigger("commit");
  };

  const cancelBatchItem = (item: BatchExportItem) => {
    if (item.jobId) mediaJobs.cancel(item.jobId);
  };

  const retryBatchItem = (item: BatchExportItem) => {
    dispatchBatch({ type: "RETRY_ITEM", itemId: item.id });
    const settings = item.settings;
    const job = mediaJobs.enqueue("export", async (signal, report) => {
      const outputUri = createBatchExportOutputUri(state.document.id, `${item.preset}-retry`, settings.format);
      const request = buildExportRequest(state.document, settings, outputUri);
      const blockReason = getNativeExportBlockReason(mediaEngine.capabilities, request, Platform.OS as "ios" | "android" | "web");
      if (blockReason) throw new Error(blockReason);
      const missingReason = getMissingMediaExportBlockReason(state.document, missingAssetIds);
      if (missingReason) throw new Error(missingReason);
      return mediaEngine.exportProject(request, { signal, onProgress: report });
    });
    batchJobMap.current.set(item.id, job.id);
    dispatchBatch({ type: "JOB_LINKED", itemId: item.id, jobId: job.id });
    job.promise.then(async (result) => { await registerCompletedExport(result, `${state.document.title} · ${item.preset}`, { inspectFile: inspectDurableMediaFile, registerAsset: registerMediaAsset, removeFile: removeDurableMediaFile }); dispatchBatch({ type: "JOB_UPDATED", itemId: item.id, snapshot: { id: job.id, kind: "export", state: "completed", progress: 1 }, outputUri: result.outputUri }); }).catch(() => undefined);
  };

  // Missing-media relink: match user-picked files against the missing
  // assets (hash → size+duration → file name, features/media/relink.ts),
  // copy matches into durable storage, and repoint both the asset
  // record and its clips at the durable copy.
  const relinkMissingMedia = async () => {
    const missingAssets = state.document.assets.filter((asset) => missingAssetIds.has(asset.id));
    if (!missingAssets.length) return;
    const picked = await DocumentPicker.getDocumentAsync({ type: ["video/*", "audio/*", "image/*"], multiple: true, copyToCacheDirectory: false });
    if (picked.canceled) return;
    const candidates: RelinkCandidate[] = picked.assets.map((file) => ({ uri: file.uri, fileName: file.name, sizeBytes: typeof file.size === "number" ? file.size : undefined }));
    const matches = matchRelinkCandidates(missingAssets, candidates);
    if (!matches.length) {
      feedback.trigger("error");
      return;
    }
    let document = state.document;
    const stillMissing = new Set(missingAssetIds);
    for (const match of matches) {
      const asset = document.assets.find((candidate) => candidate.id === match.assetId);
      if (!asset) continue;
      const copy = await copyPickedMediaIntoDurableStorage(match.candidate.uri, asset.id, asset.kind === "audio" ? "audio" : asset.kind === "image" ? "photo" : "video");
      document = {
        ...document,
        assets: document.assets.map((candidate) => candidate.id === asset.id ? { ...candidate, uri: copy.uri, durableUri: copy.durable ? copy.uri : undefined, status: "ready" as const, lastSeenAt: new Date().toISOString() } : candidate),
        tracks: document.tracks.map((track) => ({ ...track, clips: track.clips.map((clip) => clip.assetId === asset.id ? { ...clip, sourceUri: copy.uri } : clip) })),
      };
      stillMissing.delete(asset.id);
    }
    dispatch({ type: "DOCUMENT_RESTORED", document });
    setMissingAssetIds(stillMissing);
    feedback.trigger(stillMissing.size === 0 ? "success" : "tap");
  };

  const addTextClip = () => {
    const durationUs = 3_000_000;
    dispatch({ type: "CLIP_ADDED", trackId: "track-text", clip: { id: `clip-title-${Date.now()}`, kind: "text", name: "New title", startUs: clampTime(state.document.playheadUs, state.document.durationUs - durationUs), durationUs, color: AVIRA_COLORS.typeOverlay, text: "NEW TITLE", positionX: 0.5, positionY: 0.76, opacity: 1, keyframes: [] } });
    setText("NEW TITLE");
  };

  const pageCount = Math.max(1, Math.ceil(state.document.durationUs / timelineWindowDurationUs));
  const timelineMarks = rulerMarks(Math.floor(timelineWindowDurationUs / 1_000_000) * 1_000_000, pxPerSecond);
  return <ScreenContainer style={styles.screen}>
    <View style={styles.header}>
      <Pressable accessibilityRole="button" accessibilityLabel="Close video editor" onPress={() => { feedback.trigger("tap"); router.back(); }} hitSlop={12}><Ionicons name="close" size={24} color={AVIRA_COLORS.obsidian} /></Pressable>
      <View style={styles.headerTitle}><AviraSectorMark sector="video" size={30} /><Text style={styles.headerText}>A.V.I.R.A. / VIDEO</Text></View>
      <Pressable style={styles.exportButton} onPress={() => setEditorPanel("export")}><Text style={styles.exportText}>{exported ? "Done" : exporting ? `Cancel · ${Math.round((exportSnapshot?.progress ?? 0) * 100)}%` : exportSnapshot?.state === "failed" ? "Retry" : "Export"}</Text></Pressable>
    </View>
    <View style={styles.editorNavigation}>
      {([{id:"preview",label:"Preview",icon:"play-circle-outline"},{id:"timeline",label:"Timeline",icon:"albums-outline"},{id:"edit",label:"Edit",icon:"options-outline"},{id:"export",label:"Export",icon:"share-outline"}] as const).map(item=><Pressable key={item.id} accessibilityRole="tab" accessibilityState={{selected:editorPanel===item.id}} onPress={()=>setEditorPanel(item.id)} style={[styles.editorTab,editorPanel===item.id&&styles.editorTabActive]}><Ionicons name={item.icon as keyof typeof Ionicons.glyphMap} size={17} color={editorPanel===item.id?AVIRA_COLORS.surface:AVIRA_COLORS.muted}/><Text style={[styles.editorTabText,editorPanel===item.id&&styles.editorTabTextActive]}>{item.label}</Text></Pressable>)}
    </View>
    {editorPanel==="preview"?<View style={styles.panel}>
      <View style={styles.previewLarge}>{compositionPlayerEligible&&CompositionPlayerView?<CompositionPlayerView playerId={COMPOSITION_PLAYER_ID} playing={playing} onPlaybackStatus={onCompositionStatus} style={styles.mediaPreview}/>:<><PreviewSurface clip={selectedVideo} frameUri={previewFrameUri} playing={playing} sourceTimeUs={activeVideoSourceTimeUs} onPlaybackTime={updatePlayheadFromPlayback} onPlaybackStop={stopPlayback}/>{Platform.OS!=="web"?<AudioTransport clipId={activeAudio?.id} uri={activeAudio?.sourceUri} playing={playing} sourceTimeUs={activeAudioSourceTimeUs}/>:null}</>}
        <View style={styles.previewMeta}><Text style={styles.time}>{formatTime(state.document.playheadUs)} / {formatTime(state.document.durationUs)}</Text><Text numberOfLines={1} style={styles.previewState}>{compositionPreviewUnavailable?"COMPOSITION PREVIEW UNAVAILABLE":exporting?"EXPORTING":exported?"EXPORT READY":selectedVideo?.sourceUri?"LOCAL MEDIA":previewSnapshot?.state==="running"?"BUILDING FRAME":previewFrameTimeUs!==null?"FRAME READY":"NATIVE PREVIEW"}</Text></View></View>
      <View style={styles.transport}><Pressable accessibilityLabel="Go to beginning" onPress={()=>{dispatch({type:"PLAYHEAD_SET",timeUs:0});setTimelinePage(0);}}><Ionicons name="play-skip-back" size={21} color={AVIRA_COLORS.obsidian}/></Pressable><Pressable style={styles.playButton} accessibilityLabel={playing?"Pause":"Play"} onPress={()=>setPlaying(v=>!v)}><Ionicons name={playing?"pause":"play"} size={20} color={AVIRA_COLORS.surface}/></Pressable><Pressable accessibilityLabel="Advance one second" onPress={()=>dispatch({type:"PLAYHEAD_SET",timeUs:Math.min(state.document.durationUs,state.document.playheadUs+1_000_000)})}><Ionicons name="play-skip-forward" size={21} color={AVIRA_COLORS.obsidian}/></Pressable><Text style={styles.transportHint}>{playing?"Playing timeline":"Preview playback"}</Text></View>
      {missingAssetIds.size>0?<View style={styles.relinkBar}><Ionicons name="unlink-outline" size={15} color={AVIRA_COLORS.obsidian}/><Text style={styles.relinkText}>{missingAssetIds.size} missing asset{missingAssetIds.size===1?"":"s"}</Text><Pressable onPress={()=>void relinkMissingMedia()} style={styles.relinkButton}><Text style={styles.relinkButtonText}>Relink</Text></Pressable></View>:null}
      <Pressable style={styles.secondaryAction} onPress={()=>setEditorPanel("timeline")}><Text style={styles.secondaryActionText}>OPEN TIMELINE</Text><Ionicons name="arrow-forward" size={16} color={AVIRA_COLORS.obsidian}/></Pressable>
    </View>:null}
    {editorPanel==="timeline"?<View style={styles.panel}>
      <View style={styles.timelineTop}><View><Text style={styles.sectionTitle}>Timeline</Text><Text style={styles.timelineSub}>{formatTime(timelinePageStartUs)} – {formatTime(timelinePageEndUs)} · {state.document.tracks.length} tracks</Text></View><View style={styles.zoomRow}><Pressable accessibilityLabel="Zoom out" onPress={()=>{setPxPerSecond(v=>zoomTimeline(v,0.7));setTimelinePage(0);}} style={styles.zoomButton}><Ionicons name="remove" size={14} color={AVIRA_COLORS.obsidian}/></Pressable><Text style={styles.revision}>{Math.round(pxPerSecond)} px/s</Text><Pressable accessibilityLabel="Zoom in" onPress={()=>{setPxPerSecond(v=>zoomTimeline(v,1.45));setTimelinePage(0);}} style={styles.zoomButton}><Ionicons name="add" size={14} color={AVIRA_COLORS.obsidian}/></Pressable></View></View>
      <View style={styles.timelinePager}><Pressable accessibilityLabel="Previous timeline range" disabled={timelinePage===0} onPress={()=>setTimelinePage(v=>Math.max(0,v-1))} style={styles.pageButton}><Ionicons name="chevron-back" size={17} color={timelinePage===0?AVIRA_COLORS.muted:AVIRA_COLORS.obsidian}/></Pressable><Text style={styles.pageIndicator}>RANGE {timelinePage+1} / {pageCount}</Text><Pressable accessibilityLabel="Next timeline range" disabled={timelinePage>=pageCount-1} onPress={()=>setTimelinePage(v=>Math.min(pageCount-1,v+1))} style={styles.pageButton}><Ionicons name="chevron-forward" size={17} color={timelinePage>=pageCount-1?AVIRA_COLORS.muted:AVIRA_COLORS.obsidian}/></Pressable><Pressable onPress={()=>setTimelinePage(Math.floor(state.document.playheadUs/timelineWindowDurationUs))} style={styles.followPlayhead}><Text style={styles.followPlayheadText}>PLAYHEAD</Text></Pressable></View>
      <View style={[styles.timelineFixed,{width:timelineViewportWidth}]}>
        <View style={styles.timelineRulerRow}><View style={styles.timelineLabelSpacer}/><Pressable style={styles.timelineRuler} onPress={event=>selectAt(timelinePageStartUs+event.nativeEvent.locationX/pxPerSecond*1_000_000)}>{timelineMarks.map(mark=><Text key={mark.second} style={[styles.rulerLabel,{left:mark.leftPx}]}>{`${Math.floor((timelinePageStartUs/1_000_000+mark.second)/60)}:${String(Math.floor((timelinePageStartUs/1_000_000+mark.second)%60)).padStart(2,"0")}`}</Text>)}</Pressable></View>
        {state.document.tracks.map(track=><View key={track.id} style={styles.trackRow}><View style={styles.trackLabel}><Text numberOfLines={1} style={styles.trackName}>{track.name}</Text><Text style={styles.trackKind}>{track.kind.toUpperCase()}</Text>{track.kind==="audio"?<Pressable onPress={()=>dispatch({type:"TRACK_FLAGS_SET",trackId:track.id,flags:{muted:!track.muted}})}><Text style={styles.trackAction}>{track.muted?"UNMUTE":"MUTE"}</Text></Pressable>:track.kind==="video"?<Pressable onPress={()=>dispatch({type:"TRACK_FLAGS_SET",trackId:track.id,flags:{hidden:!track.hidden}})}><Text style={styles.trackAction}>{track.hidden?"SHOW":"HIDE"}</Text></Pressable>:null}</View><View style={styles.trackLane}>{track.clips.filter(clip=>clip.startUs+clip.durationUs>=timelinePageStartUs&&clip.startUs<=timelinePageEndUs).map(clip=><DraggableClip key={clip.id} leftPx={Math.max(0,(Math.max(clip.startUs,timelinePageStartUs)-timelinePageStartUs)/1_000_000*pxPerSecond)} widthPx={Math.max(30,(Math.min(clip.startUs+clip.durationUs,timelinePageEndUs)-Math.max(clip.startUs,timelinePageStartUs))/1_000_000*pxPerSecond)} showTrimHandle={clip.startUs+clip.durationUs<=timelinePageEndUs} color={clip.color} selected={selectedClipId===clip.id} pxPerSecond={pxPerSecond} onSelect={()=>dispatch({type:"CLIP_SELECTED",clipId:clip.id})} onMove={deltaUs=>dispatch({type:"CLIP_MOVED",clipId:clip.id,deltaUs})} onTrimEnd={deltaUs=>dispatch({type:"CLIP_TRIMMED",clipId:clip.id,edge:"end",deltaUs})}><Text numberOfLines={1} style={styles.clipText}>{clip.name}</Text></DraggableClip>)}</View></View>)}
        <View pointerEvents="none" style={[styles.timelinePlayhead,{left:82+Math.max(0,(state.document.playheadUs-timelinePageStartUs)/1_000_000*pxPerSecond)]}/>
      </View>
      <View style={styles.timelineBottom}><Text style={styles.timelineSub}>Tap to select · drag to move · drag edge to trim</Text><Pressable onPress={()=>setEditorPanel("edit")} style={styles.secondaryAction}><Text style={styles.secondaryActionText}>EDIT SELECTED</Text><Ionicons name="arrow-forward" size={15} color={AVIRA_COLORS.obsidian}/></Pressable></View>
    </View>:null}
    {editorPanel==="edit"?<View style={styles.panel}>
      <View style={styles.selectionCard}><View style={styles.selectionTitleRow}><View><Text style={styles.selectionEyebrow}>SELECTED CLIP</Text><Text numberOfLines={1} style={styles.selectionTitle}>{selected?.name??"Nothing selected"}</Text></View><Text style={styles.selectionTime}>{selected?formatTime(selected.durationUs):"—"}</Text></View>
        {selected?.kind==="text"?<TextInput value={text} onChangeText={value=>{setText(value);dispatch({type:"TEXT_UPDATED",clipId:selected.id,text:value});}} style={styles.textInput} placeholder="Edit title" placeholderTextColor={AVIRA_COLORS.muted}/>:null}
        <View style={styles.editToolGrid}><Tool label="Add Text" icon="add-circle-outline" onPress={addTextClip}/><Tool label="Move +1s" icon="arrow-forward-outline" onPress={()=>selected&&dispatch({type:"CLIP_MOVED",clipId:selected.id,deltaUs:1_000_000})}/><Tool label="Remove" icon="trash-outline" onPress={()=>selected&&dispatch({type:"CLIP_REMOVED",clipId:selected.id})}/><Tool label="Trim -0.5s" icon="cut-outline" onPress={()=>selected&&dispatch({type:"CLIP_TRIMMED",clipId:selected.id,edge:"end",deltaUs:-500_000})}/><Tool label="Split" icon="git-commit-outline" onPress={()=>selected&&dispatch({type:"CLIP_SPLIT",clipId:selected.id,atUs:state.document.playheadUs})}/><Tool label="Keyframe" icon="diamond-outline" onPress={()=>selected&&dispatch({type:"KEYFRAME_ADDED",clipId:selected.id,keyframe:{id:`kf-${Date.now()}`,parameter:"opacity",timeUs:localSelectedTime,value:1}})}/><Tool label="Undo" icon="arrow-undo-outline" onPress={()=>dispatch({type:"UNDO"})}/><Tool label="Redo" icon="arrow-redo-outline" onPress={()=>dispatch({type:"REDO"})}/></View>
      </View><Text style={styles.footerNote}>Non-destructive editing · {restored?"Autosaved locally":"Restoring local project"}</Text><Pressable style={styles.secondaryAction} onPress={()=>setEditorPanel("timeline")}><Text style={styles.secondaryActionText}>RETURN TO TIMELINE</Text><Ionicons name="arrow-forward" size={16} color={AVIRA_COLORS.obsidian}/></Pressable>
    </View>:null}
    {editorPanel==="export"?<View style={styles.panel}>
      <View style={styles.exportSettings}><Text style={styles.exportSettingsLabel}>DELIVERY PROFILE</Text><View style={styles.exportPresetRow}>{(["draft","social1080","master4k"] as ExportPreset[]).map(preset=><Pressable key={preset} onPress={()=>dispatchExport({type:"PRESET_SET",preset})} style={[styles.exportPreset,exportSettings.preset===preset&&styles.exportPresetActive]}><Text style={[styles.exportPresetText,exportSettings.preset===preset&&styles.exportPresetTextActive]}>{preset==="social1080"?"Social 1080":preset==="master4k"?"Master 4K":"Draft"}</Text></Pressable>)}</View><Text style={styles.exportSettingsMeta}>{getExportLabel(exportSettings)} · {exportSettings.quality} quality · {exportSettings.includeAudio?"audio on":"audio off"}</Text><View style={styles.batchActions}><Pressable onPress={startExport} style={styles.batchButton}><Ionicons name="download-outline" size={16} color={AVIRA_COLORS.surface}/><Text style={styles.batchButtonText}>{exporting?"Cancel export":"Export project"}</Text></Pressable><Pressable onPress={enqueueBatch} style={styles.queueButton}><Ionicons name="layers-outline" size={16} color={AVIRA_COLORS.obsidian}/><Text style={styles.queueButtonText}>Queue all</Text></Pressable></View></View>
      <View style={styles.batchPanel}><View style={styles.batchPanelHeader}><View><Text style={styles.exportSettingsLabel}>BATCH QUEUE</Text><Text style={styles.batchPanelTitle}>{getBatchSummary(batchQueue).active?"Processing exports":"Export history"}</Text></View><Pressable onPress={()=>dispatchBatch({type:"CLEAR_FINISHED"})}><Text style={styles.clearQueue}>Clear finished</Text></Pressable></View>{batchQueue.items.slice(-3).map(item=><View key={item.id} style={styles.batchRow}><View style={styles.batchRowCopy}><Text style={styles.batchRowTitle}>{item.preset==="social1080"?"Social 1080":item.preset==="master4k"?"Master 4K":"Draft"}</Text><Text style={styles.batchRowMeta}>{item.settings.format.toUpperCase()} · {item.state.toUpperCase()} · {Math.round(item.progress*100)}%</Text><View style={styles.batchProgress}><View style={[styles.batchProgressFill,{width:`${Math.round(item.progress*100)}%`}]}/></View>{item.error?<Text numberOfLines={2} style={styles.batchError}>{item.errorCode??"export_failed"} · {item.error}</Text>:null}</View>{item.state==="queued"||item.state==="running"?<Pressable onPress={()=>cancelBatchItem(item)} style={styles.batchIconButton}><Ionicons name="close" size={16} color={AVIRA_COLORS.obsidian}/></Pressable>:item.state==="failed"?<Pressable onPress={()=>retryBatchItem(item)} style={styles.retryButton}><Ionicons name="refresh-outline" size={15} color={AVIRA_COLORS.obsidian}/><Text style={styles.retryText}>Retry</Text></Pressable>:<Ionicons name={item.state==="completed"?"checkmark-circle-outline":"remove-circle-outline"} size={21} color={item.state==="completed"?AVIRA_COLORS.success:AVIRA_COLORS.muted}/>}</View>)}</View>
      <Text style={styles.footerNote}>Export {getExportLabel(exportSettings)} · {state.document.title}</Text>
    </View>:null}
  </ScreenContainer>;
}
/**
 * Timeline clip with gesture-commit drag interactions: drag the body
 * to move the clip (CLIP_MOVED on release), drag the right-edge handle
 * to trim its end (CLIP_TRIMMED on release), tap to select. The math
 * lives in features/timeline/drag.ts and is unit-tested; gestures never
 * mutate the document mid-drag, so an interrupted gesture changes
 * nothing.
 */
type DraggableClipHandlers = { onSelect: () => void; onMove: (deltaUs: number) => void; onTrimEnd: (deltaUs: number) => void; pxPerSecond: number };

function createClipResponders(handlers: DraggableClipHandlers) {
  const move = PanResponder.create({
    onStartShouldSetPanResponder: () => true,
    onMoveShouldSetPanResponder: (_event, gesture) => Math.abs(gesture.dx) > 2,
    onPanResponderRelease: (_event, gesture) => {
      if (isTapDrag(gesture.dx, gesture.dy)) {
        handlers.onSelect();
        return;
      }
      const deltaUs = dragDeltaToTimeUs(gesture.dx, handlers.pxPerSecond);
      if (deltaUs !== 0) handlers.onMove(deltaUs);
    },
  });
  const trim = PanResponder.create({
    onStartShouldSetPanResponderCapture: () => true,
    onMoveShouldSetPanResponderCapture: () => true,
    onPanResponderRelease: (_event, gesture) => {
      const deltaUs = dragDeltaToTimeUs(gesture.dx, handlers.pxPerSecond);
      if (deltaUs !== 0) handlers.onTrimEnd(deltaUs);
    },
  });
  return { move, trim };
}

function DraggableClip({ leftPx, widthPx, color, selected, pxPerSecond, onSelect, onMove, onTrimEnd, showTrimHandle = true, children }: { leftPx: number; widthPx: number; color: string; selected: boolean; pxPerSecond: number; onSelect: () => void; onMove: (deltaUs: number) => void; onTrimEnd: (deltaUs: number) => void; showTrimHandle?: boolean; children: React.ReactNode }) {
  // The responders are created once and read their handlers from this
  // stable box, which an effect keeps pointed at the latest props — so
  // a gesture always commits with the current zoom and callbacks.
  const [handlersBox] = useState<DraggableClipHandlers>(() => ({ onSelect, onMove, onTrimEnd, pxPerSecond }));
  useEffect(() => {
    Object.assign(handlersBox, { onSelect, onMove, onTrimEnd, pxPerSecond });
  });
  const [responders] = useState(() => createClipResponders(handlersBox));
  return <View {...responders.move.panHandlers} style={[styles.clip, { left: leftPx, width: widthPx, backgroundColor: color }, selected && styles.clipSelected]}>{children}{showTrimHandle?<View {...responders.trim.panHandlers} style={styles.trimHandle} accessibilityLabel="Drag to trim clip end" />:null}</View>;
}
function PreviewSurface({ clip, frameUri, playing, sourceTimeUs, onPlaybackTime, onPlaybackStop }: { clip?: { id?: string; sourceUri?: string; sourceKind?: "photo" | "video" | "audio"; kind: string; name: string; startUs: number; durationUs: number; sourceStartUs?: number }; frameUri: string | null; playing: boolean; sourceTimeUs: number; onPlaybackTime: (timeUs: number) => void; onPlaybackStop: () => void }) {
  if (frameUri && !playing) return <Image source={{ uri: frameUri }} contentFit="contain" style={styles.mediaPreview} />;
  if (clip?.sourceUri && (clip.sourceKind === "video" || clip.kind === "video" && !clip.sourceKind)) return <PlayableVideo clipId={clip.id} uri={clip.sourceUri} playing={playing} sourceTimeUs={sourceTimeUs} clipStartUs={clip.startUs} clipDurationUs={clip.durationUs} sourceStartUs={clip.sourceStartUs ?? 0} onPlaybackTime={onPlaybackTime} onPlaybackStop={onPlaybackStop} />;
  if (clip?.sourceUri) return <Image source={{ uri: clip.sourceUri }} contentFit="contain" style={styles.mediaPreview} />;
  return <View style={styles.previewGlow}><AviraSectorMark sector="video" size={64} color={AVIRA_COLORS.platinum} accent={AVIRA_COLORS.ivory} /><Text style={styles.previewTitle}>A.V.I.R.A.</Text><Text style={styles.previewCaption}>CREATE BEYOND THE FRAME</Text></View>;
}
function AudioTransport({ clipId, uri, playing, sourceTimeUs }: { clipId?: string; uri?: string; playing: boolean; sourceTimeUs: number }) {
  const player = useAudioPlayer(uri ?? null, { updateInterval: 100 });
  const lastClipId = useRef<string | undefined>(undefined);
  const wasPlaying = useRef(false);

  useEffect(() => {
    if (!uri || !clipId) {
      player.pause();
      lastClipId.current = undefined;
      wasPlaying.current = playing;
      return;
    }

    const targetSeconds = Math.max(0, sourceTimeUs / 1_000_000);
    const clipChanged = lastClipId.current !== clipId;
    const justStarted = playing && !wasPlaying.current;
    const drifted = Math.abs(player.currentTime - targetSeconds) > 0.25;
    const shouldSeek = !playing || clipChanged || justStarted || drifted;
    let cancelled = false;

    const synchronize = async () => {
      if (shouldSeek) await player.seekTo(targetSeconds);
      if (cancelled) return;
      if (playing) player.play(); else player.pause();
    };

    void synchronize().catch(() => {
      if (!cancelled) player.pause();
    });
    lastClipId.current = clipId;
    wasPlaying.current = playing;
    return () => { cancelled = true; };
  }, [clipId, player, playing, sourceTimeUs, uri]);

  return null;
}
function PlayableVideo({ clipId, uri, playing, sourceTimeUs, clipStartUs, clipDurationUs, sourceStartUs, onPlaybackTime, onPlaybackStop }: { clipId?: string; uri: string; playing: boolean; sourceTimeUs: number; clipStartUs: number; clipDurationUs: number; sourceStartUs: number; onPlaybackTime: (timeUs: number) => void; onPlaybackStop: () => void }) {
  const player = useVideoPlayer(uri, (instance) => {
    instance.loop = false;
    instance.timeUpdateEventInterval = 0.1;
  });
  const lastClipId = useRef<string | undefined>(undefined);

  useEffect(() => {
    if (playing) player.play(); else player.pause();
  }, [player, playing]);

  useEffect(() => {
    const subscription = player.addListener("timeUpdate", ({ currentTime }) => {
      const sourceTimeUs = Math.round(currentTime * 1_000_000);
      const elapsedInClipUs = Math.max(0, sourceTimeUs - sourceStartUs);
      const clipEndUs = clipStartUs + clipDurationUs;
      const timelineTimeUs = clipStartUs + elapsedInClipUs;
      if (timelineTimeUs >= clipEndUs) {
        onPlaybackTime(clipEndUs);
        player.pause();
        onPlaybackStop();
        return;
      }
      onPlaybackTime(timelineTimeUs);
    });
    const endSubscription = player.addListener("playToEnd", onPlaybackStop);
    return () => {
      subscription.remove();
      endSubscription.remove();
    };
  }, [clipDurationUs, clipStartUs, onPlaybackStop, onPlaybackTime, player, sourceStartUs]);

  useEffect(() => {
    if (lastClipId.current === clipId && playing) return;
    const deltaSeconds = sourceTimeUs / 1_000_000 - player.currentTime;
    if (Math.abs(deltaSeconds) > 0.05) player.seekBy(deltaSeconds);
    lastClipId.current = clipId;
  }, [clipId, player, playing, sourceTimeUs]);

  return <VideoView player={player} contentFit="contain" nativeControls={false} style={styles.mediaPreview} />;
}
function Tool({ label, icon, onPress }: { label: string; icon: keyof typeof Ionicons.glyphMap; onPress: () => void }) { const feedback = useAviraFeedback(); return <Pressable style={styles.tool} onPress={() => { feedback.trigger("commit"); onPress(); }}><Ionicons name={icon} size={20} color={AVIRA_COLORS.obsidian} /><Text style={styles.toolLabel}>{label}</Text></Pressable>; }
const styles = StyleSheet.create({
screen:{backgroundColor:AVIRA_COLORS.paper,flex:1},header:{height:58,paddingHorizontal:16,flexDirection:"row",alignItems:"center",justifyContent:"space-between",borderBottomWidth:StyleSheet.hairlineWidth,borderBottomColor:AVIRA_COLORS.border},headerTitle:{flexDirection:"row",alignItems:"center",gap:8},headerText:{color:AVIRA_COLORS.obsidian,fontSize:11,fontWeight:"800",letterSpacing:1.2},exportButton:{backgroundColor:AVIRA_COLORS.obsidian,borderRadius:999,paddingHorizontal:14,paddingVertical:9},exportText:{color:AVIRA_COLORS.surface,fontSize:12,fontWeight:"800"},
editorNavigation:{height:54,flexDirection:"row",paddingHorizontal:10,alignItems:"center",justifyContent:"space-around",backgroundColor:AVIRA_COLORS.surface,borderBottomWidth:1,borderBottomColor:AVIRA_COLORS.border},editorTab:{flex:1,minHeight:42,alignItems:"center",justifyContent:"center",flexDirection:"row",gap:6,borderRadius:12},editorTabActive:{backgroundColor:AVIRA_COLORS.obsidian},editorTabText:{fontSize:11,fontWeight:"800",color:AVIRA_COLORS.muted},editorTabTextActive:{color:AVIRA_COLORS.surface},panel:{flex:1,minHeight:0,padding:14,gap:12,justifyContent:"flex-start"},
previewLarge:{flex:1,minHeight:180,maxHeight:"72%",borderRadius:22,backgroundColor:AVIRA_COLORS.carbonFiber,padding:12},previewGlow:{flex:1,borderRadius:16,borderWidth:1,borderColor:AVIRA_COLORS.graphite,alignItems:"center",justifyContent:"center",overflow:"hidden"},mediaPreview:{flex:1,width:"100%",minHeight:140,borderRadius:16,overflow:"hidden",backgroundColor:AVIRA_COLORS.mediaCanvas},previewTitle:{color:AVIRA_COLORS.surface,fontSize:25,fontWeight:"800",letterSpacing:4,marginTop:10},previewCaption:{position:"absolute",bottom:28,color:AVIRA_COLORS.platinum,fontSize:9,fontWeight:"700",letterSpacing:1.6},previewMeta:{flexDirection:"row",justifyContent:"space-between",gap:8,marginTop:10},time:{color:AVIRA_COLORS.surface,fontSize:12,fontWeight:"800"},previewState:{color:AVIRA_COLORS.platinum,fontSize:9,fontWeight:"700",flex:1,textAlign:"right"},
transport:{height:48,flexDirection:"row",alignItems:"center",justifyContent:"center",gap:24},playButton:{backgroundColor:AVIRA_COLORS.obsidian,width:42,height:42,borderRadius:21,alignItems:"center",justifyContent:"center"},transportHint:{color:AVIRA_COLORS.muted,fontSize:11},relinkBar:{flexDirection:"row",alignItems:"center",gap:8,backgroundColor:AVIRA_COLORS.platinum,borderRadius:12,paddingHorizontal:12,paddingVertical:9},relinkText:{flex:1,color:AVIRA_COLORS.obsidian,fontSize:10,fontWeight:"700"},relinkButton:{backgroundColor:AVIRA_COLORS.obsidian,borderRadius:999,paddingHorizontal:11,paddingVertical:6},relinkButtonText:{color:AVIRA_COLORS.surface,fontSize:10,fontWeight:"800"},secondaryAction:{minHeight:42,paddingHorizontal:14,borderRadius:12,backgroundColor:AVIRA_COLORS.platinum,flexDirection:"row",alignItems:"center",justifyContent:"space-between"},secondaryActionText:{fontSize:10,fontWeight:"900",letterSpacing:1,color:AVIRA_COLORS.obsidian},
timelineTop:{flexDirection:"row",justifyContent:"space-between",alignItems:"center"},sectionTitle:{color:AVIRA_COLORS.obsidian,fontSize:19,fontWeight:"800"},timelineSub:{color:AVIRA_COLORS.muted,fontSize:10,fontWeight:"700",marginTop:3},zoomRow:{flexDirection:"row",alignItems:"center",gap:7},revision:{color:AVIRA_COLORS.muted,fontSize:10,fontWeight:"700"},zoomButton:{width:28,height:28,borderRadius:14,borderWidth:1,borderColor:AVIRA_COLORS.border,alignItems:"center",justifyContent:"center",backgroundColor:AVIRA_COLORS.surface},timelinePager:{height:38,flexDirection:"row",alignItems:"center",justifyContent:"center",gap:14},pageButton:{width:32,height:30,borderRadius:9,backgroundColor:AVIRA_COLORS.surface,alignItems:"center",justifyContent:"center",borderWidth:1,borderColor:AVIRA_COLORS.border},pageIndicator:{color:AVIRA_COLORS.obsidian,fontSize:10,fontWeight:"900",letterSpacing:1},followPlayhead:{paddingHorizontal:10,paddingVertical:7,borderRadius:9,backgroundColor:AVIRA_COLORS.platinum},followPlayheadText:{color:AVIRA_COLORS.obsidian,fontSize:9,fontWeight:"900"},
timelineFixed:{alignSelf:"center",borderRadius:16,backgroundColor:AVIRA_COLORS.pearl,borderWidth:1,borderColor:AVIRA_COLORS.border,overflow:"hidden",paddingTop:8,paddingBottom:8},timelineRulerRow:{height:30,flexDirection:"row"},timelineLabelSpacer:{width:82,backgroundColor:AVIRA_COLORS.arctic,borderRightWidth:1,borderRightColor:AVIRA_COLORS.border},timelineRuler:{flex:1,position:"relative",borderBottomWidth:1,borderBottomColor:AVIRA_COLORS.border},rulerLabel:{position:"absolute",top:6,color:AVIRA_COLORS.muted,fontSize:8,fontWeight:"700"},trackRow:{height:65,flexDirection:"row",borderBottomWidth:1,borderBottomColor:AVIRA_COLORS.arctic},trackLabel:{width:82,padding:6,backgroundColor:AVIRA_COLORS.arctic,borderRightWidth:1,borderRightColor:AVIRA_COLORS.border,justifyContent:"center"},trackName:{color:AVIRA_COLORS.obsidian,fontSize:9,fontWeight:"800"},trackKind:{color:AVIRA_COLORS.muted,fontSize:8,marginTop:3},trackAction:{color:AVIRA_COLORS.obsidian,fontSize:8,fontWeight:"900",marginTop:3},trackLane:{flex:1,position:"relative"},clip:{position:"absolute",top:10,bottom:10,borderRadius:8,paddingHorizontal:7,justifyContent:"center",overflow:"hidden"},clipSelected:{borderWidth:2,borderColor:AVIRA_COLORS.platinum},clipText:{color:AVIRA_COLORS.surface,fontSize:9,fontWeight:"800"},trimHandle:{position:"absolute",right:0,top:0,bottom:0,width:14,borderLeftWidth:1,borderLeftColor:"rgba(255,255,255,0.35)",backgroundColor:"rgba(255,255,255,0.12)",borderTopRightRadius:9,borderBottomRightRadius:9},keyframeRow:{position:"absolute",left:0,right:0,bottom:4,height:8},keyframe:{position:"absolute",width:6,height:6,backgroundColor:AVIRA_COLORS.platinum,transform:[{rotate:"45deg"}]},timelinePlayhead:{position:"absolute",top:8,bottom:8,width:2,backgroundColor:AVIRA_COLORS.obsidian,zIndex:8},timelineBottom:{flexDirection:"row",alignItems:"center",justifyContent:"space-between",gap:8},
selectionCard:{backgroundColor:AVIRA_COLORS.surface,borderRadius:20,borderWidth:1,borderColor:AVIRA_COLORS.border,padding:16,gap:12},selectionTitleRow:{flexDirection:"row",justifyContent:"space-between",alignItems:"center"},selectionEyebrow:{color:AVIRA_COLORS.muted,fontSize:10,fontWeight:"800",letterSpacing:1.5},selectionTitle:{color:AVIRA_COLORS.obsidian,fontSize:17,fontWeight:"800",marginTop:4,maxWidth:220},selectionTime:{color:AVIRA_COLORS.obsidian,fontSize:12,fontWeight:"800"},textInput:{marginTop:6,borderRadius:12,backgroundColor:AVIRA_COLORS.paper,padding:12,color:AVIRA_COLORS.obsidian,fontSize:14,minHeight:46},editToolGrid:{flexDirection:"row",flexWrap:"wrap",justifyContent:"space-between",gap:12},tool:{width:"22%",minHeight:68,alignItems:"center",justifyContent:"center",gap:6,backgroundColor:AVIRA_COLORS.paper,borderRadius:12},toolLabel:{color:AVIRA_COLORS.muted,fontSize:9,textAlign:"center",fontWeight:"700"},footerNote:{color:AVIRA_COLORS.muted,fontSize:10,textAlign:"center",lineHeight:15,paddingHorizontal:8},
exportSettings:{backgroundColor:AVIRA_COLORS.surface,borderRadius:18,borderWidth:1,borderColor:AVIRA_COLORS.border,padding:14,gap:8},exportSettingsLabel:{color:AVIRA_COLORS.muted,fontSize:9,fontWeight:"800",letterSpacing:1.2},exportPresetRow:{flexDirection:"row",gap:7,marginTop:2},exportPreset:{borderColor:AVIRA_COLORS.border,borderRadius:999,borderWidth:1,paddingHorizontal:10,paddingVertical:8},exportPresetActive:{backgroundColor:AVIRA_COLORS.obsidian,borderColor:AVIRA_COLORS.obsidian},exportPresetText:{color:AVIRA_COLORS.muted,fontSize:10,fontWeight:"800"},exportPresetTextActive:{color:AVIRA_COLORS.surface},exportSettingsMeta:{color:AVIRA_COLORS.muted,fontSize:9,marginTop:2},batchActions:{flexDirection:"row",gap:8,marginTop:6},batchButton:{alignItems:"center",backgroundColor:AVIRA_COLORS.obsidian,borderRadius:12,flex:1,flexDirection:"row",gap:6,justifyContent:"center",minHeight:44,paddingHorizontal:10},batchButtonText:{color:AVIRA_COLORS.surface,fontSize:10,fontWeight:"800"},queueButton:{alignItems:"center",backgroundColor:AVIRA_COLORS.platinum,borderRadius:12,flexDirection:"row",gap:5,justifyContent:"center",minHeight:44,paddingHorizontal:12},queueButtonText:{color:AVIRA_COLORS.obsidian,fontSize:10,fontWeight:"800"},batchPanel:{backgroundColor:AVIRA_COLORS.obsidian,borderRadius:18,gap:9,padding:12},batchPanelHeader:{alignItems:"flex-end",flexDirection:"row",justifyContent:"space-between"},batchPanelTitle:{color:AVIRA_COLORS.surface,fontSize:15,fontWeight:"800",marginTop:4},clearQueue:{color:AVIRA_COLORS.platinum,fontSize:10,fontWeight:"800"},batchRow:{alignItems:"center",backgroundColor:AVIRA_COLORS.carbonFiber,borderRadius:12,flexDirection:"row",gap:9,padding:9},batchRowCopy:{flex:1},batchRowTitle:{color:AVIRA_COLORS.surface,fontSize:11,fontWeight:"800"},batchRowMeta:{color:AVIRA_COLORS.mutedOnDark,fontSize:9,fontWeight:"700",marginTop:3},batchProgress:{backgroundColor:AVIRA_COLORS.graphite,borderRadius:3,height:5,marginTop:6,overflow:"hidden"},batchProgressFill:{backgroundColor:AVIRA_COLORS.platinum,height:5},batchError:{color:"#E5B6B6",fontSize:9,marginTop:4},batchIconButton:{alignItems:"center",backgroundColor:AVIRA_COLORS.platinum,borderRadius:15,height:30,justifyContent:"center",width:30},retryButton:{alignItems:"center",backgroundColor:AVIRA_COLORS.platinum,borderRadius:10,flexDirection:"row",gap:4,paddingHorizontal:9,paddingVertical:7},retryText:{color:AVIRA_COLORS.obsidian,fontSize:9,fontWeight:"800"},emptyQueue:{color:AVIRA_COLORS.mutedOnDark,fontSize:11,lineHeight:17}
});
