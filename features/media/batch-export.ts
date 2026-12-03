import { createExportSettings, type ExportPreset, type ExportSettings } from "./export";
import type { MediaJobErrorCode, MediaJobSnapshot } from "./job-queue";

export type BatchExportState = "queued" | "running" | "completed" | "cancelled" | "failed";

export type BatchExportItem = {
  id: string;
  projectId: string;
  projectTitle: string;
  preset: ExportPreset;
  settings: ExportSettings;
  state: BatchExportState;
  progress: number;
  jobId?: string;
  outputUri?: string;
  error?: string;
  errorCode?: MediaJobErrorCode;
  createdAt: string;
};

export type BatchExportQueue = {
  items: BatchExportItem[];
  revision: number;
};

export type BatchExportAction =
  | { type: "BATCH_ENQUEUED"; projectId: string; projectTitle: string; presets: ExportPreset[]; batchId?: string }
  | { type: "JOB_LINKED"; itemId: string; jobId: string }
  | { type: "JOB_UPDATED"; itemId: string; snapshot: MediaJobSnapshot; outputUri?: string }
  | { type: "RETRY_ITEM"; itemId: string }
  | { type: "CLEAR_FINISHED" };

export function createBatchExportQueue(): BatchExportQueue {
  return { items: [], revision: 0 };
}

export function createBatchExportId(projectId: string, preset: ExportPreset, batchId = `${Date.now()}-${Math.random().toString(36).slice(2, 7)}`): string {
  return `batch-${projectId}-${batchId}-${preset}`;
}

export function batchExportReducer(state: BatchExportQueue, action: BatchExportAction): BatchExportQueue {
  switch (action.type) {
    case "BATCH_ENQUEUED": {
      const now = new Date().toISOString();
      const items = action.presets.map((preset) => ({
        id: createBatchExportId(action.projectId, preset, action.batchId),
        projectId: action.projectId,
        projectTitle: action.projectTitle,
        preset,
        settings: createExportSettings(preset),
        state: "queued" as const,
        progress: 0,
        createdAt: now,
      }));
      return { items: [...items, ...state.items], revision: state.revision + 1 };
    }
    case "JOB_LINKED":
      return updateItem(state, action.itemId, (item) => ({ ...item, jobId: action.jobId }));
    case "JOB_UPDATED":
      return updateItem(state, action.itemId, (item) => ({
        ...item,
        state: action.snapshot.state,
        progress: action.snapshot.progress,
        error: action.snapshot.error,
        errorCode: action.snapshot.errorCode,
        outputUri: action.outputUri ?? item.outputUri,
      }));
    case "RETRY_ITEM":
      return updateItem(state, action.itemId, (item) => ({ ...item, state: "queued", progress: 0, jobId: undefined, error: undefined, errorCode: undefined, outputUri: undefined, createdAt: new Date().toISOString() }));
    case "CLEAR_FINISHED":
      return { items: state.items.filter((item) => item.state !== "completed" && item.state !== "cancelled"), revision: state.revision + 1 };
    default:
      return state;
  }
}

export function getBatchSummary(queue: BatchExportQueue): { total: number; active: number; completed: number; failed: number } {
  return {
    total: queue.items.length,
    active: queue.items.filter((item) => item.state === "queued" || item.state === "running").length,
    completed: queue.items.filter((item) => item.state === "completed").length,
    failed: queue.items.filter((item) => item.state === "failed").length,
  };
}

function updateItem(state: BatchExportQueue, itemId: string, update: (item: BatchExportItem) => BatchExportItem): BatchExportQueue {
  return { items: state.items.map((item) => item.id === itemId ? update(item) : item), revision: state.revision + 1 };
}
