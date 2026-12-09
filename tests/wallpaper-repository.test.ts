import { beforeEach, describe, expect, it, vi } from "vitest";

const { store, readError } = vi.hoisted(() => ({ store: new Map<string, string>(), readError: { current: false } }));

vi.mock("@react-native-async-storage/async-storage", () => ({
  default: {
    getItem: async (key: string) => { if (readError.current) throw new Error("temporary storage read failure"); return store.get(key) ?? null; },
    setItem: async (key: string, value: string) => { store.set(key, value); },
  },
}));

/* eslint-disable import/first -- vitest mock must precede imports */
import { createWallpaperDocument } from "../features/wallpaper/model";
import { loadWallpaperDocument, parseStoredWallpaper, saveWallpaperDocument } from "../features/wallpaper/repository";
/* eslint-enable import/first */

describe("wallpaper local repository", () => {
  beforeEach(() => { store.clear(); readError.current = false; });

  it("round-trips the complete wallpaper document", async () => {
    const document = { ...createWallpaperDocument(), device: "tablet" as const, layers: 4, revision: 9 };
    await saveWallpaperDocument(document);
    expect(await loadWallpaperDocument()).toEqual({ status: "loaded", document });
  });

  it("treats missing, malformed, unsupported, or invalid documents as empty", async () => {
    expect(await loadWallpaperDocument()).toEqual({ status: "empty" });
    store.set("avira.wallpaper.current", "{");
    expect(await loadWallpaperDocument()).toEqual({ status: "empty" });
    expect(parseStoredWallpaper({ schemaVersion: 2, document: createWallpaperDocument() })).toBeNull();
    expect(parseStoredWallpaper({ schemaVersion: 1, document: { ...createWallpaperDocument(), layers: 25 } })).toBeNull();
  });

  it("distinguishes a storage read failure from a missing project", async () => {
    readError.current = true;
    expect(await loadWallpaperDocument()).toEqual({ status: "error" });
  });

  it("serializes overlapping saves so the newest requested document wins", async () => {
    const first = { ...createWallpaperDocument(), revision: 1 };
    const second = { ...first, device: "android" as const, revision: 2 };
    await Promise.all([saveWallpaperDocument(first), saveWallpaperDocument(second)]);
    expect(await loadWallpaperDocument()).toEqual({ status: "loaded", document: second });
  });
});
