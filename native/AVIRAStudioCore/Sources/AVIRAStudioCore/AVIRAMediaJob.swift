import Foundation

/// Work that the native Assets and export surfaces queue and persist across
/// launches. Mirrors `features/media/job-queue.ts` so retry and recovery stay
/// honest: a job interrupted by an app restart is reported as failed, never
/// silently resumed.
public enum AVIRAMediaJobKind: String, Codable, CaseIterable, Sendable {
    case preview
    case export
    case proxy
}

public enum AVIRAMediaJobState: String, Codable, Sendable {
    case queued
    case preparing
    case processing
    case running
    case completed
    case cancelled
    case failed

    public var isTerminal: Bool {
        self == .completed || self == .cancelled || self == .failed
    }

    public var isActive: Bool {
        self == .queued || self == .preparing || self == .processing || self == .running
    }
}

public enum AVIRAMediaJobErrorCode: String, Codable, Sendable {
    case cancelled
    case nativeUnavailable = "native_unavailable"
    case nativeExportFailed = "native_export_failed"
    case nativeProxyFailed = "native_proxy_failed"
    case storageUnavailable = "storage_unavailable"
    case unknown
}

/// Serializable job descriptor: enough information to rebuild a runner for an
/// interrupted job when the user chooses to retry it.
public struct AVIRAMediaJobDescriptor: Codable, Equatable, Sendable {
    public var assetID: String?
    public var preset: String?
    public var name: String?
    public var projectID: String?
    public var dedupeKey: String?
    public var outputPath: String?

    public init(
        assetID: String? = nil,
        preset: String? = nil,
        name: String? = nil,
        projectID: String? = nil,
        dedupeKey: String? = nil,
        outputPath: String? = nil
    ) {
        self.assetID = assetID
        self.preset = preset
        self.name = name
        self.projectID = projectID
        self.dedupeKey = dedupeKey
        self.outputPath = outputPath
    }
}

/// Observable state of a media job, safe to publish to SwiftUI.
public struct AVIRAMediaJobSnapshot: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let kind: AVIRAMediaJobKind
    public var state: AVIRAMediaJobState
    public var progress: Double
    public var error: String?
    public var errorCode: AVIRAMediaJobErrorCode?
    public var descriptor: AVIRAMediaJobDescriptor
    public var updatedAt: Date

    public init(
        id: String,
        kind: AVIRAMediaJobKind,
        state: AVIRAMediaJobState = .queued,
        progress: Double = 0,
        error: String? = nil,
        errorCode: AVIRAMediaJobErrorCode? = nil,
        descriptor: AVIRAMediaJobDescriptor = AVIRAMediaJobDescriptor(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.state = state
        self.progress = Self.clamped(progress)
        self.error = error
        self.errorCode = errorCode
        self.descriptor = descriptor
        self.updatedAt = updatedAt
    }

    public static func clamped(_ progress: Double) -> Double {
        guard progress.isFinite else { return 0 }
        return min(1, max(0, progress))
    }
}

/// Versioned, tolerant persistence envelope for media jobs.
///
/// Only descriptors persist; runner closures die with the process. `restorable`
/// converts in-flight work into an honest interrupted state so the UI can offer
/// an explicit retry instead of pretending a native operation survived.
public enum AVIRAPersistedMediaJobs {
    public static let storageKey = "avira.mediaJobs.v1"
    public static let interruptionMessage = "Interrupted by an app restart. The media job did not finish; retry when ready."

    public struct Envelope: Codable, Sendable {
        public var version: Int
        public var jobs: [AVIRAMediaJobSnapshot]
    }

    public static func encode(_ jobs: [AVIRAMediaJobSnapshot]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(Envelope(version: 1, jobs: jobs))
    }

