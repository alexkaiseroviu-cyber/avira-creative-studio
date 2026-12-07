import React, { useEffect } from "react";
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
import type { AviraSector } from "@/constants/brand";
import { useAviraReducedMotion } from "@/components/use-reduced-motion";
import { VectraProductStamp, VectraSignalMark } from "@/components/vectra-brand";

export const AVIRA_COLORS = {
  obsidian: "#12212B",
  carbonFiber: "#1B2E3A",
  graphite: "#2B4350",
  platinum: "#A8C1C8",
  ivory: "#F3F8F7",
  porcelain: "#F5FAFA",
  pearl: "#FFFFFF",
  arctic: "#EAF1F3",
  paper: "#F3F7F8",
  surface: "#FFFFFF",
  muted: "#687C86",
  mutedOnDark: "#A8BBC2",
  border: "#D9E4E8",
  nightBorder: "#2D424C",
  accentStart: "#0F8585",
  accentEnd: "#49B9AD",
  violet: "#6977C8",
  success: "#238568",
  warning: "#C9853D",
  error: "#C94F58",
} as const;

export function AviraAccentGradient({ style }: { style?: StyleProp<ViewStyle> }) {
  return <View pointerEvents="none" style={[styles.gradientFill, style]}><Svg width="100%" height="100%" viewBox="0 0 100 100" preserveAspectRatio="none"><Defs><LinearGradient id="avira-accent" x1="0" y1="0" x2="1" y2="1"><Stop offset="0" stopColor={AVIRA_COLORS.accentStart} /><Stop offset="0.52" stopColor={AVIRA_COLORS.accentEnd} /><Stop offset="1" stopColor={AVIRA_COLORS.accentStart} /></LinearGradient></Defs><Rect width="100" height="100" fill="url(#avira-accent)" /></Svg></View>;
}

const SECTOR_ACCENTS: Record<AviraSector, string> = {
  studio: AVIRA_COLORS.accentEnd,
  wallpaper: "#38BDF8",
  photo: "#EC4899",
  video: "#2D6CDF",
};

/**
 * One kinetic-prism identity, reconfigured for each creative workspace.
 * The Y-axis hinge transition exposes the prism's extruded side before the
 * new facet arrangement resolves; it is not a cross-fade between unrelated icons.
 */
