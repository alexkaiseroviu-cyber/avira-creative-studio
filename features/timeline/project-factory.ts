import type { ProjectSettings, TimelineDocument, TimelineTrack } from "./model";

type NewVideoProjectInput = {
  title: string;
  canvas: ProjectSettings["canvas"];
  frameRate: ProjectSettings["frameRate"];
  durationSeconds: number;
};

const clampDuration = (seconds: number) => Math.max(1, Math.min(600, Math.round(seconds)));

export function createVideoProject(input: NewVideoProjectInput): TimelineDocument {
  const durationUs = clampDuration(input.durationSeconds) * 1_000_000;
  const tracks: TimelineTrack[] = [
    { id: "track-text", name: "Text & Titles", kind: "text", clips: [] },
    { id: "track-video", name: "Video 1", kind: "video", clips: [] },
    { id: "track-audio", name: "Audio", kind: "audio", clips: [] },
  ];
  return {
    id: `project-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
    title: input.title.trim() || "Untitled video",
    durationUs,
    playheadUs: 0,
    revision: 0,
    assets: [],
    markers: [],
    selection: { clipIds: [], trackIds: [] },
    settings: { canvas: input.canvas, frameRate: input.frameRate, timebase: { num: input.frameRate, den: 1 }, workingColorSpace: "rec709", audioSampleRate: 48000, audioChannels: 2 },
    // Schema v4: the main sequence wraps the track list; `tracks` remains the
    // in-memory mirror of the active sequence for existing callers.
    sequences: [{ id: "seq-main", name: "Main", tracks }],
    activeSequenceId: "seq-main",
    tracks,
  };
}