    /// Returns an empty list for corrupt or future-version payloads instead of
    /// breaking the media library.
    public static func decode(_ data: Data) -> [AVIRAMediaJobSnapshot] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let envelope = try? decoder.decode(Envelope.self, from: data), envelope.version == 1 else {
            return []
        }
        return envelope.jobs.filter { !$0.id.isEmpty }
    }

    public static func restorable(_ jobs: [AVIRAMediaJobSnapshot]) -> [AVIRAMediaJobSnapshot] {
        jobs.compactMap { job in
            guard !job.id.isEmpty else { return nil }
            switch job.state {
            case .completed, .cancelled:
                return nil
            case .preparing, .processing, .running:
                var interrupted = job
                interrupted.state = .failed
                interrupted.progress = 0
                interrupted.error = interruptionMessage
                interrupted.errorCode = .unknown
                return interrupted
            case .queued, .failed:
                return job
            }
        }
    }
}

public enum AVIRAMediaJobError: Error, Equatable, Sendable {
    case cancelled
    case failed(code: AVIRAMediaJobErrorCode, message: String)
}

/// Serial native media job queue with progress, cancellation, persistence,
/// and explicit retry of restored jobs.
///
/// At most one runner executes at a time because proxy/export encoders share
/// limited hardware resources. Restored jobs never run automatically; they
/// must be retried with a fresh runner via `retry(id:run:)`.
public actor AVIRAMediaJobQueue {
    public typealias Runner = @Sendable (RunnerContext) async throws -> Void

    public struct RunnerContext: Sendable {
        public let jobID: String
        public let descriptor: AVIRAMediaJobDescriptor
        public let report: @Sendable (Double) -> Void
        public let isCancelled: @Sendable () async -> Bool
        public let setPhase: @Sendable (AVIRAMediaJobState) -> Void
        public let registerCleanup: @Sendable (@escaping @Sendable () async -> Void) -> Void
    }

    private final class CleanupBox: @unchecked Sendable {
        private let lock = NSLock()
        private var handlers: [@Sendable () async -> Void] = []

        /// nil: still running, handler stored. non-nil: job already ended
        /// unsuccessfully, caller must run the returned handler.
        private var closedForCleanup = false
        private var closedKeepingFiles = false

        func appendOrTakeIfClosed(_ handler: @escaping @Sendable () async -> Void) -> (@Sendable () async -> Void)? {
            lock.lock()
            defer { lock.unlock() }
            if closedForCleanup { return handler }
            if closedKeepingFiles { return nil }
            handlers.append(handler)
            return nil
        }

        /// Ends registration. When runHandlers is true the pending handlers are
        /// returned for execution; otherwise they are discarded (success).
        func close(runHandlers: Bool) -> [@Sendable () async -> Void] {
            lock.lock()
            defer { lock.unlock() }
            if runHandlers { closedForCleanup = true } else { closedKeepingFiles = true }
            let result = handlers
            handlers = []
            return runHandlers ? result : []
        }
    }

    private struct Entry {
        var snapshot: AVIRAMediaJobSnapshot
        var runner: Runner?
        var task: Task<Void, Never>?
        var waiters: [CheckedContinuation<Void, Error>] = []
        var isRestored: Bool
        var cleanupBox = CleanupBox()
        var attempt = 0
    }

    private var entries: [String: Entry] = [:]
    private var runningJobID: String?
    private var onChange: (@Sendable ([AVIRAMediaJobSnapshot]) -> Void)?

    public init(onChange: (@Sendable ([AVIRAMediaJobSnapshot]) -> Void)? = nil) {
        self.onChange = onChange
    }

    public func setOnChange(_ handler: @escaping @Sendable ([AVIRAMediaJobSnapshot]) -> Void) {
        onChange = handler
    }

    /// Snapshots in descending update order, newest first.
    public func snapshots() -> [AVIRAMediaJobSnapshot] {
        entries.values.map(\.snapshot).sorted { $0.updatedAt > $1.updatedAt || ($0.updatedAt == $1.updatedAt && $0.id > $1.id) }
    }

    public func snapshot(id: String) -> AVIRAMediaJobSnapshot? {
        entries[id]?.snapshot
    }

    @discardableResult
    public func enqueue(
        kind: AVIRAMediaJobKind,
        descriptor: AVIRAMediaJobDescriptor = AVIRAMediaJobDescriptor(),
        run: @escaping Runner
    ) -> AVIRAMediaJobSnapshot {
        if let dedupeKey = descriptor.dedupeKey, !dedupeKey.isEmpty {
            for entry in entries.values where !entry.snapshot.state.isTerminal {
                if entry.snapshot.descriptor.dedupeKey == dedupeKey {
                    return entry.snapshot
                }
            }
        }
        let id = "media-\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(6).lowercased())"
        let snapshot = AVIRAMediaJobSnapshot(id: id, kind: kind, descriptor: descriptor)
        entries[id] = Entry(snapshot: snapshot, runner: run, isRestored: false)
        emit()
        pump()
        return snapshot
    }

    /// Suspends until the job reaches a terminal state. Terminal jobs resolve
    /// immediately; a failed or cancelled job throws `AVIRAMediaJobError`.
    public func waitForCompletion(id: String) async throws {
        guard let entry = entries[id] else {
            throw AVIRAMediaJobError.failed(code: .unknown, message: "Media job no longer exists.")
        }
        if entry.snapshot.state.isTerminal {
            try Self.result(for: entry.snapshot)
            return
        }
        try await withCheckedThrowingContinuation { continuation in
            var entry = entries[id]
            entry?.waiters.append(continuation)
            if let entry { entries[id] = entry }
        }
    }

    /// Loads restorable records from persistence. Terminal history is dropped.
    public func restore(_ records: [AVIRAMediaJobSnapshot]) {
        for record in AVIRAPersistedMediaJobs.restorable(records) where entries[record.id] == nil {
            entries[record.id] = Entry(snapshot: record, runner: nil, isRestored: true)
        }
        emit()
    }

    /// Attaches a fresh runner to a restored job and queues it again.
    /// Returns false when the identifier is unknown or not a restored job.
    @discardableResult
    public func retryRestored(id: String, run: @escaping Runner) -> Bool {
        guard var entry = entries[id], entry.isRestored else { return false }
        entry.runner = run
        entry.isRestored = false
        entry.snapshot.state = .queued
        entry.snapshot.progress = 0
        entry.snapshot.error = nil
        entry.snapshot.errorCode = nil
        entry.snapshot.updatedAt = Date()
        entry.cleanupBox = CleanupBox()
        entry.attempt += 1
        entries[id] = entry
        emit()
        pump()
        return true
    }

    /// Retries any failed or cancelled (or restored) job by resetting state to
    /// `.queued`, progress to `0`, clearing error/errorCode, attaching the new
    /// runner, and pumping the queue.
    @discardableResult
    public func retry(id: String, run: @escaping Runner) -> Bool {
        guard var entry = entries[id] else { return false }
        guard entry.snapshot.state == .failed || entry.snapshot.state == .cancelled || entry.isRestored else { return false }
        entry.runner = run
        entry.isRestored = false
        entry.snapshot.state = .queued
        entry.snapshot.progress = 0
        entry.snapshot.error = nil
        entry.snapshot.errorCode = nil
        entry.snapshot.updatedAt = Date()
        entry.cleanupBox = CleanupBox()
        entry.attempt += 1
        entries[id] = entry
        emit()
        pump()
        return true
    }

    public func cancel(id: String) {
        guard var entry = entries[id], !entry.snapshot.state.isTerminal else { return }
        entry.snapshot.state = .cancelled
        entry.snapshot.error = "Media job cancelled"
        entry.snapshot.errorCode = .cancelled
        entry.snapshot.updatedAt = Date()
        entry.runner = nil
        let waiters = entry.waiters
        entry.waiters = []
        entry.task?.cancel()
        for cleanup in entry.cleanupBox.close(runHandlers: true) {
            Task { await cleanup() }
        }
        entries[id] = entry
        for waiter in waiters { waiter.resume(throwing: AVIRAMediaJobError.cancelled) }
        emit()
    }

    /// Removes terminal jobs from the visible list (history pruning).
    public func pruneCompleted() {
        entries = entries.filter { !$0.value.snapshot.state.isTerminal || $0.value.isRestored }
        emit()
    }

    private func pump() {
        guard runningJobID == nil else { return }
        guard let nextID = entries
            .filter({ $0.value.snapshot.state == .queued && $0.value.runner != nil })
            .sorted(by: { lhs, rhs in
                let l = lhs.value.snapshot.updatedAt
                let r = rhs.value.snapshot.updatedAt
                if l != r { return l < r }
                return lhs.key < rhs.key
            })
            .first?.key,
              let runner = entries[nextID]?.runner else { return }
        entries[nextID]?.snapshot.state = .preparing
        entries[nextID]?.snapshot.updatedAt = Date()
        runningJobID = nextID
        let descriptor = entries[nextID]!.snapshot.descriptor
        let cleanupBox = entries[nextID]!.cleanupBox
        entries[nextID]?.attempt += 1
        let attempt = entries[nextID]!.attempt
        emit()

        var cleanupHandlers: [@Sendable () async -> Void] = []

        let task = Task { [weak self] in
            guard let self else { return }
            let context = RunnerContext(
                jobID: nextID,
                descriptor: descriptor,
                report: { progress in
                    Task { await self.updateProgress(progress, for: nextID) }
                },
                isCancelled: {
                    await self.isCancelled(nextID)
                },
                setPhase: { phase in
                    Task { await self.setPhase(phase, for: nextID) }
                },
                registerCleanup: { handler in
                    // Registered synchronously so a fast job cannot finish
                    // before its cleanup handler is recorded. If the job has
                    // already ended unsuccessfully, the handler runs at once.
                    if let late = cleanupBox.appendOrTakeIfClosed(handler) {
                        Task { await late() }
                    }
                }
            )
            do {
                try Task.checkCancellation()
                try await runner(context)
                await self.finish(nextID, attempt: attempt, result: .success(()))
            } catch {
                await self.finish(nextID, attempt: attempt, result: .failure(error))
            }
        }
        entries[nextID]?.task = task
    }

    private func isCancelled(_ id: String) -> Bool {
        entries[id]?.snapshot.state == .cancelled || Task.isCancelled
    }

    private func setPhase(_ phase: AVIRAMediaJobState, for id: String) {
        guard var entry = entries[id], entry.snapshot.state.isActive else { return }
        guard phase == .preparing || phase == .processing else { return }
        entry.snapshot.state = phase
        entry.snapshot.updatedAt = Date()
        entries[id] = entry
        emit()
    }

    private func registerCleanup(_ handler: @escaping @Sendable () async -> Void, for id: String) {
        guard let entry = entries[id] else { return }
        _ = entry.cleanupBox.appendOrTakeIfClosed(handler)
    }

    private func updateProgress(_ progress: Double, for id: String) {
        guard var entry = entries[id], entry.snapshot.state.isActive else { return }
        let clamped = AVIRAMediaJobSnapshot.clamped(progress)
        guard clamped != entry.snapshot.progress else { return }
        entry.snapshot.progress = clamped
        if clamped > 0 && entry.snapshot.state == .preparing {
            entry.snapshot.state = .processing
        }
        entry.snapshot.updatedAt = Date()
        entries[id] = entry
        emit()
    }

    private func finish(_ id: String, attempt: Int, result: Result<Void, Error>) {
        guard var entry = entries[id] else { return }
        // A cancelled attempt can unwind after the job was retried; its late
        // completion must not overwrite the new attempt's state.
        guard entry.attempt == attempt else {
            // The stale attempt still owns the serial slot until it unwinds.
            // Release it so the retried job can start, without touching its state.
            if runningJobID == id, entry.snapshot.state == .queued {
                entry.task = nil
                runningJobID = nil
                entries[id] = entry
                pump()
            }
            return
        }
        entry.task = nil
        if runningJobID == id { runningJobID = nil }
        if entry.snapshot.state == .cancelled {
            for cleanup in entry.cleanupBox.close(runHandlers: true) {
                Task { await cleanup() }
            }
            entries[id] = entry
            pump()
            return
        }
        switch result {
        case .success:
            entry.snapshot.state = .completed
            entry.snapshot.progress = 1
            entry.snapshot.error = nil
            entry.snapshot.errorCode = nil
            _ = entry.cleanupBox.close(runHandlers: false)
        case .failure(let error):
            let normalized = Self.normalize(error)
            entry.snapshot.state = .failed
            entry.snapshot.error = normalized.message
            entry.snapshot.errorCode = normalized.code
            for cleanup in entry.cleanupBox.close(runHandlers: true) {
                Task { await cleanup() }
            }
        }
        entry.snapshot.updatedAt = Date()
        let waiters = entry.waiters
        entry.waiters = []
        entries[id] = entry
        do {
            try Self.result(for: entry.snapshot)
            for waiter in waiters { waiter.resume() }
        } catch {
            for waiter in waiters { waiter.resume(throwing: error) }
        }
        emit()
        pump()
    }

    private static func result(for snapshot: AVIRAMediaJobSnapshot) throws {
        switch snapshot.state {
        case .completed:
            return
        case .cancelled:
            throw AVIRAMediaJobError.cancelled
        case .failed, .queued, .preparing, .processing, .running:
            throw AVIRAMediaJobError.failed(
                code: snapshot.errorCode ?? .unknown,
                message: snapshot.error ?? "Media job failed."
            )
        }
    }

    private func emit() {
        onChange?(snapshots())
    }

    private static func normalize(_ error: Error) -> (code: AVIRAMediaJobErrorCode, message: String) {
        if let jobError = error as? AVIRAMediaJobError {
            switch jobError {
            case .cancelled: return (.cancelled, "Media job cancelled")
            case .failed(let code, let message): return (code, message)
            }
        }
        let message = error.localizedDescription
        let lower = message.lowercased()
        if lower.contains("proxy") { return (.nativeProxyFailed, message) }
        if lower.contains("export") { return (.nativeExportFailed, message) }
        if lower.contains("storage") || lower.contains("disk") { return (.storageUnavailable, message) }
        if lower.contains("unavailable") || lower.contains("not compiled") { return (.nativeUnavailable, message) }
        return (.unknown, message)
    }
}

