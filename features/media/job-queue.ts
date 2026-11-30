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
  run: (signal: AbortSignal, report: (progress: number) => void) => Promise<T>;
  resolve: (value: T) => void;
  reject: (error: Error) => void;
  controller?: AbortController;
};

export class MediaJobQueue {
  private readonly jobs = new Map<string, JobRecord<unknown>>();
  private readonly listeners = new Set<(snapshot: MediaJobSnapshot) => void>();
  private running = false;

  subscribe(listener: (snapshot: MediaJobSnapshot) => void): () => void {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  }

  enqueue<T>(kind: MediaJobKind, run: (signal: AbortSignal, report: (progress: number) => void) => Promise<T>): { id: string; promise: Promise<T>; cancel: () => void } {
    const id = `media-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
    let resolve!: (value: T) => void;
    let reject!: (error: Error) => void;
    const promise = new Promise<T>((nextResolve, nextReject) => { resolve = nextResolve; reject = nextReject; });
    const record: JobRecord<T> = { snapshot: { id, kind, state: "queued", progress: 0 }, run, resolve, reject };
    this.jobs.set(id, record as JobRecord<unknown>);
    this.emit(record.snapshot);
    void this.pump();
    return { id, promise, cancel: () => this.cancel(id) };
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
    const next = [...this.jobs.values()].find((record) => record.snapshot.state === "queued");
    if (!next) return;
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
