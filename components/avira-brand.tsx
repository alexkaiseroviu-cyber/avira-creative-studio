import { useEffect } from "react";
import { Pressable, StyleSheet, Text, View, type StyleProp, type ViewStyle } from "react-native";
import Animated, {
  Easing,
  runOnJS,
  useAnimatedStyle,
  useSharedValue,
  withDelay,
  withRepeat,
  withTiming,
} from "react-native-reanimated";
import Svg, { Defs, LinearGradient, Path, Rect, Stop, Text as SvgText } from "react-native-svg";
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
  muted: "#636368",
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
  muted: "#636368",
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

export function AviraMicroMark({ size = 28, color = AVIRA_COLORS.obsidian, pupil = AVIRA_COLORS.platinum }: { size?: number; color?: string; pupil?: string }) {
  // The former eye/aperture placeholder is retired. The permanent mark is a
  // three-plane kinetic prism: a compact, folded A/V structure with a clear
  // silhouette at both app-icon and navigation sizes.
  return (
    <Svg width={size} height={size} viewBox="0 0 64 64" fill="none" accessibilityLabel="A.V.I.R.A. three-plane prism mark">
      <Defs>
        <LinearGradient id="avira-prism-front" x1="0" y1="0" x2="1" y2="1">
          <Stop offset="0" stopColor={pupil} />
          <Stop offset="1" stopColor={color} />
        </LinearGradient>
        <LinearGradient id="avira-prism-side" x1="0" y1="0" x2="1" y2="1">
          <Stop offset="0" stopColor={color} />
          <Stop offset="1" stopColor={pupil} />
        </LinearGradient>
      </Defs>
      <Path d="M32 5 55 18 32 31 9 18Z" fill="url(#avira-prism-front)" />
      <Path d="M9 18 32 31 32 58 9 45Z" fill={color} />
      <Path d="M55 18 32 31 32 58 55 45Z" fill="url(#avira-prism-side)" />
      <Path d="M32 5 32 31M9 18 32 31 55 18" stroke={pupil} strokeOpacity={0.9} strokeWidth={1.6} strokeLinejoin="round" />
      <Path d="M20 25 32 32 32 48" stroke={pupil} strokeOpacity={0.62} strokeWidth={1.5} strokeLinecap="round" strokeLinejoin="round" />
      <Path d="M44 25 32 32" stroke={pupil} strokeOpacity={0.62} strokeWidth={1.5} strokeLinecap="round" />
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
        <Defs>
          <LinearGradient id={`avira-sector-${sector}-front`} x1="0" y1="0" x2="1" y2="1">
            <Stop offset="0" stopColor={accent} />
            <Stop offset="1" stopColor={color} />
          </LinearGradient>
          <LinearGradient id={`avira-sector-${sector}-side`} x1="0" y1="0" x2="1" y2="1">
            <Stop offset="0" stopColor={color} />
            <Stop offset="1" stopColor={accent} />
          </LinearGradient>
        </Defs>
        {sector === "wallpaper" ? (
          <>
            <Path d="M32 5 54 17 32 30 10 17Z" fill={`url(#avira-sector-${sector}-front)`} />
            <Path d="M10 17 32 30 32 57 10 44Z" fill={color} />
            <Path d="M54 17 32 30 32 57 54 44Z" fill={`url(#avira-sector-${sector}-side)`} />
            <Path d="M18 26 32 34 46 26M18 35 32 43 46 35" stroke={accent} strokeWidth="2" strokeOpacity={0.72} strokeLinecap="round" />
          </>
        ) : null}
        {sector === "photo" ? (
          <>
            <Path d="M12 18 29 8 52 21 35 31Z" fill={`url(#avira-sector-${sector}-front)`} />
            <Path d="M12 18 35 31 35 55 12 42Z" fill={color} />
            <Path d="M52 21 35 31 35 55 52 44Z" fill={`url(#avira-sector-${sector}-side)`} />
            <Path d="M22 24 35 31 45 25M22 24V39L35 47 45 41V25" stroke={accent} strokeWidth="2.4" strokeLinejoin="round" strokeLinecap="round" />
          </>
        ) : null}
        {sector === "video" ? (
          <>
            <Path d="M9 16 31 5 55 18 33 31Z" fill={`url(#avira-sector-${sector}-front)`} />
            <Path d="M9 16 33 31 33 58 9 44Z" fill={color} />
            <Path d="M55 18 33 31 33 58 55 45Z" fill={`url(#avira-sector-${sector}-side)`} />
            <Path d="M25 22 25 43 43 32Z" fill={accent} />
            <Path d="M13 12 7 8M51 12 57 8" stroke={accent} strokeWidth="2" strokeLinecap="round" opacity={0.8} />
          </>
        ) : null}
        <Path d="M32 5 32 30M10 17 32 30 54 17M32 30V57" stroke={accent} strokeOpacity={0.72} strokeWidth="1.4" strokeLinejoin="round" />
      </Svg>
    </Animated.View>
  );
}
export function AviraWordmark({ size = 20, light = false }: { size?: number; light?: boolean }) {
  return <Text style={[styles.wordmark, { fontSize: size, color: light ? AVIRA_COLORS.surface : AVIRA_COLORS.obsidian }]} accessibilityRole="header">A.V.I.R.A.</Text>;
}

