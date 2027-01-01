import { Platform, type TextStyle } from "react-native";
import { AVIRA_PLATFORM_MONO } from "@/constants/font-catalog";

/**
 * Native-feel typography: system SF Pro on iOS (Dynamic Type-friendly),
 * Menlo for tabular numeric readouts. The bundled prototype faces are
 * retired — they made every screen look like a web page instead of a
 * native Apple app. Role names and sizes are unchanged so no screen
 * needs restyling; only the face resolution changed.
 */
export const AVIRA_FONT_FAMILY = Platform.select({
  ios: "System",
  android: "normal",
  default: "system-ui",
}) ?? "System";

export const AVIRA_MONO_FAMILY = Platform.select({
  ios: "Menlo",
  android: "monospace",
  default: "ui-monospace",
}) ?? AVIRA_PLATFORM_MONO;

const sans = { fontFamily: AVIRA_FONT_FAMILY } as const;

export const AVIRA_TYPE = {
  displayXL: { ...sans, fontSize: 44, lineHeight: 46, fontWeight: "700", letterSpacing: -2.2 } satisfies TextStyle,
  displayLG: { ...sans, fontSize: 36, lineHeight: 39, fontWeight: "700", letterSpacing: -1.7 } satisfies TextStyle,
  headingMD: { ...sans, fontSize: 20, lineHeight: 24, fontWeight: "600", letterSpacing: -0.3 } satisfies TextStyle,
  bodyLG: { ...sans, fontSize: 15, lineHeight: 22, fontWeight: "400", letterSpacing: 0 } satisfies TextStyle,
  bodyMD: { ...sans, fontSize: 13, lineHeight: 19, fontWeight: "400", letterSpacing: 0 } satisfies TextStyle,
  labelMD: { ...sans, fontSize: 11, lineHeight: 14, fontWeight: "700", letterSpacing: 1.2 } satisfies TextStyle,
  labelSM: { ...sans, fontSize: 9, lineHeight: 12, fontWeight: "700", letterSpacing: 1.1 } satisfies TextStyle,
  monoMD: { fontFamily: AVIRA_MONO_FAMILY, fontSize: 12, lineHeight: 16, fontWeight: "500", letterSpacing: 0.2, fontVariant: ["tabular-nums"] } satisfies TextStyle,
} as const;

export type AviraTypeRole = keyof typeof AVIRA_TYPE;
