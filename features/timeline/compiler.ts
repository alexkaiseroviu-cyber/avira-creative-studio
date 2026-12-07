import {
  evaluateKeyframes,
  getProjectTimebase,
  IDENTITY_COLOR_GRADE,
  isTrackAudible,
  isTrackVisible,
  type ClipColorGrade,
  type ClipTransition,
  type Keyframe,
  type Rational,
  type TimelineClip,
  type TimelineDocument,
  type TimeUs,
} from "./model";

/**
 * Phase 1 RenderGraph compiler.
 *
 * `compileTimeline` is a pure, deterministic compilation of the durable
 * TimelineDocument into a platform-neutral render graph. It is the single
 * evaluator: preview, the composition-spec builder, and (in a later phase)
 * the generalised export gate all consume the graph instead of re-walking
 * the document with their own rules.
 */

export type GraphClip = {
  clipId: string;
  trackId: string;
  kind: TimelineClip["kind"];
  name: string;
  assetId?: string;
  sourceUri?: string;
  sourceKind?: TimelineClip["sourceKind"];
  /** Timeline placement. */
  startUs: TimeUs;
  durationUs: TimeUs;
  /** Resolved source range. */
  sourceInUs: TimeUs;
  sourceOutUs: TimeUs;
  /** Static transform (keyframe evaluation happens in resolveGraphAt). */
  positionX: number;
  positionY: number;
  opacity: number;
  scale: number;
  rotation: number;
  /** Base audio gain (1 = unity). Mute/solo is applied at resolve time. */
  gain: number;
  colorGrade: ClipColorGrade;
  transitionIn?: ClipTransition;
  transitionOut?: ClipTransition;
  text?: string;
  keyframes: Keyframe[];
};

export type GraphTrack = {
  trackId: string;
  kind: TimelineClip["kind"];
  name: string;
  muted: boolean;
  solo: boolean;
  locked: boolean;
  hidden: boolean;
  clips: GraphClip[];
};

export type RenderGraph = {
  version: 1;
  projectId: string;
  title: string;
  timebase: Rational;
  durationUs: TimeUs;
  canvas: { width: number; height: number };
  tracks: GraphTrack[];
  /** Capabilities a renderer must support to render this graph faithfully. */
  requiredFeatures: string[];
};

export type ResolvedClip = {
  clip: GraphClip;
  /** Keyframe-evaluated values at the requested time. */
  opacity: number;
  positionX: number;
  positionY: number;
  scale: number;
  rotation: number;
  /** Effective audio gain after mute/solo (audio clips only). */
  gain: number;
  sourceTimeUs: TimeUs;
};

export type GraphResolution = {
  /** Active video clips, topmost first (document track order is top-to-bottom). */
  videoStack: ResolvedClip[];
  /** Active text clips, topmost first. */
  textStack: ResolvedClip[];
  /** Active, audible audio clips with effective gains. */
  audio: ResolvedClip[];
};

function requiredFeatures(document: TimelineDocument): string[] {
  const features = new Set<string>();
  const allClips = document.tracks.flatMap((track) => track.clips);
  if (allClips.length > 1) features.add("multipleClips");
  if (allClips.length === 1) features.add("singleClip");
  const videoClips = allClips.filter((clip) => clip.kind === "video");
  // "layers" means simultaneous video: clips on more than one video
  // track, or overlapping in time. Sequential clips on a single track
  // are just "multipleClips" — renderers that can only composite one
  // video stream (Android Transformer) handle those fine, and the
  // export gate must not block them as if they were layers.
  const populatedVideoTracks = document.tracks.filter((track) => track.kind === "video" && track.clips.some((clip) => clip.kind === "video"));
  const overlaps = videoClips.some((a, index) => videoClips.slice(index + 1).some((b) => a.startUs < b.startUs + b.durationUs && b.startUs < a.startUs + a.durationUs));
  if (populatedVideoTracks.length > 1 || overlaps) features.add("layers");
  if (allClips.some((clip) => clip.kind === "text")) features.add("text");
  if (allClips.some((clip) => clip.kind === "audio")) features.add("audio");
  if (allClips.some((clip) => clip.keyframes.length > 0)) features.add("keyframes");
  if (allClips.some((clip) => clip.keyframes.some((frame) => frame.parameter === "opacity"))) features.add("opacityKeyframes");
  if (allClips.some((clip) => clip.keyframes.some((frame) => frame.parameter === "volume"))) features.add("audioAutomation");
  if (allClips.some((clip) => clip.keyframes.some((frame) => ["positionX", "positionY", "scale", "rotation"].includes(frame.parameter)))) features.add("transformKeyframes");
  if (allClips.some((clip) => clip.keyframes.some((frame) => frame.interpolation === "bezier"))) features.add("bezierEasing");
  if (allClips.some((clip) => clip.transitionIn || clip.transitionOut)) features.add("transitions");
  if (allClips.some((clip) => clip.colorGrade && (clip.colorGrade.exposure !== 0 || clip.colorGrade.contrast !== 0 || clip.colorGrade.saturation !== 0 || clip.colorGrade.temperature !== 0))) features.add("colorGrade");
  // Overlap between video clips on different tracks requires compositing.
  const videoTracks = document.tracks.filter((track) => track.kind === "video" && track.clips.length > 0);
  if (videoTracks.length > 1) features.add("compositing");
  return [...features].sort();
}