export function AviraMetallicWordmark({ size = 38, light = false }: { size?: number; light?: boolean }) {
  const width = Math.round(size * 5.8);
  const height = Math.round(size * 1.35);
  return (
    <Svg width={width} height={height} viewBox="0 0 232 52" accessibilityLabel="A.V.I.R.A. metallic wordmark">
      <Defs>
        <LinearGradient id="avira-metal" x1="0" y1="0" x2="0" y2="1">
          <Stop offset="0" stopColor={light ? "#F1FAF9" : "#0F5961"} />
          <Stop offset="0.28" stopColor={light ? "#B8E4DF" : "#0D7C7D"} />
          <Stop offset="0.58" stopColor={light ? "#FFFFFF" : "#163B48"} />
          <Stop offset="0.82" stopColor={light ? "#8CCFC7" : "#0A4B57"} />
          <Stop offset="1" stopColor={light ? "#E5F5F2" : "#1B5360"} />
        </LinearGradient>
      </Defs>
      <SvgText x="116" y="38" textAnchor="middle" fill="url(#avira-metal)" fontFamily="AVIRADisplayPrototype" fontSize="34" letterSpacing="4">A.V.I.R.A.</SvgText>
    </Svg>
  );
}

export function LaunchIntro({ onFinished }: { onFinished: () => void }) {
  const progress = useSharedValue(0);
  const opacity = useSharedValue(1);
  const shimmer = useSharedValue(0);
  const reducedMotion = useAviraReducedMotion();
  useEffect(() => {
    if (reducedMotion) {
      progress.value = 1;
      shimmer.value = 0;
      opacity.value = 1;
      const timer = setTimeout(onFinished, 420);
      return () => clearTimeout(timer);
    }
    progress.value = withDelay(180, withTiming(1, { duration: 1250, easing: Easing.out(Easing.cubic) }));
    shimmer.value = withDelay(900, withRepeat(withTiming(1, { duration: 1200, easing: Easing.inOut(Easing.cubic) }), -1, false));
    opacity.value = withDelay(3100, withTiming(0, { duration: 650, easing: Easing.inOut(Easing.cubic) }, (finished) => {
      if (finished) runOnJS(onFinished)();
    }));
  }, [opacity, progress, shimmer, onFinished, reducedMotion]);
  const markStyle = useAnimatedStyle(() => ({ opacity: progress.value, transform: [{ scale: 0.72 + progress.value * 0.28 }, { rotate: `${-18 + progress.value * 18}deg` }] }));
  const wordStyle = useAnimatedStyle(() => ({ opacity: Math.max(0, progress.value - 0.35), transform: [{ translateY: 16 - progress.value * 16 }, { scale: 0.96 + progress.value * 0.04 }] }));
  const shimmerStyle = useAnimatedStyle(() => ({ opacity: 0.34 * Math.max(0, progress.value - 0.4), transform: [{ translateX: -150 + shimmer.value * 300 }, { rotate: "18deg" }] }));
  const screenStyle = useAnimatedStyle(() => ({ opacity: opacity.value }));
  return (
    <Animated.View style={[styles.launch, screenStyle]} accessibilityLabel="A.V.I.R.A. launch animation">
      <View style={styles.launchInner}>
        <Animated.View style={markStyle}><AviraMicroMark size={94} color={AVIRA_COLORS.platinum} pupil={AVIRA_COLORS.ivory} /></Animated.View>
        <Animated.View style={[styles.wordmarkStage, wordStyle]}>
          <AviraMetallicWordmark size={38} />
          {!reducedMotion ? <Animated.View pointerEvents="none" style={[styles.wordmarkSweep, shimmerStyle]} /> : null}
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
      <View style={styles.headerBrand}><AviraMicroMark size={28} color={dark ? AVIRA_COLORS.platinum : AVIRA_COLORS.obsidian} pupil={dark ? AVIRA_COLORS.ivory : AVIRA_COLORS.platinum} />{dark ? <AviraWordmark size={16} light /> : <AviraMetallicWordmark size={16} />}</View>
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
