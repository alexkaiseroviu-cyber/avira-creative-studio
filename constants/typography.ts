import { Platform, type TextStyle } from "react-native";

export const AVIRA_FONT_FAMILY = Platform.select({
  ios: "AVIRAStudioSansPrototype",
  android: "AVIRAStudioSansPrototype",
  default: "AVIRAStudioSansPrototype",
}) ?? "AVIRAStudioSansPrototype";

export const AVIRA_MONO_FAMILY = Platform.select({
  ios: "Menlo",
  android: "monospace",
  default: "ui-monospace",
}) ?? "monospace";

export const AVIRA_TYPE = {
  displayXL: { fontFamily: AVIRA_FONT_FAMILY, fontSize: 44, lineHeight: 46, fontWeight: "800", letterSpacing: -2.2 } satisfies TextStyle,
  displayLG: { fontFamily: AVIRA_FONT_FAMILY, fontSize: 36, lineHeight: 39, fontWeight: "800", letterSpacing: -1.7 } satisfies TextStyle,
  headingMD: { fontFamily: AVIRA_FONT_FAMILY, fontSize: 20, lineHeight: 24, fontWeight: "800", letterSpacing: -0.3 } satisfies TextStyle,
  bodyLG: { fontFamily: AVIRA_FONT_FAMILY, fontSize: 15, lineHeight: 22, fontWeight: "400", letterSpacing: 0 } satisfies TextStyle,
  bodyMD: { fontFamily: AVIRA_FONT_FAMILY, fontSize: 13, lineHeight: 19, fontWeight: "400", letterSpacing: 0 } satisfies TextStyle,
  labelMD: { fontFamily: AVIRA_FONT_FAMILY, fontSize: 11, lineHeight: 14, fontWeight: "700", letterSpacing: 1.2 } satisfies TextStyle,
  labelSM: { fontFamily: AVIRA_FONT_FAMILY, fontSize: 9, lineHeight: 12, fontWeight: "700", letterSpacing: 1.1 } satisfies TextStyle,
  monoMD: { fontFamily: AVIRA_MONO_FAMILY, fontSize: 12, lineHeight: 16, fontWeight: "500", letterSpacing: 0.2, fontVariant: ["tabular-nums"] } satisfies TextStyle,
} as const;

export type AviraTypeRole = keyof typeof AVIRA_TYPE;
