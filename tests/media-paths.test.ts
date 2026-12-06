import { describe, expect, it } from "vitest";
import { createProxyOutputUri } from "../features/media/paths";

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
});
