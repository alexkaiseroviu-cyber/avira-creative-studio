import { describe, expect, it } from "vitest";
import { createBatchExportOutputUri, createExportOutputUri, createProxyOutputUri, isCacheMediaUri, isDurableMediaUri } from "../features/media/paths";

describe("native media proxy paths", () => {
  it("uses app-owned local destinations for every supported media kind", () => {
    expect(createProxyOutputUri("asset-123", "photo")).toBe("local://avira/proxies/asset-123.jpg");
    expect(createProxyOutputUri("asset-123", "video")).toBe("local://avira/proxies/asset-123.mp4");
    expect(createProxyOutputUri("asset-123", "audio")).toBe("local://avira/proxies/asset-123.m4a");
  });

  it("rejects identifiers that could escape the proxy directory", () => {
    expect(() => createProxyOutputUri("../outside", "video")).toThrow("Invalid proxy asset id");
    expect(() => createProxyOutputUri("", "photo")).toThrow("Invalid proxy asset id");
    expect(() => createProxyOutputUri("asset/child", "audio")).toThrow("Invalid proxy asset id");
  });

  it("builds durable export destinations under the same virtual root (Phase 0)", () => {
    expect(createExportOutputUri("project-1", "mp4")).toBe("local://avira/export/project-1.mp4");
    expect(createExportOutputUri("project-1", "mov")).toBe("local://avira/export/project-1.mov");
    expect(createBatchExportOutputUri("project-1", "draft", "mp4")).toBe("local://avira/batch/project-1-draft.mp4");
    expect(() => createExportOutputUri("../outside", "mp4")).toThrow("Invalid export project id");
  });

  it("classifies durable and purgeable-cache media URIs (Phase 0)", () => {
    expect(isDurableMediaUri("local://avira/export/project-1.mp4")).toBe(true);
    expect(isDurableMediaUri("file:///documents/avira/export/project-1.mp4")).toBe(true);
    expect(isDurableMediaUri("https://example.com/video.mp4")).toBe(false);
    expect(isCacheMediaUri("file:///var/mobile/Containers/Data/Caches/avira/x.mp4")).toBe(true);
    expect(isCacheMediaUri("file:///data/user/0/app/cache/x.mp4")).toBe(true);
    expect(isCacheMediaUri("file:///documents/avira/export/project-1.mp4")).toBe(false);
  });
});
