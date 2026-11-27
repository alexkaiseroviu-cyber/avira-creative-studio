import { Platform, type TextStyle } from "react-native";
import { getAviraFontStyle, AVIRA_PLATFORM_MONO } from "@/constants/font-catalog";

export const AVIRA_FONT_FAMILY = Platform.select({
  ios: "AVIRAStudioSansPrototype",
  android: "AVIRAStudioSansPrototype",
  default: "AVIRAStudioSansPrototype",
}) ?? "AVIRAStudioSansPrototype";

export const AVIRA_MONO_FAMILY = Platform.select({
  ios: "Menlo",
  android: "monospace",
  default: "ui-monospace",
}) ?? AVIRA_PLATFORM_MONO;

export const AVIRA_TYPE = {
  displayXL: { ...getAviraFontStyle("display-01"), fontSize: 44, lineHeight: 46, letterSpacing: -2.2 } satisfies TextStyle,
  displayLG: { ...getAviraFontStyle("display-02"), fontSize: 36, lineHeight: 39, letterSpacing: -1.7 } satisfies TextStyle,
  headingMD: { ...getAviraFontStyle("display-03"), fontSize: 20, lineHeight: 24, letterSpacing: -0.3 } satisfies TextStyle,
  bodyLG: { ...getAviraFontStyle("utility-01"), fontSize: 15, lineHeight: 22, fontWeight: "400", letterSpacing: 0 } satisfies TextStyle,
  bodyMD: { ...getAviraFontStyle("utility-02"), fontSize: 13, lineHeight: 19, fontWeight: "400", letterSpacing: 0 } satisfies TextStyle,
  labelMD: { ...getAviraFontStyle("utility-03"), fontSize: 11, lineHeight: 14, fontWeight: "700", letterSpacing: 1.2 } satisfies TextStyle,
  labelSM: { ...getAviraFontStyle("utility-04"), fontSize: 9, lineHeight: 12, fontWeight: "700", letterSpacing: 1.1 } satisfies TextStyle,
  monoMD: { ...getAviraFontStyle("mono-01"), fontFamily: AVIRA_MONO_FAMILY, fontSize: 12, lineHeight: 16, fontVariant: ["tabular-nums"] } satisfies TextStyle,
} as const;

export type AviraTypeRole = keyof typeof AVIRA_TYPE;
