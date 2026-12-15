import { Pressable, StyleSheet, View } from "react-native";
import { useEffect } from "react";
import Animated, { Easing, useAnimatedStyle, useSharedValue, withSequence, withTiming } from "react-native-reanimated";
import Svg, { Circle, Line, Path, Rect } from "react-native-svg";
import { AVIRA_COLORS, AVIRA_OLED_COLORS, AviraMicroMark } from "@/components/avira-brand";
import { useAviraReducedMotion } from "@/components/use-reduced-motion";

type MotionIconProps = {
  size?: number;
  color?: string;
  onPress?: () => void;
  accessibilityLabel?: string;
};

export function AviraMotionIcon({ kind, size = 48, color = AVIRA_COLORS.obsidian, onPress, accessibilityLabel }: MotionIconProps & { kind: "crop" | "timeline" | "ai" }) {
  const pressed = useSharedValue(0);
  const reducedMotion = useAviraReducedMotion();
  const style = useAnimatedStyle(() => ({ transform: [{ scale: 1 - pressed.value * 0.08 }] }));
  const trigger = () => {
    if (!reducedMotion) {
      pressed.value = withSequence(withTiming(1, { duration: 90, easing: Easing.out(Easing.quad) }), withTiming(0, { duration: 260, easing: Easing.out(Easing.cubic) }));
    }
    onPress?.();
  };
  return (
    <Pressable onPress={trigger} hitSlop={8} accessibilityRole="button" accessibilityLabel={accessibilityLabel}>
      <Animated.View style={[styles.icon, { width: size, height: size, borderRadius: size * 0.32 }, style]}>
        {kind === "crop" ? <CropGlyph size={size} color={color} /> : null}
        {kind === "timeline" ? <TimelineGlyph size={size} color={color} /> : null}
        {kind === "ai" ? <AiGlyph size={size} color={color} /> : null}
        <View pointerEvents="none" style={[styles.imprint, { right: size * 0.12, bottom: size * 0.12 }]}><AviraMicroMark size={size * 0.2} color={AVIRA_COLORS.platinum} pupil={AVIRA_COLORS.platinum} /></View>
      </Animated.View>
    </Pressable>
  );
}

export function AviraTimelinePlayhead({ height = 120 }: { height?: number }) {
  const pulse = useSharedValue(0);
  const reducedMotion = useAviraReducedMotion();
  useEffect(() => {
    pulse.value = reducedMotion ? 0 : withSequence(withTiming(1, { duration: 900 }), withTiming(0, { duration: 900 }));
  }, [pulse, reducedMotion]);
  const markStyle = useAnimatedStyle(() => ({ transform: [{ scale: 1 + pulse.value * 0.12 }] }));
  return <Animated.View pointerEvents="none" accessibilityLabel="A.V.I.R.A. timeline playhead" style={[styles.playheadRoot, { height }, markStyle]}><AviraMicroMark size={18} color={AVIRA_OLED_COLORS.playhead} pupil={AVIRA_OLED_COLORS.playhead} /><View style={styles.playheadLine} /></Animated.View>;
}

function CropGlyph({ size, color }: { size: number; color: string }) {
  return <Svg width={size * 0.62} height={size * 0.62} viewBox="0 0 48 48" fill="none"><Path d="M14 8v26c0 2.2 1.8 4 4 4h22M8 14h26c2.2 0 4 1.8 4 4v22" stroke={color} strokeWidth="3.5" strokeLinecap="round" /><Path d="M8 8h10M8 8v10M40 40H30M40 40V30" stroke={color} strokeWidth="3.5" strokeLinecap="round" /></Svg>;
}

function TimelineGlyph({ size, color }: { size: number; color: string }) {
  return <Svg width={size * 0.68} height={size * 0.68} viewBox="0 0 52 52" fill="none"><Rect x="7" y="10" width="38" height="8" rx="4" fill={color} opacity="0.16" /><Rect x="7" y="22" width="25" height="8" rx="4" fill={color} opacity="0.3" /><Rect x="7" y="34" width="32" height="8" rx="4" fill={color} opacity="0.16" /><Line x1="34" y1="6" x2="34" y2="46" stroke={AVIRA_COLORS.platinum} strokeWidth="3" strokeLinecap="round" /><Circle cx="34" cy="12" r="4" fill={color} /></Svg>;
}

function AiGlyph({ size, color }: { size: number; color: string }) {
  return <Svg width={size * 0.68} height={size * 0.68} viewBox="0 0 52 52" fill="none"><Path d="M26 6 29.2 20.8 44 24l-14.8 3.2L26 42l-3.2-14.8L8 24l14.8-3.2L26 6Z" stroke={color} strokeWidth="3" strokeLinejoin="round" /><Path d="m42 7 .9 4.1L47 12l-4.1.9L42 17l-.9-4.1L37 12l4.1-.9L42 7Z" fill={AVIRA_COLORS.platinum} /></Svg>;
}

const styles = StyleSheet.create({
  icon: { backgroundColor: AVIRA_COLORS.paper, alignItems: "center", justifyContent: "center", position: "relative" },
  imprint: { position: "absolute" },
  playheadRoot: { position: "absolute", top: -2, width: 22, alignItems: "center", zIndex: 5 },
  playheadLine: { position: "absolute", top: 15, bottom: 0, width: 2, borderRadius: 1, backgroundColor: AVIRA_OLED_COLORS.playhead },
});