export function compileTimeline(document: TimelineDocument): RenderGraph {
  const tracks: GraphTrack[] = document.tracks.map((track) => ({
    trackId: track.id,
    kind: track.kind,
    name: track.name,
    muted: Boolean(track.muted),
    solo: Boolean(track.solo),
    locked: Boolean(track.locked),
    hidden: Boolean(track.hidden),
    clips: track.clips.map((clip) => ({
      clipId: clip.id,
      trackId: track.id,
      kind: clip.kind,
      name: clip.name,
      assetId: clip.assetId,
      sourceUri: clip.sourceUri,
      sourceKind: clip.sourceKind,
      startUs: clip.startUs,
      durationUs: clip.durationUs,
      sourceInUs: clip.sourceStartUs ?? 0,
      sourceOutUs: (clip.sourceStartUs ?? 0) + clip.durationUs,
      positionX: clip.positionX,
      positionY: clip.positionY,
      opacity: clip.opacity,
      scale: clip.scale ?? 1,
      rotation: clip.rotation ?? 0,
      gain: clip.volume ?? 1,
      colorGrade: clip.colorGrade ?? IDENTITY_COLOR_GRADE,
      transitionIn: clip.transitionIn,
      transitionOut: clip.transitionOut,
      text: clip.text,
      keyframes: [...clip.keyframes].sort((a, b) => a.timeUs - b.timeUs),
    })),
  }));
  return {
    version: 1,
    projectId: document.id,
    title: document.title,
    timebase: getProjectTimebase(document),
    durationUs: document.durationUs,
    canvas: document.settings?.canvas ?? { width: 1080, height: 1920 },
    tracks,
    requiredFeatures: requiredFeatures(document),
  };
}

function timelineClipFromGraph(clip: GraphClip): TimelineClip {
  return {
    id: clip.clipId,
    kind: clip.kind,
    name: clip.name,
    startUs: clip.startUs,
    durationUs: clip.durationUs,
    color: "",
    positionX: clip.positionX,
    positionY: clip.positionY,
    opacity: clip.opacity,
    scale: clip.scale,
    rotation: clip.rotation,
    volume: clip.gain,
    keyframes: clip.keyframes,
  } satisfies TimelineClip;
}

/**
 * Sample a keyframed parameter into (timeline time, value) points for
 * native renderers, which apply them as linear ramps. Keyframe times are
 * sampled exactly; Bézier segments get a midpoint sample and hold
 * segments get a step point, so the polyline stays close to the exact
 * TS evaluation without pretending native ramps are curves.
 */
export function buildKeyframeRamp(clip: GraphClip, parameter: "opacity" | "volume"): { timeUs: TimeUs; value: number }[] {
  const frames = clip.keyframes.filter((frame) => frame.parameter === parameter).sort((a, b) => a.timeUs - b.timeUs);
  if (!frames.length) return [];
  const timelineClip = timelineClipFromGraph(clip);
  const localTimes = new Set<number>([0, clip.durationUs]);
  frames.forEach((frame, index) => {
    localTimes.add(frame.timeUs);
    const next = frames[index + 1];
    if (next) {
      if (frame.interpolation === "hold" && next.timeUs > frame.timeUs + 1) localTimes.add(next.timeUs - 1);
      if (frame.interpolation === "bezier") localTimes.add(Math.round((frame.timeUs + next.timeUs) / 2));
    }
  });
  return [...localTimes]
    .filter((time) => time >= 0 && time <= clip.durationUs)
    .sort((a, b) => a - b)
    .map((localTimeUs) => ({ timeUs: clip.startUs + localTimeUs, value: evaluateKeyframes(timelineClip, parameter, localTimeUs) }));
}

function resolveClip(clip: GraphClip, timeUs: TimeUs, gain: number): ResolvedClip {
  const localTimeUs = timeUs - clip.startUs;
  const timelineClip = timelineClipFromGraph(clip);
  // Cross-dissolve in: the clip fades in over its transition window on
  // top of whatever precedes/underlies it. Native renderers implement
  // the same ramp, so preview and export agree.
  const dissolveIn = clip.transitionIn?.type === "crossDissolve" && clip.transitionIn.durationUs > 0 && localTimeUs < clip.transitionIn.durationUs
    ? localTimeUs / clip.transitionIn.durationUs
    : 1;
  return {
    clip,
    opacity: evaluateKeyframes(timelineClip, "opacity", localTimeUs) * dissolveIn,
    positionX: evaluateKeyframes(timelineClip, "positionX", localTimeUs),
    positionY: evaluateKeyframes(timelineClip, "positionY", localTimeUs),
    scale: evaluateKeyframes(timelineClip, "scale", localTimeUs),
    rotation: evaluateKeyframes(timelineClip, "rotation", localTimeUs),
    // Audio gain is the keyframe-evaluated volume; non-audio callers pass
    // their own gain through unchanged.
    gain: clip.kind === "audio" ? evaluateKeyframes(timelineClip, "volume", localTimeUs) : gain,
    sourceTimeUs: clip.sourceInUs + localTimeUs,
  };
}

