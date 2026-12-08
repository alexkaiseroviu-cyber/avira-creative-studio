import { describe, expect, it } from "vitest";
import { resolveAviraSector } from "../constants/brand";

describe("AVIRA adaptive identity route mapping", () => {
  it("selects the wallpaper identity for the wallpaper editor", () => {
    expect(resolveAviraSector("/editor/wallpaper")).toBe("wallpaper");
  });

  it("selects the photo identity for the photo editor", () => {
    expect(resolveAviraSector("/editor/photo")).toBe("photo");
  });

  it("selects the video identity for the video editor", () => {
    expect(resolveAviraSector("/editor/video")).toBe("video");
  });

  it("returns the studio identity outside an editor route", () => {
    expect(resolveAviraSector("/(tabs)/index")).toBe("studio");
    expect(resolveAviraSector("/editor/video?projectId=demo")).toBe("video");
  });
});
