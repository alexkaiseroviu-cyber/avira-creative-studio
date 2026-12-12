import { Ionicons } from "@expo/vector-icons";
import { useCallback, useEffect, useMemo, useState } from "react";
import { ActivityIndicator, Platform, Pressable, StyleSheet, Text, View } from "react-native";
import { AVIRA_OLED_COLORS as AVIRA_COLORS, AviraSectorMark } from "@/components/avira-brand";
import { CompositionPlayerView } from "@/components/composition-player-view";
import { ScreenContainer } from "@/components/screen-container";
import { AVIRA_TYPE } from "@/constants/typography";
import { router, useLocalSearchParams } from "@/lib/navigation/router";
import { getMediaEngine } from "@/features/media/engine";
import { pickNativeMedia } from "@/features/media/native-picker";
import { loadCompositionPlayer, seekCompositionPlayer, setCompositionPlayerPlaying, type CompositionPlaybackStatus } from "@/features/media/composition-player";
import { loadLocalProject, saveLocalProject } from "@/features/projects/local-repository";
import { buildCompositionSpec, compileTimeline } from "@/features/timeline/compiler";
import { nextTimelineAppendUs } from "@/features/timeline/import-placement";
import type { TimelineClip, TimelineDocument, TimelineTrack } from "@/features/timeline/model";

const formatTime = (timeUs: number) => {
  const seconds = Math.max(0, Math.floor(timeUs / 1_000_000));
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
};

function makeClip(id: string, kind: "video" | "audio", name: string, uri: string, startUs: number, durationUs: number, assetId: string): TimelineClip {
  return { id, kind, name, assetId, sourceUri: uri, sourceKind: kind, sourceStartUs: 0, startUs, durationUs, color: kind === "video" ? "#7795A8" : "#688A9A", positionX: 0.5, positionY: 0.5, opacity: 1, scale: 1, rotation: 0, volume: 1, keyframes: [] };
}

function appendClip(document: TimelineDocument, clip: TimelineClip, trackKind: "video" | "audio"): TimelineDocument {
  let inserted = false;
  const tracks = document.tracks.map((track) => {
    if (!inserted && track.kind === trackKind && !track.locked) {
      inserted = true;
      return { ...track, clips: [...track.clips, clip] };
    }
    return track;
  });
  if (!inserted) {
    const track: TimelineTrack = { id: `track-${trackKind}-${clip.id}`, name: trackKind === "video" ? "Video" : "Audio", kind: trackKind, clips: [clip] };
    tracks.push(track);
  }
  const endUs = Math.max(document.durationUs, clip.startUs + clip.durationUs);
  return {
    ...document,
    tracks,
    durationUs: endUs,
    revision: document.revision + 1,
    selection: { clipIds: [clip.id], trackIds: tracks.filter((track) => track.clips.some((item) => item.id === clip.id)).map((track) => track.id) },
    assets: [...document.assets, { id: clip.assetId!, kind: trackKind, uri: clip.sourceUri!, originalUri: clip.sourceUri, durableUri: clip.sourceUri, name: clip.name, durationUs: clip.durationUs, status: "ready" }],
  };
}

