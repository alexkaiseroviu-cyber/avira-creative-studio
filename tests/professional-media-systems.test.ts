import { describe, expect, it, vi } from "vitest";

import {
  clampPxPerSecond,
  dragDeltaToTimeUs,
  isTapDrag,
  rulerMarks,
  timelineWidthForDuration,
  zoomTimeline,
} from "../features/timeline/drag";
import { matchRelinkCandidate, matchRelinkCandidates, type RelinkCandidate } from "../features/media/relink";
import {
  createJobPersister,
  loadPersistedJobs,
  parsePersistedJobs,
  restorableJobs,
  savePersistedJobs,
  serializePersistedJobs,
  type PersistedMediaJob,
} from "../features/media/job-persistence";
import { MediaJobQueue } from "../features/media/job-queue";
import type { TimelineAsset } from "../features/timeline/model";

const { store } = vi.hoisted(() => ({ store: new Map<string, string>() }));

vi.mock("@react-native-async-storage/async-storage", () => ({
  default: {
    getItem: async (key: string) => store.get(key) ?? null,
    setItem: async (key: string, value: string) => { store.set(key, value); },
    removeItem: async (key: string) => { store.delete(key); },
  },
}));

describe("timeline drag and zoom geometry", () => {
  it("converts drag distance to time at the current zoom", () => {
    expect(dragDeltaToTimeUs(48, 48)).toBe(1_000_000);
    expect(dragDeltaToTimeUs(-24, 48)).toBe(-500_000);
    expect(dragDeltaToTimeUs(10, 0)).toBe(0);
  });

  it("clamps zoom and grows the timeline width with duration", () => {
    expect(clampPxPerSecond(1)).toBe(12);
    expect(clampPxPerSecond(10_000)).toBe(240);
    expect(zoomTimeline(48, 2)).toBe(96);
    expect(timelineWidthForDuration(5_000_000, 48)).toBe(720);
    expect(timelineWidthForDuration(60_000_000, 48)).toBe(60 * 48 + 48);
  });

  it("generates ruler marks for the whole duration with zoom-aware steps", () => {
    const fine = rulerMarks(5_500_000, 48);
    expect(fine.map((mark) => mark.second)).toEqual([0, 1, 2, 3, 4, 5, 6]);
    const coarse = rulerMarks(65_000_000, 12);
    expect(coarse[1]!.second).toBe(5);
    expect(coarse[coarse.length - 1]!.second).toBe(65);
  });

  it("treats sub-slop drags as taps", () => {
    expect(isTapDrag(2, 1)).toBe(true);
    expect(isTapDrag(30, 0)).toBe(false);
  });
});

describe("missing-media relink matching", () => {
  const asset: TimelineAsset = {
    id: "asset-1",
    kind: "video",
    uri: "file:///old/CLIP_0042.mp4",
    name: "CLIP_0042.mp4",
    durationUs: 4_000_000,
    sizeBytes: 12_345_678,
    hash: "hash-abc",
    status: "missing",
  };

  it("prefers a hash match over every weaker signal", () => {
    const candidates: RelinkCandidate[] = [
      { uri: "file:///new/CLIP_0042.mp4", sizeBytes: 12_345_678, durationUs: 4_000_000 },
      { uri: "file:///elsewhere/copy.mp4", contentHash: "hash-abc" },
    ];
    const match = matchRelinkCandidate(asset, candidates);
    expect(match?.strength).toBe("hash");
    expect(match?.candidate.uri).toContain("copy.mp4");
    expect(match?.unambiguous).toBe(true);
  });

  it("falls back to size + duration, then to file name", () => {
    const bySize = matchRelinkCandidate(asset, [{ uri: "file:///x/y.mp4", sizeBytes: 12_345_678, durationUs: 4_010_000 }]);
    expect(bySize?.strength).toBe("sizeDuration");
    const byName = matchRelinkCandidate(asset, [{ uri: "file:///x/CLIP_0042.mp4" }]);
    expect(byName?.strength).toBe("fileName");
    expect(matchRelinkCandidate(asset, [{ uri: "file:///x/other.mp4", sizeBytes: 1 }])).toBeNull();
  });

  it("flags ambiguity and never assigns one file to two assets", () => {
    const ambiguous = matchRelinkCandidate(asset, [
      { uri: "file:///a/CLIP_0042.mp4" },
      { uri: "file:///b/CLIP_0042.mp4" },
    ]);
    expect(ambiguous?.unambiguous).toBe(false);
    const second: TimelineAsset = { ...asset, id: "asset-2" };
    const matches = matchRelinkCandidates([asset, second], [{ uri: "file:///a/CLIP_0042.mp4" }]);
    expect(matches).toHaveLength(1);
  });
});

describe("persistent media jobs", () => {
  const base: PersistedMediaJob = {
    id: "job-1",
    kind: "export",
    state: "running",
    progress: 0.4,
    descriptor: { projectId: "p1", format: "mp4" },
    updatedAt: "2026-12-07T00:00:00.000Z",
  };

  it("round-trips through serialisation and storage", async () => {
    store.clear();
    expect(parsePersistedJobs(serializePersistedJobs([base]))).toEqual([base]);
    expect(parsePersistedJobs("not json")).toEqual([]);
    expect(parsePersistedJobs(null)).toEqual([]);
    await savePersistedJobs([base]);
    expect(await loadPersistedJobs()).toEqual([base]);
  });

  it("restores running jobs as interrupted and drops finished history", () => {
    const restored = restorableJobs([
      base,
      { ...base, id: "job-2", state: "queued" },
      { ...base, id: "job-3", state: "completed" },
      { ...base, id: "job-4", state: "cancelled" },
    ]);
    expect(restored.map((job) => job.id)).toEqual(["job-1", "job-2"]);
    expect(restored[0]!.state).toBe("failed");
    expect(restored[0]!.error).toContain("Interrupted");
    expect(restored[1]!.state).toBe("queued");
  });

  it("restored queue jobs never auto-run, and retryRestored runs them once", async () => {
    const queue = new MediaJobQueue();
    queue.restoreJobs(restorableJobs([base, { ...base, id: "job-2", state: "queued" }]));
    expect(queue.getSnapshot("job-1")?.state).toBe("failed");
    expect(queue.getSnapshot("job-2")?.state).toBe("queued");
    // Give the pump a chance: a runner-less restored job must not move.
    await new Promise((resolve) => setTimeout(resolve, 10));
    expect(queue.getSnapshot("job-2")?.state).toBe("queued");
    let runs = 0;
    const retried = queue.retryRestored("job-2", async () => { runs += 1; return "done"; });
    expect(retried).not.toBeNull();
    await retried!.promise;
    expect(runs).toBe(1);
    expect(queue.getSnapshot("job-2")?.state).toBe("completed");
    expect(queue.retryRestored("job-2", async () => "again")).toBeNull();
  });

  it("persists snapshots through the queue persister hook", async () => {
    const saved: PersistedMediaJob[][] = [];
    const queue = new MediaJobQueue();
    queue.setPersister(createJobPersister((jobs) => { saved.push(jobs as PersistedMediaJob[]); }));
    const job = queue.enqueue("export", async () => "ok", { descriptor: { projectId: "p9" } });
    await job.promise;
    const last = saved[saved.length - 1]!;
    expect(last[0]!.state).toBe("completed");
    expect(last[0]!.descriptor).toEqual({ projectId: "p9" });
  });
});
