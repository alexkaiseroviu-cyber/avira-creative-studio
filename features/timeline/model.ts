export type ClipKind = "video" | "audio" | "text";
export type TimeUs = number;
export type Id = string;

export type Keyframe = {
  id: Id;
  parameter: "positionX" | "positionY" | "opacity";
  timeUs: TimeUs;
  value: number;
};

export type TimelineClip = {
  id: Id;
  kind: ClipKind;
  name: string;
  assetId?: Id;
  sourceUri?: string;
  sourceKind?: "photo" | "video" | "audio";
  sourceStartUs?: TimeUs;
  startUs: TimeUs;
  durationUs: TimeUs;
  color: string;
  text?: string;
  positionX: number;
  positionY: number;
  opacity: number;
  keyframes: Keyframe[];
};

export type TimelineTrack = {
  id: Id;
  name: string;
  kind: ClipKind;
  clips: TimelineClip[];
};

export type TimelineAsset = {
  id: Id;
  kind: "video" | "audio" | "image" | "font";
  uri: string;
  name: string;
  durationUs?: TimeUs;
  metadata?: Record<string, string | number | boolean>;
};

export type TimelineMarker = {
  id: Id;
  timeUs: TimeUs;
  label: string;
  color: string;
};

export type TimelineSelection = {
  clipIds: Id[];
  trackIds: Id[];
  range?: { startUs: TimeUs; endUs: TimeUs };
};

export type ProjectSettings = {
  canvas: { width: number; height: number };
  frameRate: 24 | 30 | 60;
};

export type TimelineDocument = {
  id: Id;
  title: string;
  durationUs: TimeUs;
  playheadUs: TimeUs;
  tracks: TimelineTrack[];
  assets: TimelineAsset[];
  markers: TimelineMarker[];
  selection: TimelineSelection;
  revision: number;
  settings?: ProjectSettings;
};

export type TimelineAction =
  | { type: "DOCUMENT_RESTORED"; document: TimelineDocument }
  | { type: "PLAYHEAD_SET"; timeUs: TimeUs }
  | { type: "CLIP_SELECTED"; clipId?: Id }
  | { type: "CLIP_ADDED"; trackId: Id; clip: TimelineClip }
  | { type: "CLIP_MOVED"; clipId: Id; deltaUs: TimeUs }
  | { type: "CLIP_REMOVED"; clipId: Id }
  | { type: "CLIP_SPLIT"; clipId: Id; atUs: TimeUs }
  | { type: "CLIP_TRIMMED"; clipId: Id; edge: "start" | "end"; deltaUs: TimeUs }
  | { type: "TEXT_UPDATED"; clipId: Id; text: string }
  | { type: "KEYFRAME_ADDED"; clipId: Id; keyframe: Keyframe }
  | { type: "KEYFRAME_MOVED"; clipId: Id; keyframeId: Id; timeUs: TimeUs }
  | { type: "UNDO" }
  | { type: "REDO" };

export type TimelineState = {
  document: TimelineDocument;
  undo: TimelineDocument[];
  redo: TimelineDocument[];
};

export const FRAME_US = Math.round(1_000_000 / 30);
export const clampTime = (value: number, durationUs: number) => Math.max(0, Math.min(durationUs, Math.round(value)));

export function getActiveClip(track: TimelineTrack | undefined, timeUs: TimeUs): TimelineClip | undefined {
  return track?.clips.find((clip) => timeUs >= clip.startUs && timeUs < clip.startUs + clip.durationUs);
}

export function getClipSourceTimeUs(clip: TimelineClip, timelineTimeUs: TimeUs): TimeUs {
  return Math.max(0, timelineTimeUs - clip.startUs + (clip.sourceStartUs ?? 0));
}

export function evaluateKeyframes(clip: TimelineClip, parameter: Keyframe["parameter"], localTimeUs: number): number {
  const frames = clip.keyframes.filter((frame) => frame.parameter === parameter).sort((a, b) => a.timeUs - b.timeUs);
  if (!frames.length) return clip[parameter];
  if (localTimeUs <= frames[0].timeUs) return frames[0].value;
  if (localTimeUs >= frames[frames.length - 1].timeUs) return frames[frames.length - 1].value;
  const rightIndex = frames.findIndex((frame) => frame.timeUs >= localTimeUs);
  const left = frames[rightIndex - 1];
  const right = frames[rightIndex];
  const t = (localTimeUs - left.timeUs) / (right.timeUs - left.timeUs);
  return left.value + (right.value - left.value) * t;
}

export function cloneDocument(document: TimelineDocument): TimelineDocument {
  return JSON.parse(JSON.stringify(document)) as TimelineDocument;
}

function withRevision(state: TimelineState, document: TimelineDocument): TimelineState {
  return { document: { ...document, revision: document.revision + 1 }, undo: [...state.undo, state.document], redo: [] };
}

function updateClip(document: TimelineDocument, clipId: Id, updater: (clip: TimelineClip) => TimelineClip): TimelineDocument {
  return { ...document, tracks: document.tracks.map((track) => ({ ...track, clips: track.clips.map((clip) => clip.id === clipId ? updater(clip) : clip) })) };
}

