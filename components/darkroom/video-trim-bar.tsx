import { useCallback, useEffect, useMemo, useRef } from "react";
import { Pressable, StyleSheet, Text, View } from "react-native";
import { Gesture, GestureDetector } from "react-native-gesture-handler";
import Animated, { runOnJS, useAnimatedStyle, useSharedValue } from "react-native-reanimated";
import { Darkroom, darkroomFont } from "@/constants/darkroom";
import { useAviraFeedback } from "@/components/avira-feedback";
import { IconSymbol } from "@/components/ui/icon-symbol";

export const formatUs = (us: number) => {
  const totalSeconds = Math.max(0, Math.floor(us / 1_000_000));
  const tenths = Math.floor((Math.max(0, us) % 1_000_000) / 100_000);
  return `${Math.floor(totalSeconds / 60)}:${String(totalSeconds % 60).padStart(2, "0")}.${tenths}`;
};

/**
 * Minimalist scrubber/trim bar in the dial slot: filmstrip surface,
 * playhead, play/pause + mute. Seeking calls back in microseconds so
 * the native composition player stays the single clock.
 */
export function VideoTrimBar({
  positionUs,
  durationUs,
  playing,
  muted,
  rate,
  loop,
  onCycleRate,
  onToggleLoop,
  onTogglePlay,
  onToggleMute,
  onSeek,
}: {
  positionUs: number;
  durationUs: number;
  playing: boolean;
  muted: boolean;
  rate: number;
  loop: boolean;
  onCycleRate: () => void;
  onToggleLoop: () => void;
  onTogglePlay: () => void;
  onToggleMute: () => void;
  onSeek: (positionUs: number) => void;
}) {
  const feedback = useAviraFeedback();
  const width = useSharedValue(1);
  const seekRef = useRef(onSeek);
  useEffect(() => {
    seekRef.current = onSeek;
  }, [onSeek]);

  // Stable JS-thread entry point for runOnJS; dereferences the ref at
  // call time so the gesture worklet never captures a render-scope value.
  const seekFromGesture = useCallback((positionUs: number) => { seekRef.current(positionUs); }, []);

  // Memoized so the gesture object is built once per stable callback set,
  // not on every render (playback status re-renders this bar at 4 Hz).
  const scrub = useMemo(
    () =>
      Gesture.Pan()
        .onBegin((e) => {
          const ratio = Math.max(0, Math.min(1, e.x / Math.max(1, width.value)));
          runOnJS(seekFromGesture)(Math.round(ratio * durationUs));
        })
        .onUpdate((e) => {
          const ratio = Math.max(0, Math.min(1, e.x / Math.max(1, width.value)));
          runOnJS(seekFromGesture)(Math.round(ratio * durationUs));
        }),
    [durationUs, seekFromGesture, width],
  );

  const progress = durationUs > 0 ? Math.max(0, Math.min(1, positionUs / durationUs)) : 0;
  const playheadStyle = useAnimatedStyle(() => ({ left: `${progress * 100}%` }));

  return (
    <View style={styles.root}>
      <View style={styles.transportRow}>
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={playing ? "Pause" : "Play"}
          style={styles.playButton}
          onPress={() => { feedback.trigger("select"); onTogglePlay(); }}
        >
          <IconSymbol name={playing ? "pause.fill" : "play.fill"} size={16} color={Darkroom.onInk} weight="semibold" />
        </Pressable>
        <Text style={styles.timeText}>{formatUs(positionUs)} <Text style={styles.timeMuted}>/ {formatUs(durationUs)}</Text></Text>
        <View style={styles.spacer} />
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={`Playback speed ${rate} times`}
          accessibilityHint="Cycles through 0.5, 1, 1.5 and 2 times"
          style={styles.rateButton}
          onPress={() => { feedback.trigger("select"); onCycleRate(); }}
        >
          <Text style={styles.rateText}>{rate}×</Text>
        </Pressable>
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={loop ? "Loop on" : "Loop off"}
          accessibilityState={{ selected: loop }}
          style={[styles.muteButton, loop && styles.loopActive]}
          onPress={() => { feedback.trigger("select"); onToggleLoop(); }}
        >
          <IconSymbol name="repeat" size={17} color={loop ? Darkroom.onInk : Darkroom.ink} weight="regular" />
        </Pressable>
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={muted ? "Unmute preview" : "Mute preview"}
          accessibilityState={{ selected: muted }}
          style={styles.muteButton}
          onPress={() => { feedback.trigger("select"); onToggleMute(); }}
        >
          <IconSymbol name={muted ? "speaker.slash.fill" : "speaker.wave.2.fill"} size={18} color={Darkroom.ink} weight="regular" />
        </Pressable>
      </View>
      <GestureDetector gesture={scrub}>
        <Animated.View
          style={styles.track}
          accessible
          accessibilityRole="adjustable"
          accessibilityLabel="Timeline scrubber"
          accessibilityValue={{ text: `${formatUs(positionUs)} of ${formatUs(durationUs)}` }}
          onLayout={(e) => { width.value = e.nativeEvent.layout.width; }}
        >
          <View style={styles.filmstrip}>
            {Array.from({ length: 8 }).map((_, i) => (
              <View key={i} style={[styles.frameCell, i % 2 === 0 ? styles.frameCellLight : styles.frameCellDark]} />
            ))}
          </View>
          <View style={[styles.dimLeft, { width: `${progress * 100}%` }]} />
          <Animated.View style={[styles.playhead, playheadStyle]}>
            <View style={styles.playheadKnob} />
          </Animated.View>
          <View style={[styles.edgeHandle, styles.edgeLeft]} />
          <View style={[styles.edgeHandle, styles.edgeRight]} />
        </Animated.View>
      </GestureDetector>
      <View style={styles.captionRow}>
        <Text style={styles.caption}>TRIM START 0:00.0</Text>
        <Text style={styles.caption}>{formatUs(durationUs)}</Text>
        <Text style={styles.caption}>END {formatUs(durationUs)}</Text>
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  root: { paddingHorizontal: 16, paddingTop: 10, paddingBottom: 4 },
  transportRow: { flexDirection: "row", alignItems: "center", gap: 12, marginBottom: 10 },
  playButton: { width: 44, height: 44, borderRadius: 22, backgroundColor: Darkroom.ink, alignItems: "center", justifyContent: "center" },
  timeText: { color: Darkroom.ink, fontFamily: darkroomFont.mono, fontSize: 13, fontVariant: ["tabular-nums"] },
  timeMuted: { color: Darkroom.inkMuted },
  spacer: { flex: 1 },
  muteButton: { width: 44, height: 44, borderRadius: 22, backgroundColor: Darkroom.surface2, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline, alignItems: "center", justifyContent: "center" },
  rateButton: { minWidth: 44, height: 44, paddingHorizontal: 10, borderRadius: 22, backgroundColor: Darkroom.surface2, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline, alignItems: "center", justifyContent: "center" },
  rateText: { color: Darkroom.ink, fontFamily: darkroomFont.mono, fontSize: 12, fontWeight: "600", fontVariant: ["tabular-nums"] },
  loopActive: { backgroundColor: Darkroom.ink, borderColor: Darkroom.ink },
  track: { height: 48, borderRadius: 10, overflow: "hidden", backgroundColor: Darkroom.surface2, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline },
  filmstrip: { ...StyleSheet.absoluteFill, flexDirection: "row" },
  frameCell: { flex: 1, height: "100%" },
  frameCellLight: { backgroundColor: "#2A2A2E" },
  frameCellDark: { backgroundColor: "#1E1E21" },
  dimLeft: { position: "absolute", top: 0, bottom: 0, left: 0, backgroundColor: "rgba(0,0,0,0.55)" },
  playhead: { position: "absolute", top: 0, bottom: 0, width: 2, marginLeft: -1, backgroundColor: Darkroom.ink },
  playheadKnob: { position: "absolute", top: "50%", marginTop: -7, marginLeft: -6, width: 14, height: 14, borderRadius: 7, backgroundColor: Darkroom.ink },
  edgeHandle: { position: "absolute", top: 0, bottom: 0, width: 3, backgroundColor: "rgba(255,255,255,0.9)" },
  edgeLeft: { left: 0 },
  edgeRight: { right: 0 },
  captionRow: { flexDirection: "row", justifyContent: "space-between", marginTop: 6 },
  caption: { color: Darkroom.inkMuted, fontFamily: darkroomFont.mono, fontSize: 10, fontVariant: ["tabular-nums"] },
});
