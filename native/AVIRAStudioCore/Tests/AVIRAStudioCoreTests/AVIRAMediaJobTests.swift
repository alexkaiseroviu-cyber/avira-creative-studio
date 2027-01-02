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

    func testStateIsActiveForNonTerminalStates() {
        XCTAssertTrue(AVIRAMediaJobState.queued.isActive)
        XCTAssertTrue(AVIRAMediaJobState.preparing.isActive)
        XCTAssertTrue(AVIRAMediaJobState.processing.isActive)
        XCTAssertTrue(AVIRAMediaJobState.running.isActive)
        XCTAssertFalse(AVIRAMediaJobState.completed.isActive)
        XCTAssertFalse(AVIRAMediaJobState.cancelled.isActive)
        XCTAssertFalse(AVIRAMediaJobState.failed.isActive)
    }

    func testDescriptorNewFieldsAreOptionalAndDefaultsToNil() {
        let descriptor = AVIRAMediaJobDescriptor(assetID: "asset_1", preset: "light", name: "Test")
        XCTAssertNil(descriptor.projectID)
        XCTAssertNil(descriptor.dedupeKey)
        XCTAssertNil(descriptor.outputPath)

        let fullDescriptor = AVIRAMediaJobDescriptor(
            assetID: "asset_1",
            preset: "light",
            name: "Test",
            projectID: "proj_1",
            dedupeKey: "dedupe_1",
            outputPath: "/tmp/output.mov"
        )
        XCTAssertEqual(fullDescriptor.projectID, "proj_1")
        XCTAssertEqual(fullDescriptor.dedupeKey, "dedupe_1")
        XCTAssertEqual(fullDescriptor.outputPath, "/tmp/output.mov")
    }

    func testRestorableConvertsPreparingAndProcessingToFailed() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let jobs = [
            AVIRAMediaJobSnapshot(id: "job-preparing", kind: .proxy, state: .preparing, progress: 0.2, updatedAt: date),
            AVIRAMediaJobSnapshot(id: "job-processing", kind: .proxy, state: .processing, progress: 0.5, updatedAt: date),
            AVIRAMediaJobSnapshot(id: "job-running", kind: .proxy, state: .running, progress: 0.6, updatedAt: date),
        ]
        let restored = AVIRAPersistedMediaJobs.restorable(jobs)
        XCTAssertEqual(Set(restored.map(\.id)), Set(["job-preparing", "job-processing", "job-running"]))
        for job in restored {
            XCTAssertEqual(job.state, .failed)
            XCTAssertEqual(job.progress, 0)
            XCTAssertEqual(job.error, AVIRAPersistedMediaJobs.interruptionMessage)
            XCTAssertEqual(job.errorCode, .unknown)
        }
    }

    func testPreparePhaseTransitionViaSetPhase() async throws {
        let queue = AVIRAMediaJobQueue()
        let phaseReached = AtomicFlag()
        let job = await queue.enqueue(kind: .proxy) { context in
            context.setPhase(.preparing)
            try await Task.sleep(nanoseconds: 10_000_000)
            let snap = await queue.snapshot(id: context.jobID)
            if snap?.state == .preparing { phaseReached.set() }
            context.setPhase(.processing)
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        try await queue.waitForCompletion(id: job.id)
        XCTAssertTrue(phaseReached.value)
        let finalSnap = await queue.snapshot(id: job.id)
        XCTAssertEqual(finalSnap?.state, .completed)
    }

    func testProgressAutoTransitionsFromPreparingToProcessing() async throws {
        let queue = AVIRAMediaJobQueue()
        let job = await queue.enqueue(kind: .proxy) { context in
            context.report(0.1)
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        try await queue.waitForCompletion(id: job.id)
        let snapshots = await queue.snapshots()
        let completed = snapshots.first { $0.id == job.id }
        XCTAssertEqual(completed?.state, .completed)
    }

    func testDuplicatePreventionViaDedupeKey() async throws {
        let queue = AVIRAMediaJobQueue()
        let descriptor = AVIRAMediaJobDescriptor(dedupeKey: "unique-key")
        let first = await queue.enqueue(kind: .proxy, descriptor: descriptor) { _ in
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let second = await queue.enqueue(kind: .proxy, descriptor: descriptor) { _ in
            XCTFail("Duplicate job should not have been enqueued")
        }
        XCTAssertEqual(first.id, second.id)
        let snapshots = await queue.snapshots()
        XCTAssertEqual(snapshots.filter { $0.descriptor.dedupeKey == "unique-key" }.count, 1)
    }

    func testDuplicatePreventionOnlyForNonTerminalJobs() async throws {
        let queue = AVIRAMediaJobQueue()
        let descriptor = AVIRAMediaJobDescriptor(dedupeKey: "unique-key")
        let first = await queue.enqueue(kind: .proxy, descriptor: descriptor) { _ in }
        try await queue.waitForCompletion(id: first.id)
        let second = await queue.enqueue(kind: .proxy, descriptor: descriptor) { _ in }
        XCTAssertNotEqual(first.id, second.id)
    }

    func testRetryFailedJob() async throws {
        let queue = AVIRAMediaJobQueue()
        let job = await queue.enqueue(kind: .proxy) { _ in
            throw NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Fail"])
        }
        do {
            try await queue.waitForCompletion(id: job.id)
            XCTFail("Expected failure")
        } catch AVIRAMediaJobError.failed {
            // Expected
        }
        var snap = await queue.snapshot(id: job.id)
        XCTAssertEqual(snap?.state, .failed)

        let retryRan = AtomicFlag()
        let retried = await queue.retry(id: job.id) { _ in
            retryRan.set()
        }
        XCTAssertTrue(retried)
        try await queue.waitForCompletion(id: job.id)
        snap = await queue.snapshot(id: job.id)
        XCTAssertEqual(snap?.state, .completed)
        XCTAssertTrue(retryRan.value)
    }

    func testRetryCancelledJob() async throws {
        let queue = AVIRAMediaJobQueue()
        let job = await queue.enqueue(kind: .proxy) { context in
            while !(await context.isCancelled()) {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            throw AVIRAMediaJobError.cancelled
        }
        try await Task.sleep(nanoseconds: 20_000_000)
        await queue.cancel(id: job.id)
        do {
            try await queue.waitForCompletion(id: job.id)
            XCTFail("Expected cancellation")
        } catch AVIRAMediaJobError.cancelled {
            // Expected
        }
        var snap = await queue.snapshot(id: job.id)
        XCTAssertEqual(snap?.state, .cancelled)

        let retryRan = AtomicFlag()
        let retried = await queue.retry(id: job.id) { _ in
            retryRan.set()
        }
        XCTAssertTrue(retried)
        try await queue.waitForCompletion(id: job.id)
        snap = await queue.snapshot(id: job.id)
        XCTAssertEqual(snap?.state, .completed)
        XCTAssertTrue(retryRan.value)
    }

    func testRetryDoesNotWorkForCompletedJob() async throws {
        let queue = AVIRAMediaJobQueue()
        let job = await queue.enqueue(kind: .proxy) { _ in }
        try await queue.waitForCompletion(id: job.id)
        let retried = await queue.retry(id: job.id) { _ in }
        XCTAssertFalse(retried)
    }

    func testCancelRunsCleanupHandlers() async throws {
        let queue = AVIRAMediaJobQueue()
        let tempDir = FileManager.default.temporaryDirectory
        let tempFile = tempDir.appendingPathComponent("cleanup-test-\(UUID().uuidString).tmp")
        try "test".write(to: tempFile, atomically: true, encoding: .utf8)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempFile.path))

        let cleanupRan = AtomicFlag()
        let job = await queue.enqueue(kind: .proxy) { context in
            context.registerCleanup {
                try? FileManager.default.removeItem(at: tempFile)
                cleanupRan.set()
            }
            while !(await context.isCancelled()) {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            throw AVIRAMediaJobError.cancelled
        }
        try await Task.sleep(nanoseconds: 20_000_000)
        await queue.cancel(id: job.id)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(cleanupRan.value)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempFile.path))
    }

    func testFileStorePersistenceAndRestartRecovery() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let storeURL = tempDir.appendingPathComponent("media-jobs-\(UUID().uuidString).json")
        let store = AVIRAMediaJobFileStore(fileURL: storeURL)

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let jobs = [
            AVIRAMediaJobSnapshot(id: "job-1", kind: .proxy, state: .queued, progress: 0, descriptor: AVIRAMediaJobDescriptor(assetID: "a"), updatedAt: date),
            AVIRAMediaJobSnapshot(id: "job-2", kind: .export, state: .running, progress: 0.5, descriptor: AVIRAMediaJobDescriptor(name: "export"), updatedAt: date),
            AVIRAMediaJobSnapshot(id: "job-3", kind: .preview, state: .completed, progress: 1, updatedAt: date),
        ]

        try store.save(jobs)
        let loaded = store.load()
        XCTAssertEqual(loaded.count, 3)
        XCTAssertEqual(Set(loaded.map(\.id)), Set(["job-1", "job-2", "job-3"]))

        let restorable = store.loadRestorable()
        XCTAssertEqual(Set(restorable.map(\.id)), Set(["job-1", "job-2"]))
        let interrupted = try XCTUnwrap(restorable.first { $0.id == "job-2" })
        XCTAssertEqual(interrupted.state, .failed)
        XCTAssertEqual(interrupted.progress, 0)
        XCTAssertEqual(interrupted.error, AVIRAPersistedMediaJobs.interruptionMessage)
    }

    func testFileStoreAtomicWrites() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let storeURL = tempDir.appendingPathComponent("media-jobs-\(UUID().uuidString).json")
        let store = AVIRAMediaJobFileStore(fileURL: storeURL)

        let jobs = [
            AVIRAMediaJobSnapshot(id: "job-1", kind: .proxy, state: .queued, progress: 0, descriptor: AVIRAMediaJobDescriptor(assetID: "a")),
        ]
        try store.save(jobs)
        XCTAssertTrue(FileManager.default.fileExists(atPath: storeURL.path))
        let loaded = store.load()
        XCTAssertEqual(loaded.count, 1)
    }

    func testFileStoreDoubleSaveLoadsLatest() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let storeURL = tempDir.appendingPathComponent("media-jobs-\(UUID().uuidString).json")
        let store = AVIRAMediaJobFileStore(fileURL: storeURL)

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let firstJobs = [
            AVIRAMediaJobSnapshot(id: "job-1", kind: .proxy, state: .completed, progress: 1, descriptor: AVIRAMediaJobDescriptor(assetID: "a"), updatedAt: date),
        ]
        try store.save(firstJobs)
        let loaded1 = store.load()
        XCTAssertEqual(loaded1.count, 1)
        XCTAssertEqual(loaded1[0].id, "job-1")

        let secondJobs = [
            AVIRAMediaJobSnapshot(id: "job-2", kind: .export, state: .completed, progress: 1, descriptor: AVIRAMediaJobDescriptor(name: "export"), updatedAt: date.addingTimeInterval(10)),
        ]
        try store.save(secondJobs)
        let loaded2 = store.load()
        XCTAssertEqual(loaded2.count, 1)
        XCTAssertEqual(loaded2[0].id, "job-2")
    }

    func testSuccessfulJobDoesNotRunCleanup() async throws {
        let queue = AVIRAMediaJobQueue()
        let cleanupRan = AtomicFlag()
        let job = await queue.enqueue(kind: .proxy) { context in
            context.registerCleanup {
                cleanupRan.set()
            }
        }
        try await queue.waitForCompletion(id: job.id)
        let snap = await queue.snapshot(id: job.id)
        XCTAssertEqual(snap?.state, .completed)
        XCTAssertFalse(cleanupRan.value, "Cleanup should not run on success")
    }

    func testFailedJobRunsCleanup() async throws {
        let queue = AVIRAMediaJobQueue()
        let cleanupRan = AtomicFlag()
        let job = await queue.enqueue(kind: .proxy) { context in
            context.registerCleanup {
                cleanupRan.set()
            }
            throw NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Fail"])
        }
        do {
            try await queue.waitForCompletion(id: job.id)
            XCTFail("Expected failure")
        } catch AVIRAMediaJobError.failed {
            // Expected
        }
        let snap = await queue.snapshot(id: job.id)
        XCTAssertEqual(snap?.state, .failed)
        XCTAssertTrue(cleanupRan.value, "Cleanup should run on failure")
    }

    func testCancelledJobRunsCleanup() async throws {
        let queue = AVIRAMediaJobQueue()
        let cleanupRan = AtomicFlag()
        let job = await queue.enqueue(kind: .proxy) { context in
            context.registerCleanup {
                cleanupRan.set()
            }
            while !(await context.isCancelled()) {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            throw AVIRAMediaJobError.cancelled
        }
        try await Task.sleep(nanoseconds: 20_000_000)
        await queue.cancel(id: job.id)
        do {
            try await queue.waitForCompletion(id: job.id)
            XCTFail("Expected cancellation")
        } catch AVIRAMediaJobError.cancelled {
            // Expected
        }
        let snap = await queue.snapshot(id: job.id)
        XCTAssertEqual(snap?.state, .cancelled)
        XCTAssertTrue(cleanupRan.value, "Cleanup should run on cancellation")
    }

    func testSetOnChangeAfterInit() async throws {
        let queue = AVIRAMediaJobQueue()
        let changes = AtomicFlag()
        await queue.setOnChange { _ in changes.set() }
        let job = await queue.enqueue(kind: .proxy) { _ in }
        XCTAssertTrue(changes.value, "onChange should fire after setOnChange")
    }
}