export function timelineReducer(state: TimelineState, action: TimelineAction): TimelineState {
  const document = state.document;
  switch (action.type) {
    case "DOCUMENT_RESTORED":
      return { document: action.document, undo: [], redo: [] };
    case "PLAYHEAD_SET":
      return { ...state, document: { ...document, playheadUs: clampTime(action.timeUs, document.durationUs) } };
    case "CLIP_SELECTED":
      return { ...state, document: { ...document, selection: { ...document.selection, clipIds: action.clipId ? [action.clipId] : [] } } };
    case "CLIP_ADDED": {
      const track = document.tracks.find((candidate) => candidate.id === action.trackId);
      if (!track || document.tracks.some((candidate) => candidate.clips.some((clip) => clip.id === action.clip.id))) return state;
      const clip = { ...action.clip, startUs: clampTime(action.clip.startUs, document.durationUs - action.clip.durationUs) };
      const next = { ...document, tracks: document.tracks.map((candidate) => candidate.id === action.trackId ? { ...candidate, clips: [...candidate.clips, clip] } : candidate), selection: { ...document.selection, clipIds: [clip.id], trackIds: [action.trackId] } };
      return withRevision(state, next);
    }
    case "CLIP_MOVED": {
      const exists = document.tracks.some((track) => track.clips.some((clip) => clip.id === action.clipId));
      if (!exists) return state;
      const next = updateClip(document, action.clipId, (clip) => ({ ...clip, startUs: clampTime(clip.startUs + action.deltaUs, document.durationUs - clip.durationUs) }));
      return withRevision(state, next);
    }
    case "CLIP_REMOVED": {
      const exists = document.tracks.some((track) => track.clips.some((clip) => clip.id === action.clipId));
      if (!exists) return state;
      const next = { ...document, tracks: document.tracks.map((track) => ({ ...track, clips: track.clips.filter((clip) => clip.id !== action.clipId) })), selection: { ...document.selection, clipIds: document.selection.clipIds.filter((clipId) => clipId !== action.clipId) } };
      return withRevision(state, next);
    }
    case "CLIP_TRIMMED": {
      const next = updateClip(document, action.clipId, (clip) => {
        if (action.edge === "start") {
          const delta = Math.max(-clip.startUs, Math.min(action.deltaUs, clip.durationUs - FRAME_US));
          return { ...clip, startUs: clip.startUs + delta, sourceStartUs: clip.sourceStartUs === undefined ? undefined : Math.max(0, clip.sourceStartUs + delta), durationUs: clip.durationUs - delta, keyframes: clip.keyframes.filter((frame) => frame.timeUs >= delta).map((frame) => ({ ...frame, timeUs: frame.timeUs - delta })) };
        }
        const delta = Math.max(FRAME_US - clip.durationUs, Math.min(action.deltaUs, document.durationUs - (clip.startUs + clip.durationUs)));
        return { ...clip, durationUs: clip.durationUs + delta, keyframes: clip.keyframes.filter((frame) => frame.timeUs <= clip.durationUs + delta) };
      });
      return withRevision(state, next);
    }
    case "CLIP_SPLIT": {
      let splitClip: TimelineClip | undefined;
      let splitTrack: TimelineTrack | undefined;
      for (const track of document.tracks) for (const clip of track.clips) if (clip.id === action.clipId) { splitClip = clip; splitTrack = track; }
      if (!splitClip || !splitTrack) return state;
      const local = action.atUs - splitClip.startUs;
      if (local <= FRAME_US || local >= splitClip.durationUs - FRAME_US) return state;
      const left: TimelineClip = { ...splitClip, id: `${splitClip.id}-a`, durationUs: local, keyframes: splitClip.keyframes.filter((frame) => frame.timeUs <= local) };
      const right: TimelineClip = { ...splitClip, id: `${splitClip.id}-b`, startUs: action.atUs, sourceStartUs: splitClip.sourceStartUs === undefined ? undefined : splitClip.sourceStartUs + local, durationUs: splitClip.durationUs - local, keyframes: splitClip.keyframes.filter((frame) => frame.timeUs >= local).map((frame) => ({ ...frame, id: `${frame.id}-b`, timeUs: frame.timeUs - local })) };
      const next = { ...document, tracks: document.tracks.map((track) => track.id === splitTrack?.id ? { ...track, clips: track.clips.flatMap((clip) => clip.id === action.clipId ? [left, right] : [clip]) } : track), selection: { ...document.selection, clipIds: [right.id], trackIds: [splitTrack.id] } };
      return withRevision(state, next);
    }
    case "TEXT_UPDATED":
      return withRevision(state, updateClip(document, action.clipId, (clip) => ({ ...clip, text: action.text })));
    case "KEYFRAME_ADDED":
      return withRevision(state, updateClip(document, action.clipId, (clip) => ({ ...clip, keyframes: [...clip.keyframes.filter((frame) => !(frame.parameter === action.keyframe.parameter && frame.timeUs === action.keyframe.timeUs)), action.keyframe].sort((a, b) => a.timeUs - b.timeUs) })));
    case "KEYFRAME_MOVED":
      return withRevision(state, updateClip(document, action.clipId, (clip) => ({ ...clip, keyframes: clip.keyframes.map((frame) => frame.id === action.keyframeId ? { ...frame, timeUs: Math.max(0, Math.min(action.timeUs, clip.durationUs)) } : frame) })));
    case "UNDO": {
      const previous = state.undo[state.undo.length - 1];
      return previous ? { document: previous, undo: state.undo.slice(0, -1), redo: [document, ...state.redo] } : state;
    }
    case "REDO": {
      const next = state.redo[0];
      return next ? { document: next, undo: [...state.undo, document], redo: state.redo.slice(1) } : state;
    }
  }
}
