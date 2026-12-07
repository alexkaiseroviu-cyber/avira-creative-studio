/**
 * Pure adjustment mathematics.
 * Deterministic, side-effect free, fully unit-testable.
 * Values are typically -100..100 unless noted.
 */

import type { CurvePoint, HslChannel, ParametricCurve, ToneCurve } from "./types";

const clamp = (v: number, min: number, max: number) => Math.max(min, Math.min(max, v));

/** Linear interpolation */
export function lerp(a: number, b: number, t: number): number {
  return a + (b - a) * t;
}

/** Smoothstep */
export function smoothstep(edge0: number, edge1: number, x: number): number {
  const t = clamp((x - edge0) / (edge1 - edge0), 0, 1);
  return t * t * (3 - 2 * t);
}

/**
 * Exposure in stops → linear multiplier.
 * +1 stop ≈ ×2, -1 ≈ ×0.5
 */
export function exposureMultiplier(stops: number): number {
  return Math.pow(2, stops / 100);
}

/**
 * Contrast around midpoint 0.5 (normalised linear RGB).
 * amount -100..100
 */
export function applyContrast(value: number, amount: number): number {
  const a = amount / 100;
  const factor = (259 * (a * 255 + 255)) / (255 * (259 - a * 255));
  return clamp(factor * (value - 0.5) + 0.5, 0, 1);
}

export function applyHighlights(value: number, amount: number): number {
  if (amount === 0) return value;
  const t = amount / 100;
  if (value > 0.5) {
    const w = smoothstep(0.5, 1, value);
    return lerp(value, value * (1 - t * 0.6) + 0.5 * t * 0.3, w);
  }
  return value;
}

export function applyShadows(value: number, amount: number): number {
  if (amount === 0) return value;
  const t = amount / 100;
  if (value < 0.5) {
    const w = 1 - smoothstep(0, 0.5, value);
    return lerp(value, value + (0.5 - value) * t * 0.7, w);
  }
  return value;
}

export function applyWhites(value: number, amount: number): number {
  if (amount === 0) return value;
  const t = amount / 100;
  const w = smoothstep(0.7, 1, value);
  return lerp(value, clamp(value + t * 0.15, 0, 1), w);
}

export function applyBlacks(value: number, amount: number): number {
  if (amount === 0) return value;
  const t = amount / 100;
  const w = 1 - smoothstep(0, 0.3, value);
  return lerp(value, clamp(value + t * 0.12, 0, 1), w);
}

export function applyTemperature(r: number, g: number, b: number, amount: number): [number, number, number] {
  const t = amount / 100;
  return [clamp(r + t * 0.08, 0, 1), g, clamp(b - t * 0.08, 0, 1)];
}

export function applyTint(r: number, g: number, b: number, amount: number): [number, number, number] {
  const t = amount / 100;
  return [clamp(r + t * 0.04, 0, 1), clamp(g - t * 0.06, 0, 1), clamp(b + t * 0.04, 0, 1)];
}

export function rgbToHsl(r: number, g: number, b: number): [number, number, number] {
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const l = (max + min) / 2;
  if (max === min) return [0, 0, l];
  const d = max - min;
  const s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
  let h = 0;
  if (max === r) h = ((g - b) / d + (g < b ? 6 : 0)) / 6;
  else if (max === g) h = ((b - r) / d + 2) / 6;
  else h = ((r - g) / d + 4) / 6;
  return [h, s, l];
}

export function hslToRgb(h: number, s: number, l: number): [number, number, number] {
  if (s === 0) return [l, l, l];
  const hue2rgb = (p: number, q: number, t: number) => {
    if (t < 0) t += 1;
    if (t > 1) t -= 1;
    if (t < 1 / 6) return p + (q - p) * 6 * t;
    if (t < 1 / 2) return q;
    if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
    return p;
  };
  const q = l < 0.5 ? l * (1 + s) : l + s - l * s;
  const p = 2 * l - q;
  return [hue2rgb(p, q, h + 1 / 3), hue2rgb(p, q, h), hue2rgb(p, q, h - 1 / 3)];
}

