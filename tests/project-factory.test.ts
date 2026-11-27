import { describe, expect, it } from "vitest";
import { createVideoProject } from "../features/timeline/project-factory";

describe("A.V.I.R.A. project factory", () => {
  it("creates a normalized video project with canvas and frame-rate settings", () => {
    const project = createVideoProject({ title: "  Launch film  ", canvas: { width: 1920, height: 1080 }, frameRate: 60, durationSeconds: 18 });
    expect(project.id).toMatch(/^project-/);
    expect(project.title).toBe("Launch film");
    expect(project.durationUs).toBe(18_000_000);
    expect(project.settings).toEqual({ canvas: { width: 1920, height: 1080 }, frameRate: 60 });
    expect(project.tracks.map((track) => track.kind)).toEqual(["text", "video", "audio"]);
    expect(project.assets).toEqual([]);
    expect(project.markers).toEqual([]);
    expect(project.selection).toEqual({ clipIds: [], trackIds: [] });
  });

  it("normalizes empty titles and bounds duration", () => {
    const project = createVideoProject({ title: " ", canvas: { width: 1080, height: 1920 }, frameRate: 24, durationSeconds: 999 });
    expect(project.title).toBe("Untitled video");
    expect(project.durationUs).toBe(600_000_000);
  });
});
