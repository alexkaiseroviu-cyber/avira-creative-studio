import { useEffect } from "react";
import { Pressable, StyleSheet, Text, View, type StyleProp, type ViewStyle } from "react-native";
import Animated, {
  Easing,
  runOnJS,
  useAnimatedStyle,
  useSharedValue,
  withDelay,
  withTiming,
} from "react-native-reanimated";
import Svg, { Defs, LinearGradient, Path, Rect, Stop } from "react-native-svg";
import { AVIRA_TYPE } from "@/constants/typography";
import { resolveAviraSector } from "@/constants/brand";
import { useAviraReducedMotion } from "@/components/use-reduced-motion";
import { VectraProductStamp, VectraSignalMark } from "@/components/vectra-brand";

/**
 * Primary palette — Pro Darkroom (OLED Minimalist) values. The app is
 * dark-only now: true-black canvas, #0F0F11/#18181B surfaces, white ink,
 * #8E8E93 muted text, hairline borders. `surface` remains the ink token
 * legacy screens use as a foreground colour (white on black), and
 * `obsidian`/`paper` remain the screen background (true black).
 */
export const AVIRA_COLORS = {
  obsidian: "#000000",
  carbonFiber: "#0F0F11",
  graphite: "#18181B",
  platinum: "#8E8E93",
  ivory: "#FFFFFF",
  porcelain: "#FFFFFF",
  pearl: "#FFFFFF",
  arctic: "#18181B",
  paper: "#000000",
  surface: "#FFFFFF",
  muted: "#98989F",
  mutedOnDark: "#8E8E93",
  border: "rgba(255,255,255,0.08)",
  nightBorder: "rgba(255,255,255,0.08)",
  accentStart: "#FFFFFF",
  accentEnd: "#FFFFFF",
  violet: "#8E8E93",
  success: "#30D158",
  warning: "#FF9F0A",
  error: "#FF453A",
} as const;

export const AVIRA_OLED_COLORS = {
  // OLED-native, color-neutral editor surfaces.
  obsidian: "#000000",
  carbonFiber: "#0F0F11",
  graphite: "#18181B",
  mediaCanvas: "#000000",
  surfaceFloating: "#18181B",
  platinum: "#8E8E93",
  ivory: "#FFFFFF",
  porcelain: "#FFFFFF",
  pearl: "#FFFFFF",
  arctic: "#18181B",
  paper: "#000000",
  // Legacy editor screens use surface as foreground ink.
  surface: "#FFFFFF",
  muted: "#98989F",
  mutedOnDark: "#8E8E93",
  border: "rgba(255,255,255,0.08)",
  nightBorder: "rgba(255,255,255,0.08)",
  accentStart: "#FFFFFF",
  accentEnd: "#FFFFFF",
  violet: "#8B5CF6",
  aiMask: "#8B5CF6",
  videoClip: "#2D6CDF",
  audioBeat: "#10B981",
  lutLayer: "#EC4899",
  typeOverlay: "#F59E0B",
  playhead: "#FF453A",
  p3Hdr: "#FFFFFF",
  rec709: "#22C55E",
  hdrPeak: "#F59E0B",
  clipping: "#EF4444",
  wallpaperPreviewLight: "#F8FAFC",
  success: "#22C55E",
  warning: "#F59E0B",
  error: "#EF4444",
} as const;

export function AviraAccentGradient({ style }: { style?: StyleProp<ViewStyle> }) {
  return <View pointerEvents="none" style={[styles.gradientFill, style]}><Svg width="100%" height="100%" viewBox="0 0 100 100" preserveAspectRatio="none"><Defs><LinearGradient id="avira-accent" x1="0" y1="0" x2="1" y2="1"><Stop offset="0" stopColor={AVIRA_COLORS.accentStart} /><Stop offset="0.52" stopColor={AVIRA_COLORS.accentEnd} /><Stop offset="1" stopColor={AVIRA_COLORS.accentStart} /></LinearGradient></Defs><Rect width="100" height="100" fill="url(#avira-accent)" /></Svg></View>;
}



export function AviraOledAccentGradient({ style }: { style?: StyleProp<ViewStyle> }) {
  return <View pointerEvents="none" style={[styles.gradientFill, style]}><Svg width="100%" height="100%" viewBox="0 0 100 100" preserveAspectRatio="none"><Defs><LinearGradient id="avira-oled-accent" x1="0" y1="0" x2="1" y2="1"><Stop offset="0" stopColor={AVIRA_OLED_COLORS.accentStart} /><Stop offset="0.52" stopColor={AVIRA_OLED_COLORS.accentEnd} /><Stop offset="1" stopColor={AVIRA_OLED_COLORS.accentStart} /></LinearGradient></Defs><Rect width="100" height="100" fill="url(#avira-oled-accent)" /></Svg></View>;
}

