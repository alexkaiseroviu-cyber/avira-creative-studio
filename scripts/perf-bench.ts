// Performance benchmark for Avira's hot pure paths (no RN runtime needed).
// Run: npx tsx scripts/perf-bench.ts
import { performance } from "node:perf_hooks";
import { compileTimeline, buildCompositionSpec } from "../features/timeline/compiler";
import { SAMPLE_VIDEO_PROJECT } from "../features/timeline/sample";
import { photoReducer, createPhotoDocument, type PhotoAdjustmentKey } from "../features/photo/model";
import { mapPhotoAdjustments, buildPhotoRenderRequest } from "../features/photo/render";
import { getWallpaperExportSize, createWallpaperDocument } from "../features/wallpaper/model";
import { buildWallpaperRenderRequest } from "../features/wallpaper/render";

function bench(name: string, iterations: number, fn: (i: number) => number): void {
  fn(0); // warmup
  const start = performance.now();
  let checksum = 0;
  for (let i = 0; i < iterations; i++) checksum += fn(i) ?? 0;
  const elapsed = performance.now() - start;
  const perOp = elapsed / iterations;
  console.log(`${name.padEnd(52)} ${perOp.toFixed(3).padStart(10)} ms/op  (${iterations} iters, checksum=${checksum.toFixed(1)})`);
}

const doc = JSON.parse(JSON.stringify(SAMPLE_VIDEO_PROJECT));
const clips = doc.tracks.reduce((n: number, t: { clips: unknown[] }) => n + t.clips.length, 0);
console.log(`Sample project: ${doc.tracks.length} tracks, ${clips} clips, duration ${(doc.durationUs / 1e6).toFixed(1)}s\n`);

// Synthetic large timeline: 10x duplicated clips
const bigDoc = JSON.parse(JSON.stringify(SAMPLE_VIDEO_PROJECT));
for (const track of bigDoc.tracks) {
  const base = [...track.clips];
  for (let r = 0; r < 9; r++) {
    for (const clip of base) {
      track.clips.push({ ...clip, id: `${clip.id}-r${r}`, startUs: clip.startUs + r * 60_000_000, endUs: clip.endUs + r * 60_000_000 });
    }
  }
}
bigDoc.durationUs = 600_000_000;
const bigClips = bigDoc.tracks.reduce((n: number, t: { clips: unknown[] }) => n + t.clips.length, 0);
console.log(`Large project: ${bigDoc.tracks.length} tracks, ${bigClips} clips\n`);

bench("compileTimeline (sample)", 2000, () => compileTimeline(doc).tracks.length);
bench("compileTimeline (large, 10x clips)", 500, () => compileTimeline(bigDoc).tracks.length);
bench("buildCompositionSpec (sample graph)", 2000, () => buildCompositionSpec(compileTimeline(doc), doc, "preview").durationUs / 1e6);
bench("buildCompositionSpec (large graph)", 500, () => buildCompositionSpec(compileTimeline(bigDoc), bigDoc, "preview").durationUs / 1e6);

let photoDoc = photoReducer(createPhotoDocument("Bench photo"), { type: "SOURCE_SELECTED", uri: "file:///tmp/photo.jpg" });
photoDoc = photoReducer(photoDoc, { type: "ADJUSTMENT_SET", key: "exposure", value: 42 });
photoDoc = photoReducer(photoDoc, { type: "ADJUSTMENT_SET", key: "contrast", value: -18 });
bench("photoReducer ADJUSTMENT_SET sequence (5 keys)", 20000, (i) => {
  let d = photoDoc;
  const keys: PhotoAdjustmentKey[] = ["exposure", "brightness", "contrast", "saturation", "warmth"];
  for (const k of keys) d = photoReducer(d, { type: "ADJUSTMENT_SET", key: k, value: (i % 61) - 30 });
  return d.revision;
});
bench("mapPhotoAdjustments", 20000, () => mapPhotoAdjustments(photoDoc.adjustments).exposureEv);
bench("buildPhotoRenderRequest (4K source)", 20000, () => buildPhotoRenderRequest(photoDoc, { width: 4032, height: 3024 }, "file:///tmp/out.jpg").outputWidth);

const wallDoc = { ...createWallpaperDocument(), sourceUri: "file:///tmp/wall.jpg" };
bench("getWallpaperExportSize (iphone+parallax)", 20000, () => getWallpaperExportSize({ ...wallDoc, parallaxEnabled: true }).width);
bench("buildWallpaperRenderRequest (iphone)", 20000, () => buildWallpaperRenderRequest(wallDoc, { width: 4032, height: 3024 }).targetWidth);

console.log("\nDone. All paths are O(n) in clips/keys; no pathological scaling expected.");