function isActive(clip: GraphClip, timeUs: TimeUs): boolean {
  return timeUs >= clip.startUs && timeUs < clip.startUs + clip.durationUs;
}

/**
 * Resolve the graph at a timeline time: the active video stack (topmost
 * first, hidden tracks excluded), active text, and audible audio with
 * effective gains (muted excluded; solo isolates). This is the resolution
 * composition preview consumes.
 */
export function resolveGraphAt(graph: RenderGraph, timeUs: TimeUs): GraphResolution {
  const videoStack: ResolvedClip[] = [];
  const textStack: ResolvedClip[] = [];
  const audio: ResolvedClip[] = [];
  const modelTracks = graph.tracks.map((track) => ({ id: track.trackId, name: track.name, kind: track.kind, clips: [], muted: track.muted, solo: track.solo, hidden: track.hidden, locked: track.locked }));
  for (const track of graph.tracks) {
    const modelTrack = modelTracks.find((candidate) => candidate.id === track.trackId)!;
    for (const clip of track.clips) {
      if (!isActive(clip, timeUs)) continue;
      if (clip.kind === "video" && isTrackVisible(modelTrack)) videoStack.push(resolveClip(clip, timeUs, 1));
      if (clip.kind === "text" && isTrackVisible(modelTrack)) textStack.push(resolveClip(clip, timeUs, 1));
      if (clip.kind === "audio" && isTrackAudible(modelTrack, modelTracks)) audio.push(resolveClip(clip, timeUs, clip.gain));
    }
  }
  return { videoStack, textStack, audio };
}

/**
 * Serialised composition spec handed to the native composition builders.
 * Preview mode substitutes a ready proxy URI for the original wherever the
 * document's asset record carries one; export mode always uses originals.
 */
export type CompositionSpecClip = {
  clipId: string;
  trackId: string;
  kind: TimelineClip["kind"];
  uri?: string;
  usingProxy: boolean;
  startUs: TimeUs;
  durationUs: TimeUs;
  sourceInUs: TimeUs;
  sourceOutUs: TimeUs;
  opacity: number;
  gain: number;
  scale: number;
  rotation: number;
  colorGrade: ClipColorGrade;
  transitionIn?: ClipTransition;
  transitionOut?: ClipTransition;
  /** Timeline-time ramps sampled from keyframes (empty = static value). */
  opacityRamp: { timeUs: TimeUs; value: number }[];
  volumeRamp: { timeUs: TimeUs; value: number }[];
  text?: string;
};

export type CompositionSpec = {
  version: 1;
  mode: "preview" | "export";
  projectId: string;
  timebase: Rational;
  durationUs: TimeUs;
  canvas: { width: number; height: number };
  videoClips: CompositionSpecClip[];
  audioClips: CompositionSpecClip[];
  textClips: CompositionSpecClip[];
};

export function buildCompositionSpec(graph: RenderGraph, document: TimelineDocument, mode: "preview" | "export"): CompositionSpec {
  const assetById = new Map(document.assets.map((asset) => [asset.id, asset]));
  const toSpecClip = (clip: GraphClip): CompositionSpecClip => {
    const asset = clip.assetId ? assetById.get(clip.assetId) : undefined;
    const proxyUri = mode === "preview" ? asset?.proxyUri : undefined;
    const useProxy = Boolean(proxyUri);
    return {
      clipId: clip.clipId,
      trackId: clip.trackId,
      kind: clip.kind,
      uri: useProxy ? proxyUri : (clip.sourceUri ?? asset?.uri),
      usingProxy: useProxy,
      startUs: clip.startUs,
      durationUs: clip.durationUs,
      sourceInUs: clip.sourceInUs,
      sourceOutUs: clip.sourceOutUs,
      opacity: clip.opacity,
      gain: clip.gain,
      scale: clip.scale,
      rotation: clip.rotation,
      colorGrade: clip.colorGrade,
      transitionIn: clip.transitionIn,
      transitionOut: clip.transitionOut,
      opacityRamp: buildKeyframeRamp(clip, "opacity"),
      volumeRamp: buildKeyframeRamp(clip, "volume"),
      text: clip.text,
    };
  };
  const all = graph.tracks.flatMap((track) => track.clips);
  return {
    version: 1,
    mode,
    projectId: graph.projectId,
    timebase: graph.timebase,
    durationUs: graph.durationUs,
    canvas: graph.canvas,
    videoClips: all.filter((clip) => clip.kind === "video").map(toSpecClip),
    audioClips: all.filter((clip) => clip.kind === "audio").map(toSpecClip),
    textClips: all.filter((clip) => clip.kind === "text").map(toSpecClip),
  };
}
