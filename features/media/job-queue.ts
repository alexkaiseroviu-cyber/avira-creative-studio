export type MediaJobKind = "preview" | "export" | "proxy";

export type MediaJobState = "queued" | "running" | "completed" | "cancelled" | "failed";
export type MediaJobErrorCode = "cancelled" | "native_unavailable" | "native_export_failed" | "native_proxy_failed" | "storage_unavailable" | "unknown";

export class MediaJobError extends Error {
  constructor(public readonly code: MediaJobErrorCode, message: string, public readonly recoverable = true) {
    super(message);
    this.name = "MediaJobError";
  }
}

export type MediaJobSnapshot = {
  id: string;
  kind: MediaJobKind;
  state: MediaJobState;
  progress: number;
  error?: string;
  errorCode?: MediaJobErrorCode;
};

type JobRecord<T> = {
  snapshot: MediaJobSnapshot;
  run?: (signal: AbortSignal, report: (progress: number) => void) => Promise<T>;
  resolve: (value: T) => void;
  reject: (error: Error) => void;
  controller?: AbortController;
  /** Serialisable request payload persisted for restart recovery. */
  descriptor?: Record<string, unknown>;
  /** True for records restored from persistence: they carry no runner
   * until retryRestored supplies one, and never auto-run. */
  restored?: boolean;
};

export interface PersistedJobLike {
  id: string;
  kind: MediaJobKind;
  state: MediaJobState;
  progress: number;
  error?: string;
  errorCode?: MediaJobErrorCode;
  descriptor?: Record<string, unknown>;
  updatedAt: string;
}

export class MediaJobQueue {
  private readonly jobs = new Map<string, JobRecord<unknown>>();
  private readonly listeners = new Set<(snapshot: MediaJobSnapshot) => void>();
  private running = false;
  private onPersist?: (jobs: PersistedJobLike[]) => void;

  /** Attach a persistence sink (see features/media/job-persistence.ts).
   * It receives the full restorable job list on every change. */
  setPersister(onPersist: (jobs: PersistedJobLike[]) => void): void {
    this.onPersist = onPersist;
  }

  subscribe(listener: (snapshot: MediaJobSnapshot) => void): () => void {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  }

