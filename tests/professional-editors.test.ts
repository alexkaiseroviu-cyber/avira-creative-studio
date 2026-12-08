import { beforeEach, describe, expect, it, vi } from "vitest";
import { createPhotoDocument, photoReducer } from "../features/photo/model";
import {
  buildPhotoRenderRequest,
  computePhotoCrop,
  mapPhotoAdjustments,
  normalizeRotationDeg,
  renderPhotoToFile,
  rotatedDimensions,
} from "../features/photo/render";
import { saveImageToPhotoLibrary } from "../features/media/photo-library";
import { createWallpaperDocument, getWallpaperExportSize, wallpaperReducer } from "../features/wallpaper/model";
import { buildWallpaperRenderRequest } from "../features/wallpaper/render";

const { requireNativeModule } = vi.hoisted(() => ({ requireNativeModule: vi.fn() }));

vi.mock("expo-modules-core", () => ({ requireNativeModule }));
vi.mock("react-native", () => ({ Platform: { OS: "ios" }, NativeModules: {} }));

describe("photo render pipeline", () => {
  it("maps document adjustments into native filter units", () => {
    const params = mapPhotoAdjustments({ exposure: 100, brightness: -50, contrast: 100, saturation: -100, warmth: 50 });
    expect(params.exposureEv).toBeCloseTo(1.5);
    expect(params.brightness).toBeCloseTo(-0.2);
    expect(params.contrast).toBeCloseTo(1.5);
    expect(params.saturation).toBe(0); // mono preset reaches true zero saturation
    expect(params.temperatureDeltaK).toBe(1000);
  });

  it("normalizes rotation and swaps frame dimensions on quarter turns", () => {
    expect(normalizeRotationDeg(450)).toBe(90);
    expect(normalizeRotationDeg(-90)).toBe(270);
    expect(rotatedDimensions(4000, 3000, 90)).toEqual({ width: 3000, height: 4000 });
    expect(rotatedDimensions(4000, 3000, 180)).toEqual({ width: 4000, height: 3000 });
  });

  it("computes a centered square crop at full resolution", () => {
    const geometry = computePhotoCrop(4000, 3000, { preset: "square", rotation: 0, zoom: 1 });
    expect(geometry.rect).toEqual({ x: 500, y: 0, width: 3000, height: 3000 });
    expect(geometry.outputWidth).toBe(3000);
  });

  it("applies zoom by shrinking the crop, and rotation by cropping the rotated frame", () => {
    const zoomed = computePhotoCrop(4000, 3000, { preset: "original", rotation: 0, zoom: 2 });
    expect(zoomed.rect.width).toBe(2000);
    expect(zoomed.rect.height).toBe(1500);
    const rotated = computePhotoCrop(4000, 3000, { preset: "landscape", rotation: 90, zoom: 1 });
    // Rotated frame is 3000x4000; a 16:9 crop inside it is 3000x1688.
    expect(rotated.rect.width).toBe(3000);
    expect(rotated.rect.height).toBe(1688);
  });

  it("builds a complete render request from a document and rejects a missing source", () => {
    let document = createPhotoDocument("Render me");
    document = photoReducer(document, { type: "SOURCE_SELECTED", uri: "file://input.jpg" });
    document = photoReducer(document, { type: "PRESET_APPLIED", preset: "mono" });
    const request = buildPhotoRenderRequest(document, { width: 6000, height: 4000 }, "local://avira/photos/x.jpg");
    expect(request.sourceUri).toBe("file://input.jpg");
    expect(request.params.saturation).toBe(0);
    expect(request.outputWidth).toBeGreaterThan(0);
    expect(() => buildPhotoRenderRequest(createPhotoDocument(), { width: 10, height: 10 }, "local://avira/photos/x.jpg")).toThrow(/imported source/);
  });

  it("rejects honestly when the native renderer is unavailable", async () => {
    requireNativeModule.mockImplementation(() => {
      throw new Error("module not found");
    });
    const document = photoReducer(createPhotoDocument(), { type: "SOURCE_SELECTED", uri: "file://in.jpg" });
    const request = buildPhotoRenderRequest(document, { width: 100, height: 100 }, "local://avira/photos/x.jpg");
    await expect(renderPhotoToFile(request)).rejects.toThrow(/unavailable in this build/);
  });

  it("returns the native render result when the module is present", async () => {
    requireNativeModule.mockReturnValue({
      renderPhoto: vi.fn().mockResolvedValue({ outputUri: "file://out.jpg", width: 3000, height: 3000 }),
    });
    const document = photoReducer(createPhotoDocument(), { type: "SOURCE_SELECTED", uri: "file://in.jpg" });
    const request = buildPhotoRenderRequest(document, { width: 3000, height: 3000 }, "local://avira/photos/x.jpg");
    await expect(renderPhotoToFile(request)).resolves.toEqual({ outputUri: "file://out.jpg", width: 3000, height: 3000 });
  });
});

describe("photo library saving", () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it("reports saved only when the native module confirms it", async () => {
    requireNativeModule.mockReturnValue({ saveToPhotoLibrary: vi.fn().mockResolvedValue({ saved: true }) });
    await expect(saveImageToPhotoLibrary("file://out.jpg")).resolves.toEqual({ status: "saved" });
  });

  it("reports unavailable when the module is missing instead of pretending", async () => {
    requireNativeModule.mockReturnValue({});
    const result = await saveImageToPhotoLibrary("file://out.jpg");
    expect(result.status).toBe("unavailable");
  });

  it("classifies permission failures as denied", async () => {
    requireNativeModule.mockReturnValue({
      saveToPhotoLibrary: vi.fn().mockRejectedValue(new Error("Photo library permission denied by user")),
    });
    const result = await saveImageToPhotoLibrary("file://out.jpg");
    expect(result.status).toBe("denied");
  });
});

describe("wallpaper render pipeline", () => {
  it("targets exact flagship panel pixels and applies parallax overscan to width only", () => {
    const base = createWallpaperDocument();
    expect(getWallpaperExportSize(base)).toEqual({ width: 1320, height: 2868, overscanned: false });
    const parallax = wallpaperReducer(base, { type: "PARALLAX_TOGGLED" });
    const size = getWallpaperExportSize(parallax);
    expect(size.width).toBe(Math.round(1320 * 1.1));
    expect(size.height).toBe(2868);
    expect(size.overscanned).toBe(true);
  });

  it("builds a render plan at panel size for a large source", () => {
    let document = createWallpaperDocument();
    document = wallpaperReducer(document, { type: "SOURCE_SELECTED", uri: "file://wall.jpg" });
    const plan = buildWallpaperRenderRequest(document, { width: 6000, height: 4000 });
    expect(plan.request.outputWidth).toBe(1320);
    expect(plan.request.outputHeight).toBe(2868);
    expect(plan.belowPanelResolution).toBe(false);
    expect(plan.request.outputUri).toContain("local://avira/wallpapers/");
  });

  it("never upscales a small source and reports that honestly", () => {
    let document = createWallpaperDocument();
    document = wallpaperReducer(document, { type: "SOURCE_SELECTED", uri: "file://small.jpg" });
    const plan = buildWallpaperRenderRequest(document, { width: 800, height: 1200 });
    expect(plan.belowPanelResolution).toBe(true);
    expect(plan.request.outputWidth).toBeLessThan(1320);
  });

  it("rejects export without a source image", () => {
    expect(() => buildWallpaperRenderRequest(createWallpaperDocument(), { width: 100, height: 100 })).toThrow(/imported source/);
  });
});
