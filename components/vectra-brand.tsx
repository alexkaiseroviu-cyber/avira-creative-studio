import { StyleSheet, Text, View } from "react-native";
import Svg, { Circle, Path } from "react-native-svg";
import { PARENT_COMPANY_NAME } from "@/constants/brand";

const VECTRA_OBSIDIAN = "#0B0F14";
const VECTRA_PLATINUM = "#C8CDD4";

/**
 * VECTRA SIGNAL is the parent-company imprint: three directional vectors
 * converging on a shared node. It is intentionally abstract and never uses
 * eye, aperture, or product-specific imagery.
 */
export function VectraSignalMark({ size = 18, color = VECTRA_OBSIDIAN }: { size?: number; color?: string }) {
  return <Svg width={size} height={size} viewBox="0 0 36 36" fill="none" accessibilityLabel="VECTRA TECHNOLOGIES signal mark"><Path d="M5 8 14 28 18 18 22 28 31 8" stroke={color} strokeWidth="3.2" strokeLinecap="round" strokeLinejoin="round" /><Path d="M10 8 18 24 26 8" stroke={color} strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" opacity="0.58" /><Circle cx="18" cy="18" r="2.2" fill={color} /></Svg>;
}

export function VectraProductStamp({ light = false, compact = false }: { light?: boolean; compact?: boolean }) {
  const color = light ? VECTRA_PLATINUM : VECTRA_OBSIDIAN;
  return <View style={[styles.stamp, compact && styles.compactStamp]} accessibilityLabel={`A ${PARENT_COMPANY_NAME} product`}><VectraSignalMark size={compact ? 15 : 19} color={color} /><Text style={[styles.label, { color }, compact && styles.compactLabel]}>A {PARENT_COMPANY_NAME} PRODUCT</Text></View>;
}

const styles = StyleSheet.create({
  stamp: { flexDirection: "row", alignItems: "center", gap: 8 },
  compactStamp: { gap: 5 },
  label: { fontSize: 9, fontWeight: "800", letterSpacing: 1.4 },
  compactLabel: { fontSize: 7, letterSpacing: 1.05 },
});
