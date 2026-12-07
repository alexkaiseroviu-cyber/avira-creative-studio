import { describe, expect, it } from "vitest";
import { MediaJobError, MediaJobQueue } from "../features/media/job-queue";

const tick = () => new Promise((resolve) => setTimeout(resolve, 5));

describe("A.V.I.R.A. media job queue", () => {
  it("runs queued jobs sequentially and reports completion", async () => {
    const queue = new MediaJobQueue();
    const order: string[] = [];
    const first = queue.enqueue("preview", async (_signal, report) => { order.push("first-start"); report(0.5); await tick(); order.push("first-end"); return "one"; });
    const second = queue.enqueue("export", async () => { order.push("second-start"); return "two"; });
    await expect(first.promise).resolves.toBe("one");
    await expect(second.promise).resolves.toBe("two");
    expect(order).toEqual(["first-start", "first-end", "second-start"]);
    expect(queue.getSnapshot(first.id)?.state).toBe("completed");
  });

  it("cancels a queued job before it starts", async () => {
    const queue = new MediaJobQueue();
    const blocker = queue.enqueue("preview", async () => { await tick(); return "done"; });
    const cancelled = queue.enqueue("export", async () => "should not run");
    cancelled.cancel();
    await expect(cancelled.promise).rejects.toThrow("cancelled");
    await expect(blocker.promise).resolves.toBe("done");
    expect(queue.getSnapshot(cancelled.id)?.state).toBe("cancelled");
  });

  it("cancels an active job through its abort signal", async () => {
    const queue = new MediaJobQueue();
    const active = queue.enqueue("preview", (signal) => new Promise<string>((resolve, reject) => {
      signal.addEventListener("abort", () => reject(new Error("aborted")), { once: true });
    }));
    await tick();
    expect(queue.getSnapshot(active.id)?.state).toBe("running");
    active.cancel();
    await expect(active.promise).rejects.toThrow("cancelled");
    expect(queue.getSnapshot(active.id)?.state).toBe("cancelled");
  });

  it("cancelling a proxy job does not cancel an export job (Phase 0 domain isolation)", async () => {
    const queue = new MediaJobQueue();
    const proxy = queue.enqueue("proxy", (signal) => new Promise<string>((_resolve, reject) => {
      signal.addEventListener("abort", () => reject(new Error("aborted")), { once: true });
    }));
    const exported = queue.enqueue("export", async () => "export-result");
    await tick();
    expect(queue.getSnapshot(proxy.id)?.state).toBe("running");
    proxy.cancel();
    await expect(proxy.promise).rejects.toThrow("cancelled");
    await expect(exported.promise).resolves.toBe("export-result");
    expect(queue.getSnapshot(exported.id)?.state).toBe("completed");
  });

  it("cancelling an export job does not cancel a queued proxy job (Phase 0 domain isolation)", async () => {
    const queue = new MediaJobQueue();
    const blocker = queue.enqueue("preview", async () => { await tick(); return "done"; });
    const cancelledExport = queue.enqueue("export", async () => "should not run");
    const proxy = queue.enqueue("proxy", async () => "proxy-result");
    cancelledExport.cancel();
    await expect(cancelledExport.promise).rejects.toThrow("cancelled");
    await expect(blocker.promise).resolves.toBe("done");
    await expect(proxy.promise).resolves.toBe("proxy-result");
    expect(queue.getSnapshot(proxy.id)?.state).toBe("completed");
  });

  it("records structured native export failures", async () => {
    const queue = new MediaJobQueue();
    const failed = queue.enqueue("export", async () => { throw new MediaJobError("native_export_failed", "Encoder rejected the output settings"); });
    await expect(failed.promise).rejects.toMatchObject({ code: "native_export_failed" });
    expect(queue.getSnapshot(failed.id)).toMatchObject({ state: "failed", errorCode: "native_export_failed" });
  });

  it("normalizes structured native proxy error envelopes", async () => {
    const queue = new MediaJobQueue();
    const failed = queue.enqueue("proxy", async () => {
      throw { domain: "AVIRAMediaCore", code: "proxy_failed", message: "Proxy encoder could not write the output", recoverable: true };
    });
    await expect(failed.promise).rejects.toMatchObject({ code: "native_proxy_failed", recoverable: true });
    expect(queue.getSnapshot(failed.id)).toMatchObject({ state: "failed", errorCode: "native_proxy_failed" });
  });
});
