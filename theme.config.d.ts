export const themeColors: {
  primary: { light: string; dark: string };
  background: { light: string; dark: string };
  surface: { light: string; dark: string };
  surfaceElevated: { light: string; dark: string };
  surfaceFloating: { light: string; dark: string };
  mediaCanvas: { light: string; dark: string };
  foreground: { light: string; dark: string };
  muted: { light: string; dark: string };
  mutedSubtle: { light: string; dark: string };
  border: { light: string; dark: string };
  success: { light: string; dark: string };
  warning: { light: string; dark: string };
  error: { light: string; dark: string };
  aiMask: { light: string; dark: string };
  videoClip: { light: string; dark: string };
  audioBeat: { light: string; dark: string };
  lutLayer: { light: string; dark: string };
  typeOverlay: { light: string; dark: string };
  playhead: { light: string; dark: string };
  p3Hdr: { light: string; dark: string };
  rec709: { light: string; dark: string };
  hdrPeak: { light: string; dark: string };
  clipping: { light: string; dark: string };
  wallpaperPreviewLight: { light: string; dark: string };
};

declare const themeConfig: {
  themeColors: typeof themeColors;
};

export default themeConfig;
