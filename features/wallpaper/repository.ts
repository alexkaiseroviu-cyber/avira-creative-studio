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
    sourceUri: typeof document.sourceUri === "string" && document.sourceUri ? document.sourceUri : undefined,
    revision: document.revision,
  };
}

export type WallpaperLoadResult =
  | { status: "loaded"; document: WallpaperDocument }
  | { status: "empty" }
  | { status: "error" };

export async function loadWallpaperDocument(): Promise<WallpaperLoadResult> {
  let value: string | null;
  try {
    value = await AsyncStorage.getItem(STORAGE_KEY);
  } catch {
    return { status: "error" };
  }
  if (!value) return { status: "empty" };

  let parsed: unknown;
  try {
    parsed = JSON.parse(value) as unknown;
  } catch {
    return { status: "empty" };
  }
  const document = parseStoredWallpaper(parsed);
  return document ? { status: "loaded", document } : { status: "empty" };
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
