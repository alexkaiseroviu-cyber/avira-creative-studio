export type WallpaperDevice = "iphone" | "android" | "tablet";

export type WallpaperDocument = {
  id: string;
  device: WallpaperDevice;
  showSafeZones: boolean;
  parallaxEnabled: boolean;
  liveWallpaperEnabled: boolean;
  layers: number;
  revision: number;
};

export type WallpaperAction =
  | { type: "DEVICE_SET"; device: WallpaperDevice }
  | { type: "SAFE_ZONES_TOGGLED" }
  | { type: "PARALLAX_TOGGLED" }
  | { type: "LIVE_WALLPAPER_TOGGLED" }
  | { type: "LAYER_ADDED" }
  | { type: "DOCUMENT_RESTORED"; document: WallpaperDocument };

export const wallpaperDevices: Record<WallpaperDevice, { label: string; ratio: string; width: number; height: number }> = {
  iphone: { label: "iPhone", ratio: "9:19.5", width: 390, height: 844 },
  android: { label: "Android", ratio: "9:20", width: 412, height: 915 },
  tablet: { label: "Tablet", ratio: "3:4", width: 768, height: 1024 },
};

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
    default:
      return state;
  }
}
