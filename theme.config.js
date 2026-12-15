/** @type {const} */
const themeColors = {
  // Core OLED-native neutral UI system.
  primary: { light: '#087F83', dark: '#38BDF8' },
  background: { light: '#F3F7F8', dark: '#09090B' },
  surface: { light: '#FFFFFF', dark: '#121215' },
  surfaceElevated: { light: '#F3F7F8', dark: '#1A1A1F' },
  surfaceFloating: { light: '#FFFFFF', dark: '#1A1A1F' },
  mediaCanvas: { light: '#000000', dark: '#000000' },
  foreground: { light: '#142630', dark: '#F2F4F7' },
  muted: { light: '#657B85', dark: '#9CA3AF' },
  mutedSubtle: { light: '#657B85', dark: '#646B75' },
  border: { light: '#D9E4E8', dark: '#2A2A32' },

  // Semantic status colours.
  success: { light: '#238568', dark: '#22C55E' },
  warning: { light: '#C9853D', dark: '#F59E0B' },
  error: { light: '#C94F58', dark: '#EF4444' },

  // Mode and layer accents. These are UI labels/indicators only; never apply
  // them as overlays, tints, LUTs, or processing transforms to source media.
  aiMask: { light: '#8B5CF6', dark: '#8B5CF6' },
  videoClip: { light: '#2D6CDF', dark: '#2D6CDF' },
  audioBeat: { light: '#10B981', dark: '#10B981' },
  lutLayer: { light: '#EC4899', dark: '#EC4899' },
  typeOverlay: { light: '#F59E0B', dark: '#F59E0B' },
  playhead: { light: '#FF453A', dark: '#FF453A' },
  p3Hdr: { light: '#38BDF8', dark: '#38BDF8' },
  rec709: { light: '#22C55E', dark: '#22C55E' },
  hdrPeak: { light: '#F59E0B', dark: '#F59E0B' },
  clipping: { light: '#EF4444', dark: '#EF4444' },
  wallpaperPreviewLight: { light: '#F8FAFC', dark: '#F8FAFC' },
};

module.exports = { themeColors };
