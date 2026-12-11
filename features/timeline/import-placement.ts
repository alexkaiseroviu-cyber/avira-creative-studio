import type { TimelineDocument, TimelineClip } from "./model";

/** Place a newly imported clip after the latest clip of the same media kind. */
export function nextTimelineAppendUs(document: TimelineDocument, kind: Extract<TimelineClip["kind"], "video" | "audio">): number {
  return document.tracks
    .filter((track) => track.kind === kind)
    .reduce((trackEndUs, track) => Math.max(
      trackEndUs,
      ...track.clips.map((clip) => clip.startUs + clip.durationUs),
    ), 0);
}
