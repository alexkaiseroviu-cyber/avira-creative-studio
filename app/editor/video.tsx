import { useCallback, useEffect, useMemo, useState } from "react";
import { ActivityIndicator, Platform, Pressable, StyleSheet, Text, View } from "react-native";
import { CompositionPlayerView } from "@/components/composition-player-view";
import { ScreenContainer } from "@/components/screen-container";
import { Darkroom, darkroomFont, darkroomRadius } from "@/constants/darkroom";
import { DarkroomTopBar, ModeSwitcher } from "@/components/darkroom/editor-shell";
import { EditorCanvas } from "@/components/darkroom/editor-canvas";
import { VideoTrimBar, formatUs } from "@/components/darkroom/video-trim-bar";
import { IconSymbol } from "@/components/ui/icon-symbol";
import { useAviraFeedback } from "@/components/avira-feedback";
import { router, useLocalSearchParams } from "@/lib/navigation/router";
import { getMediaEngine } from "@/features/media/engine";
import { pickNativeMedia } from "@/features/media/native-picker";
import { COMPOSITION_PLAYBACK_RATES, loadCompositionPlayer, seekCompositionPlayer, setCompositionPlayerMuted, setCompositionPlayerPlaying, setCompositionPlayerRate, type CompositionPlaybackRate, type CompositionPlaybackStatus } from "@/features/media/composition-player";
import { loadLocalProject, saveLocalProject } from "@/features/projects/local-repository";
import { buildCompositionSpec, compileTimeline } from "@/features/timeline/compiler";
import { appendTimelineClip, nextTimelineAppendUs } from "@/features/timeline/import-placement";
import type { TimelineClip, TimelineDocument } from "@/features/timeline/model";

function makeClip(id: string, kind: "video" | "audio", name: string, uri: string, startUs: number, durationUs: number, assetId: string): TimelineClip & Required<Pick<TimelineClip, "assetId" | "sourceUri">> {
  return { id, kind, name, assetId, sourceUri: uri, sourceKind: kind, sourceStartUs: 0, startUs, durationUs, color: kind === "video" ? "#3A3A3C" : "#2A2A2E", positionX: 0.5, positionY: 0.5, opacity: 1, scale: 1, rotation: 0, volume: 1, keyframes: [] };
}

