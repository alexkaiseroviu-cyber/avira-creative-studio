import AsyncStorage from "@react-native-async-storage/async-storage";
import type { WallpaperDevice, WallpaperDocument } from "@/features/wallpaper/model";

const STORAGE_KEY = "avira.wallpaper.current";
const SCHEMA_VERSION = 1;

type StoredWallpaper = {
  schemaVersion: number;
  savedAt: string;
  document: WallpaperDocument;
};

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null;
}

function isWallpaperDevice(value: unknown): value is WallpaperDevice {
  return value === "iphone" || value === "android" || value === "tablet";
}

export function parseStoredWallpaper(value: unknown): WallpaperDocument | null {
  if (!isRecord(value) || value.schemaVersion !== SCHEMA_VERSION || !isRecord(value.document)) return null;
  const document = value.document;
  if (
    typeof document.id !== "string" ||
    !isWallpaperDevice(document.device) ||
    typeof document.showSafeZones !== "boolean" ||
    typeof document.parallaxEnabled !== "boolean" ||
    typeof document.liveWallpaperEnabled !== "boolean" ||
    typeof document.layers !== "number" ||
    !Number.isInteger(document.layers) ||
    document.layers < 1 ||
    document.layers > 24 ||
    typeof document.revision !== "number" ||
    !Number.isInteger(document.revision) ||
    document.revision < 0
  ) return null;

  return {
    id: document.id,
    device: document.device,
    showSafeZones: document.showSafeZones,
    parallaxEnabled: document.parallaxEnabled,
    liveWallpaperEnabled: document.liveWallpaperEnabled,
    layers: document.layers,
    revision: document.revision,
  };
}

export async function loadWallpaperDocument(): Promise<WallpaperDocument | null> {
  try {
    const value = await AsyncStorage.getItem(STORAGE_KEY);
    if (!value) return null;
    return parseStoredWallpaper(JSON.parse(value) as unknown);
  } catch {
    return null;
  }
}

let pendingWrite: Promise<void> = Promise.resolve();

export function saveWallpaperDocument(document: WallpaperDocument): Promise<void> {
  const stored: StoredWallpaper = {
    schemaVersion: SCHEMA_VERSION,
    savedAt: new Date().toISOString(),
    document,
  };
  const serialized = JSON.stringify(stored);
  pendingWrite = pendingWrite.catch(() => undefined).then(() => AsyncStorage.setItem(STORAGE_KEY, serialized));
  return pendingWrite;
}
