
import type { CompositionSpec } from "../timeline/compiler";
import { getAviraMediaCore } from "../../modules/avira-media-core/native-bridge";

/**
 * Control surface for the native composition player view
 * (AVIRACompositionPlayerView on iOS). The iOS view owns a player
 * whose item is built from the compiled spec, so preview plays its multitrack
 * timeline from one clock.
 *
 * Every function degrades to a falsy/no-op result when the module or
 * view is absent (web, unmounted view); nothing here pretends
 * playback happened.
 */

export interface CompositionPlaybackStatus {
  positionUs: number;
  durationUs: number;
  isPlaying: boolean;
  didJustFinish: boolean;
  error?: string;
}

interface NativeCompositionPlayerModule {
  compositionPlayerLoad?: (playerId: string, spec: CompositionSpec) => Promise<boolean>;
  compositionPlayerSetPlaying?: (playerId: string, playing: boolean) => void;
  compositionPlayerSeek?: (playerId: string, timeUs: number) => void;
  compositionPlayerSetMuted?: (playerId: string, muted: boolean) => void;
}

function nativeModule(): NativeCompositionPlayerModule | null {
  try {
    return getAviraMediaCore<NativeCompositionPlayerModule>();
  } catch {
    return null;
  }
}

export function isCompositionPlayerModuleAvailable(): boolean {
  const module = nativeModule();
  return typeof module?.compositionPlayerLoad === "function";
}

/** Load a compiled preview spec into a mounted player view. Returns
 * false when no view is mounted for the id or the module is absent. */
export async function loadCompositionPlayer(playerId: string, spec: CompositionSpec): Promise<boolean> {
  const module = nativeModule();
  if (!module?.compositionPlayerLoad) return false;
  try {
    return (await module.compositionPlayerLoad(playerId, spec)) === true;
  } catch {
    return false;
  }
}

export function setCompositionPlayerPlaying(playerId: string, playing: boolean): void {
  try {
    nativeModule()?.compositionPlayerSetPlaying?.(playerId, playing);
  } catch {
    // View gone or module absent: the editor's state remains the truth.
  }
}

export function seekCompositionPlayer(playerId: string, timeUs: number): void {
  try {
    nativeModule()?.compositionPlayerSeek?.(playerId, Math.max(0, Math.round(timeUs)));
  } catch {
    // See setCompositionPlayerPlaying.
  }
}

/** Mute/unmute the preview player (AVPlayer volume). No-op when absent. */
export function setCompositionPlayerMuted(playerId: string, muted: boolean): void {
  try {
    nativeModule()?.compositionPlayerSetMuted?.(playerId, muted);
  } catch {
    // View gone or module absent: the editor's state remains the truth.
  }
}
