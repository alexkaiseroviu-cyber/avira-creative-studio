/**
 * Pure geometry for the editor timeline: zoom (pixels per second),
 * drag-to-move / drag-to-trim deltas, and ruler marks. Kept free of
 * React Native so the gesture math is unit-tested; the screen feeds it
 * PanResponder deltas and dispatches the existing reducer actions
 * (CLIP_MOVED / CLIP_TRIMMED) on gesture release.
 */

export const MIN_PX_PER_SECOND = 12;
export const MAX_PX_PER_SECOND = 240;
export const DEFAULT_PX_PER_SECOND = 48;

export function clampPxPerSecond(value: number): number {
  if (!Number.isFinite(value)) return DEFAULT_PX_PER_SECOND;
  return Math.max(MIN_PX_PER_SECOND, Math.min(MAX_PX_PER_SECOND, value));
}

export function zoomTimeline(current: number, factor: number): number {
  return clampPxPerSecond(current * factor);
}

/** Convert a horizontal drag distance to a signed time delta. */
export function dragDeltaToTimeUs(dxPx: number, pxPerSecond: number): number {
  if (!Number.isFinite(dxPx) || !Number.isFinite(pxPerSecond) || pxPerSecond <= 0) return 0;
  return Math.round((dxPx / pxPerSecond) * 1_000_000);
}

/** Timeline content width: at least the historical minimum, otherwise
 * the full duration at the current zoom plus room for the end label. */
export function timelineWidthForDuration(durationUs: number, pxPerSecond: number, minWidth = 720): number {
  const seconds = Math.max(0, durationUs) / 1_000_000;
  return Math.max(minWidth, Math.ceil(seconds * pxPerSecond) + 48);
}

export interface RulerMark {
  second: number;
  leftPx: number;
}

/**
 * Ruler labels for the whole timeline (the Phase 1 screen hard-coded
 * 0–12 s). The step widens as the user zooms out so labels stay at
 * least ~56 px apart.
 */
export function rulerMarks(durationUs: number, pxPerSecond: number): RulerMark[] {
  const totalSeconds = Math.max(1, Math.ceil(Math.max(0, durationUs) / 1_000_000));
  const step = pxPerSecond >= 40 ? 1 : pxPerSecond >= 20 ? 2 : pxPerSecond >= 10 ? 5 : 10;
  const marks: RulerMark[] = [];
  for (let second = 0; second <= totalSeconds; second += step) {
    marks.push({ second, leftPx: Math.round(second * pxPerSecond) });
  }
  if (marks[marks.length - 1]?.second !== totalSeconds && totalSeconds % step !== 0) {
    marks.push({ second: totalSeconds, leftPx: Math.round(totalSeconds * pxPerSecond) });
  }
  return marks;
}

/** A drag smaller than this (in px) is a tap: select, don't move. */
export const TAP_SLOP_PX = 4;

export function isTapDrag(dxPx: number, dyPx: number): boolean {
  return Math.abs(dxPx) < TAP_SLOP_PX && Math.abs(dyPx) < TAP_SLOP_PX;
}
