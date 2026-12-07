export type ClipKind = "video" | "audio" | "text";
export type TimeUs = number;
export type Id = string;

/**
 * Phase 1: rational timebase. A frame rate expressed as num/den frames per
 * second so non-integer broadcast rates are exact: 24000/1001 (23.976),
 * 30000/1001 (29.97), 60000/1001 (59.94). Integer rates use den = 1.
 */
export type Rational = { num: number; den: number };

export const TIMEBASE_23_976: Rational = { num: 24000, den: 1001 };
export const TIMEBASE_29_97: Rational = { num: 30000, den: 1001 };
export const TIMEBASE_59_94: Rational = { num: 60000, den: 1001 };

function gcd(a: number, b: number): number {
  let x = Math.abs(Math.round(a));
  let y = Math.abs(Math.round(b));
  while (y !== 0) { const t = x % y; x = y; y = t; }
  return x || 1;
}

export function normalizeRational(value: Rational): Rational {
  const divisor = gcd(value.num, value.den);
  return { num: Math.round(value.num) / divisor, den: Math.round(value.den) / divisor };
}

/** Exact frame duration in microseconds (may be fractional, e.g. 30000/1001). */
export function frameDurationUs(timebase: Rational): number {
  return (timebase.den * 1_000_000) / timebase.num;
}

/**
 * Microseconds at the start of frame `index`: the FIRST whole microsecond
 * belonging to that frame (ceiling of the exact rational instant).
 * Truncation — and even round-to-nearest — can land below the true frame
 * boundary, i.e. inside the previous frame, which breaks the
 * frameIndexToUs/usToFrameIndex round-trip; the ceiling never does, because
 * a frame is always far longer than one microsecond. This is the exact twin
 * of the C++ `frame_time_us_rational` in native/avira-media-core and the two
 * implementations are conformance-tested against the same vectors.
 */
export function frameIndexToUs(frameIndex: number, timebase: Rational): TimeUs {
  if (frameIndex <= 0) return 0;
  return Math.floor((frameIndex * timebase.den * 1_000_000 + timebase.num - 1) / timebase.num);
}

/** Index of the frame containing `us` (floor). Exact integer arithmetic. */
export function usToFrameIndex(us: number, timebase: Rational): number {
  if (us <= 0) return 0;
  return Math.floor((us * timebase.num) / (timebase.den * 1_000_000));
}

/** Snap a microsecond time to the nearest frame boundary of the timebase. */
export function snapToFrameUs(us: number, timebase: Rational): TimeUs {
  if (us <= 0) return 0;
  const index = Math.round((us * timebase.num) / (timebase.den * 1_000_000));
  return frameIndexToUs(index, timebase);
}

export type KeyframeParameter = "positionX" | "positionY" | "opacity" | "scale" | "rotation" | "volume";

/**
 * Segment interpolation, stored on the keyframe that STARTS the segment:
 * - "linear" (default): straight interpolation to the next keyframe.
 * - "hold": keep this value until the next keyframe.
 * - "bezier": ease the segment with a cubic Bézier whose control points
 *   are in segment-normalized coordinates (x: 0..1 time, y: value
 *   fraction); see cubicBezierEasing.
 */
export type KeyframeInterpolation = "linear" | "hold" | "bezier";

export type Keyframe = {
  id: Id;
  parameter: KeyframeParameter;
  timeUs: TimeUs;
  value: number;
  interpolation?: KeyframeInterpolation;
  /** [x1, y1, x2, y2] for interpolation: "bezier". */
  controlPoints?: [number, number, number, number];
};

/** Per-clip colour grade, in the same -100..100 units as the photo editor. */
export type ClipColorGrade = {
  exposure: number;
  contrast: number;
  saturation: number;
  temperature: number;
};

export const IDENTITY_COLOR_GRADE: ClipColorGrade = { exposure: 0, contrast: 0, saturation: 0, temperature: 0 };

