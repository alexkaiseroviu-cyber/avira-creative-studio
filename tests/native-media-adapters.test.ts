import { beforeEach, describe, expect, it, vi } from "vitest";

const nativeState = vi.hoisted(() => ({
  module: {
    pickMedia: vi.fn(),
    captureMedia: vi.fn(),
    ensureMediaDirectories: vi.fn(),
    inspectMediaFile: vi.fn(),
    deleteMediaFile: vi.fn(),
    copyMediaFile: vi.fn(),
    writeTextFile: vi.fn(),
  } as Record<string, any> | null,
  platform: "ios" as string,
}));

vi.mock("react-native", () => ({ Platform: { get OS() { return nativeState.platform; } } }));
vi.mock("@/modules/avira-media-core/native-bridge", () => ({
  getAviraMediaCore: () => nativeState.module,
}));

/* eslint-disable import/first -- vitest mock must precede imports */
import { captureNativeMedia, pickNativeMedia } from "@/features/media/native-picker";
import {
  copyPickedMediaIntoDurableStorage,
  ensureDurableMediaDirectories,
  inspectDurableMediaFile,
  removeDurableMediaFile,
  saveWaveformPeaksSidecar,
} from "@/features/media/storage";
/* eslint-enable import/first */

describe("native media picker", () => {
  beforeEach(() => {
    nativeState.platform = "ios";
    nativeState.module = {
      pickMedia: vi.fn(),
      captureMedia: vi.fn(),
      ensureMediaDirectories: vi.fn(),
      inspectMediaFile: vi.fn(),
      deleteMediaFile: vi.fn(),
      copyMediaFile: vi.fn(),
      writeTextFile: vi.fn(),
    };
  });

  it("forwards picker type and multi-select intent to AVIRAMediaCore", async () => {
    const items = [{ kind: "photo", name: "cover.jpg", uri: "file:///avira/cover.jpg", sizeBytes: 42 }];
    nativeState.module!.pickMedia.mockResolvedValue(items);
    await expect(pickNativeMedia("photo", false)).resolves.toEqual(items);
    expect(nativeState.module!.pickMedia).toHaveBeenCalledWith("photo", false);
  });

  it("rejects native picker use on web instead of returning a fake selection", async () => {
    nativeState.platform = "web";
    await expect(pickNativeMedia("video", true)).rejects.toThrow(/native iOS and Android/);
  });

  it("uses native camera capture for photos and video", async () => {
    const captured = [{ kind: "photo", name: "Camera photo.jpg", uri: "file:///avira/camera.jpg" }];
    nativeState.module!.captureMedia.mockResolvedValue(captured);
    await expect(captureNativeMedia()).resolves.toEqual(captured);
    expect(nativeState.module!.captureMedia).toHaveBeenCalledOnce();
  });

  it("reports an unavailable picker when the native module is missing", async () => {
    nativeState.module = null;
    await expect(pickNativeMedia("all", true)).rejects.toThrow(/AVIRAMediaCore/);
  });
});

describe("native durable media storage", () => {
  beforeEach(() => {
    nativeState.platform = "ios";
    nativeState.module = {
      pickMedia: vi.fn(),
      ensureMediaDirectories: vi.fn().mockResolvedValue(true),
      inspectMediaFile: vi.fn().mockResolvedValue({ exists: true, sizeBytes: 128 }),
      deleteMediaFile: vi.fn().mockResolvedValue({ deleted: true }),
      copyMediaFile: vi.fn().mockResolvedValue({ uri: "file:///avira/imports/asset.jpg", sizeBytes: 128, durable: true }),
      writeTextFile: vi.fn().mockResolvedValue({ uri: "file:///avira/waveforms/a.peaks.json", sizeBytes: 32 }),
    };
  });

  it("prepares native durable directories and inspects actual file metadata", async () => {
    await ensureDurableMediaDirectories();
    await expect(inspectDurableMediaFile("file:///avira/export/out.mp4")).resolves.toEqual({ exists: true, sizeBytes: 128 });
    expect(nativeState.module!.ensureMediaDirectories).toHaveBeenCalledOnce();
    expect(nativeState.module!.inspectMediaFile).toHaveBeenCalledWith({ uri: "file:///avira/export/out.mp4" });
  });

  it("copies imported media into native app-owned storage", async () => {
    await expect(copyPickedMediaIntoDurableStorage("file:///tmp/cover.jpg", "asset-1", "photo")).resolves.toEqual({
      uri: "file:///avira/imports/asset.jpg",
      durable: true,
    });
    expect(nativeState.module!.copyMediaFile).toHaveBeenCalledWith({
      sourceUri: "file:///tmp/cover.jpg",
      assetId: "asset-1",
      kind: "photo",
    });
  });

  it("keeps unsupported provider URIs explicitly non-durable", async () => {
    const result = await copyPickedMediaIntoDurableStorage("content://provider/item", "asset-2", "video");
    expect(result.durable).toBe(false);
    expect(result.warning).toMatch(/could not be copied/);
    expect(nativeState.module!.copyMediaFile).not.toHaveBeenCalled();
  });

  it("deletes native media and writes waveform JSON sidecars", async () => {
    await removeDurableMediaFile("file:///avira/export/out.mp4");
    await expect(saveWaveformPeaksSidecar("asset-3", [{ min: -0.2, max: 0.7 }])).resolves.toBe("file:///avira/waveforms/a.peaks.json");
    expect(nativeState.module!.deleteMediaFile).toHaveBeenCalledWith({ uri: "file:///avira/export/out.mp4" });
    expect(nativeState.module!.writeTextFile).toHaveBeenCalledWith({
      uri: "local://avira-media/waveforms/asset-3.peaks.json",
      contents: JSON.stringify({ version: 1, buckets: [{ min: -0.2, max: 0.7 }] }),
    });
  });
});
