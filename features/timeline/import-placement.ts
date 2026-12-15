import type { TimelineDocument, TimelineClip, TimelineTrack } from "./model";

/** Place a newly imported clip after the latest clip of the same media kind. */
export function nextTimelineAppendUs(document: TimelineDocument, kind: Extract<TimelineClip["kind"], "video" | "audio">): number {
  return document.tracks
    .filter((track) => track.kind === kind)
    .reduce((trackEndUs, track) => Math.max(
      trackEndUs,
      ...track.clips.map((clip) => clip.startUs + clip.durationUs),
    ), 0);
}

/** Add an imported media clip without ever mutating a locked track. */
export function appendTimelineClip(
  document: TimelineDocument,
  clip: TimelineClip & Required<Pick<TimelineClip, "assetId" | "sourceUri">>,
  trackKind: Extract<TimelineClip["kind"], "video" | "audio">,
): TimelineDocument {
  let inserted = false;
  const tracks = document.tracks.map((track) => {
    if (!inserted && track.kind === trackKind && !track.locked) {
      inserted = true;
      return { ...track, clips: [...track.clips, clip] };
    }
    return track;
  });

  if (!inserted) {
    const track: TimelineTrack = {
      id: `track-${trackKind}-${clip.id}`,
      name: trackKind === "video" ? "Video" : "Audio",
      kind: trackKind,
      clips: [clip],
    };
    tracks.push(track);
  }

  return {
    ...document,
    tracks,
    durationUs: Math.max(document.durationUs, clip.startUs + clip.durationUs),
    revision: document.revision + 1,
    selection: {
      clipIds: [clip.id],
      trackIds: tracks.filter((track) => track.clips.some((item) => item.id === clip.id)).map((track) => track.id),
    },
    assets: [...document.assets, {
      id: clip.assetId,
      kind: trackKind,
      uri: clip.sourceUri,
      originalUri: clip.sourceUri,
      durableUri: clip.sourceUri,
      name: clip.name,
      durationUs: clip.durationUs,
      status: "ready",
    }],
  };
}