export type ClipTransition = {
  type: "crossDissolve";
  durationUs: TimeUs;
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
  /** Uniform scale multiplier (1 = native size). Keyframeable. */
  scale?: number;
  /** Rotation in degrees, clockwise. Keyframeable. */
  rotation?: number;
  /** Audio gain for audio clips (1 = unity). Keyframeable. */
  volume?: number;
  /** Non-destructive colour grade; absent means identity. */
  colorGrade?: ClipColorGrade;
  transitionIn?: ClipTransition;
  transitionOut?: ClipTransition;
  keyframes: Keyframe[];
};

export type TimelineTrack = {
  id: Id;
  name: string;
  kind: ClipKind;
  clips: TimelineClip[];
  /** Phase 1 track controls. Absent means false (pre-v4 documents). */
  muted?: boolean;
  solo?: boolean;
  locked?: boolean;
  hidden?: boolean;
};

export type TrackFlags = Pick<TimelineTrack, "muted" | "solo" | "locked" | "hidden">;

/**
 * Phase 1 unified asset record. `uri` remains the canonical reference for
 * existing callers; the optional fields carry the merged library/timeline
 * view: durable copy location, proxy, probe metadata, and presence status.
 */
export type TimelineAsset = {
  id: Id;
  kind: "video" | "audio" | "image" | "font";
  uri: string;
  name: string;
  durationUs?: TimeUs;
  metadata?: Record<string, string | number | boolean>;
  originalUri?: string;
  durableUri?: string;
  proxyUri?: string;
  waveformUri?: string;
  status?: "ready" | "missing" | "proxying" | "failed";
  sizeBytes?: number;
  hash?: string;
  probe?: import("@/features/media/probe").MediaProbe | null;
  lastSeenAt?: string;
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
  /** Phase 1: rational project timebase. Derived from frameRate when absent. */
  timebase?: Rational;
  workingColorSpace?: "rec709" | "rec2020-hlg" | "rec2020-pq" | "source";
  audioSampleRate?: number;
  audioChannels?: number;
};

/** The project's rational timebase: explicit timebase wins, then frameRate. */
export function getProjectTimebase(document: TimelineDocument): Rational {
  if (document.settings?.timebase) return normalizeRational(document.settings.timebase);
  if (document.settings?.frameRate) return { num: document.settings.frameRate, den: 1 };
  return { num: 30, den: 1 };
}

