import type { TimelineClip, TimelineDocument } from "../timeline/model";

export type RoutedImportKind = "photo" | "video" | "audio";

export type RoutedImportInput = {
  uri: string;
  kind: RoutedImportKind;
  name: string;
  /** Clip id for the appended clip; generated when omitted. */
  clipId?: string;
  /** Asset id recorded on the document and the appended clip; generated when omitted. */
  assetId?: string;
  /** Source duration when known (e.g. from the picker); defaults to 5 seconds. */
  durationUs?: number;
};

const DEFAULT_IMPORT_DURATION_US = 5_000_000;

/**
 * Append routed/imported media to a timeline document.
 *
 * Phase 0 fix: the editor previously rewrote clip index 0 of the target track
 * with the imported source, silently destroying the existing first clip. This
 * helper always appends a new clip after the last clip on the correct-kind
 * track (video track for photo/video, audio track for audio), registers the
 * asset on the document, selects the new clip, and extends the document
 * duration when the appended clip would otherwise overflow it. Existing clips
 * and their source references are never modified.
 */
export function appendImportedClip(document: TimelineDocument, input: RoutedImportInput): TimelineDocument {
  const trackKind = input.kind === "audio" ? "audio" : "video";
  const track = document.tracks.find((candidate) => candidate.kind === trackKind);
  if (!track) return document;

  const assetId = input.assetId ?? `asset-routed-${input.uri.length}-${track.clips.length}`;
  const clipId = input.clipId ?? `clip-imported-${assetId}`;
  if (track.clips.some((clip) => clip.id === clipId)) return document;

  const startUs = track.clips.reduce((end, clip) => Math.max(end, clip.startUs + clip.durationUs), 0);
  const durationUs = Math.max(1, Math.round(input.durationUs ?? DEFAULT_IMPORT_DURATION_US));
  const clip: TimelineClip = {
    id: clipId,
    kind: trackKind,
    name: input.name,
    assetId,
    sourceUri: input.uri,
    sourceKind: input.kind,
    sourceStartUs: 0,
    startUs,
    durationUs,
    color: trackKind === "audio" ? "#10B981" : "#2D6CDF",
    positionX: 0.5,
    positionY: 0.5,
    opacity: 1,
    keyframes: [],
  };

  return {
    ...document,
    durationUs: Math.max(document.durationUs, startUs + durationUs),
    assets: document.assets.some((asset) => asset.id === assetId)
      ? document.assets
      : [...document.assets, { id: assetId, kind: input.kind === "photo" ? "image" as const : input.kind, uri: input.uri, name: input.name }],
    selection: { clipIds: [clipId], trackIds: [track.id] },
    tracks: document.tracks.map((candidate) => candidate.id === track.id ? { ...candidate, clips: [...candidate.clips, clip] } : candidate),
  };
}
