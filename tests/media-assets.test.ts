import { describe, expect, it } from "vitest";
import { createExportedVideoAsset, createMediaLibraryDocument, createPendingAsset, mediaLibraryReducer } from "../features/media/assets";
import { proxyProfileForKind, unavailableNativeMediaEngine, validateProxyRequest } from "../features/media/native-engine";

describe("A.V.I.R.A. media asset library", () => {
  it("keeps imports local-first and transitions an asset to ready", () => {
    const pending = createPendingAsset({ kind: "video", name: "Launch reel", mimeType: "video/mp4" });
    const queued = mediaLibraryReducer(createMediaLibraryDocument(), { type: "IMPORT_QUEUED", asset: pending });
    const ready = mediaLibraryReducer(queued, { type: "IMPORT_COMPLETED", assetId: pending.id, uri: "file:///media/launch-reel.mp4", metadata: { durationMs: 12000, width: 1080, height: 1920 } });
    expect(ready.assets[0].status).toBe("ready");
    expect(ready.assets[0].uri).toContain("file:///");
    expect(ready.assets[0].durationMs).toBe(12000);
  });

  it("records proxy readiness and failed imports without losing the asset record", () => {
    const pending = createPendingAsset({ kind: "photo", name: "Portrait" });
    let document = mediaLibraryReducer(createMediaLibraryDocument(), { type: "IMPORT_QUEUED", asset: pending });
    document = mediaLibraryReducer(document, { type: "PROXY_READY", assetId: pending.id, proxyUri: "file:///proxies/portrait.avif" });
    expect(document.assets[0].proxyUri).toContain("proxies");
    document = mediaLibraryReducer(document, { type: "IMPORT_FAILED", assetId: pending.id });
    expect(document.assets[0].status).toBe("failed");
  });

  it("keeps the original asset ready when proxy preparation fails and clears the error on retry", () => {
    const pending = createPendingAsset({ kind: "video", name: "Recoverable source" });
    let document = mediaLibraryReducer(createMediaLibraryDocument(), { type: "IMPORT_QUEUED", asset: pending });
    document = mediaLibraryReducer(document, { type: "IMPORT_COMPLETED", assetId: pending.id, uri: "file:///media/source.mov" });
    document = mediaLibraryReducer(document, { type: "PROXY_FAILED", assetId: pending.id, error: "Native proxy adapter unavailable" });
    expect(document.assets[0].status).toBe("ready");
    expect(document.assets[0].proxyError).toContain("unavailable");
    document = mediaLibraryReducer(document, { type: "PROXY_READY", assetId: pending.id, proxyUri: "file:///proxies/source.mp4" });
    expect(document.assets[0].proxyError).toBeUndefined();
    expect(document.assets[0].proxyUri).toContain("source.mp4");
  });

  it("exposes a structured proxy request boundary and native-unavailable fallback", async () => {
    const pending = createPendingAsset({ kind: "video", name: "Proxy source", width: 1920, height: 1080 });
    const request = {
      assetId: pending.id,
      inputUri: "file:///media/source.mov",
      outputUri: `file:///avira/proxies/${pending.id}.mp4`,
      kind: pending.kind,
      width: pending.width,
      height: pending.height,
      quality: "preview" as const,
    };
    await expect(unavailableNativeMediaEngine.prepareProxy(request)).rejects.toThrow("Native proxy engine unavailable");
    expect(request.outputUri).toContain(`/proxies/${pending.id}.mp4`);
    expect(request.quality).toBe("preview");
    expect(proxyProfileForKind("video")).toEqual({ maxWidth: 1280, maxHeight: 720 });
    expect(proxyProfileForKind("photo")).toEqual({ maxWidth: 2048, maxHeight: 2048 });
    expect(proxyProfileForKind("audio")).toEqual({ audioBitrateKbps: 160 });
  });

  it("freezes valid proxy requests and rejects unsafe paths or dimensions", () => {
    const request = validateProxyRequest({ assetId: "asset-1", inputUri: "file:///source.mov", outputUri: "file:///proxy.mp4", kind: "video", maxWidth: 1280, maxHeight: 720, quality: "preview" });
    expect(Object.isFrozen(request)).toBe(true);
    expect(() => validateProxyRequest({ ...request, outputUri: request.inputUri })).toThrow("outputUri");
    expect(() => validateProxyRequest({ ...request, maxWidth: 0 })).toThrow("maxWidth");
  });

  it("registers a completed export as a reusable local video asset", () => {
    const exported = createExportedVideoAsset("file:///avira/exports/reel.mp4", 12_500_000, "Launch reel · Export");
    const document = mediaLibraryReducer(createMediaLibraryDocument(), { type: "ASSET_REGISTERED", asset: exported });
    expect(document.assets).toHaveLength(1);
    expect(document.assets[0]).toMatchObject({ kind: "video", name: "Launch reel · Export", uri: "file:///avira/exports/reel.mp4", durationMs: 12_500, status: "ready" });
  });
});