export default function VideoEditorScreen() {
  const { projectId: routeProjectId } = useLocalSearchParams<{ projectId?: string | string[] }>();
  const projectId = Array.isArray(routeProjectId) ? routeProjectId[0] : routeProjectId;
  const playerId = useMemo(() => `avira-preview-${projectId ?? "unassigned"}`, [projectId]);
  const [document, setDocument] = useState<TimelineDocument | null>(null);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [nativeReady, setNativeReady] = useState(false);
  const [loadedSpecKey, setLoadedSpecKey] = useState("");
  const [playing, setPlaying] = useState(false);
  const [playback, setPlayback] = useState<CompositionPlaybackStatus>({ positionUs: 0, durationUs: 0, isPlaying: false, didJustFinish: false });
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    if (!projectId) return () => { active = false; };
    void loadLocalProject(projectId).then((loaded) => {
      if (!active) return;
      if (!loaded) setError("This project is not available in the local archive.");
      setDocument(loaded);
      setLoading(false);
    }).catch((reason: unknown) => {
      if (active) {
        setError(reason instanceof Error ? reason.message : "The project could not be opened.");
        setLoading(false);
      }
    });
    return () => { active = false; };
  }, [projectId]);

  const specKey = document ? `${document.id}:${document.revision}` : "";
  const playerReady = Boolean(specKey) && loadedSpecKey === specKey;
  const spec = useMemo(() => {
    if (!document) return null;
    const compiled = buildCompositionSpec(compileTimeline(document), document, "preview");
    return compiled.videoClips.length || compiled.audioClips.length ? compiled : null;
  }, [document]);

  useEffect(() => {
    let active = true;
    if (Platform.OS !== "ios" || !nativeReady || !spec) return () => { active = false; };
    setCompositionPlayerPlaying(playerId, false);
    void loadCompositionPlayer(playerId, spec).then((loaded) => {
      if (!active) return;
      setLoadedSpecKey(loaded ? specKey : "");
      if (!loaded) setError("The native composition player could not load this timeline. Check that its imported media is present and supported.");
    });
    return () => { active = false; };
  }, [nativeReady, playerId, spec, specKey]);

  useEffect(() => () => setCompositionPlayerPlaying(playerId, false), [playerId]);

  const importMedia = useCallback(async (kind: "video" | "audio") => {
    if (!document || saving) return;
    setSaving(true);
    setError(null);
    try {
      const [picked] = await pickNativeMedia(kind, false);
      if (!picked) return;
      const metadata = await getMediaEngine().probeMedia(picked.uri);
      if (!metadata.durationUs || !Number.isSafeInteger(metadata.durationUs) || metadata.durationUs <= 0) {
        throw new Error("AVIRA could not determine the selected file’s duration; it was not added to the timeline.");
      }
      const id = `asset-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
      const startUs = nextTimelineAppendUs(document, kind);
      const next = appendClip(document, makeClip(`clip-${id}`, kind, picked.name || (kind === "video" ? "Video clip" : "Audio clip"), picked.uri, startUs, metadata.durationUs, id), kind);
      await saveLocalProject(next);
      setPlaying(false);
      setLoadedSpecKey("");
      setDocument(next);
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : `Could not import ${kind}.`);
    } finally {
      setSaving(false);
    }
  }, [document, saving]);

  const handleSeek = (deltaUs: number) => {
    if (!spec) return;
    const positionUs = Math.max(0, Math.min(spec.durationUs, playback.positionUs + deltaUs));
    seekCompositionPlayer(playerId, positionUs);
    setPlayback((previous) => ({ ...previous, positionUs }));
  };

  const handlePlaybackStatus = (event: { nativeEvent: CompositionPlaybackStatus }) => {
    const next = event.nativeEvent;
    setPlayback(next);
    setPlaying(next.isPlaying);
    if (next.error) setError(next.error);
  };

  const videoCount = spec?.videoClips.length ?? 0;
  const audioCount = spec?.audioClips.length ?? 0;

  return (
    <ScreenContainer edges={["top", "left", "right", "bottom"]} style={styles.screen}>
      <View style={styles.header}>
        <Pressable accessibilityLabel="Close video editor" onPress={() => router.back()} hitSlop={12} style={styles.iconButton}><Ionicons name="close" size={22} color={AVIRA_COLORS.ivory} /></Pressable>
        <View style={styles.headerTitle}><AviraSectorMark sector="video" size={30} color={AVIRA_COLORS.platinum} accent={AVIRA_COLORS.ivory} /><View><Text style={styles.headerKicker}>A.V.I.R.A. / VIDEO</Text><Text style={styles.headerDocument} numberOfLines={1}>{document?.title ?? "Timeline Studio"}</Text></View></View>
        <Text style={styles.platform}>iOS</Text>
      </View>

      <View style={styles.content}>
        {(Boolean(projectId) && loading) ? <View style={styles.center}><ActivityIndicator color={AVIRA_COLORS.platinum} /><Text style={styles.secondary}>Opening local project…</Text></View> : <>
          <Text style={styles.eyebrow}>VIDEO STUDIO / LOCAL</Text>
          <View style={styles.previewShell}>
            {CompositionPlayerView && Platform.OS === "ios" ? <CompositionPlayerView playerId={playerId} playing={playing} onLayout={() => setNativeReady(true)} onPlaybackStatus={handlePlaybackStatus} style={[styles.preview, { aspectRatio: document?.settings?.canvas.width && document?.settings?.canvas.height ? document.settings.canvas.width / document.settings.canvas.height : 9 / 16 }]} /> : <View style={[styles.preview, styles.previewEmpty]}><Ionicons name="film-outline" size={30} color={AVIRA_COLORS.platinum} /><Text style={styles.previewEmptyText}>AVFoundation composition playback is available in the iOS app.</Text></View>}
            {spec && !playerReady && Platform.OS === "ios" && !error ? <View style={styles.loadingOverlay}><ActivityIndicator color={AVIRA_COLORS.ivory} /><Text style={styles.secondary}>Preparing composition…</Text></View> : null}
            {!spec && !error && !loading ? <View pointerEvents="none" style={styles.previewOverlay}><AviraSectorMark sector="video" size={38} color={AVIRA_COLORS.platinum} accent={AVIRA_COLORS.mutedOnDark} /><Text style={styles.previewEmptyText}>Import media to preview the composition.</Text></View> : null}
          </View>

          <View style={styles.transport}>
            <Text style={styles.time}>{formatTime(playback.positionUs)}</Text>
            <View style={styles.transportButtons}>
              <Pressable accessibilityRole="button" accessibilityLabel="Seek back five seconds" disabled={!playerReady} onPress={() => handleSeek(-5_000_000)} style={styles.transportButton}><Ionicons name="play-back" size={18} color={AVIRA_COLORS.ivory} /></Pressable>
              <Pressable accessibilityRole="button" accessibilityLabel={playing ? "Pause preview" : "Play preview"} disabled={!playerReady} onPress={() => { const next = !playing; setPlaying(next); setCompositionPlayerPlaying(playerId, next); }} style={[styles.playButton, !playerReady && styles.disabled]}><Ionicons name={playing ? "pause" : "play"} size={20} color={AVIRA_COLORS.obsidian} /></Pressable>
              <Pressable accessibilityRole="button" accessibilityLabel="Seek forward five seconds" disabled={!playerReady} onPress={() => handleSeek(5_000_000)} style={styles.transportButton}><Ionicons name="play-forward" size={18} color={AVIRA_COLORS.ivory} /></Pressable>
            </View>
            <Text style={styles.time}>{formatTime(playback.durationUs || spec?.durationUs || 0)}</Text>
          </View>

          <View style={styles.timelineCard}>
            <View style={styles.timelineHeading}><View><Text style={styles.eyebrow}>COMPOSITION</Text><Text style={styles.timelineTitle}>{videoCount} video · {audioCount} audio</Text></View><Text style={styles.duration}>{formatTime(spec?.durationUs ?? 0)}</Text></View>
            {spec ? <View style={styles.trackStack}>
              {spec.videoClips.map((clip) => <View key={clip.clipId} style={styles.trackRow}><View style={styles.trackTag}><Ionicons name="videocam-outline" size={13} color={AVIRA_COLORS.platinum} /></View><View style={[styles.clipBlock, { left: `${Math.min(90, (clip.startUs / Math.max(spec.durationUs, 1)) * 100)}%`, width: `${Math.max(8, Math.min(100, (clip.durationUs / Math.max(spec.durationUs, 1)) * 100))}%` }]}><Text numberOfLines={1} style={styles.clipName}>{clip.clipId}</Text></View></View>)}
              {spec.audioClips.map((clip) => <View key={clip.clipId} style={styles.trackRow}><View style={styles.trackTag}><Ionicons name="musical-notes-outline" size={13} color={AVIRA_COLORS.platinum} /></View><View style={[styles.clipBlock, styles.audioBlock, { left: `${Math.min(90, (clip.startUs / Math.max(spec.durationUs, 1)) * 100)}%`, width: `${Math.max(8, Math.min(100, (clip.durationUs / Math.max(spec.durationUs, 1)) * 100))}%` }]}><Text numberOfLines={1} style={styles.clipName}>{clip.clipId}</Text></View></View>)}
            </View> : <Text style={styles.secondary}>No clips yet. Add local video or audio to start a composition.</Text>}
            <View style={styles.importRow}>
              <Pressable accessibilityRole="button" disabled={saving} onPress={() => void importMedia("video")} style={[styles.importButton, saving && styles.disabled]}><Ionicons name="add" size={16} color={AVIRA_COLORS.ivory} /><Text style={styles.importText}>{saving ? "Working…" : "Add video"}</Text></Pressable>
              <Pressable accessibilityRole="button" disabled={saving} onPress={() => void importMedia("audio")} style={[styles.importButton, saving && styles.disabled]}><Ionicons name="add" size={16} color={AVIRA_COLORS.ivory} /><Text style={styles.importText}>{saving ? "Working…" : "Add audio"}</Text></Pressable>
            </View>
          </View>
          {(!projectId || error) ? <View accessibilityRole="alert" style={styles.error}><Ionicons name="alert-circle-outline" size={17} color={AVIRA_COLORS.platinum} /><Text style={styles.errorText}>{error ?? "This editor route is missing its project identifier."}</Text></View> : null}
          <Text style={styles.disclaimer}>{Platform.OS === "ios" ? "Native AVFoundation preview · local media · v1 composition contract" : "Full multitrack composition playback is iOS-only; no Android parity is claimed."}</Text>
        </>}
      </View>
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  screen: { backgroundColor: AVIRA_COLORS.obsidian },
  header: { minHeight: 68, paddingHorizontal: 16, flexDirection: "row", alignItems: "center", borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: AVIRA_COLORS.nightBorder },
  iconButton: { width: 44, height: 44, alignItems: "center", justifyContent: "center" },
  headerTitle: { flexDirection: "row", alignItems: "center", gap: 8, flexGrow: 1, minWidth: 0, marginLeft: 4 },
  headerKicker: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.platinum, letterSpacing: 1.35 },
  headerDocument: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.mutedOnDark, marginTop: 2, maxWidth: 230 },
  platform: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.platinum, letterSpacing: 1.2, paddingHorizontal: 8 },
  content: { flex: 1, paddingHorizontal: 16, paddingTop: 16, paddingBottom: 8, gap: 10 },
  center: { flex: 1, alignItems: "center", justifyContent: "center", gap: 12 },
  eyebrow: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark, letterSpacing: 1.6 },
  secondary: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.mutedOnDark, lineHeight: 20 },
  previewShell: { width: "100%", position: "relative", justifyContent: "center", alignItems: "center", overflow: "hidden", borderRadius: 16, backgroundColor: "#090B0D", borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder },
  preview: { width: "100%", maxHeight: 310, minHeight: 145 },
  previewEmpty: { alignItems: "center", justifyContent: "center", padding: 24, gap: 10 },
  previewEmptyText: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.mutedOnDark, textAlign: "center", maxWidth: 250 },
  previewOverlay: { position: "absolute", alignItems: "center", justifyContent: "center", gap: 12, padding: 20 },
  loadingOverlay: { ...StyleSheet.absoluteFill, alignItems: "center", justifyContent: "center", gap: 10, backgroundColor: "#090B0DDD" },
  transport: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", minHeight: 48, paddingHorizontal: 4 },
  time: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.platinum, minWidth: 42, fontVariant: ["tabular-nums"] },
  transportButtons: { flexDirection: "row", alignItems: "center", gap: 18 },
  transportButton: { width: 38, height: 38, alignItems: "center", justifyContent: "center" },
  playButton: { width: 42, height: 42, borderRadius: 21, backgroundColor: AVIRA_COLORS.ivory, alignItems: "center", justifyContent: "center" },
  disabled: { opacity: 0.45 },
  timelineCard: { flex: 1, minHeight: 105, padding: 14, borderRadius: 16, backgroundColor: AVIRA_COLORS.carbonFiber, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, gap: 10 },
  timelineHeading: { flexDirection: "row", justifyContent: "space-between", alignItems: "center" },
  timelineTitle: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.ivory, marginTop: 4 },
  duration: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.platinum, fontVariant: ["tabular-nums"] },
  trackStack: { gap: 5 },
  trackRow: { height: 24, position: "relative", flexDirection: "row", alignItems: "center", backgroundColor: "#111519", borderRadius: 6, overflow: "hidden" },
  trackTag: { width: 26, height: "100%", alignItems: "center", justifyContent: "center", backgroundColor: "#20272D", zIndex: 1 },
  clipBlock: { position: "absolute", height: "100%", justifyContent: "center", paddingHorizontal: 6, borderRadius: 5, backgroundColor: "#4F7185", borderWidth: 1, borderColor: "#7495A8" },
  audioBlock: { backgroundColor: "#3F6662", borderColor: "#5B8C84" },
  clipName: { color: AVIRA_COLORS.ivory, fontSize: 9, fontWeight: "700" },
  importRow: { flexDirection: "row", gap: 8, marginTop: "auto" },
  importButton: { flexDirection: "row", alignItems: "center", justifyContent: "center", gap: 5, minHeight: 36, paddingHorizontal: 12, borderRadius: 10, backgroundColor: "#222A30", borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder },
  importText: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.ivory },
  error: { flexDirection: "row", alignItems: "flex-start", gap: 8, padding: 11, borderRadius: 10, backgroundColor: "#20252A", borderWidth: 1, borderColor: "#4B5358" },
  errorText: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.ivory, flex: 1, lineHeight: 18 },
  disclaimer: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark, textAlign: "center", fontSize: 9, letterSpacing: 0.5 },
});