export function AviraMicroMark({ size = 28, color = AVIRA_COLORS.ivory, pupil = AVIRA_COLORS.platinum }: { size?: number; color?: string; pupil?: string }) {
  // Avira primary mark (v2): sliced tapered A — a filled lambda with a
  // truncated apex, a triangular counter, and a full-width horizontal slice
  // cut through the crossbar (the crop/edit slice). Single-colour fill;
  // the slice is a knockout so whatever sits behind the mark shows through.
  // At ≤36px the slice closes up and the mark degrades to a solid A.
  // `pupil` is accepted for legacy callers and ignored.
  void pupil;
  return (
    <Svg width={size} height={size} viewBox="0 0 64 64" fill="none" accessibilityLabel="Avira sliced A mark">
      <Path d="M26.5 9H37.5L49.14 39.6H14.86Z M32 28L38.2 37H25.8Z" fill={color} fillRule="evenodd" />
      <Path d="M13.98 41.9H50.02L55 55H43.5L38.81 44H25.19L20.5 55H9Z" fill={color} />
    </Svg>
  );
}

export type AviraCreativeSector = "wallpaper" | "photo" | "video";

/**
 * Route-driven identity mark: the studio MicroMark outside the editors,
 * and the sector's Kinetic-Prism facet inside them. The sector comes
 * from `resolveAviraSector` (recovered from PR #59) so a screen's mark
 * always matches the route it is actually mounted on.
 */
export function AviraRouteMark({
  pathname,
  size = 30,
  color,
  accent,
}: {
  pathname: string;
  size?: number;
  color?: string;
  accent?: string;
}) {
  const sector = resolveAviraSector(pathname);
  if (sector === "studio") return <AviraMicroMark size={size} />;
  return <AviraSectorMark sector={sector} size={size} color={color} accent={accent} />;
}

export function AviraSectorMark({
  sector,
  size = 30,
  color = AVIRA_OLED_COLORS.platinum,
  accent = AVIRA_OLED_COLORS.ivory,
}: {
  sector: AviraCreativeSector;
  size?: number;
  color?: string;
  accent?: string;
}) {
  const reveal = useSharedValue(1);
  useEffect(() => {
    reveal.value = 0;
    reveal.value = withTiming(1, { duration: 680, easing: Easing.out(Easing.cubic) });
  }, [sector, reveal]);
  const motionStyle = useAnimatedStyle(() => ({
    opacity: 0.72 + reveal.value * 0.28,
    transform: [
      { perspective: 700 },
      { rotateY: `${(1 - reveal.value) * 76}deg` },
      { rotateZ: `${(1 - reveal.value) * -7}deg` },
      { scale: 0.9 + reveal.value * 0.1 },
    ],
  }));
  return (
    <Animated.View style={motionStyle} accessibilityLabel={`A.V.I.R.A. ${sector} identity mark`}>
      <Svg width={size} height={size} viewBox="0 0 64 64" fill="none">
        <Path d="M26.5 9H37.5L49.14 39.6H14.86Z M32 28L38.2 37H25.8Z" fill={accent} fillRule="evenodd" />
        <Path d="M13.98 41.9H50.02L55 55H43.5L38.81 44H25.19L20.5 55H9Z" fill={accent} />
        {sector === "video" ? <Path d="M29.8 30.5 36.2 33.5 29.8 36.5Z" fill={color} /> : null}
      </Svg>
    </Animated.View>
  );
}
export function AviraWordmark({ size = 20, light = false }: { size?: number; light?: boolean }) {
  return <Text style={[styles.wordmark, { fontSize: size, color: AVIRA_COLORS.ivory }]} accessibilityRole="header">A.V.I.R.A.</Text>;
}

export function AviraMetallicWordmark({ size = 38, light = false }: { size?: number; light?: boolean }) {
  // Retired teal-metallic treatment. The wordmark is now plain SF Pro,
  // semibold, white on dark / black on light — same component name and
  // props so every caller keeps working unchanged.
  return <Text style={[styles.wordmark, { fontSize: size, color: AVIRA_COLORS.ivory }]} accessibilityRole="header">A.V.I.R.A.</Text>;
}

