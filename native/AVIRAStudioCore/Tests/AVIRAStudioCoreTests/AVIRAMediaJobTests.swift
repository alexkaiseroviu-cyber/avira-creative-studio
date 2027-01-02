import Foundation
import XCTest
@testable import AVIRAStudioCore

private final class AtomicFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false

    func set() {
        lock.lock()
        stored = true
        lock.unlock()
    }

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

private final class ConcurrencyTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    private var peak = 0

    func enter() {
        lock.lock()
        active += 1
        peak = max(peak, active)
        lock.unlock()
    }

    func leave() {
        lock.lock()
        active -= 1
        lock.unlock()
    }

    var maximumActive: Int {
        lock.lock()
        defer { lock.unlock() }
        return peak
    }
}

final class AVIRAMediaJobTests: XCTestCase {
    func testPersistedJobsEncodeDecodeAndHonestRestartRecovery() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let jobs = [
            AVIRAMediaJobSnapshot(id: "job-running", kind: .proxy, state: .running, progress: 0.6, descriptor: AVIRAMediaJobDescriptor(assetID: "asset_1", preset: "light"), updatedAt: date),
            AVIRAMediaJobSnapshot(id: "job-queued", kind: .export, state: .queued, progress: 0, descriptor: AVIRAMediaJobDescriptor(name: "Cut.mov"), updatedAt: date),
            AVIRAMediaJobSnapshot(id: "job-done", kind: .proxy, state: .completed, progress: 1, updatedAt: date),
            AVIRAMediaJobSnapshot(id: "job-cancelled", kind: .preview, state: .cancelled, progress: 0.2, updatedAt: date),
            AVIRAMediaJobSnapshot(id: "job-failed", kind: .proxy, state: .failed, progress: 0.1, error: "Encoder failed", errorCode: .nativeProxyFailed, updatedAt: date),
        ]
        let data = try AVIRAPersistedMediaJobs.encode(jobs)
        let decoded = AVIRAPersistedMediaJobs.decode(data)
        XCTAssertEqual(decoded, jobs)
        XCTAssertEqual(AVIRAPersistedMediaJobs.decode(Data("not json".utf8)), [])

        let restored = AVIRAPersistedMediaJobs.restorable(decoded)
        XCTAssertEqual(Set(restored.map(\.id)), Set(["job-running", "job-queued", "job-failed"]))
        let interrupted = try XCTUnwrap(restored.first { $0.id == "job-running" })
        XCTAssertEqual(interrupted.state, .failed)
        XCTAssertEqual(interrupted.progress, 0)
        XCTAssertEqual(interrupted.error, AVIRAPersistedMediaJobs.interruptionMessage)
        XCTAssertEqual(interrupted.errorCode, .unknown)
        XCTAssertEqual(interrupted.descriptor.assetID, "asset_1")
        XCTAssertEqual(interrupted.descriptor.preset, "light")
    }

    func testQueueRunsSeriallyAndReportsClampedProgress() async throws {
        let queue = AVIRAMediaJobQueue()
        let tracker = ConcurrencyTracker()

        let first = await queue.enqueue(kind: .proxy, descriptor: AVIRAMediaJobDescriptor(assetID: "a")) { context in
            tracker.enter()
            defer { tracker.leave() }
            context.report(-1)
            context.report(0.25)
            try await Task.sleep(nanoseconds: 20_000_000)
            context.report(42)
            context.report(0.75)
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let second = await queue.enqueue(kind: .export) { _ in
            tracker.enter()
            defer { tracker.leave() }
            try await Task.sleep(nanoseconds: 5_000_000)
        }

        try await queue.waitForCompletion(id: first.id)
        try await queue.waitForCompletion(id: second.id)

        let snapshots = await queue.snapshots()
        XCTAssertEqual(snapshots.count, 2)
        XCTAssertTrue(snapshots.allSatisfy { $0.state == .completed && $0.progress == 1 })
        XCTAssertEqual(tracker.maximumActive, 1)
    }

    func testCancelStopsRunningAndQueuedJobs() async throws {
        let queue = AVIRAMediaJobQueue()
        let first = await queue.enqueue(kind: .proxy) { context in
            while !(await context.isCancelled()) {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            throw AVIRAMediaJobError.cancelled
        }
        let second = await queue.enqueue(kind: .proxy) { _ in
            try await Task.sleep(nanoseconds: 5_000_000)
        }

        try await Task.sleep(nanoseconds: 20_000_000)
        await queue.cancel(id: first.id)

        do {
            try await queue.waitForCompletion(id: first.id)
            XCTFail("A cancelled job must not complete successfully.")
        } catch AVIRAMediaJobError.cancelled {
            // Expected.
        }
        try await queue.waitForCompletion(id: second.id)

        let firstSnapshot = await queue.snapshot(id: first.id)
        let secondSnapshot = await queue.snapshot(id: second.id)
        XCTAssertEqual(firstSnapshot?.state, .cancelled)
        XCTAssertEqual(firstSnapshot?.errorCode, .cancelled)
        XCTAssertEqual(secondSnapshot?.state, .completed)
    }

    func testRestoredJobsNeverAutoRunUntilExplicitRetry() async throws {
        let queue = AVIRAMediaJobQueue()
        let persisted = [
            AVIRAMediaJobSnapshot(id: "restored-queued", kind: .proxy, state: .queued, descriptor: AVIRAMediaJobDescriptor(assetID: "asset_1", preset: "light")),
            AVIRAMediaJobSnapshot(id: "restored-running", kind: .proxy, state: .running, progress: 0.4, descriptor: AVIRAMediaJobDescriptor(assetID: "asset_2")),
            AVIRAMediaJobSnapshot(id: "restored-done", kind: .proxy, state: .completed, progress: 1),
        ]
        await queue.restore(persisted)
        try await Task.sleep(nanoseconds: 30_000_000)

        let restored = await queue.snapshots()
        XCTAssertEqual(Set(restored.map(\.id)), Set(["restored-queued", "restored-running"]))
        XCTAssertEqual(restored.first { $0.id == "restored-running" }?.state, .failed)

        let ran = AtomicFlag()
        let retried = await queue.retryRestored(id: "restored-queued") { _ in
            ran.set()
        }
        XCTAssertTrue(retried)
        try await queue.waitForCompletion(id: "restored-queued")
        XCTAssertTrue(ran.value)
        let retriedSnapshot = await queue.snapshot(id: "restored-queued")
        XCTAssertEqual(retriedSnapshot?.state, .completed)

        let retryUnknown = await queue.retryRestored(id: "restored-done") { _ in }
        XCTAssertFalse(retryUnknown)
    }

    func testFailureNormalizationPreservesErrorCodes() async throws {
        let queue = AVIRAMediaJobQueue()
        let job = await queue.enqueue(kind: .proxy) { _ in
            throw NSError(domain: "AVIRA", code: 1, userInfo: [NSLocalizedDescriptionKey: "Proxy encoder failed"])
        }
        do {
            try await queue.waitForCompletion(id: job.id)
            XCTFail("A failing runner must surface its error.")
        } catch let error as AVIRAMediaJobError {
            XCTAssertEqual(error, .failed(code: .nativeProxyFailed, message: "Proxy encoder failed"))
        }
        let snapshot = await queue.snapshot(id: job.id)
        XCTAssertEqual(snapshot?.state, .failed)
        XCTAssertEqual(snapshot?.errorCode, .nativeProxyFailed)
    }
}