export function AviraAdaptiveMark({
  size = 28,
  sector = "studio",
  color = AVIRA_COLORS.obsidian,
  pupil = AVIRA_COLORS.platinum,
}: {
  size?: number;
  sector?: AviraSector;
  color?: string;
  pupil?: string;
}) {
  const [displayedSector, setDisplayedSector] = React.useState<AviraSector>(sector);
  const hinge = useSharedValue(0);
  const shimmer = useSharedValue(0);
  const reducedMotion = useAviraReducedMotion();

  useEffect(() => {
    if (sector === displayedSector) return;
    if (reducedMotion) {
      hinge.value = 0;
      return;
    }
    hinge.value = withTiming(88, { duration: 320, easing: Easing.in(Easing.cubic) }, (finished) => {
      if (finished) {
        runOnJS(setDisplayedSector)(sector);
        hinge.value = withTiming(0, { duration: 520, easing: Easing.out(Easing.back(1.18)) });
      }
    });
  }, [sector, displayedSector, reducedMotion, hinge]);

  useEffect(() => {
    if (reducedMotion) {
      shimmer.value = 0;
      return;
    }
    shimmer.value = withDelay(420, withRepeat(withTiming(1, { duration: 2600, easing: Easing.inOut(Easing.cubic) }), -1, false));
  }, [reducedMotion, shimmer]);

  const prismStyle = useAnimatedStyle(() => ({
    opacity: 1,
    transform: [
      { perspective: 720 },
      { rotateY: `${hinge.value}deg` },
      { rotateX: `${Math.sin((shimmer.value * Math.PI * 2)) * 1.4}deg` },
      { rotateZ: `${Math.sin((shimmer.value * Math.PI * 2)) * 0.8}deg` },
      { scale: 1 + Math.sin(shimmer.value * Math.PI * 2) * 0.012 },
    ],
  }));

  // Reduced-motion mode renders the requested sector directly instead of
  // synchronizing React state from an effect.
  const activeSector = reducedMotion ? sector : displayedSector;
  const accent = SECTOR_ACCENTS[activeSector];
  return (
    <Animated.View
      accessibilityRole="image"
      accessibilityLabel={`A.V.I.R.A. ${activeSector} identity`}
      style={[styles.prismStage, { width: size, height: size }, prismStyle]}
    >
      <Svg width={size} height={size} viewBox="0 0 64 64" fill="none">
        <Defs>
          <LinearGradient id={`avira-prism-face-${activeSector}`} x1="8" y1="8" x2="56" y2="56">
            <Stop offset="0" stopColor={pupil} />
            <Stop offset="0.48" stopColor={color} />
            <Stop offset="1" stopColor={color} />
          </LinearGradient>
        </Defs>
        {activeSector === "wallpaper" ? (
          <>
            <Path d="M12 13 39 5 55 14 28 23Z" fill={pupil} opacity={0.82} />
            <Path d="M12 13 28 23 28 31 12 21Z" fill={color} opacity={0.52} />
            <Path d="M28 23 55 14 55 22 28 31Z" fill={color} opacity={0.82} />
            <Path d="M8 28 35 20 56 32 29 41Z" fill={`url(#avira-prism-face-${activeSector})`} />
            <Path d="M8 28 29 41 29 58 8 45Z" fill={color} opacity={0.72} />
            <Path d="M29 41 56 32 56 49 29 58Z" fill={color} />
            <Path d="M29 41 56 32" stroke={accent} strokeWidth="2.8" strokeLinecap="round" />
          </>
        ) : activeSector === "photo" ? (
          <>
            <Path d="M12 8 45 8 56 19 23 19Z" fill={pupil} opacity={0.92} />
            <Path d="M12 8 23 19 23 55 12 44Z" fill={color} opacity={0.62} />
            <Path d="M23 19 56 19 56 55 23 55Z" fill={color} opacity={0.9} />
            <Path d="M19 16 42 16 50 24 27 24Z" fill={accent} opacity={0.95} />
            <Path d="M19 16 27 24 27 47 19 39Z" fill={pupil} opacity={0.75} />
            <Path d="M27 24 50 24 50 47 27 47Z" fill={color} />
            <Path d="M27 24 50 24 50 47 27 47Z" stroke={pupil} strokeWidth="2" opacity={0.9} />
            <Path d="M31 29 44 29 44 42 31 42Z" fill={accent} opacity={0.28} />
          </>
        ) : activeSector === "video" ? (
          <>
            <Path d="M8 13 39 5 55 14 24 22Z" fill={pupil} opacity={0.85} />
            <Path d="M8 13 24 22 24 30 8 21Z" fill={color} opacity={0.62} />
            <Path d="M24 22 55 14 55 22 24 30Z" fill={color} opacity={0.9} />
            <Path d="M8 28 35 21 56 33 29 41Z" fill={color} opacity={0.9} />
            <Path d="M8 28 29 41 29 49 8 36Z" fill={color} opacity={0.58} />
            <Path d="M29 41 56 33 56 41 29 49Z" fill={pupil} opacity={0.72} />
            <Path d="M8 43 35 36 56 48 29 56Z" fill={`url(#avira-prism-face-${activeSector})`} />
            <Path d="M8 43 29 56 29 61 8 48Z" fill={color} opacity={0.68} />
            <Path d="M29 56 56 48 56 53 29 61Z" fill={color} />
            <Path d="m38 37 8 4-8 4Z" fill={accent} />
          </>
        ) : (
          <>
            <Path d="M10 18 32 6 54 18 32 30Z" fill={pupil} opacity={0.9} />
            <Path d="M10 18 32 30 32 56 10 44Z" fill={color} opacity={0.64} />
            <Path d="M32 30 54 18 54 44 32 56Z" fill={color} />
            <Path d="M20 22 32 15 44 22 32 29Z" fill={accent} />
            <Path d="M20 22 32 29 32 43 20 36Z" fill={pupil} opacity={0.7} />
            <Path d="M32 29 44 22 44 36 32 43Z" fill={color} opacity={0.82} />
          </>
        )}
        <Path d="M10 18 32 6 54 18 54 44 32 56 10 44Z" stroke={pupil} strokeWidth="1.2" opacity={0.42} />
        <Path d="M32 30V56" stroke={accent} strokeWidth="1.8" opacity={0.85} />
      </Svg>
    </Animated.View>
  );
}

export function AviraMicroMark({
  size = 28,
  color = AVIRA_COLORS.obsidian,
  pupil = AVIRA_COLORS.platinum,
  sector = "studio",
}: {
  size?: number;
  color?: string;
  pupil?: string;
  sector?: AviraSector;
}) {
  return <AviraAdaptiveMark size={size} sector={sector} color={color} pupil={pupil} />;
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
  prismStage: { alignItems: "center", justifyContent: "center", overflow: "visible", backfaceVisibility: "visible" },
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