  enqueue<T>(kind: MediaJobKind, run: (signal: AbortSignal, report: (progress: number) => void) => Promise<T>, options?: { descriptor?: Record<string, unknown> }): { id: string; promise: Promise<T>; cancel: () => void } {
    const id = `media-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
    let resolve!: (value: T) => void;
    let reject!: (error: Error) => void;
    const promise = new Promise<T>((nextResolve, nextReject) => { resolve = nextResolve; reject = nextReject; });
    const record: JobRecord<T> = { snapshot: { id, kind, state: "queued", progress: 0 }, run, resolve, reject, descriptor: options?.descriptor };
    this.jobs.set(id, record as JobRecord<unknown>);
    this.emit(record.snapshot);
    void this.pump();
    return { id, promise, cancel: () => this.cancel(id) };
  }

  /** Serializable view of every job, for persistence. */
  getPersistedJobs(): PersistedJobLike[] {
    return [...this.jobs.values()].map((record) => ({
      id: record.snapshot.id,
      kind: record.snapshot.kind,
      state: record.snapshot.state,
      progress: record.snapshot.progress,
      error: record.snapshot.error,
      errorCode: record.snapshot.errorCode,
      descriptor: record.descriptor,
      updatedAt: new Date().toISOString(),
    }));
  }

  /**
   * Restore persisted jobs (already passed through restorableJobs()).
   * Restored records are listed with their state but have no runner:
   * they never execute until retryRestored attaches one. This is the
   * honest recovery contract — a job interrupted by an app restart is
   * shown as failed/interrupted, not silently resumed.
   */
  restoreJobs(jobs: PersistedJobLike[]): void {
    for (const job of jobs) {
      if (this.jobs.has(job.id)) continue;
      let resolve!: (value: unknown) => void;
      let reject!: (error: Error) => void;
      // The promise is intentionally never settled for restored records
      // until a retry runs them; callers observe them via snapshots.
      void new Promise<unknown>((nextResolve, nextReject) => { resolve = nextResolve; reject = nextReject; });
      const record: JobRecord<unknown> = {
        snapshot: { id: job.id, kind: job.kind, state: job.state, progress: job.progress, error: job.error, errorCode: job.errorCode },
        resolve,
        reject,
        descriptor: job.descriptor,
        restored: true,
      };
      this.jobs.set(job.id, record);
      this.emit(record.snapshot);
    }
  }

  /** Attach a runner to a restored job and queue it again. Returns
   * false when the id is unknown or the job is not a restored one. */
  retryRestored<T>(id: string, run: (signal: AbortSignal, report: (progress: number) => void) => Promise<T>): { promise: Promise<T> } | null {
    const record = this.jobs.get(id);
    if (!record || !record.restored) return null;
    let resolve!: (value: T) => void;
    let reject!: (error: Error) => void;
    const promise = new Promise<T>((nextResolve, nextReject) => { resolve = nextResolve; reject = nextReject; });
    record.run = run as JobRecord<unknown>["run"];
    record.resolve = resolve as (value: unknown) => void;
    record.reject = reject;
    record.restored = false;
    record.snapshot.state = "queued";
    record.snapshot.progress = 0;
    record.snapshot.error = undefined;
    record.snapshot.errorCode = undefined;
    this.emit(record.snapshot);
    void this.pump();
    return { promise };
  }

  getSnapshot(id: string): MediaJobSnapshot | undefined {
    return this.jobs.get(id)?.snapshot;
  }

  cancel(id: string): void {
    const record = this.jobs.get(id);
    if (!record || record.snapshot.state === "completed" || record.snapshot.state === "failed" || record.snapshot.state === "cancelled") return;
    record.snapshot.state = "cancelled";
    record.controller?.abort();
    const error = new MediaJobError("cancelled", "Media job cancelled");
    record.snapshot.error = error.message;
    record.snapshot.errorCode = error.code;
    record.reject(error);
    this.emit(record.snapshot);
    void this.pump();
  }

  private async pump(): Promise<void> {
    if (this.running) return;
    const next = [...this.jobs.values()].find((record) => record.snapshot.state === "queued" && record.run);
    if (!next || !next.run) return;
    this.running = true;
    next.snapshot.state = "running";
    next.controller = new AbortController();
    this.emit(next.snapshot);
    try {
      const value = await next.run(next.controller.signal, (progress) => {
        next.snapshot.progress = Math.max(0, Math.min(1, progress));
        this.emit(next.snapshot);
      });
      if (!next.controller.signal.aborted) {
        next.snapshot.state = "completed";
        next.snapshot.progress = 1;
        next.resolve(value);
        this.emit(next.snapshot);
      }
    } catch (error) {
      if (!next.controller.signal.aborted) {
        next.snapshot.state = "failed";
        const normalized = normalizeMediaJobError(error);
        next.snapshot.error = normalized.message;
        next.snapshot.errorCode = normalized.code;
        next.reject(normalized);
        this.emit(next.snapshot);
      }
    } finally {
      this.running = false;
      void this.pump();
    }
  }

  private emit(snapshot: MediaJobSnapshot): void {
    const immutable = { ...snapshot };
    this.listeners.forEach((listener) => listener(immutable));
    this.onPersist?.(this.getPersistedJobs());
  }
}

function normalizeMediaJobError(error: unknown): MediaJobError {
  if (error instanceof MediaJobError) return error;
  if (isNativeMediaErrorEnvelope(error)) {
    const code = error.code === "cancelled" ? "cancelled" : error.code === "unavailable" ? "native_unavailable" : error.code === "proxy_failed" ? "native_proxy_failed" : error.code === "export_failed" ? "native_export_failed" : error.code === "storage" ? "storage_unavailable" : "unknown";
    return new MediaJobError(code, error.message, error.recoverable);
  }
  const message = error instanceof Error ? error.message : "Media job failed";
  const lower = message.toLowerCase();
  if (lower.includes("native") && (lower.includes("unavailable") || lower.includes("not compiled"))) return new MediaJobError("native_unavailable", message);
  if (lower.includes("proxy")) return new MediaJobError("native_proxy_failed", message);
  if (lower.includes("export")) return new MediaJobError("native_export_failed", message);
  if (lower.includes("storage") || lower.includes("disk")) return new MediaJobError("storage_unavailable", message);
  return new MediaJobError("unknown", message);
}

function isNativeMediaErrorEnvelope(error: unknown): error is { domain: "AVIRAMediaCore"; code: "cancelled" | "unavailable" | "proxy_failed" | "preview_failed" | "export_failed" | "storage" | "unknown"; message: string; recoverable: boolean } {
  if (!error || typeof error !== "object") return false;
  const candidate = error as Record<string, unknown>;
  return candidate.domain === "AVIRAMediaCore" && typeof candidate.code === "string" && typeof candidate.message === "string" && typeof candidate.recoverable === "boolean";
}
