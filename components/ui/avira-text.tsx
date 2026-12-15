import React from "react";
import {
  Text,
  type TextProps,
  type TextStyle,
  type StyleProp,
} from "react-native";

import { Fonts } from "@/lib/_core/theme";

export type AviraTextVariant =
  | "display"
  | "title"
  | "section"
  | "cardTitle"
  | "body"
  | "secondary"
  | "caption"
  | "technical"
  | "editorial";

const VARIANTS: Record<AviraTextVariant, TextStyle> = {
  display: { fontSize: 34, lineHeight: 41, fontWeight: "700", letterSpacing: -0.6 },
  title: { fontSize: 28, lineHeight: 34, fontWeight: "700", letterSpacing: -0.4 },
  section: { fontSize: 22, lineHeight: 28, fontWeight: "600", letterSpacing: -0.2 },
  cardTitle: { fontSize: 17, lineHeight: 22, fontWeight: "600", letterSpacing: -0.2 },
  body: { fontSize: 17, lineHeight: 24, fontWeight: "400" },
  secondary: { fontSize: 15, lineHeight: 20, fontWeight: "400" },
  caption: { fontSize: 12, lineHeight: 16, fontWeight: "500", letterSpacing: 0.1 },
  technical: {
    fontFamily: Fonts.mono,
    fontSize: 13,
    lineHeight: 18,
    fontWeight: "500",
    fontVariant: ["tabular-nums"],
  },
  editorial: {
    fontFamily: Fonts.serif,
    fontSize: 28,
    lineHeight: 36,
    fontWeight: "400",
    letterSpacing: -0.3,
  },
};

export type AviraTextProps = TextProps & {
  variant?: AviraTextVariant;
  style?: StyleProp<TextStyle>;
};

export function AviraText({
  variant = "body",
  style,
  ...props
}: AviraTextProps) {
  const fontFamily =
    variant === "technical" || variant === "editorial" ? undefined : Fonts.sans;

  return (
    <Text
      {...props}
      allowFontScaling={props.allowFontScaling ?? true}
      style={[{ fontFamily }, VARIANTS[variant], style]}
    />
  );
}

export default AviraText;
