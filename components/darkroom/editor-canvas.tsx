import { useEffect, useRef, useState, type ReactNode } from "react";
import { StyleSheet, Text, View } from "react-native";
import { Gesture, GestureDetector } from "react-native-gesture-handler";
import Animated, { runOnJS, useAnimatedStyle, useSharedValue, withSpring } from "react-native-reanimated";
import * as Haptics from "expo-haptics";
import { Darkroom, darkroomFont, darkroomRadius, darkroomSpring } from "@/constants/darkroom";

/**
 * Hero preview canvas: pinch-to-zoom, pan, double-tap to fit/reset,
 * press-and-hold for instant Before/After. Children render the live
 * (edited) artwork; `before` renders while holding.
 */
export function EditorCanvas({
  children,
  before,
  height,
  radius = darkroomRadius.card,
  lockFrame = false,
  guides,
  onDoubleTapReset,
}: {
  children: ReactNode;
  before?: ReactNode;
  height: number;
  radius?: number;
  lockFrame?: boolean;
  guides?: ReactNode;
  onDoubleTapReset?: () => void;
}) {
  const scale = useSharedValue(1);
  const savedScale = useSharedValue(1);
  const translateX = useSharedValue(0);
  const translateY = useSharedValue(0);
  const savedX = useSharedValue(0);
  const savedY = useSharedValue(0);
  const [comparing, setComparing] = useState(false);
  const holdTimer = useRef<ReturnType<typeof setTimeout> | null>(null);

  const beginHold = () => {
    holdTimer.current = setTimeout(() => {
      setComparing(true);
      void Haptics.selectionAsync().catch(() => undefined);
    }, 320);
  };
  const endHold = () => {
    if (holdTimer.current) clearTimeout(holdTimer.current);
    holdTimer.current = null;
    setComparing(false);
  };

  const pinch = Gesture.Pinch()
    .onUpdate((e) => {
      scale.value = Math.max(1, Math.min(4, savedScale.value * e.scale));
    })
    .onEnd(() => {
      savedScale.value = scale.value;
      if (scale.value <= 1.01) {
        translateX.value = withSpring(0, darkroomSpring);
        translateY.value = withSpring(0, darkroomSpring);
        savedX.value = 0;
        savedY.value = 0;
      }
    });

  const pan = Gesture.Pan()
    .enabled(true)
    .onUpdate((e) => {
      if (scale.value > 1) {
        translateX.value = savedX.value + e.translationX;
        translateY.value = savedY.value + e.translationY;
      }
    })
    .onEnd(() => {
      savedX.value = translateX.value;
      savedY.value = translateY.value;
    });

  const doubleTap = Gesture.Tap()
    .numberOfTaps(2)
    .onEnd(() => {
      scale.value = withSpring(1, darkroomSpring);
      translateX.value = withSpring(0, darkroomSpring);
      translateY.value = withSpring(0, darkroomSpring);
      savedScale.value = 1;
      savedX.value = 0;
      savedY.value = 0;
      if (onDoubleTapReset) runOnJS(onDoubleTapReset)();
    });

  const composed = Gesture.Simultaneous(pinch, pan, doubleTap);
  const animatedStyle = useAnimatedStyle(() => ({
    transform: [{ translateX: translateX.value }, { translateY: translateY.value }, { scale: scale.value }],
  }));

  return (
    <GestureDetector gesture={composed}>
      <Animated.View
        style={[styles.frame, { height, borderRadius: radius }, lockFrame && styles.lockFrame, animatedStyle]}
        accessible
        accessibilityLabel="Artwork canvas. Pinch to zoom, double tap to fit, press and hold to compare before and after."
        onTouchStart={beginHold}
        onTouchEnd={endHold}
        onTouchCancel={endHold}
      >
        {comparing && before ? before : children}
        {guides}
        {comparing ? (
          <View style={styles.beforeBadge}>
            <Text style={styles.beforeBadgeText}>BEFORE</Text>
          </View>
        ) : null}
      </Animated.View>
    </GestureDetector>
  );
}

/** Realistic iOS Lock Screen chrome: Dynamic Island, live clock, home indicator. */
export function LockScreenChrome({ showGuides = false }: { showGuides?: boolean }) {
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    const t = setInterval(() => setNow(new Date()), 1000);
    return () => clearInterval(t);
  }, []);
  const time = now.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" }).replace(/\s?[AP]M/i, "");
  const date = now.toLocaleDateString([], { weekday: "long", month: "long", day: "numeric" });
  return (
    <View style={StyleSheet.absoluteFill} pointerEvents="none">
      <View style={styles.dynamicIsland} />
      <View style={styles.clockBlock}>
        <Text style={styles.dateText}>{date}</Text>
        <Text style={styles.timeText}>{time}</Text>
      </View>
      {showGuides ? (
        <>
          <View style={[styles.safeZone, styles.clockSafeZone]}>
            <Text style={styles.safeZoneLabel}>CLOCK SAFE ZONE</Text>
          </View>
          <View style={[styles.safeZone, styles.widgetSafeZone]}>
            <Text style={styles.safeZoneLabel}>WIDGETS</Text>
          </View>
        </>
      ) : null}
      <View style={styles.homeIndicator} />
    </View>
  );
}

const styles = StyleSheet.create({
  frame: { width: "100%", overflow: "hidden", backgroundColor: "#111111", borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairlineStrong },
  lockFrame: { borderRadius: darkroomRadius.lockScreen, borderColor: "rgba(255,255,255,0.22)" },
  beforeBadge: { position: "absolute", top: 12, left: 12, backgroundColor: "rgba(0,0,0,0.6)", borderRadius: 999, paddingHorizontal: 9, paddingVertical: 4 },
  beforeBadgeText: { color: "#FFFFFF", fontFamily: darkroomFont.sans, fontSize: 10, fontWeight: "700", letterSpacing: 1.4 },
  dynamicIsland: { position: "absolute", top: 10, left: "50%", marginLeft: -43, width: 86, height: 24, borderRadius: 12, backgroundColor: "#000000" },
  clockBlock: { position: "absolute", top: 46, left: 0, right: 0, alignItems: "center" },
  dateText: { color: "rgba(255,255,255,0.95)", fontFamily: darkroomFont.sans, fontSize: 13, fontWeight: "500", textShadowColor: "rgba(0,0,0,0.45)", textShadowRadius: 10 },
  timeText: { color: "#FFFFFF", fontFamily: darkroomFont.sans, fontSize: 52, lineHeight: 56, fontWeight: "700", letterSpacing: -1, fontVariant: ["tabular-nums"], textShadowColor: "rgba(0,0,0,0.4)", textShadowRadius: 14 },
  safeZone: { position: "absolute", left: 12, right: 12, borderWidth: 1, borderStyle: "dashed", borderColor: "rgba(255,255,255,0.5)", borderRadius: 12, backgroundColor: "rgba(255,255,255,0.04)", padding: 6 },
  clockSafeZone: { top: 96, height: 74 },
  widgetSafeZone: { bottom: 64, height: 54 },
  safeZoneLabel: { color: "rgba(255,255,255,0.8)", fontFamily: darkroomFont.sans, fontSize: 8, fontWeight: "600", letterSpacing: 1.4 },
  homeIndicator: { position: "absolute", bottom: 6, left: "50%", marginLeft: -56, width: 112, height: 4, borderRadius: 2, backgroundColor: "rgba(255,255,255,0.9)" },
});
