import { beforeEach, describe, expect, it, vi } from "vitest";

const { store } = vi.hoisted(() => ({ store: new Map<string, string>() }));

vi.mock("@react-native-async-storage/async-storage", () => ({
  default: {
    getItem: async (key: string) => store.get(key) ?? null,
    setItem: async (key: string, value: string) => { store.set(key, value); },
  },
}));

import { createWallpaperDocument } from "../features/wallpaper/model";
import { loadWallpaperDocument, parseStoredWallpaper, saveWallpaperDocument } from "../features/wallpaper/repository";

describe("wallpaper local repository", () => {
  beforeEach(() => store.clear());

  it("round-trips the complete wallpaper document", async () => {
    const document = { ...createWallpaperDocument(), device: "tablet" as const, layers: 4, revision: 9 };
    await saveWallpaperDocument(document);
    expect(await loadWallpaperDocument()).toEqual(document);
  });

  it("returns null for missing, malformed, unsupported, or invalid documents", async () => {
    expect(await loadWallpaperDocument()).toBeNull();
    store.set("avira.wallpaper.current", "{");
    expect(await loadWallpaperDocument()).toBeNull();
    expect(parseStoredWallpaper({ schemaVersion: 2, document: createWallpaperDocument() })).toBeNull();
    expect(parseStoredWallpaper({ schemaVersion: 1, document: { ...createWallpaperDocument(), layers: 25 } })).toBeNull();
  });

  it("serializes overlapping saves so the newest requested document wins", async () => {
    const first = { ...createWallpaperDocument(), revision: 1 };
    const second = { ...first, device: "android" as const, revision: 2 };
    await Promise.all([saveWallpaperDocument(first), saveWallpaperDocument(second)]);
    expect(await loadWallpaperDocument()).toEqual(second);
  });
});