export type TimelineSequence = {
  id: Id;
  name: string;
  tracks: TimelineTrack[];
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
  /** Phase 1 (schema v4): sequences wrap the track list; sequences[0] mirrors `tracks`. */
  sequences?: TimelineSequence[];
  activeSequenceId?: Id;
  /** Set only for read-only recovery of future schema versions. */
  readOnly?: boolean;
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
  | { type: "CLIP_PROPERTIES_SET"; clipId: Id; scale?: number; rotation?: number; volume?: number }
  | { type: "CLIP_GRADE_SET"; clipId: Id; grade: Partial<ClipColorGrade> }
  | { type: "CLIP_TRANSITION_SET"; clipId: Id; edge: "in" | "out"; transition: ClipTransition | null }
  | { type: "KEYFRAME_MOVED"; clipId: Id; keyframeId: Id; timeUs: TimeUs }
  | { type: "TRACK_FLAGS_SET"; trackId: Id; flags: TrackFlags }
  | { type: "UNDO" }
  | { type: "REDO" };

export type TimelineState = {
  document: TimelineDocument;
  undo: TimelineDocument[];
  redo: TimelineDocument[];
  /** Internal: clip id of the current coalesced TEXT_UPDATED run, if any. */
  lastTextEditClipId?: Id;
};

/** @deprecated Legacy 30 fps constant. New code snaps to the project timebase. */
export const FRAME_US = Math.round(1_000_000 / 30);

/** Minimum document duration: one second, matching project creation semantics. */
export const MIN_DURATION_US = 1_000_000;

/**
 * Phase 1: document duration is derived from content — the latest clip end
 * across all tracks, floored at MIN_DURATION_US. Adding media beyond the
 * previous duration extends the project; removing the longest clip shrinks it.
 */
export function recomputeDurationUs(document: TimelineDocument): TimeUs {
  let end = 0;
  for (const track of document.tracks) for (const clip of track.clips) end = Math.max(end, clip.startUs + clip.durationUs);
  return Math.max(MIN_DURATION_US, end);
}

function withDerivedDuration(document: TimelineDocument): TimelineDocument {
  const durationUs = recomputeDurationUs(document);
  return { ...document, durationUs, playheadUs: Math.min(document.playheadUs, durationUs) };
}

export function isTrackVisible(track: TimelineTrack): boolean {
  return !track.hidden;
}

/** Audibility under mute/solo: a solo on any audio track mutes all non-solo audio tracks. */
export function isTrackAudible(track: TimelineTrack, allTracks: TimelineTrack[]): boolean {
  if (track.kind !== "audio") return true;
  if (track.muted) return false;
  const anySolo = allTracks.some((candidate) => candidate.kind === "audio" && candidate.solo);
  return !anySolo || Boolean(track.solo);
}

function findClipTrack(document: TimelineDocument, clipId: Id): TimelineTrack | undefined {
  return document.tracks.find((track) => track.clips.some((clip) => clip.id === clipId));
}
export const clampTime = (value: number, durationUs: number) => Math.max(0, Math.min(durationUs, Math.round(value)));

export function getActiveClip(track: TimelineTrack | undefined, timeUs: TimeUs, options?: { allTracks?: TimelineTrack[]; respectTrackControls?: boolean }): TimelineClip | undefined {
  if (!track) return undefined;
  if (options?.respectTrackControls) {
    if (track.hidden) return undefined;
    if (track.kind === "audio" && options.allTracks && !isTrackAudible(track, options.allTracks)) return undefined;
  }
  return track.clips.find((clip) => timeUs >= clip.startUs && timeUs < clip.startUs + clip.durationUs);
}

export function getClipSourceTimeUs(clip: TimelineClip, timelineTimeUs: TimeUs): TimeUs {
  return Math.max(0, timelineTimeUs - clip.startUs + (clip.sourceStartUs ?? 0));
}

const KEYFRAME_BASE_DEFAULTS: Record<KeyframeParameter, number> = {
  positionX: 0.5,
  positionY: 0.5,
  opacity: 1,
  scale: 1,
  rotation: 0,
  volume: 1,
};

export function getKeyframeBaseValue(clip: TimelineClip, parameter: KeyframeParameter): number {
  return clip[parameter] ?? KEYFRAME_BASE_DEFAULTS[parameter];
}

/**
 * Cubic Bézier easing over a segment: given normalized time x and the
 * control points (x1, y1, x2, y2) — endpoints are fixed at (0,0) and
 * (1,1) — solve the curve parameter for x (Newton iterations with a
 * bisection fallback) and return the eased fraction y. The C++ core
 * implements the same math; conformance vectors run both.
 */
export function cubicBezierEasing(x: number, controlPoints: [number, number, number, number]): number {
  const [x1, y1, x2, y2] = controlPoints;
  const clampedX = Math.max(0, Math.min(1, x));
  if (clampedX === 0 || clampedX === 1) return clampedX;
  const sampleX = (t: number) => 3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t;
  const sampleY = (t: number) => 3 * (1 - t) * (1 - t) * t * y1 + 3 * (1 - t) * t * t * y2 + t * t * t;
  const sampleDerivativeX = (t: number) => 3 * (1 - t) * (1 - t) * x1 + 6 * (1 - t) * t * (x2 - x1) + 3 * t * t * (1 - x2);
  let t = clampedX;
  for (let i = 0; i < 8; i += 1) {
    const error = sampleX(t) - clampedX;
    if (Math.abs(error) < 1e-6) return sampleY(t);
    const derivative = sampleDerivativeX(t);
    if (Math.abs(derivative) < 1e-6) break;
    t -= error / derivative;
    if (t < 0 || t > 1) break;
  }
  // Bisection fallback for curves Newton could not solve.
  let low = 0;
  let high = 1;
  t = clampedX;
  for (let i = 0; i < 24; i += 1) {
    const value = sampleX(t);
    if (Math.abs(value - clampedX) < 1e-6) break;
    if (value < clampedX) low = t;
    else high = t;
    t = (low + high) / 2;
  }
  return sampleY(t);
}

export function evaluateKeyframes(clip: TimelineClip, parameter: KeyframeParameter, localTimeUs: number): number {
  const frames = clip.keyframes.filter((frame) => frame.parameter === parameter).sort((a, b) => a.timeUs - b.timeUs);
  if (!frames.length) return getKeyframeBaseValue(clip, parameter);
  if (localTimeUs <= frames[0].timeUs) return frames[0].value;
  if (localTimeUs >= frames[frames.length - 1].timeUs) return frames[frames.length - 1].value;
  const rightIndex = frames.findIndex((frame) => frame.timeUs >= localTimeUs);
  const left = frames[rightIndex - 1];
  const right = frames[rightIndex];
  const t = (localTimeUs - left.timeUs) / (right.timeUs - left.timeUs);
  if (left.interpolation === "hold") return left.value;
  const eased = left.interpolation === "bezier" && left.controlPoints ? cubicBezierEasing(t, left.controlPoints) : t;
  return left.value + (right.value - left.value) * eased;
}

export function cloneDocument(document: TimelineDocument): TimelineDocument {
  return JSON.parse(JSON.stringify(document)) as TimelineDocument;
}

function withRevision(state: TimelineState, document: TimelineDocument, options?: { coalesceUndo?: boolean; lastTextEditClipId?: Id }): TimelineState {
  return {
    document: { ...document, revision: document.revision + 1 },
    undo: options?.coalesceUndo ? state.undo : [...state.undo, state.document],
    redo: [],
    lastTextEditClipId: options?.lastTextEditClipId,
  };
}

function updateClip(document: TimelineDocument, clipId: Id, updater: (clip: TimelineClip) => TimelineClip): TimelineDocument {
  return { ...document, tracks: document.tracks.map((track) => ({ ...track, clips: track.clips.map((clip) => clip.id === clipId ? updater(clip) : clip) })) };
}

export function timelineReducer(state: TimelineState, action: TimelineAction): TimelineState {
  const document = state.document;
  switch (action.type) {
    case "DOCUMENT_RESTORED":
      return { document: action.document, undo: [], redo: [], lastTextEditClipId: undefined };
    case "PLAYHEAD_SET":
      return { ...state, document: { ...document, playheadUs: clampTime(action.timeUs, document.durationUs) } };
    case "CLIP_SELECTED":
      return { ...state, document: { ...document, selection: { ...document.selection, clipIds: action.clipId ? [action.clipId] : [] } } };
    case "CLIP_ADDED": {
      const track = document.tracks.find((candidate) => candidate.id === action.trackId);
      if (!track || track.locked || document.tracks.some((candidate) => candidate.clips.some((clip) => clip.id === action.clip.id))) return state;
      // Phase 1: snap to the project timebase; the start is no longer clamped
      // to the old duration — adding media may extend the project, and the
      // duration is recomputed from clip extents below.
      const clip = { ...action.clip, startUs: snapToFrameUs(Math.max(0, action.clip.startUs), getProjectTimebase(document)) };
      const next = { ...document, tracks: document.tracks.map((candidate) => candidate.id === action.trackId ? { ...candidate, clips: [...candidate.clips, clip] } : candidate), selection: { ...document.selection, clipIds: [clip.id], trackIds: [action.trackId] } };
      return withRevision(state, withDerivedDuration(next));
    }
    case "CLIP_MOVED": {
      const track = findClipTrack(document, action.clipId);
      if (!track || track.locked) return state;
      const timebase = getProjectTimebase(document);
      const next = updateClip(document, action.clipId, (clip) => ({ ...clip, startUs: snapToFrameUs(Math.max(0, clip.startUs + action.deltaUs), timebase) }));
      return withRevision(state, withDerivedDuration(next));
    }
    case "CLIP_REMOVED": {
      const track = findClipTrack(document, action.clipId);
      if (!track || track.locked) return state;
      const next = { ...document, tracks: document.tracks.map((candidate) => ({ ...candidate, clips: candidate.clips.filter((clip) => clip.id !== action.clipId) })), selection: { ...document.selection, clipIds: document.selection.clipIds.filter((clipId) => clipId !== action.clipId) } };
      return withRevision(state, withDerivedDuration(next));
    }
    case "CLIP_TRIMMED": {
      const track = findClipTrack(document, action.clipId);
      if (!track || track.locked) return state;
      const timebase = getProjectTimebase(document);
      const minClipUs = Math.max(1, Math.round(frameDurationUs(timebase)));
      const next = updateClip(document, action.clipId, (clip) => {
        if (action.edge === "start") {
          const targetStart = snapToFrameUs(clip.startUs + action.deltaUs, timebase);
          const delta = Math.max(-clip.startUs, Math.min(targetStart - clip.startUs, clip.durationUs - minClipUs));
          return { ...clip, startUs: clip.startUs + delta, sourceStartUs: clip.sourceStartUs === undefined ? undefined : Math.max(0, clip.sourceStartUs + delta), durationUs: clip.durationUs - delta, keyframes: clip.keyframes.filter((frame) => frame.timeUs >= delta).map((frame) => ({ ...frame, timeUs: frame.timeUs - delta })) };
        }
        const targetDuration = snapToFrameUs(clip.durationUs + action.deltaUs, timebase);
        const delta = Math.max(minClipUs - clip.durationUs, targetDuration - clip.durationUs);
        return { ...clip, durationUs: clip.durationUs + delta, keyframes: clip.keyframes.filter((frame) => frame.timeUs <= clip.durationUs + delta) };
      });
      return withRevision(state, withDerivedDuration(next));
    }
    case "CLIP_SPLIT": {
      let splitClip: TimelineClip | undefined;
      let splitTrack: TimelineTrack | undefined;
      for (const track of document.tracks) for (const clip of track.clips) if (clip.id === action.clipId) { splitClip = clip; splitTrack = track; }
      if (!splitClip || !splitTrack || splitTrack.locked) return state;
      const timebase = getProjectTimebase(document);
      const minClipUs = Math.max(1, Math.round(frameDurationUs(timebase)));
      const snappedAtUs = snapToFrameUs(action.atUs, timebase);
      const local = snappedAtUs - splitClip.startUs;
      if (local < minClipUs || local > splitClip.durationUs - minClipUs) return state;
      const left: TimelineClip = { ...splitClip, id: `${splitClip.id}-a`, durationUs: local, keyframes: splitClip.keyframes.filter((frame) => frame.timeUs <= local) };
      const right: TimelineClip = { ...splitClip, id: `${splitClip.id}-b`, startUs: snappedAtUs, sourceStartUs: splitClip.sourceStartUs === undefined ? undefined : splitClip.sourceStartUs + local, durationUs: splitClip.durationUs - local, keyframes: splitClip.keyframes.filter((frame) => frame.timeUs >= local).map((frame) => ({ ...frame, id: `${frame.id}-b`, timeUs: frame.timeUs - local })) };
      const next = { ...document, tracks: document.tracks.map((track) => track.id === splitTrack?.id ? { ...track, clips: track.clips.flatMap((clip) => clip.id === action.clipId ? [left, right] : [clip]) } : track), selection: { ...document.selection, clipIds: [right.id], trackIds: [splitTrack.id] } };
      return withRevision(state, withDerivedDuration(next));
    }
    case "TEXT_UPDATED": {
      const track = findClipTrack(document, action.clipId);
      if (!track || track.locked) return state;
      // Phase 1: consecutive text edits to the same clip coalesce into one
      // undo entry — typing a title is one undo step, not one per keystroke.
      const coalesce = state.lastTextEditClipId === action.clipId && state.undo.length > 0;
      return withRevision(state, updateClip(document, action.clipId, (clip) => ({ ...clip, text: action.text })), { coalesceUndo: coalesce, lastTextEditClipId: action.clipId });
    }
    case "KEYFRAME_ADDED": {
      const track = findClipTrack(document, action.clipId);
      if (!track || track.locked) return state;
      return withRevision(state, updateClip(document, action.clipId, (clip) => ({ ...clip, keyframes: [...clip.keyframes.filter((frame) => !(frame.parameter === action.keyframe.parameter && frame.timeUs === action.keyframe.timeUs)), action.keyframe].sort((a, b) => a.timeUs - b.timeUs) })));
    }
    case "KEYFRAME_MOVED": {
      const track = findClipTrack(document, action.clipId);
      if (!track || track.locked) return state;
      return withRevision(state, updateClip(document, action.clipId, (clip) => ({ ...clip, keyframes: clip.keyframes.map((frame) => frame.id === action.keyframeId ? { ...frame, timeUs: Math.max(0, Math.min(action.timeUs, clip.durationUs)) } : frame) })));
    }
    case "CLIP_PROPERTIES_SET": {
      const track = findClipTrack(document, action.clipId);
      if (!track || track.locked) return state;
      return withRevision(state, updateClip(document, action.clipId, (clip) => ({
        ...clip,
        scale: action.scale !== undefined ? Math.max(0.05, Math.min(8, action.scale)) : clip.scale,
        rotation: action.rotation !== undefined ? ((action.rotation % 360) + 360) % 360 : clip.rotation,
        volume: action.volume !== undefined ? Math.max(0, Math.min(2, action.volume)) : clip.volume,
      })));
    }
    case "CLIP_GRADE_SET": {
      const track = findClipTrack(document, action.clipId);
      if (!track || track.locked) return state;
      const clampGrade = (value: number) => Math.max(-100, Math.min(100, Math.round(value)));
      return withRevision(state, updateClip(document, action.clipId, (clip) => {
        const grade = { ...(clip.colorGrade ?? IDENTITY_COLOR_GRADE) };
        if (action.grade.exposure !== undefined) grade.exposure = clampGrade(action.grade.exposure);
        if (action.grade.contrast !== undefined) grade.contrast = clampGrade(action.grade.contrast);
        if (action.grade.saturation !== undefined) grade.saturation = clampGrade(action.grade.saturation);
        if (action.grade.temperature !== undefined) grade.temperature = clampGrade(action.grade.temperature);
        return { ...clip, colorGrade: grade };
      }));
    }
    case "CLIP_TRANSITION_SET": {
      const track = findClipTrack(document, action.clipId);
      if (!track || track.locked) return state;
      return withRevision(state, updateClip(document, action.clipId, (clip) => {
        if (!action.transition) {
          return action.edge === "in" ? { ...clip, transitionIn: undefined } : { ...clip, transitionOut: undefined };
        }
        // A transition can never be longer than the clip it belongs to.
        const transition = { ...action.transition, durationUs: Math.max(0, Math.min(action.transition.durationUs, clip.durationUs)) };
        return action.edge === "in" ? { ...clip, transitionIn: transition } : { ...clip, transitionOut: transition };
      }));
    }
    case "TRACK_FLAGS_SET": {
      const track = document.tracks.find((candidate) => candidate.id === action.trackId);
      if (!track) return state;
      const next = { ...document, tracks: document.tracks.map((candidate) => candidate.id === action.trackId ? { ...candidate, muted: action.flags.muted ?? candidate.muted, solo: action.flags.solo ?? candidate.solo, locked: action.flags.locked ?? candidate.locked, hidden: action.flags.hidden ?? candidate.hidden } : candidate) };
      return withRevision(state, next);
    }
    case "UNDO": {
      const previous = state.undo[state.undo.length - 1];
      return previous ? { document: previous, undo: state.undo.slice(0, -1), redo: [document, ...state.redo], lastTextEditClipId: undefined } : state;
    }
    case "REDO": {
      const next = state.redo[0];
      return next ? { document: next, undo: [...state.undo, document], redo: state.redo.slice(1), lastTextEditClipId: undefined } : state;
    }
  }
}
