import type { Rational } from "@/features/timeline/model";

/**
 * Phase 1 native import probe.
 *
 * The native modules report what the platform actually exposes about a media
 * file. Fields a platform cannot determine are null — never estimated or
 * fabricated. `validateProbeResult` normalises a raw native payload into this
 * shape and drops anything malformed.
 */
export type MediaProbe = {
  durationUs: number | null;
  width: number | null;
  height: number | null;
  /** Rational frame rate when the platform reports one. */
  frameRate: Rational | null;
  codec: string | null;
  colorPrimaries: string | null;
  colorTransfer: string | null;
  colorMatrix: string | null;
  /** Detected HDR format (report only — HDR export is not certified). */
  hdrFormat: "hlg" | "pq" | "dolby-vision" | null;
  audioChannels: number | null;
  audioSampleRate: number | null;
  /** Clockwise rotation in degrees (0/90/180/270) when reported. */
  rotation: number | null;
};

export const EMPTY_PROBE: MediaProbe = {
  durationUs: null,
  width: null,
  height: null,
  frameRate: null,
  codec: null,
  colorPrimaries: null,
  colorTransfer: null,
  colorMatrix: null,
  hdrFormat: null,
  audioChannels: null,
  audioSampleRate: null,
  rotation: null,
};

function numberOrNull(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

function positiveOrNull(value: unknown): number | null {
  const parsed = numberOrNull(value);
  return parsed !== null && parsed > 0 ? parsed : null;
}

function stringOrNull(value: unknown): string | null {
  return typeof value === "string" && value.trim().length > 0 ? value : null;
}

export function validateProbeResult(raw: unknown): MediaProbe {
  if (!raw || typeof raw !== "object") return { ...EMPTY_PROBE };
  const value = raw as Record<string, unknown>;
  const frameRateRaw = value.frameRate && typeof value.frameRate === "object" ? value.frameRate as Record<string, unknown> : null;
  const frameRateNum = frameRateRaw ? positiveOrNull(frameRateRaw.num) : null;
  const frameRateDen = frameRateRaw ? positiveOrNull(frameRateRaw.den) : null;
  const hdr = value.hdrFormat;
  return {
    durationUs: positiveOrNull(value.durationUs),
    width: positiveOrNull(value.width),
    height: positiveOrNull(value.height),
    frameRate: frameRateNum !== null && frameRateDen !== null ? { num: frameRateNum, den: frameRateDen } : null,
    codec: stringOrNull(value.codec),
    colorPrimaries: stringOrNull(value.colorPrimaries),
    colorTransfer: stringOrNull(value.colorTransfer),
    colorMatrix: stringOrNull(value.colorMatrix),
    hdrFormat: hdr === "hlg" || hdr === "pq" || hdr === "dolby-vision" ? hdr : null,
    audioChannels: positiveOrNull(value.audioChannels),
    audioSampleRate: positiveOrNull(value.audioSampleRate),
    rotation: numberOrNull(value.rotation),
  };
}