const MODES = [
  { value: "wallpaper", label: "Wallpaper" },
  { value: "photo", label: "Photo" },
  { value: "video", label: "Video" },
] as const;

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
  const [muted, setMuted] = useState(false);
  const [rate, setRate] = useState<CompositionPlaybackRate>(1);
  const [loop, setLoop] = useState(false);
  const [playback, setPlayback] = useState<CompositionPlaybackStatus>({ positionUs: 0, durationUs: 0, isPlaying: false, didJustFinish: false });
  const [error, setError] = useState<string | null>(null);
  const feedback = useAviraFeedback();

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

  // Mute is imperative-only (no view prop), so re-apply it whenever a
  // (re)load completes — a recreated native view starts unmuted and
  // would otherwise desync from the editor's `muted` state.
  useEffect(() => {
    if (playerReady) setCompositionPlayerMuted(playerId, muted);
  }, [playerReady, playerId, muted]);

  // Rate is imperative-only too, and a recreated native view starts at
  // 1× — re-apply the editor's chosen rate after every (re)load.
  useEffect(() => {
    if (playerReady) setCompositionPlayerRate(playerId, rate);
  }, [playerReady, playerId, rate]);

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
      const next = appendTimelineClip(document, makeClip(`clip-${id}`, kind, picked.name || (kind === "video" ? "Video clip" : "Audio clip"), picked.uri, startUs, metadata.durationUs, id), kind);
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

  const handleScrub = (positionUs: number) => {
    if (!spec) return;
    const clamped = Math.max(0, Math.min(spec.durationUs, positionUs));
    seekCompositionPlayer(playerId, clamped);
    setPlayback((previous) => ({ ...previous, positionUs: clamped }));
  };

  const togglePlay = () => {
    if (!playerReady) return;
    const next = !playing;
    setPlaying(next);
    setCompositionPlayerPlaying(playerId, next);
  };

  const toggleMute = () => {
    const next = !muted;
    setMuted(next);
    setCompositionPlayerMuted(playerId, next);
    feedback.trigger("select");
  };

  const handlePlaybackStatus = (event: { nativeEvent: CompositionPlaybackStatus }) => {
    const next = event.nativeEvent;
    setPlayback(next);
    setPlaying(next.isPlaying);
    if (next.error) setError(next.error);
    if (next.didJustFinish && loop && playerReady && spec) {
      // Loop is a preview convenience handled in JS: rewind to zero and
      // resume. The native player has no loop flag, and didJustFinish is
      // emitted once per end-of-item, so this cannot spin.
      seekCompositionPlayer(playerId, 0);
      setCompositionPlayerPlaying(playerId, true);
      setPlaying(true);
      setPlayback((previous) => ({ ...previous, positionUs: 0, didJustFinish: false }));
    }
  };

  const switchMode = (mode: string) => {
    if (mode === "video") return;
    if (mode === "photo") router.replace("/editor/photo");
    if (mode === "wallpaper") router.replace("/editor/wallpaper");
  };

  const videoCount = spec?.videoClips.length ?? 0;
  const audioCount = spec?.audioClips.length ?? 0;
  const durationUs = playback.durationUs || spec?.durationUs || 0;

  return (
    <ScreenContainer edges={["top", "left", "right", "bottom"]} style={styles.screen}>
      <DarkroomTopBar
        title={document?.title ?? "Avira"}
        onClose={() => router.back()}
      />

      <View style={styles.content}>
        {(Boolean(projectId) && loading) ? (
          <View style={styles.center}>
            <ActivityIndicator color={Darkroom.inkMuted} />
            <Text style={styles.secondary}>Opening local project…</Text>
          </View>
        ) : <>
          <EditorCanvas height={300}>
            {CompositionPlayerView && Platform.OS === "ios" ? (
              <CompositionPlayerView
                playerId={playerId}
                playing={playing}
                onLayout={() => setNativeReady(true)}
                onPlaybackStatus={handlePlaybackStatus}
                style={[StyleSheet.absoluteFill, { aspectRatio: document?.settings?.canvas.width && document?.settings?.canvas.height ? document.settings.canvas.width / document.settings.canvas.height : 9 / 16 }]}
              />
            ) : (
              <View style={styles.previewEmpty}>
                <IconSymbol name="video" size={30} color={Darkroom.inkMuted} weight="regular" />
                <Text style={styles.previewEmptyText}>AVFoundation composition playback is available in the iOS app.</Text>
              </View>
            )}
            {spec && !playerReady && Platform.OS === "ios" && !error ? (
              <View style={styles.loadingOverlay}>
                <ActivityIndicator color={Darkroom.ink} />
                <Text style={styles.secondary}>Preparing composition…</Text>
              </View>
            ) : null}
            {!spec && !error && !loading ? (
              <View pointerEvents="none" style={styles.previewOverlay}>
                <IconSymbol name="video" size={30} color={Darkroom.inkMuted} weight="regular" />
                <Text style={styles.previewEmptyText}>Import media to preview the composition.</Text>
              </View>
            ) : null}
          </EditorCanvas>

          <VideoTrimBar
            positionUs={playback.positionUs}
            durationUs={durationUs}
            playing={playing}
            muted={muted}
            rate={rate}
            loop={loop}
            onCycleRate={() => {
              const index = COMPOSITION_PLAYBACK_RATES.indexOf(rate);
              const next = COMPOSITION_PLAYBACK_RATES[(index + 1) % COMPOSITION_PLAYBACK_RATES.length];
              setRate(next);
              setCompositionPlayerRate(playerId, next);
              feedback.trigger("select");
            }}
            onToggleLoop={() => {
              const next = !loop;
              setLoop(next);
              feedback.trigger("select");
            }}
            onTogglePlay={togglePlay}
            onToggleMute={toggleMute}
            onSeek={handleScrub}
          />

          <View style={styles.quickSeekRow}>
            <Pressable accessibilityRole="button" accessibilityLabel="Seek back five seconds" disabled={!playerReady} onPress={() => handleSeek(-5_000_000)} style={[styles.quickSeek, !playerReady && styles.disabled]}>
              <Text style={styles.quickSeekText}>−5s</Text>
            </Pressable>
            <Pressable accessibilityRole="button" accessibilityLabel="Seek forward five seconds" disabled={!playerReady} onPress={() => handleSeek(5_000_000)} style={[styles.quickSeek, !playerReady && styles.disabled]}>
              <Text style={styles.quickSeekText}>+5s</Text>
            </Pressable>
          </View>

          <View style={styles.timelineCard}>
            <View style={styles.timelineHeading}>
              <View>
                <Text style={styles.eyebrow}>COMPOSITION</Text>
                <Text style={styles.timelineTitle}>{videoCount} video · {audioCount} audio</Text>
              </View>
              <Text style={styles.duration}>{formatUs(spec?.durationUs ?? 0)}</Text>
            </View>
            {spec ? (
              <View style={styles.trackStack}>
                {spec.videoClips.map((clip) => (
                  <View key={clip.clipId} style={styles.trackRow}>
                    <View style={styles.trackTag}><IconSymbol name="video" size={12} color={Darkroom.inkMuted} weight="regular" /></View>
                    <View style={[styles.clipBlock, { left: `${Math.min(90, (clip.startUs / Math.max(spec.durationUs, 1)) * 100)}%`, width: `${Math.max(8, Math.min(100, (clip.durationUs / Math.max(spec.durationUs, 1)) * 100))}%` }]}>
                      <Text numberOfLines={1} style={styles.clipName}>{clip.clipId}</Text>
                    </View>
                  </View>
                ))}
                {spec.audioClips.map((clip) => (
                  <View key={clip.clipId} style={styles.trackRow}>
                    <View style={styles.trackTag}><IconSymbol name="speaker.wave.2.fill" size={12} color={Darkroom.inkMuted} weight="regular" /></View>
                    <View style={[styles.clipBlock, styles.audioBlock, { left: `${Math.min(90, (clip.startUs / Math.max(spec.durationUs, 1)) * 100)}%`, width: `${Math.max(8, Math.min(100, (clip.durationUs / Math.max(spec.durationUs, 1)) * 100))}%` }]}>
                      <Text numberOfLines={1} style={styles.clipName}>{clip.clipId}</Text>
                    </View>
                  </View>
                ))}
              </View>
            ) : (
              <Text style={styles.secondary}>No clips yet. Add local video or audio to start a composition.</Text>
            )}
            <View style={styles.importRow}>
              <Pressable accessibilityRole="button" disabled={saving} onPress={() => void importMedia("video")} style={[styles.importButton, saving && styles.disabled]}>
                <IconSymbol name="plus.circle" size={15} color={Darkroom.ink} weight="regular" />
                <Text style={styles.importText}>{saving ? "Working…" : "Add video"}</Text>
              </Pressable>
              <Pressable accessibilityRole="button" disabled={saving} onPress={() => void importMedia("audio")} style={[styles.importButton, saving && styles.disabled]}>
                <IconSymbol name="plus.circle" size={15} color={Darkroom.ink} weight="regular" />
                <Text style={styles.importText}>{saving ? "Working…" : "Add audio"}</Text>
              </Pressable>
            </View>
          </View>

          {(!projectId || error) ? (
            <View accessibilityRole="alert" style={styles.error}>
              <IconSymbol name="xmark" size={13} color={Darkroom.inkMuted} weight="regular" />
              <Text style={styles.errorText}>{error ?? "This editor route is missing its project identifier."}</Text>
            </View>
          ) : null}
          <Text style={styles.disclaimer}>{Platform.OS === "ios" ? "Native AVFoundation preview · local media · v1 composition contract" : "Full multitrack composition playback is available in the native iOS app."}</Text>
        </>}
      </View>

      <ModeSwitcher options={MODES} value="video" onChange={switchMode} label="Editor mode" />
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  screen: { backgroundColor: Darkroom.canvas },
  content: { flex: 1, paddingHorizontal: 16, paddingTop: 12, paddingBottom: 8, gap: 12 },
  center: { flex: 1, alignItems: "center", justifyContent: "center", gap: 12 },
  eyebrow: { color: Darkroom.inkMuted, fontFamily: darkroomFont.mono, fontSize: 10, letterSpacing: 1.4 },
  secondary: { color: Darkroom.inkMuted, fontFamily: darkroomFont.sans, fontSize: 14, lineHeight: 20 },
  previewEmpty: { flex: 1, alignItems: "center", justifyContent: "center", padding: 24, gap: 10, backgroundColor: Darkroom.surface1 },
  previewEmptyText: { color: Darkroom.inkMuted, fontFamily: darkroomFont.sans, fontSize: 14, textAlign: "center", maxWidth: 250 },
  previewOverlay: { position: "absolute", alignItems: "center", justifyContent: "center", gap: 12, padding: 20 },
  loadingOverlay: { ...StyleSheet.absoluteFill, alignItems: "center", justifyContent: "center", gap: 10, backgroundColor: "rgba(0,0,0,0.88)" },
  quickSeekRow: { flexDirection: "row", gap: 8, justifyContent: "center" },
  quickSeek: { minWidth: 64, minHeight: 44, paddingHorizontal: 14, borderRadius: 999, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairlineStrong, backgroundColor: Darkroom.surface1, alignItems: "center", justifyContent: "center" },
  quickSeekText: { color: Darkroom.ink, fontFamily: darkroomFont.mono, fontSize: 12, fontVariant: ["tabular-nums"] },
  disabled: { opacity: 0.45 },
  timelineCard: { flex: 1, minHeight: 105, padding: 14, borderRadius: darkroomRadius.card, backgroundColor: Darkroom.surface1, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline, gap: 10 },
  timelineHeading: { flexDirection: "row", justifyContent: "space-between", alignItems: "center" },
  timelineTitle: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 14, fontWeight: "600", marginTop: 4 },
  duration: { color: Darkroom.inkMuted, fontFamily: darkroomFont.mono, fontSize: 12, fontVariant: ["tabular-nums"] },
  trackStack: { gap: 5 },
  trackRow: { height: 24, position: "relative", flexDirection: "row", alignItems: "center", backgroundColor: Darkroom.canvas, borderRadius: 6, overflow: "hidden" },
  trackTag: { width: 26, height: "100%", alignItems: "center", justifyContent: "center", backgroundColor: Darkroom.surface2, zIndex: 1 },
  clipBlock: { position: "absolute", height: "100%", justifyContent: "center", paddingHorizontal: 6, borderRadius: 5, backgroundColor: "#2C2C2E", borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairlineStrong },
  audioBlock: { backgroundColor: "#1C1C1E" },
  clipName: { color: Darkroom.inkMuted, fontFamily: darkroomFont.mono, fontSize: 9 },
  importRow: { flexDirection: "row", gap: 8, marginTop: "auto" },
  importButton: { flexDirection: "row", alignItems: "center", justifyContent: "center", gap: 6, minHeight: 44, paddingHorizontal: 14, borderRadius: 999, backgroundColor: Darkroom.surface2, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairlineStrong },
  importText: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 13, fontWeight: "600" },
  error: { flexDirection: "row", alignItems: "flex-start", gap: 8, padding: 11, borderRadius: 10, backgroundColor: Darkroom.surface1, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairlineStrong },
  errorText: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 14, flex: 1, lineHeight: 18 },
  disclaimer: { color: Darkroom.inkFaint, fontFamily: darkroomFont.mono, textAlign: "center", fontSize: 9, letterSpacing: 0.5 },
});
