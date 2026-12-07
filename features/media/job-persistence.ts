import AsyncStorage from "@react-native-async-storage/async-storage";

import type { MediaJobErrorCode, MediaJobKind, MediaJobState } from "./job-queue";

/**
 * Persistent media job records. The job queue itself runs closures,
 * which cannot be serialised; what persists is the job's DESCRIPTOR —
 * enough information (kind + caller-supplied request payload) for the
 * app to offer an honest retry after a restart. A job that was running
 * when the app died is restored as interrupted/failed, never as
 * silently resumed: the native operation died with the process, and
 * pretending otherwise would fake progress.
 */

export interface PersistedMediaJob {
  id: string;
  kind: MediaJobKind;
  state: MediaJobState;
  progress: number;
  error?: string;
  errorCode?: MediaJobErrorCode;
  /** Caller-supplied serialisable request payload (e.g. export
   * settings + project id) used to rebuild the job on retry. */
  descriptor?: Record<string, unknown>;
  updatedAt: string;
}

export const MEDIA_JOBS_STORAGE_KEY = "avira.mediaJobs.v1";

const KINDS: MediaJobKind[] = ["preview", "export", "proxy"];
const STATES: MediaJobState[] = ["queued", "running", "completed", "cancelled", "failed"];

export function serializePersistedJobs(jobs: PersistedMediaJob[]): string {
  return JSON.stringify({ version: 1, jobs });
}

export function parsePersistedJobs(raw: string | null): PersistedMediaJob[] {
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw) as { version?: unknown; jobs?: unknown };
    if (parsed.version !== 1 || !Array.isArray(parsed.jobs)) return [];
    const jobs: PersistedMediaJob[] = [];
    for (const candidate of parsed.jobs) {
      if (!candidate || typeof candidate !== "object") continue;
      const job = candidate as Record<string, unknown>;
      if (typeof job.id !== "string" || !KINDS.includes(job.kind as MediaJobKind) || !STATES.includes(job.state as MediaJobState)) continue;
      jobs.push({
        id: job.id,
        kind: job.kind as MediaJobKind,
        state: job.state as MediaJobState,
        progress: typeof job.progress === "number" ? Math.max(0, Math.min(1, job.progress)) : 0,
        error: typeof job.error === "string" ? job.error : undefined,
        errorCode: typeof job.errorCode === "string" ? (job.errorCode as MediaJobErrorCode) : undefined,
        descriptor: job.descriptor && typeof job.descriptor === "object" ? (job.descriptor as Record<string, unknown>) : undefined,
        updatedAt: typeof job.updatedAt === "string" ? job.updatedAt : new Date(0).toISOString(),
      });
    }
    return jobs;
  } catch {
    return [];
  }
}

/**
 * Jobs worth restoring after a launch: anything that had not reached a
 * terminal state, plus failures the user may want to retry. Running
 * jobs become failed-with-interruption (their native operation is
 * gone); queued jobs stay queued-for-retry. Completed and cancelled
 * jobs are history and are dropped.
 */
export function restorableJobs(jobs: PersistedMediaJob[]): PersistedMediaJob[] {
  const restored: PersistedMediaJob[] = [];
  for (const job of jobs) {
    if (job.state === "completed" || job.state === "cancelled") continue;
    if (job.state === "running") {
      restored.push({
        ...job,
        state: "failed",
        progress: 0,
        error: "Interrupted by an app restart. The export did not finish; retry when ready.",
        errorCode: "unknown",
      });
    } else {
      restored.push(job);
    }
  }
  return restored;
}

export async function savePersistedJobs(jobs: PersistedMediaJob[]): Promise<void> {
  try {
    await AsyncStorage.setItem(MEDIA_JOBS_STORAGE_KEY, serializePersistedJobs(jobs));
  } catch {
    // Persistence is best-effort: a storage failure must not break the
    // queue itself. The job still runs; it just will not be restorable.
  }
}

export async function loadPersistedJobs(): Promise<PersistedMediaJob[]> {
  try {
    return parsePersistedJobs(await AsyncStorage.getItem(MEDIA_JOBS_STORAGE_KEY));
  } catch {
    return [];
  }
}

/**
 * Throttled persister for queue change notifications: progress ticks
 * are coalesced to one write per second, terminal snapshots write
 * immediately so a crash right after completion is not recorded as an
 * interruption.
 */
export function createJobPersister(save: (jobs: PersistedMediaJob[]) => void = (jobs) => { void savePersistedJobs(jobs); }): (jobs: PersistedMediaJob[]) => void {
  let lastWriteAt = 0;
  let pending: PersistedMediaJob[] | null = null;
  let timer: ReturnType<typeof setTimeout> | null = null;
  return (jobs) => {
    const hasTerminal = jobs.some((job) => job.state === "completed" || job.state === "failed" || job.state === "cancelled");
    const now = Date.now();
    if (hasTerminal || now - lastWriteAt >= 1000) {
      lastWriteAt = now;
      pending = null;
      if (timer) { clearTimeout(timer); timer = null; }
      save(jobs);
      return;
    }
    pending = jobs;
    if (!timer) {
      timer = setTimeout(() => {
        timer = null;
        if (pending) {
          lastWriteAt = Date.now();
          save(pending);
          pending = null;
        }
      }, 1000);
    }
  };
}
