export type WallpaperDevice = "iphone" | "android" | "tablet";

export type WallpaperDocument = {
  id: string;
  device: WallpaperDevice;
  showSafeZones: boolean;
  parallaxEnabled: boolean;
  /** Legacy field retained so previously saved documents still restore.
   *  Live wallpaper is not offered as a feature: iOS has no public
   *  live-wallpaper API and Android requires a separate live-wallpaper
   *  service, so the editor no longer presents a control for it. */
  liveWallpaperEnabled: boolean;
  /** Legacy layer count retained for restore compatibility only. */
  layers: number;
  /** Imported source image, if any. Wallpaper export renders from this. */
  sourceUri?: string;
  revision: number;
};

export type WallpaperAction =
  | { type: "DEVICE_SET"; device: WallpaperDevice }
  | { type: "SAFE_ZONES_TOGGLED" }
  | { type: "PARALLAX_TOGGLED" }
  | { type: "LIVE_WALLPAPER_TOGGLED" }
  | { type: "LAYER_ADDED" }
  | { type: "SOURCE_SELECTED"; uri: string }
  | { type: "DOCUMENT_RESTORED"; document: WallpaperDocument };

/**
 * Device classes with their preview size in points and the reference
 * full-resolution render size in pixels (current flagship-class panels:
 * iPhone 1320×2868, Android 1440×3120, tablet 2048×2732). Export renders
 * at exactly these pixel sizes, cropped from the source — never upscaled
 * beyond the source's own resolution.
 */
export const wallpaperDevices: Record<WallpaperDevice, { label: string; ratio: string; width: number; height: number; pixelWidth: number; pixelHeight: number }> = {
  iphone: { label: "iPhone", ratio: "9:19.5", width: 390, height: 844, pixelWidth: 1320, pixelHeight: 2868 },
  android: { label: "Android", ratio: "9:20", width: 412, height: 915, pixelWidth: 1440, pixelHeight: 3120 },
  tablet: { label: "Tablet", ratio: "3:4", width: 768, height: 1024, pixelWidth: 2048, pixelHeight: 2732 },
};

/** Extra width rendered when parallax is on, so home-screen scrolling has image to reveal. */
export const WALLPAPER_PARALLAX_OVERSCAN = 1.1;

export type WallpaperExportSize = { width: number; height: number; overscanned: boolean };

/** The exact pixel size a wallpaper export will render for this document. */
export function getWallpaperExportSize(document: WallpaperDocument): WallpaperExportSize {
  const device = wallpaperDevices[document.device];
  const width = document.parallaxEnabled ? Math.round(device.pixelWidth * WALLPAPER_PARALLAX_OVERSCAN) : device.pixelWidth;
  return { width, height: device.pixelHeight, overscanned: document.parallaxEnabled };
}

export function createWallpaperDocument(): WallpaperDocument {
  return {
    id: `wallpaper-${Date.now()}`,
    device: "iphone",
    showSafeZones: true,
    parallaxEnabled: false,
    liveWallpaperEnabled: false,
    layers: 1,
    revision: 0,
  };
}

export function wallpaperReducer(state: WallpaperDocument, action: WallpaperAction): WallpaperDocument {
  switch (action.type) {
    case "DOCUMENT_RESTORED":
      return action.document;
    case "DEVICE_SET":
      return state.device === action.device ? state : { ...state, device: action.device, revision: state.revision + 1 };
    case "SAFE_ZONES_TOGGLED":
      return { ...state, showSafeZones: !state.showSafeZones, revision: state.revision + 1 };
    case "PARALLAX_TOGGLED":
      return { ...state, parallaxEnabled: !state.parallaxEnabled, revision: state.revision + 1 };
    case "LIVE_WALLPAPER_TOGGLED":
      return { ...state, liveWallpaperEnabled: !state.liveWallpaperEnabled, revision: state.revision + 1 };
    case "LAYER_ADDED":
      return state.layers >= 24 ? state : { ...state, layers: state.layers + 1, revision: state.revision + 1 };
    case "SOURCE_SELECTED":
      return { ...state, sourceUri: action.uri, revision: state.revision + 1 };
    default:
      return state;
  }
}