export function LaunchIntro({ onFinished }: { onFinished: () => void }) {
  const progress = useSharedValue(0);
  const opacity = useSharedValue(1);
  const reducedMotion = useAviraReducedMotion();
  useEffect(() => {
    if (reducedMotion) {
      progress.value = 1;
      opacity.value = 1;
      const timer = setTimeout(onFinished, 420);
      return () => clearTimeout(timer);
    }
    progress.value = withDelay(180, withTiming(1, { duration: 1250, easing: Easing.out(Easing.cubic) }));
    opacity.value = withDelay(3100, withTiming(0, { duration: 650, easing: Easing.inOut(Easing.cubic) }, (finished) => {
      if (finished) runOnJS(onFinished)();
    }));
  }, [opacity, progress, onFinished, reducedMotion]);
  const markStyle = useAnimatedStyle(() => ({ opacity: progress.value, transform: [{ scale: 0.72 + progress.value * 0.28 }, { rotate: `${-18 + progress.value * 18}deg` }] }));
  const wordStyle = useAnimatedStyle(() => ({ opacity: Math.max(0, progress.value - 0.35), transform: [{ translateY: 16 - progress.value * 16 }, { scale: 0.96 + progress.value * 0.04 }] }));
  const screenStyle = useAnimatedStyle(() => ({ opacity: opacity.value }));
  return (
    <Animated.View style={[styles.launch, screenStyle]} accessibilityLabel="A.V.I.R.A. launch animation">
      <View style={styles.launchInner}>
        <Animated.View style={markStyle}><AviraMicroMark size={94} color={AVIRA_COLORS.ivory} /></Animated.View>
        <Animated.View style={[styles.wordmarkStage, wordStyle]}>
          <AviraWordmark size={38} light />
        </Animated.View>
        <Animated.Text style={[styles.tagline, wordStyle]}>CREATE BEYOND THE FRAME</Animated.Text>
      </View>
      <View style={styles.launchCaption}><VectraProductStamp light compact /><Text style={styles.launchCaptionDetail}>VISUAL INTELLIGENCE / CREATIVE MOTION</Text></View>
    </Animated.View>
  );
}

export function BrandHeader({ onProfile, onVectra, dark = false }: { onProfile?: () => void; onVectra?: () => void; dark?: boolean }) {
  return (
    <View style={styles.header}>
      <View style={styles.headerBrand}><AviraMicroMark size={28} color={AVIRA_COLORS.ivory} /><AviraWordmark size={16} light /></View>
      <View style={styles.headerActions}>{onVectra ? <Pressable onPress={onVectra} accessibilityLabel="Open VECTRA application home"><VectraSignalMark size={16} color={dark ? AVIRA_COLORS.platinum : AVIRA_COLORS.muted} /></Pressable> : <VectraSignalMark size={16} color={dark ? AVIRA_COLORS.platinum : AVIRA_COLORS.muted} />}{onProfile ? <Pressable onPress={onProfile} style={[styles.profileButton, dark && styles.profileButtonDark]}><Text style={[styles.profileText, dark && styles.profileTextDark]}>Profile</Text></Pressable> : null}</View>
    </View>
  );
}

const styles = StyleSheet.create({
  gradientFill: { position: "absolute", top: 0, right: 0, bottom: 0, left: 0 },
  wordmark: { ...AVIRA_TYPE.labelMD, fontWeight: "800", letterSpacing: 2.2 },
  launch: { ...StyleSheet.absoluteFill, zIndex: 20, alignItems: "center", justifyContent: "center", backgroundColor: AVIRA_COLORS.paper },
  launchInner: { alignItems: "center", gap: 20, marginTop: -16 },
  wordmarkStage: { overflow: "hidden", height: 54, width: 238, alignItems: "center", justifyContent: "center" },
  wordmarkSweep: { position: "absolute", width: 22, height: 74, backgroundColor: AVIRA_COLORS.accentEnd, left: 108, top: -10 },
  tagline: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, fontWeight: "800", letterSpacing: 3.2 },
  launchCaption: { position: "absolute", bottom: 30, alignItems: "center", gap: 5 },
  launchCaptionDetail: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, letterSpacing: 1.1 },
  header: { flexDirection: "row", alignItems: "center", justifyContent: "space-between" },
  headerBrand: { flexDirection: "row", alignItems: "center", gap: 9 },
  headerActions: { flexDirection: "row", alignItems: "center", gap: 10 },
  profileButton: { borderWidth: 1, borderColor: AVIRA_COLORS.border, backgroundColor: AVIRA_COLORS.surface, borderRadius: 999, paddingHorizontal: 13, paddingVertical: 8 },
  profileButtonDark: { borderColor: AVIRA_COLORS.nightBorder, backgroundColor: AVIRA_COLORS.carbonFiber },
  profileText: { color: AVIRA_COLORS.obsidian, fontSize: 12, fontWeight: "700" },
  profileTextDark: { color: AVIRA_COLORS.ivory },
});