export function applyVibrance(r: number, g: number, b: number, amount: number): [number, number, number] {
  if (amount === 0) return [r, g, b];
  const [h, s, l] = rgbToHsl(r, g, b);
  const t = amount / 100;
  const protect = smoothstep(0.4, 0.9, s) * (1 - Math.abs(l - 0.5) * 1.5);
  const newS = clamp(s + t * (1 - protect) * 0.5, 0, 1);
  return hslToRgb(h, newS, l);
}

export function applySaturation(r: number, g: number, b: number, amount: number): [number, number, number] {
  if (amount === 0) return [r, g, b];
  const [h, s, l] = rgbToHsl(r, g, b);
  const newS = clamp(s * (1 + amount / 100), 0, 1);
  return hslToRgb(h, newS, l);
}

export function evaluateCurve(points: CurvePoint[], x: number): number {
  if (points.length === 0) return x;
  if (points.length === 1) return points[0].y;
  const sorted = [...points].sort((a, b) => a.x - b.x);
  if (x <= sorted[0].x) return sorted[0].y;
  if (x >= sorted[sorted.length - 1].x) return sorted[sorted.length - 1].y;
  for (let i = 0; i < sorted.length - 1; i++) {
    const a = sorted[i];
    const b = sorted[i + 1];
    if (x >= a.x && x <= b.x) {
      const t = (x - a.x) / (b.x - a.x || 1);
      const t2 = t * t;
      const t3 = t2 * t;
      return a.y * (2 * t3 - 3 * t2 + 1) + b.y * (-2 * t3 + 3 * t2);
    }
  }
  return x;
}

export function applyToneCurve(r: number, g: number, b: number, curve: ToneCurve): [number, number, number] {
  const rr = evaluateCurve(curve.red.length ? curve.red : curve.rgb, r);
  const gg = evaluateCurve(curve.green.length ? curve.green : curve.rgb, g);
  const bb = evaluateCurve(curve.blue.length ? curve.blue : curve.rgb, b);
  return [evaluateCurve(curve.rgb, rr), evaluateCurve(curve.rgb, gg), evaluateCurve(curve.rgb, bb)];
}

export function applyParametric(value: number, p: ParametricCurve): number {
  let v = value;
  if (p.shadows !== 0 && v < 0.25) {
    const w = 1 - smoothstep(0, 0.25, v);
    v = lerp(v, v + (p.shadows / 100) * 0.15, w);
  }
  if (p.darks !== 0 && v >= 0.15 && v < 0.5) {
    const w = smoothstep(0.15, 0.35, v) * (1 - smoothstep(0.35, 0.5, v));
    v = lerp(v, v + (p.darks / 100) * 0.12, w);
  }
  if (p.lights !== 0 && v >= 0.5 && v < 0.85) {
    const w = smoothstep(0.5, 0.65, v) * (1 - smoothstep(0.65, 0.85, v));
    v = lerp(v, v + (p.lights / 100) * 0.12, w);
  }
  if (p.highlights !== 0 && v >= 0.75) {
    const w = smoothstep(0.75, 1, v);
    v = lerp(v, v + (p.highlights / 100) * 0.15, w);
  }
  return clamp(v, 0, 1);
}

export function identityCurve(): CurvePoint[] {
  return [{ x: 0, y: 0 }, { x: 1, y: 1 }];
}

export function defaultHslChannel(): HslChannel {
  return { hue: 0, saturation: 0, luminance: 0 };
}

export function applyHslChannel(
  r: number, g: number, b: number,
  targetHue: number, width: number, channel: HslChannel,
): [number, number, number] {
  if (channel.hue === 0 && channel.saturation === 0 && channel.luminance === 0) return [r, g, b];
  const [h, s, l] = rgbToHsl(r, g, b);
  let dh = Math.abs(h - targetHue);
  if (dh > 0.5) dh = 1 - dh;
  const weight = 1 - smoothstep(0, width, dh);
  if (weight < 0.001) return [r, g, b];
  const newH = (h + (channel.hue / 180) * weight * 0.5 + 1) % 1;
  const newS = clamp(s + (channel.saturation / 100) * weight * 0.5, 0, 1);
  const newL = clamp(l + (channel.luminance / 100) * weight * 0.3, 0, 1);
  return hslToRgb(newH, newS, newL);
}

export function luminance(r: number, g: number, b: number): number {
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}