public final class AVIRAMediaJobFileStore: Sendable {
    private let fileURL: URL
    private let fileManager: FileManager

    public init(
        fileURL: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = try? fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let aviraDir = appSupport?.appendingPathComponent("AVIRA", isDirectory: true) ?? fileManager.temporaryDirectory.appendingPathComponent("AVIRA", isDirectory: true)
            try? fileManager.createDirectory(at: aviraDir, withIntermediateDirectories: true)
            self.fileURL = aviraDir.appendingPathComponent("media-jobs.json", isDirectory: false)
        }
    }

    public func load() -> [AVIRAMediaJobSnapshot] {
        guard fileManager.fileExists(atPath: fileURL.path) else { return [] }
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return AVIRAPersistedMediaJobs.decode(data)
    }

    public func loadRestorable() -> [AVIRAMediaJobSnapshot] {
        AVIRAPersistedMediaJobs.restorable(load())
    }

    public func save(_ jobs: [AVIRAMediaJobSnapshot]) throws {
        let data = try AVIRAPersistedMediaJobs.encode(jobs)
        let tempURL = fileURL.deletingLastPathComponent().appendingPathComponent(".avira-jobs-\(UUID().uuidString).tmp")
        defer { try? fileManager.removeItem(at: tempURL) }
        try data.write(to: tempURL, options: .atomic)
        if fileManager.fileExists(atPath: fileURL.path) {
            try fileManager.removeItem(at: fileURL)
        }
        try fileManager.moveItem(at: tempURL, to: fileURL)
    }
}
