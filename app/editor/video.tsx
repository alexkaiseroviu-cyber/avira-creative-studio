import { Ionicons } from "@expo/vector-icons";
import { Image } from "expo-image";
import { useAudioPlayer } from "expo-audio";
import { router, useLocalSearchParams } from "expo-router";
import { useCallback, useEffect, useMemo, useReducer, useRef, useState } from "react";
import { Platform, Pressable, ScrollView, StyleSheet, Text, TextInput, View } from "react-native";
import { useVideoPlayer, VideoView } from "expo-video";
import { AVIRA_COLORS, AviraMicroMark } from "@/components/avira-brand";
import { AviraTimelinePlayhead } from "@/components/avira-icons";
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
import { getMissingMediaExportBlockReason, getNativeExportBlockReason } from "@/features/media/native-engine";
import { buildCompositionSpec, compileTimeline, resolveGraphAt } from "@/features/timeline/compiler";
import { clampTime, getActiveClip, getClipSourceTimeUs, timelineReducer, type TimelineState } from "@/features/timeline/model";

const TRACK_WIDTH = 720;
const PX_PER_SECOND = 48;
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
  const mediaJobs = useMemo(() => new MediaJobQueue(), []);
  const [exportSettings, dispatchExport] = useReducer(exportReducer, undefined, () => createExportSettings("social1080"));
  const [batchQueue, dispatchBatch] = useReducer(batchExportReducer, undefined, () => ({ items: [], revision: 0 } satisfies BatchExportQueue));
  const batchJobMap = useRef(new Map<string, string>());
  const [batchOpen, setBatchOpen] = useState(false);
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

  const selectAt = (timeUs: number) => dispatch({ type: "PLAYHEAD_SET", timeUs });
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
  void compositionSpec;
  // Native composition *playback* is not shipped in this build on either
  // platform (see docs/PHASE1.md): multi-clip timelines keep the still-frame
  // scrub preview plus the single-clip player, labelled honestly below.
  const compositionPreviewUnavailable = graph.requiredFeatures.includes("multipleClips") || graph.requiredFeatures.includes("layers");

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
  }, [mediaEngine, mediaJobs, playing, restored, previewClip?.sourceKind, previewSourceUri, state.document.id, state.document.playheadUs, previewSourceTimeUs]);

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
      const blockReason = getNativeExportBlockReason(mediaEngine.capabilities, exportRequest, Platform.OS as "ios" | "android" | "web");
      if (blockReason) throw new Error(blockReason);
      const missingReason = getMissingMediaExportBlockReason(state.document, missingAssetIds);
      if (missingReason) throw new Error(missingReason);
      report(0.1);
      const result = await mediaEngine.exportProject(exportRequest, { signal, onProgress: report });
      report(1);
      return { ...result, settings: exportSettings };
    });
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
      });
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

  const addTextClip = () => {
    const durationUs = 3_000_000;
    dispatch({ type: "CLIP_ADDED", trackId: "track-text", clip: { id: `clip-title-${Date.now()}`, kind: "text", name: "New title", startUs: clampTime(state.document.playheadUs, state.document.durationUs - durationUs), durationUs, color: AVIRA_COLORS.platinum, text: "NEW TITLE", positionX: 0.5, positionY: 0.76, opacity: 1, keyframes: [] } });
    setText("NEW TITLE");
  };

  return <ScreenContainer style={styles.screen}>
      <View style={styles.header}><Pressable onPress={() => { feedback.trigger("tap"); router.back(); }} hitSlop={12}><Ionicons name="close" size={24} color={AVIRA_COLORS.obsidian} /></Pressable><View style={styles.headerTitle}><AviraMicroMark size={24} /><Text style={styles.headerText}>A.V.I.R.A. / VIDEO</Text></View><Pressable style={styles.exportButton} onPress={startExport}><Text style={styles.exportText}>{exported ? "Done" : exporting ? `Cancel · ${Math.round((exportSnapshot?.progress ?? 0) * 100)}%` : exportSnapshot?.state === "failed" ? "Retry" : "Export"}</Text></Pressable></View>
      <View style={styles.exportSettings}><Text style={styles.exportSettingsLabel}>DELIVERY PROFILE</Text><View style={styles.exportPresetRow}>{(["draft", "social1080", "master4k"] as ExportPreset[]).map((preset) => <Pressable key={preset} onPress={() => dispatchExport({ type: "PRESET_SET", preset })} style={[styles.exportPreset, exportSettings.preset === preset && styles.exportPresetActive]}><Text style={[styles.exportPresetText, exportSettings.preset === preset && styles.exportPresetTextActive]}>{preset === "social1080" ? "Social 1080" : preset === "master4k" ? "Master 4K" : "Draft"}</Text></Pressable>)}</View><Text style={styles.exportSettingsMeta}>{getExportLabel(exportSettings)} · {exportSettings.quality} quality target · {exportSettings.includeAudio ? "audio on" : "audio off"}</Text><View style={styles.batchActions}><Pressable accessibilityRole="button" accessibilityLabel="Queue all export profiles" onPress={enqueueBatch} style={styles.batchButton}><Ionicons name="layers-outline" size={16} color={AVIRA_COLORS.surface} /><Text style={styles.batchButtonText}>Queue all profiles</Text></Pressable><Pressable accessibilityRole="button" accessibilityLabel="Open export queue" onPress={() => setBatchOpen((value) => !value)} style={styles.queueButton}><Ionicons name="list-outline" size={16} color={AVIRA_COLORS.obsidian} /><Text style={styles.queueButtonText}>Queue {batchQueue.items.length ? `· ${batchQueue.items.length}` : ""}</Text></Pressable></View></View>
      {batchOpen ? <View style={styles.batchPanel}><View style={styles.batchPanelHeader}><View><Text style={styles.exportSettingsLabel}>BATCH QUEUE</Text><Text style={styles.batchPanelTitle}>{getBatchSummary(batchQueue).active ? "Processing exports" : "Export history"}</Text></View><Pressable onPress={() => dispatchBatch({ type: "CLEAR_FINISHED" })}><Text style={styles.clearQueue}>Clear finished</Text></Pressable></View>{batchQueue.items.length ? batchQueue.items.map((item) => <View key={item.id} style={styles.batchRow}><View style={styles.batchRowCopy}><Text style={styles.batchRowTitle}>{item.preset === "social1080" ? "Social 1080" : item.preset === "master4k" ? "Master 4K" : "Draft"}</Text><Text style={styles.batchRowMeta}>{item.settings.format.toUpperCase()} · {item.state.toUpperCase()} · {Math.round(item.progress * 100)}%</Text><View style={styles.batchProgress}><View style={[styles.batchProgressFill, { width: `${Math.round(item.progress * 100)}%` }]} /></View>{item.error ? <Text style={styles.batchError}>{item.errorCode ?? "export_failed"} · {item.error}</Text> : null}</View>{item.state === "queued" || item.state === "running" ? <Pressable accessibilityLabel={`Cancel ${item.preset} export`} onPress={() => cancelBatchItem(item)} style={styles.batchIconButton}><Ionicons name="close" size={16} color={AVIRA_COLORS.obsidian} /></Pressable> : item.state === "failed" ? <Pressable accessibilityLabel={`Retry ${item.preset} export`} onPress={() => retryBatchItem(item)} style={styles.retryButton}><Ionicons name="refresh-outline" size={15} color={AVIRA_COLORS.obsidian} /><Text style={styles.retryText}>Retry</Text></Pressable> : <Ionicons name={item.state === "completed" ? "checkmark-circle-outline" : "remove-circle-outline"} size={21} color={item.state === "completed" ? AVIRA_COLORS.success : AVIRA_COLORS.muted} />}</View>) : <Text style={styles.emptyQueue}>Queue multiple delivery profiles from this project. Work continues sequentially and remains local-first.</Text>}</View> : null}
    <ScrollView contentContainerStyle={styles.content} showsVerticalScrollIndicator={false}>
      <View style={styles.preview}><PreviewSurface clip={selectedVideo} frameUri={previewFrameUri} playing={playing} sourceTimeUs={activeVideoSourceTimeUs} onPlaybackTime={updatePlayheadFromPlayback} onPlaybackStop={stopPlayback} />{Platform.OS !== "web" ? <AudioTransport clipId={activeAudio?.id} uri={activeAudio?.sourceUri} playing={playing} sourceTimeUs={activeAudioSourceTimeUs} /> : null}<View style={styles.previewMeta}><Text style={styles.time}>{formatTime(state.document.playheadUs)} / {formatTime(state.document.durationUs)}</Text><Text style={styles.previewState}>{compositionPreviewUnavailable ? "COMPOSITION PREVIEW UNAVAILABLE IN THIS BUILD · " : ""}{exportSnapshot?.state === "failed" ? `${exportSnapshot.errorCode ?? "unknown"} · ${exportSnapshot.error ?? "Export failed"}` : exporting ? "EXPORTING PREVIEW" : exported ? "EXPORT READY" : selectedVideo?.sourceUri ? "IMPORTED MEDIA · LOCAL" : previewSnapshot?.state === "running" ? "BUILDING FRAME" : previewFrameTimeUs !== null ? `FRAME READY · ${formatTime(previewFrameTimeUs)}` : mediaEngine.capabilities.decoding ? "PREVIEW · NATIVE ENGINE" : "PREVIEW · LOCAL FALLBACK"}</Text></View></View>
      <View style={styles.transport}><Pressable onPress={() => dispatch({ type: "PLAYHEAD_SET", timeUs: 0 })}><Ionicons name="play-skip-back" size={20} color={AVIRA_COLORS.obsidian} /></Pressable><Pressable style={styles.playButton} onPress={() => setPlaying((value) => !value)}><Ionicons name={playing ? "pause" : "play"} size={20} color={AVIRA_COLORS.surface} /></Pressable><Pressable onPress={() => dispatch({ type: "PLAYHEAD_SET", timeUs: state.document.playheadUs + 1_000_000 })}><Ionicons name="play-skip-forward" size={20} color={AVIRA_COLORS.obsidian} /></Pressable><Text style={styles.transportHint}>{playing ? "Playing timeline" : "Press play to preview"}</Text></View>
      <View style={styles.timelineHeader}><Text style={styles.sectionTitle}>Timeline</Text><Text style={styles.revision}>Revision {state.document.revision}</Text></View>
      <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.timelineScroll}><View style={[styles.timeline, { width: TRACK_WIDTH }]}><Pressable style={styles.ruler} onPress={(event) => selectAt((event.nativeEvent.locationX / PX_PER_SECOND) * 1_000_000)}>{[0, 2, 4, 6, 8, 10, 12].map((second) => <Text key={second} style={[styles.rulerLabel, { left: second * PX_PER_SECOND }]}>{`0:${String(second).padStart(2, "0")}`}</Text>)}<View style={[styles.playheadPosition, { left: state.document.playheadUs / 1_000_000 * PX_PER_SECOND }]}><AviraTimelinePlayhead height={120} /></View></Pressable>{state.document.tracks.map((track) => <View key={track.id} style={styles.trackRow}><View style={styles.trackLabel}><Text style={styles.trackName}>{track.name}</Text><Text style={styles.trackKind}>{track.kind}</Text>{track.kind === "audio" ? <Pressable onPress={() => dispatch({ type: "TRACK_FLAGS_SET", trackId: track.id, flags: { muted: !track.muted } })}><Text style={styles.trackKind}>{track.muted ? "UNMUTE" : "MUTE"}</Text></Pressable> : track.kind === "video" ? <Pressable onPress={() => dispatch({ type: "TRACK_FLAGS_SET", trackId: track.id, flags: { hidden: !track.hidden } })}><Text style={styles.trackKind}>{track.hidden ? "SHOW" : "HIDE"}</Text></Pressable> : null}</View><View style={styles.trackLane}>{track.clips.map((clip) => <Pressable key={clip.id} onPress={() => dispatch({ type: "CLIP_SELECTED", clipId: clip.id })} style={[styles.clip, { left: clip.startUs / 1_000_000 * PX_PER_SECOND, width: Math.max(42, clip.durationUs / 1_000_000 * PX_PER_SECOND), backgroundColor: clip.color }, selectedClipId === clip.id && styles.clipSelected]}><Text numberOfLines={1} style={styles.clipText}>{clip.name}</Text>{clip.keyframes.length ? <View style={styles.keyframeRow}>{clip.keyframes.map((keyframe) => <View key={keyframe.id} style={[styles.keyframe, { left: keyframe.timeUs / 1_000_000 * PX_PER_SECOND }]} />)}</View> : null}</Pressable>)}</View></View>)}</View></ScrollView>
      <View style={styles.selectionCard}><View style={styles.selectionTitleRow}><View><Text style={styles.selectionEyebrow}>SELECTED CLIP</Text><Text style={styles.selectionTitle}>{selected?.name ?? "Nothing selected"}</Text></View><Text style={styles.selectionTime}>{selected ? formatTime(selected.durationUs) : "—"}</Text></View>{selected?.kind === "text" ? <TextInput value={text} onChangeText={(value) => { setText(value); dispatch({ type: "TEXT_UPDATED", clipId: selected.id, text: value }); }} style={styles.textInput} placeholder="Edit title" placeholderTextColor={AVIRA_COLORS.muted} /> : null}<View style={styles.toolRow}><Tool label="Add Text" icon="add-circle-outline" onPress={addTextClip} /><Tool label="Move +1s" icon="arrow-forward-outline" onPress={() => selected && dispatch({ type: "CLIP_MOVED", clipId: selected.id, deltaUs: 1_000_000 })} /><Tool label="Remove" icon="trash-outline" onPress={() => selected && dispatch({ type: "CLIP_REMOVED", clipId: selected.id })} /></View><View style={styles.toolRow}><Tool label="Trim -0.5s" icon="cut-outline" onPress={() => selected && dispatch({ type: "CLIP_TRIMMED", clipId: selected.id, edge: "end", deltaUs: -500_000 })} /><Tool label="Split" icon="git-commit-outline" onPress={() => selected && dispatch({ type: "CLIP_SPLIT", clipId: selected.id, atUs: state.document.playheadUs })} /><Tool label="Keyframe" icon="diamond-outline" onPress={() => selected && dispatch({ type: "KEYFRAME_ADDED", clipId: selected.id, keyframe: { id: `kf-${Date.now()}`, parameter: "opacity", timeUs: localSelectedTime, value: 1 } })} /><Tool label="Undo" icon="arrow-undo-outline" onPress={() => dispatch({ type: "UNDO" })} /><Tool label="Redo" icon="arrow-redo-outline" onPress={() => dispatch({ type: "REDO" })} /></View></View>
      <Text style={styles.footerNote}>Non-destructive timeline · {restored ? "Autosaved locally" : "Restoring local project"} · Export {getExportLabel(exportSettings)} · A.V.I.R.A. Platinum Silver micro-mark</Text>
    </ScrollView>
  </ScreenContainer>;
}
function PreviewSurface({ clip, frameUri, playing, sourceTimeUs, onPlaybackTime, onPlaybackStop }: { clip?: { id?: string; sourceUri?: string; sourceKind?: "photo" | "video" | "audio"; kind: string; name: string; startUs: number; durationUs: number; sourceStartUs?: number }; frameUri: string | null; playing: boolean; sourceTimeUs: number; onPlaybackTime: (timeUs: number) => void; onPlaybackStop: () => void }) {
  if (frameUri && !playing) return <Image source={{ uri: frameUri }} contentFit="contain" style={styles.mediaPreview} />;
  if (clip?.sourceUri && (clip.sourceKind === "video" || clip.kind === "video" && !clip.sourceKind)) return <PlayableVideo clipId={clip.id} uri={clip.sourceUri} playing={playing} sourceTimeUs={sourceTimeUs} clipStartUs={clip.startUs} clipDurationUs={clip.durationUs} sourceStartUs={clip.sourceStartUs ?? 0} onPlaybackTime={onPlaybackTime} onPlaybackStop={onPlaybackStop} />;
  if (clip?.sourceUri) return <Image source={{ uri: clip.sourceUri }} contentFit="contain" style={styles.mediaPreview} />;
  return <View style={styles.previewGlow}><AviraMicroMark size={54} color={AVIRA_COLORS.platinum} pupil={AVIRA_COLORS.platinum} /><Text style={styles.previewTitle}>A.V.I.R.A.</Text><Text style={styles.previewCaption}>CREATE BEYOND THE FRAME</Text></View>;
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
const styles = StyleSheet.create({ screen: { backgroundColor: AVIRA_COLORS.paper }, header: { height: 62, paddingHorizontal: 18, flexDirection: "row", alignItems: "center", justifyContent: "space-between", borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: AVIRA_COLORS.border }, headerTitle: { flexDirection: "row", alignItems: "center", gap: 8 }, headerText: { color: AVIRA_COLORS.obsidian, fontSize: 11, fontWeight: "800", letterSpacing: 1.2 }, exportButton: { backgroundColor: AVIRA_COLORS.obsidian, borderRadius: 999, paddingHorizontal: 14, paddingVertical: 9 }, exportText: { color: AVIRA_COLORS.surface, fontSize: 12, fontWeight: "800" }, exportSettings: { backgroundColor: AVIRA_COLORS.surface, borderBottomColor: AVIRA_COLORS.border, borderBottomWidth: 1, paddingHorizontal: 18, paddingVertical: 10 }, exportSettingsLabel: { color: AVIRA_COLORS.muted, fontSize: 9, fontWeight: "800", letterSpacing: 1.2 }, exportPresetRow: { flexDirection: "row", gap: 7, marginTop: 7 }, exportPreset: { borderColor: AVIRA_COLORS.border, borderRadius: 999, borderWidth: 1, paddingHorizontal: 10, paddingVertical: 7 }, exportPresetActive: { backgroundColor: AVIRA_COLORS.obsidian, borderColor: AVIRA_COLORS.obsidian }, exportPresetText: { color: AVIRA_COLORS.muted, fontSize: 10, fontWeight: "800" }, exportPresetTextActive: { color: AVIRA_COLORS.surface }, exportSettingsMeta: { color: AVIRA_COLORS.muted, fontSize: 9, marginTop: 7 }, content: { padding: 18, paddingBottom: 80, gap: 16 }, preview: { borderRadius: 24, backgroundColor: AVIRA_COLORS.carbonFiber, padding: 16, minHeight: 280 }, previewGlow: { flex: 1, borderRadius: 16, borderWidth: 1, borderColor: AVIRA_COLORS.graphite, alignItems: "center", justifyContent: "center", overflow: "hidden" }, mediaPreview: { flex: 1, width: "100%", minHeight: 235, borderRadius: 16, overflow: "hidden" }, previewTitle: { color: AVIRA_COLORS.surface, fontSize: 25, fontWeight: "800", letterSpacing: 4, marginTop: 10 }, previewCaption: { position: "absolute", bottom: 28, color: AVIRA_COLORS.platinum, fontSize: 9, fontWeight: "700", letterSpacing: 1.6 }, previewMeta: { flexDirection: "row", justifyContent: "space-between", marginTop: 12 }, time: { color: AVIRA_COLORS.surface, fontSize: 12, fontWeight: "800" }, previewState: { color: AVIRA_COLORS.platinum, fontSize: 10, fontWeight: "700" }, transport: { flexDirection: "row", alignItems: "center", justifyContent: "center", gap: 22, paddingVertical: 4 }, playButton: { backgroundColor: AVIRA_COLORS.obsidian, width: 42, height: 42, borderRadius: 21, alignItems: "center", justifyContent: "center" }, transportHint: { color: AVIRA_COLORS.muted, fontSize: 12, marginLeft: 2 }, timelineHeader: { flexDirection: "row", justifyContent: "space-between", alignItems: "center" }, sectionTitle: { color: AVIRA_COLORS.obsidian, fontSize: 19, fontWeight: "800" }, revision: { color: AVIRA_COLORS.muted, fontSize: 11, fontWeight: "700" }, timelineScroll: { paddingBottom: 4 }, timeline: { borderRadius: 18, backgroundColor: AVIRA_COLORS.pearl, borderWidth: 1, borderColor: AVIRA_COLORS.border, paddingTop: 32, paddingBottom: 10, overflow: "hidden" }, ruler: { height: 22, borderBottomWidth: 1, borderBottomColor: AVIRA_COLORS.border, position: "relative" }, rulerLabel: { position: "absolute", top: 1, color: AVIRA_COLORS.muted, fontSize: 9, fontWeight: "700" }, playheadPosition: { position: "absolute", top: 0, zIndex: 6 }, trackRow: { height: 62, flexDirection: "row", borderBottomWidth: 1, borderBottomColor: AVIRA_COLORS.arctic }, trackLabel: { width: 90, padding: 8, backgroundColor: AVIRA_COLORS.arctic, borderRightWidth: 1, borderRightColor: AVIRA_COLORS.border }, trackName: { color: AVIRA_COLORS.obsidian, fontSize: 10, fontWeight: "800" }, trackKind: { color: AVIRA_COLORS.muted, fontSize: 9, marginTop: 4 }, trackLane: { flex: 1, position: "relative" }, clip: { position: "absolute", top: 10, bottom: 10, borderRadius: 9, paddingHorizontal: 10, justifyContent: "center", overflow: "hidden" }, clipSelected: { borderWidth: 2, borderColor: AVIRA_COLORS.platinum }, clipText: { color: AVIRA_COLORS.surface, fontSize: 10, fontWeight: "800" }, keyframeRow: { position: "absolute", left: 0, right: 0, bottom: 4, height: 8 }, keyframe: { position: "absolute", width: 6, height: 6, backgroundColor: AVIRA_COLORS.platinum, transform: [{ rotate: "45deg" }] }, selectionCard: { backgroundColor: AVIRA_COLORS.surface, borderRadius: 20, borderWidth: 1, borderColor: AVIRA_COLORS.border, padding: 16 }, selectionTitleRow: { flexDirection: "row", justifyContent: "space-between", alignItems: "center" }, selectionEyebrow: { color: AVIRA_COLORS.muted, fontSize: 10, fontWeight: "800", letterSpacing: 1.5 }, selectionTitle: { color: AVIRA_COLORS.obsidian, fontSize: 17, fontWeight: "800", marginTop: 4 }, selectionTime: { color: AVIRA_COLORS.obsidian, fontSize: 12, fontWeight: "800" }, textInput: { marginTop: 14, borderRadius: 12, backgroundColor: AVIRA_COLORS.paper, padding: 12, color: AVIRA_COLORS.obsidian, fontSize: 14 }, toolRow: { flexDirection: "row", justifyContent: "space-between", gap: 6, marginTop: 15 }, tool: { flex: 1, alignItems: "center", gap: 5 }, toolLabel: { color: AVIRA_COLORS.muted, fontSize: 9, textAlign: "center" }, batchActions: { flexDirection: "row", gap: 8, marginTop: 10 }, batchButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.obsidian, borderRadius: 12, flex: 1, flexDirection: "row", gap: 6, justifyContent: "center", minHeight: 42, paddingHorizontal: 10 }, batchButtonText: { color: AVIRA_COLORS.surface, fontSize: 10, fontWeight: "800" }, queueButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.platinum, borderRadius: 12, flexDirection: "row", gap: 5, justifyContent: "center", minHeight: 42, paddingHorizontal: 12 }, queueButtonText: { color: AVIRA_COLORS.obsidian, fontSize: 10, fontWeight: "800" }, batchPanel: { backgroundColor: AVIRA_COLORS.obsidian, borderRadius: 18, gap: 10, padding: 14 }, batchPanelHeader: { alignItems: "flex-end", flexDirection: "row", justifyContent: "space-between" }, batchPanelTitle: { color: AVIRA_COLORS.surface, fontSize: 16, fontWeight: "800", marginTop: 4 }, clearQueue: { color: AVIRA_COLORS.platinum, fontSize: 10, fontWeight: "800" }, batchRow: { alignItems: "center", backgroundColor: AVIRA_COLORS.carbonFiber, borderRadius: 12, flexDirection: "row", gap: 9, padding: 10 }, batchRowCopy: { flex: 1 }, batchRowTitle: { color: AVIRA_COLORS.surface, fontSize: 12, fontWeight: "800" }, batchRowMeta: { color: AVIRA_COLORS.mutedOnDark, fontSize: 9, fontWeight: "700", marginTop: 3 }, batchProgress: { backgroundColor: AVIRA_COLORS.graphite, borderRadius: 3, height: 5, marginTop: 8, overflow: "hidden" }, batchProgressFill: { backgroundColor: AVIRA_COLORS.platinum, height: 5 }, batchError: { color: "#E5B6B6", fontSize: 9, marginTop: 5 }, batchIconButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.platinum, borderRadius: 15, height: 30, justifyContent: "center", width: 30 }, retryButton: { alignItems: "center", backgroundColor: AVIRA_COLORS.platinum, borderRadius: 10, flexDirection: "row", gap: 4, paddingHorizontal: 9, paddingVertical: 7 }, retryText: { color: AVIRA_COLORS.obsidian, fontSize: 9, fontWeight: "800" }, emptyQueue: { color: AVIRA_COLORS.mutedOnDark, fontSize: 11, lineHeight: 17 }, footerNote: { color: AVIRA_COLORS.muted, fontSize: 11, textAlign: "center", lineHeight: 16, paddingHorizontal: 12 } });
