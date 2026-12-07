import type { TimelineAsset, TimelineDocument } from "@/features/timeline/model";
import { isDurableMediaUri } from "@/features/media/paths";

/**
 * Phase 1 project-format migrations.
 *
 * Chained pure functions: v1 → v2 → v3 → v4. The structural normalisation of
 * legacy documents (v1/v2 → v3) lives in local-repository's migrateDocument;
 * this module owns the v3 → v4 step and the asset merge, so each step is
 * fixture-testable in isolation.
 *
 * Schema v4 changes relative to v3:
 * - settings gains a rational `timebase` plus working colour space and audio
 *   format defaults.
 * - the track list is wrapped in `sequences` (single main sequence); the
 *   in-memory `tracks` field remains as the active sequence's mirror.
 * - asset records are merged into the unified Phase 1 shape (original /
 *   durable URIs, presence status, probe slot).
 */

export const MAIN_SEQUENCE_ID = "seq-main";

function gcd(a: number, b: number): number {
  let x = Math.abs(a);
  let y = Math.abs(b);
  while (y !== 0) { const t = x % y; x = y; y = t; }
  return x || 1;
}

/** Merge a legacy TimelineAsset into the unified Phase 1 asset shape. */
export function mergeAssetRecord(asset: TimelineAsset): TimelineAsset {
  const originalUri = asset.originalUri ?? asset.uri;
  return {
    ...asset,
    originalUri,
    durableUri: asset.durableUri ?? (isDurableMediaUri(asset.uri) ? asset.uri : undefined),
    status: asset.status ?? "ready",
    probe: asset.probe ?? null,
    lastSeenAt: asset.lastSeenAt ?? undefined,
  };
}

export function migrateV3ToV4(document: TimelineDocument): TimelineDocument {
  const frameRate = document.settings?.frameRate ?? 30;
  const divisor = gcd(frameRate, 1);
  const settings = {
    canvas: document.settings?.canvas ?? { width: 1080, height: 1920 },
    frameRate: (document.settings?.frameRate ?? 30) as 24 | 30 | 60,
    timebase: document.settings?.timebase ?? { num: frameRate / divisor, den: 1 / divisor },
    workingColorSpace: document.settings?.workingColorSpace ?? ("rec709" as const),
    audioSampleRate: document.settings?.audioSampleRate ?? 48000,
    audioChannels: document.settings?.audioChannels ?? 2,
  };
  const tracks = document.tracks.map((track) => ({
    ...track,
    muted: track.muted ?? false,
    solo: track.solo ?? false,
    locked: track.locked ?? false,
    hidden: track.hidden ?? false,
  }));
  return {
    ...document,
    settings,
    tracks,
    sequences: [{ id: MAIN_SEQUENCE_ID, name: "Main", tracks }],
    activeSequenceId: MAIN_SEQUENCE_ID,
    assets: document.assets.map(mergeAssetRecord),
  };
}

/**
 * Rebuild the stored v4 shape from an in-memory document: `tracks` is the
 * canonical in-memory field (the reducer produces new track arrays), so the
 * active sequence is re-derived from it at persistence time.
 */
export function toStoredV4Document(document: TimelineDocument): TimelineDocument {
  const v4 = document.sequences ? document : migrateV3ToV4(document);
  return {
    ...v4,
    settings: v4.settings ? { ...v4.settings, timebase: v4.settings.timebase ?? { num: v4.settings.frameRate, den: 1 } } : v4.settings,
    sequences: [{ id: v4.activeSequenceId ?? MAIN_SEQUENCE_ID, name: "Main", tracks: document.tracks }],
    activeSequenceId: v4.activeSequenceId ?? MAIN_SEQUENCE_ID,
    assets: document.assets.map(mergeAssetRecord),
  };
}
