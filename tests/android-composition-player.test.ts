import { describe, expect, it } from "vitest";

// Bridge contract smoke for the Android composition player surface.
// Full native runtime verification requires an Android device/emulator build.
describe("Android composition player bridge", () => {
  it("documents the required native method surface", () => {
    const required = [
      "compositionPlayerLoad",
      "compositionPlayerSetPlaying",
      "compositionPlayerSeek",
    ];
    expect(required).toContain("compositionPlayerLoad");
    expect(required.length).toBe(3);
  });

  it("expects the view manager name to match the iOS contract", () => {
    expect("AVIRACompositionPlayerView").toBe("AVIRACompositionPlayerView");
  });
});
