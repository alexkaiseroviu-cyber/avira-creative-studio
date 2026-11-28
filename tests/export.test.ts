import { describe, expect, it } from "vitest";
import { createExportSettings, exportReducer, getExportLabel } from "../features/media/export";

describe("A.V.I.R.A. production export settings", () => {
  it("creates social and master presets with explicit delivery settings", () => {
    const social = createExportSettings("social1080");
    const master = createExportSettings("master4k");
    expect(getExportLabel(social)).toBe("1080×1920 · 30fps · MP4");
    expect(master).toMatchObject({ width: 2160, height: 3840, frameRate: 60, format: "mov", quality: "maximum" });
  });

  it("changes presets and allows audio to be disabled independently", () => {
    let settings = createExportSettings("draft");
    settings = exportReducer(settings, { type: "PRESET_SET", preset: "master4k" });
    settings = exportReducer(settings, { type: "AUDIO_TOGGLED" });
    expect(settings.preset).toBe("master4k");
    expect(settings.includeAudio).toBe(false);
  });
});
