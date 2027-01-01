import { existsSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { beforeEach, describe, expect, it, vi } from "vitest";

const disk = vi.hoisted(() => ({ files: new Map<string, string>() }));
const picker = vi.hoisted(() => ({ result: { canceled: true, assets: null } as unknown }));

vi.mock("expo-file-system", () => {
  const join = (parts: (string | { uri: string })[]) => parts.map((p) => (typeof p === "string" ? p : p.uri)).join("/");
  class File {
    uri: string;
    constructor(...parts: (string | { uri: string })[]) {
      this.uri = join(parts);
    }
    get name() {
      return this.uri.slice(this.uri.lastIndexOf("/") + 1);
    }
    get exists() {
      return disk.files.has(this.uri);
    }
    get size() {
      return disk.files.get(this.uri)?.length ?? 0;
    }
    async text() {
      return disk.files.get(this.uri) ?? "";
    }
    create() {
      disk.files.set(this.uri, "");
    }
    async write(value: string) {
      disk.files.set(this.uri, value);
    }
    async copy(target: File) {
      disk.files.set(target.uri, disk.files.get(this.uri) ?? "media");
    }
    delete() {
      disk.files.delete(this.uri);
    }
  }
  class Directory {
    uri: string;
    constructor(...parts: (string | { uri: string })[]) {
      this.uri = join(parts);
    }
    get exists() {
      return this.list().length > 0;
    }
    create() {}
    list() {
      return [...disk.files.keys()]
        .filter((uri) => uri.slice(0, uri.lastIndexOf("/")) === this.uri)
        .map((uri) => new File(uri));
    }
  }
  return { File, Directory, Paths: { document: "file:///doc" } };
});
vi.mock("expo-image-picker", () => ({ launchImageLibraryAsync: async () => picker.result }));
vi.mock("expo-document-picker", () => ({}));
vi.mock("expo-haptics", () => ({}));
vi.mock("expo-audio", () => ({}));

const { root, FILE_OVERRIDES, MODULE_OVERRIDES } = createRequire(import.meta.url)("../expo-go/overrides.js") as {
  root: string;
  FILE_OVERRIDES: Record<string, string>;
  MODULE_OVERRIDES: Record<string, string>;
};

beforeEach(() => disk.files.clear());

describe("Expo Go stand-ins", () => {
  it("only redirects between files that exist", () => {
    const targets = [...Object.entries(FILE_OVERRIDES).flat(), ...Object.values(MODULE_OVERRIDES)];
    for (const file of targets) expect(existsSync(path.join(root, file)), file).toBe(true);
  });

  it("stores, lists and removes AsyncStorage keys, including unsafe characters", async () => {
    const { default: storage } = await import("../expo-go/async-storage");
    const keys = ["avira.projects.v1.a", "odd key/?#%~é"];
    for (const key of keys) await storage.setItem(key, `value of ${key}`);

    expect((await storage.getAllKeys()).sort()).toEqual([...keys].sort());
    expect(await storage.multiGet([keys[1], "missing"])).toEqual([
      [keys[1], `value of ${keys[1]}`],
      ["missing", null],
    ]);
    await storage.removeItem(keys[0]);
    expect(await storage.getItem(keys[0])).toBeNull();
  });

  it("keeps picked video metadata so it can be probed", async () => {
    const bridge = await import("../expo-go/native-bridge");
    const core = bridge.getAviraMediaCore<{
      pickMedia: (kind: "video", multiple: boolean) => Promise<{ uri: string }[]>;
      copyMediaFile: (r: { sourceUri: string; assetId: string }) => Promise<{ uri: string }>;
    }>()!;
    picker.result = {
      canceled: false,
      assets: [{ type: "video", uri: "file:///cache/clip.mov", fileName: "clip.mov", duration: 1500, width: 4, height: 3 }],
    };

    const [picked] = await core.pickMedia("video", false);
    const copy = await core.copyMediaFile({ sourceUri: picked.uri, assetId: "asset-1" });

    expect(picked.uri).toContain("file:///doc/avira-media/imports/");
    expect(await bridge.probeMedia(copy.uri)).toEqual({ durationUs: 1_500_000, width: 4, height: 3 });
  });

  it("rejects virtual paths that leave the documents directory", async () => {
    const bridge = await import("../expo-go/native-bridge");
    const core = bridge.getAviraMediaCore<{ deleteMediaFile: (r: { uri: string }) => Promise<unknown> }>()!;
    await expect(core.deleteMediaFile({ uri: "local://avira-media/../secret" })).rejects.toThrow("Unsafe media path");
  });
});
