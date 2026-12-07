import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { Appearance, View } from "react-native";
import { colorScheme as nativewindColorScheme, vars } from "nativewind";

import { SchemeColors, type ColorScheme } from "@/constants/theme";

type ThemeContextValue = {
  colorScheme: ColorScheme;
  setColorScheme: (scheme: ColorScheme) => void;
};

const ThemeContext = createContext<ThemeContextValue | null>(null);

export function ThemeProvider({ children }: { children: React.ReactNode }) {
  // AVIRA is a dark-first creative suite; the wallpaper lockscreen preview
  // has its own independent light-preview token and does not switch app chrome.
  const [colorScheme, setColorSchemeState] = useState<ColorScheme>("dark");

  const applyScheme = useCallback((scheme: ColorScheme) => {
    nativewindColorScheme.set(scheme);
    Appearance.setColorScheme?.(scheme);
    if (typeof document !== "undefined") {
      const root = document.documentElement;
      root.dataset.theme = scheme;
      root.classList.toggle("dark", scheme === "dark");
      const palette = SchemeColors[scheme];
      Object.entries(palette).forEach(([token, value]) => {
        root.style.setProperty(`--color-${token}`, value);
      });
    }
  }, []);

  const setColorScheme = useCallback((scheme: ColorScheme) => {
    setColorSchemeState(scheme);
    applyScheme(scheme);
  }, [applyScheme]);

  useEffect(() => {
    applyScheme(colorScheme);
  }, [applyScheme, colorScheme]);

  const themeVariables = useMemo(
    () =>
      vars({
        "color-primary": SchemeColors[colorScheme].primary,
        "color-background": SchemeColors[colorScheme].background,
        "color-surface": SchemeColors[colorScheme].surface,
        "color-surface-elevated": SchemeColors[colorScheme].surfaceElevated,
        "color-surface-floating": SchemeColors[colorScheme].surfaceFloating,
        "color-media-canvas": SchemeColors[colorScheme].mediaCanvas,
        "color-foreground": SchemeColors[colorScheme].foreground,
        "color-muted": SchemeColors[colorScheme].muted,
        "color-muted-subtle": SchemeColors[colorScheme].mutedSubtle,
        "color-border": SchemeColors[colorScheme].border,
        "color-success": SchemeColors[colorScheme].success,
        "color-warning": SchemeColors[colorScheme].warning,
        "color-error": SchemeColors[colorScheme].error,
        "color-ai-mask": SchemeColors[colorScheme].aiMask,
        "color-video-clip": SchemeColors[colorScheme].videoClip,
        "color-audio-beat": SchemeColors[colorScheme].audioBeat,
        "color-lut-layer": SchemeColors[colorScheme].lutLayer,
        "color-type-overlay": SchemeColors[colorScheme].typeOverlay,
        "color-playhead": SchemeColors[colorScheme].playhead,
        "color-p3-hdr": SchemeColors[colorScheme].p3Hdr,
        "color-rec709": SchemeColors[colorScheme].rec709,
        "color-hdr-peak": SchemeColors[colorScheme].hdrPeak,
        "color-clipping": SchemeColors[colorScheme].clipping,
        "color-wallpaper-preview-light": SchemeColors[colorScheme].wallpaperPreviewLight,
      }),
    [colorScheme],
  );

  const value = useMemo(
    () => ({
      colorScheme,
      setColorScheme,
    }),
    [colorScheme, setColorScheme],
  );

  return (
    <ThemeContext.Provider value={value}>
      <View style={[{ flex: 1 }, themeVariables]}>{children}</View>
    </ThemeContext.Provider>
  );
}

export function useThemeContext(): ThemeContextValue {
  const ctx = useContext(ThemeContext);
  if (!ctx) {
    throw new Error("useThemeContext must be used within ThemeProvider");
  }
  return ctx;
}
