import type { TimelineDocument } from "./model";

export const SAMPLE_VIDEO_PROJECT: TimelineDocument = {
  id: "project-avira-demo",
  title: "A.V.I.R.A. Intro",
  durationUs: 12_000_000,
  playheadUs: 2_000_000,
  revision: 0,
  assets: [],
  markers: [],
  selection: { clipIds: ["clip-intro"], trackIds: ["track-video"] },
  tracks: [
    { id: "track-text", name: "Text & Titles", kind: "text", clips: [{ id: "clip-title", kind: "text", name: "A.V.I.R.A. title", startUs: 0, durationUs: 5_000_000, color: "#F59E0B", text: "CREATE BEYOND THE FRAME", positionX: 0.5, positionY: 0.76, opacity: 1, keyframes: [{ id: "kf-title-0", parameter: "opacity", timeUs: 0, value: 0 }, { id: "kf-title-1", parameter: "opacity", timeUs: 900_000, value: 1 }] }] },
    { id: "track-video", name: "Video 1", kind: "video", clips: [{ id: "clip-intro", kind: "video", name: "Intro footage", startUs: 0, durationUs: 7_200_000, color: "#2D6CDF", positionX: 0.5, positionY: 0.5, opacity: 1, keyframes: [{ id: "kf-video-0", parameter: "positionX", timeUs: 0, value: 0.48 }, { id: "kf-video-1", parameter: "positionX", timeUs: 7_200_000, value: 0.52 }] }, { id: "clip-broll", kind: "video", name: "Creative b-roll", startUs: 7_200_000, durationUs: 4_800_000, color: "#2D6CDF", positionX: 0.5, positionY: 0.5, opacity: 1, keyframes: [] }] },
    { id: "track-audio", name: "Audio", kind: "audio", clips: [{ id: "clip-audio", kind: "audio", name: "Atmosphere", startUs: 0, durationUs: 12_000_000, color: "#10B981", positionX: 0.5, positionY: 0.5, opacity: 1, keyframes: [] }] },
  ],
};
