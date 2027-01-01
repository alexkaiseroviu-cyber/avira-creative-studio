/**
 * Avira — Pro Darkroom (OLED Minimalist) design tokens.
 *
 * Single source of truth for the editor chrome. Colour lives strictly
 * inside the user's artwork; every control is white or #8E8E93 on true
 * black with hairline separation. Native-feel springs mirror Apple's
 * `Animation.spring(response: 0.35, dampingFraction: 0.85)`.
 */
import { Platform } from "react-native";

export const Darkroom = {
  canvas: "#000000",
  surface1: "#0F0F11",
  surface2: "#18181B",
  hairline: "rgba(255,255,255,0.08)",
  hairlineStrong: "rgba(255,255,255,0.16)",
  ink: "#FFFFFF",
  inkMuted: "#8E8E93",
  inkFaint: "#98989F",
  onInk: "#000000",
} as const;

export type DarkroomColor = (typeof Darkroom)[keyof typeof Darkroom];

/** Reanimated spring approximating response 0.35 / dampingFraction 0.85. */
export const darkroomSpring = { damping: 26, stiffness: 320, mass: 0.9 } as const;
export const darkroomSpringSoft = { damping: 30, stiffness: 260, mass: 1 } as const;

export const darkroomRadius = {
  card: 14,
  sheet: 24,
  lockScreen: 38,
  pill: 999,
} as const;

/** SF Pro on iOS (system face); tabular numerals for every readout. */
export const darkroomFont = {
  sans: Platform.select({ ios: "System", default: "normal", web: "system-ui, -apple-system, sans-serif" }),
  mono: Platform.select({ ios: "Menlo", default: "monospace", web: "ui-monospace, Menlo, monospace" }),
} as const;

export const numericStyle = {
  fontVariant: ["tabular-nums"] as const,
};
