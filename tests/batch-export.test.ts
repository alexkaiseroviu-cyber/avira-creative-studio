import { describe, expect, it } from "vitest";
import { batchExportReducer, createBatchExportQueue, getBatchSummary } from "../features/media/batch-export";

describe("A.V.I.R.A. batch export queue", () => {
  it("enqueues delivery profiles with independent settings", () => {
    const queued = batchExportReducer(createBatchExportQueue(), { type: "BATCH_ENQUEUED", projectId: "project-1", projectTitle: "Launch film", presets: ["draft", "social1080", "master4k"] });
    expect(queued.items).toHaveLength(3);
    expect(queued.items.map((item) => item.preset)).toEqual(["draft", "social1080", "master4k"]);
    expect(queued.items[2].settings.format).toBe("mov");
    expect(queued.items.every((item) => item.state === "queued" && item.progress === 0)).toBe(true);
  });

  it("tracks a media job and exposes queue summary counts", () => {
    let state = batchExportReducer(createBatchExportQueue(), { type: "BATCH_ENQUEUED", projectId: "project-1", projectTitle: "Launch film", presets: ["draft", "social1080"] });
    const first = state.items[0];
    state = batchExportReducer(state, { type: "JOB_LINKED", itemId: first.id, jobId: "media-1" });
    state = batchExportReducer(state, { type: "JOB_UPDATED", itemId: first.id, snapshot: { id: "media-1", kind: "export", state: "running", progress: 0.5 } });
    state = batchExportReducer(state, { type: "JOB_UPDATED", itemId: first.id, snapshot: { id: "media-1", kind: "export", state: "completed", progress: 1 }, outputUri: "local://export/draft.mp4" });

    expect(state.items[0]).toMatchObject({ jobId: "media-1", state: "completed", progress: 1, outputUri: "local://export/draft.mp4" });
    expect(getBatchSummary(state)).toMatchObject({ total: 2, active: 1, completed: 1, failed: 0 });
  });

  it("resets failed work for retry and clears finished history", () => {
    let state = batchExportReducer(createBatchExportQueue(), { type: "BATCH_ENQUEUED", projectId: "project-1", projectTitle: "Launch film", presets: ["draft", "social1080", "master4k"] });
    const failedId = state.items[0].id;
    const completedId = state.items[1].id;
    state = batchExportReducer(state, { type: "JOB_UPDATED", itemId: failedId, snapshot: { id: "media-failed", kind: "export", state: "failed", progress: 0.4, error: "Encoder failed", errorCode: "native_export_failed" } });
    state = batchExportReducer(state, { type: "JOB_UPDATED", itemId: completedId, snapshot: { id: "media-complete", kind: "export", state: "completed", progress: 1 } });
    state = batchExportReducer(state, { type: "RETRY_ITEM", itemId: failedId });

    expect(state.items[0]).toMatchObject({ state: "queued", progress: 0, error: undefined, errorCode: undefined });
    state = batchExportReducer(state, { type: "CLEAR_FINISHED" });
    expect(state.items).toHaveLength(2);
    expect(state.items.some((item) => item.id === completedId)).toBe(false);
  });
});
