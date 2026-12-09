import { beforeEach, describe, expect, it, vi } from "vitest";

const { nativeModules } = vi.hoisted(() => ({ nativeModules: {} as Record<string, unknown> }));


vi.mock("react-native", () => ({
  Platform: { OS: "ios" },
  NativeModules: nativeModules,
  NativeEventEmitter: class { addListener() { return { remove: vi.fn() }; } },
}));

/* eslint-disable import/first -- vitest mock must precede imports */
import { getMediaEngine } from "../features/media/engine";
/* eslint-enable import/first */

describe("A.V.I.R.A. native media bridge cancellation", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    delete nativeModules.AVIRAMediaCore;
    nativeModules.AVIRAMediaCore = {
      getCapabilities: () => ({
        decoding: true,
        proxyGeneration: true,
        compositing: false,
        audioMixing: false,
        productionExport: true,
      }),
      renderPreview: vi.fn(),
      prepareProxy: vi.fn().mockResolvedValue({ proxyUri: "file://proxy.mp4" }),
      cancelProxy: vi.fn().mockResolvedValue(undefined),
      exportProject: vi.fn().mockResolvedValue({ outputUri: "file://export.mp4", durationUs: 1_000_000 }),
      cancelExport: vi.fn().mockResolvedValue(undefined),
    };
  });

  it("does not start proxy generation when the signal was already aborted", async () => {
    const controller = new AbortController();
    controller.abort();
    const engine = getMediaEngine();

    await expect(engine.prepareProxy({
      assetId: "asset-1",
      inputUri: "file://source.mp4",
      outputUri: "file://proxy.mp4",
      kind: "video",
      quality: "preview",
    }, { signal: controller.signal })).rejects.toMatchObject({
      domain: "AVIRAMediaCore",
      code: "cancelled",
      message: "Native media operation was cancelled before it started.",
    });

    expect(nativeModules.AVIRAMediaCore).toBeDefined();
    expect((nativeModules.AVIRAMediaCore as { prepareProxy: ReturnType<typeof vi.fn> }).prepareProxy).not.toHaveBeenCalled();
    expect((nativeModules.AVIRAMediaCore as { cancelProxy: ReturnType<typeof vi.fn> }).cancelProxy).not.toHaveBeenCalled();
  });

  it("uses a registered React Native module", async () => {
    const rnModule = {
      getCapabilities: () => ({
        decoding: true,
        proxyGeneration: true,
        compositing: false,
        audioMixing: false,
        productionExport: true,
      }),
      renderPreview: vi.fn(),
      prepareProxy: vi.fn().mockResolvedValue({ proxyUri: "file://rn-proxy.mp4" }),
      cancelProxy: vi.fn().mockResolvedValue(undefined),
      exportProject: vi.fn().mockResolvedValue({ outputUri: "file://rn-export.mp4", durationUs: 1_000_000 }),
      cancelExport: vi.fn().mockResolvedValue(undefined),
    };
    nativeModules.AVIRAMediaCore = rnModule;

    const engine = getMediaEngine();
    await expect(engine.prepareProxy({
      assetId: "asset-rn",
      inputUri: "file://source.mp4",
      outputUri: "file://proxy.mp4",
      kind: "video",
      quality: "preview",
    })).resolves.toEqual({ proxyUri: "file://rn-proxy.mp4" });

    expect(rnModule.prepareProxy).toHaveBeenCalledOnce();
  });

});
