import { useCallback, useEffect, useMemo, useRef } from "react";
import { StyleSheet, Text, View } from "react-native";
import { Gesture, GestureDetector } from "react-native-gesture-handler";
import Animated, { runOnJS, useAnimatedStyle, useSharedValue, withSpring } from "react-native-reanimated";
import * as Haptics from "expo-haptics";
import { Darkroom, darkroomFont, darkroomSpring } from "@/constants/darkroom";
import { useAviraFeedback } from "@/components/avira-feedback";

const PX_PER_UNIT = 3.2;
const TICKS: number[] = [];
for (let t = -100; t <= 100; t += 5) TICKS.push(t);

const clampValue = (v: number) => Math.max(-100, Math.min(100, Math.round(v)));

/**
 * Precision adjustment dial: horizontal hairline ruler with a centre
 * zero tick and a floating numeric readout above the active tick.
 * Drag horizontally; detent haptics fire per integer step, stronger
 * when crossing zero. Accessible as an adjustable slider.
 */
export function PrecisionRuler({
  value,
  label,
  onChange,
  onCommit,
}: {
  value: number;
  label: string;
  onChange: (value: number) => void;
  onCommit?: () => void;
}) {
  const feedback = useAviraFeedback();
  const startX = useSharedValue(0);
  const startValue = useSharedValue(0);
  const startValueFromProp = useSharedValue(Math.round(value));
  const readoutScale = useSharedValue(1);
  const lastDetent = useRef(Math.round(value));
  const emitRef = useRef<(next: number) => void>(() => undefined);
  const commitRef = useRef<(() => void) | undefined>(onCommit);

  // Keep the gesture-start snapshot in sync with the controlled value
  // (preset apply, undo, accessibility steps) without reading props on
  // the UI thread mid-gesture.
  useEffect(() => {
    startValueFromProp.value = Math.round(value);
  }, [value, startValueFromProp]);

  const emit = useCallback(
    (next: number) => {
      const detent = clampValue(next);
      if (detent !== lastDetent.current) {
        const crossingZero = detent === 0 || (lastDetent.current < 0 && detent > 0) || (lastDetent.current > 0 && detent < 0);
        if (crossingZero) {
          void Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(() => undefined);
        } else {
          feedback.trigger("select");
        }
        lastDetent.current = detent;
      }
      onChange(detent);
    },
    [feedback, onChange],
  );
  // Gesture worklets read these refs on the UI thread via runOnJS; keep
  // them pointed at the latest callbacks from an effect (never render).
  useEffect(() => {
    emitRef.current = emit;
    commitRef.current = onCommit;
  }, [emit, onCommit]);

  // Stable JS-thread entry points for runOnJS: they dereference the refs
  // at call time, so gesture callbacks never capture render-scope values.
  const emitFromGesture = useCallback((next: number) => { emitRef.current(next); }, []);
  const commitFromGesture = useCallback(() => { commitRef.current?.(); }, []);
  const beginFromGesture = useCallback((start: number) => {
    lastDetent.current = start;
  }, []);

  // Memoized so the gesture object (and its worklet closures over shared
  // values) is built once per stable callback set, not on every render.
  const pan = useMemo(
    () =>
      Gesture.Pan()
        .activeOffsetX([-4, 4])
        .onBegin((e) => {
          startX.value = e.x;
          startValue.value = startValueFromProp.value;
          runOnJS(beginFromGesture)(startValue.value);
        })
        .onUpdate((e) => {
          const next = clampValue(startValue.value + (startX.value - e.x) / PX_PER_UNIT);
          runOnJS(emitFromGesture)(next);
        })
        .onEnd(() => {
          readoutScale.value = withSpring(1.12, darkroomSpring, () => {
            readoutScale.value = withSpring(1, darkroomSpring);
          });
          runOnJS(commitFromGesture)();
        }),
    [beginFromGesture, commitFromGesture, emitFromGesture, readoutScale, startValue, startValueFromProp, startX],
  );

  const readoutStyle = useAnimatedStyle(() => ({ transform: [{ scale: readoutScale.value }] }));

  return (
    <View style={styles.root}>
      <View style={styles.readoutRow}>
        <Animated.View style={[styles.readout, readoutStyle]}>
          <Text style={styles.readoutText}>{value === 0 ? "0" : value > 0 ? `+${value}` : `${value}`}</Text>
        </Animated.View>
      </View>
      <GestureDetector gesture={pan}>
        <View
          style={styles.track}
          accessible
          accessibilityRole="adjustable"
          accessibilityLabel={label}
          accessibilityValue={{ text: `${value}` }}
          onAccessibilityAction={(event) => {
            if (event.nativeEvent.actionName === "increment") emit(value + 1);
            if (event.nativeEvent.actionName === "decrement") emit(value - 1);
          }}
        >
          <View style={styles.baseline} />
          {TICKS.map((t) => {
            const offset = (t - value) * PX_PER_UNIT;
            const isZero = t === 0;
            const major = t % 25 === 0;
            const mid = t % 10 === 0;
            return (
              <View key={t} style={[styles.tickWrap, { transform: [{ translateX: offset }] }]}>
                <View style={[styles.tick, isZero ? styles.tickZero : major ? styles.tickMajor : mid ? styles.tickMid : styles.tickMinor]} />
                {major ? <Text style={styles.tickLabel}>{t}</Text> : null}
              </View>
            );
          })}
          <View style={styles.centerIndicator} />
        </View>
      </GestureDetector>
      <View style={styles.scaleRow}>
        <Text style={styles.scaleText}>−100</Text>
        <Text style={styles.scaleText}>0</Text>
        <Text style={styles.scaleText}>+100</Text>
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  root: { paddingHorizontal: 4 },
  readoutRow: { height: 34, alignItems: "center", justifyContent: "center" },
  readout: { backgroundColor: Darkroom.ink, borderRadius: 6, paddingHorizontal: 10, paddingVertical: 4, minWidth: 44, alignItems: "center" },
  readoutText: { color: Darkroom.onInk, fontFamily: darkroomFont.sans, fontSize: 13, fontWeight: "600", fontVariant: ["tabular-nums"] },
  track: { height: 54, overflow: "hidden", justifyContent: "center", alignItems: "center" },
  baseline: { position: "absolute", left: 0, right: 0, height: StyleSheet.hairlineWidth, backgroundColor: Darkroom.hairlineStrong },
  tickWrap: { position: "absolute", left: "50%", alignItems: "center", width: 20, marginLeft: -10 },
  tick: { width: 1, backgroundColor: "#FFFFFF" },
  tickZero: { height: 22, width: 2, marginTop: 8 },
  tickMajor: { height: 16, opacity: 0.7, marginTop: 12 },
  tickMid: { height: 11, opacity: 0.45, marginTop: 15 },
  tickMinor: { height: 7, opacity: 0.25, marginTop: 18 },
  tickLabel: { color: Darkroom.inkFaint, fontFamily: darkroomFont.mono, fontSize: 9, marginTop: 2, fontVariant: ["tabular-nums"] },
  centerIndicator: { position: "absolute", left: "50%", marginLeft: -1, top: 6, width: 2, height: 26, borderRadius: 1, backgroundColor: Darkroom.ink },
  scaleRow: { flexDirection: "row", justifyContent: "space-between", paddingHorizontal: 2, marginTop: 2 },
  scaleText: { color: Darkroom.inkFaint, fontFamily: darkroomFont.mono, fontSize: 9, letterSpacing: 1, fontVariant: ["tabular-nums"] },
});
