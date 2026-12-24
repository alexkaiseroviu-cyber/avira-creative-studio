import Foundation

// MARK: - Render Queue Models

public enum AVIRARenderJobStatus: String, Codable, Equatable, Sendable {
    case pending
    case processing
    case completed
    case failed
    case cancelled

    public var label: String {
        switch self {
        case .pending: return "Pending"
        case .processing: return "Processing"
        case .completed: return "Completed"
        case .failed: return "Failed"
        case .cancelled: return "Cancelled"
        }
    }

    public var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled: return true
        case .pending, .processing: return false
        }
    }
}

public enum AVIRARenderOutputType: String, Codable, Equatable, Sendable {
    case photoJPEG
    case photoPNG
    case videoMP4
    case wallpaperPNG

    public var label: String {
        switch self {
        case .photoJPEG: return "JPEG Image"
        case .photoPNG: return "PNG Image"
        case .videoMP4: return "MP4 Video"
        case .wallpaperPNG: return "Wallpaper PNG"
        }
    }
}

public struct AVIRARenderJob: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var mode: AVIRAStudioMode
    public var outputType: AVIRARenderOutputType
    public var status: AVIRARenderJobStatus
    public var progress: Double?
    public var outputPath: String?
    public var errorMessage: String?
    public let createdAt: Date
    public var startedAt: Date?
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        mode: AVIRAStudioMode,
        outputType: AVIRARenderOutputType,
        status: AVIRARenderJobStatus = .pending,
        progress: Double? = nil,
        outputPath: String? = nil,
        errorMessage: String? = nil,
        createdAt: Date = Date(),
        startedAt: Date? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.mode = mode
        self.outputType = outputType
        self.status = status
        self.progress = progress
        self.outputPath = outputPath
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.startedAt = startedAt
        self.updatedAt = updatedAt
    }

    public var outputURL: URL? {
        outputPath.map { URL(fileURLWithPath: $0) }
    }

    /// Returns an estimated completion duration in seconds only when reliable
    /// (actively processing, at least 5% complete, and at least 0.5s elapsed).
    public func estimatedSecondsRemaining(now: Date = Date()) -> Double? {
        guard status == .processing,
              let startedAt,
              let progress,
              progress >= 0.05,
              progress < 1.0 else {
            return nil
        }
        let elapsed = now.timeIntervalSince(startedAt)
        guard elapsed >= 0.5 else { return nil }
        let totalEstimated = elapsed / progress
        return max(0, totalEstimated - elapsed)
    }
}

// MARK: - Render Queue State Machine

public struct AVIRARenderQueueState: Equatable, Sendable {
    public private(set) var jobs: [AVIRARenderJob]

    public init(jobs: [AVIRARenderJob] = []) {
        self.jobs = jobs
    }

    public var activeCount: Int {
        jobs.filter { !$0.status.isTerminal }.count
    }

    public var completedCount: Int {
        jobs.filter { $0.status == .completed }.count
    }

    @discardableResult
    public mutating func enqueue(
        id: UUID = UUID(),
        title: String,
        mode: AVIRAStudioMode,
        outputType: AVIRARenderOutputType,
        now: Date = Date()
    ) -> AVIRARenderJob {
        let job = AVIRARenderJob(
            id: id,
            title: title,
            mode: mode,
            outputType: outputType,
            status: .pending,
            progress: 0,
            createdAt: now,
            startedAt: nil,
            updatedAt: now
        )
        jobs.insert(job, at: 0)
        return job
    }

    @discardableResult
    public mutating func markProcessing(id: UUID, progress: Double? = nil, now: Date = Date()) -> Bool {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return false }
        guard jobs[idx].status == .pending || jobs[idx].status == .processing else { return false }
        jobs[idx].status = .processing
        if jobs[idx].startedAt == nil {
            jobs[idx].startedAt = now
        }
        if let progress {
            jobs[idx].progress = max(0, min(1, progress))
        }
        jobs[idx].errorMessage = nil
        jobs[idx].updatedAt = now
        return true
    }

    @discardableResult
    public mutating func markCompleted(id: UUID, outputURL: URL?, now: Date = Date()) -> Bool {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return false }
        guard !jobs[idx].status.isTerminal else { return false }
        jobs[idx].status = .completed
        jobs[idx].progress = 1.0
        jobs[idx].outputPath = outputURL?.path
        jobs[idx].errorMessage = nil
        jobs[idx].updatedAt = now
        return true
    }

    @discardableResult
    public mutating func markFailed(id: UUID, message: String, now: Date = Date()) -> Bool {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return false }
        guard !jobs[idx].status.isTerminal else { return false }
        jobs[idx].status = .failed
        jobs[idx].errorMessage = message
        jobs[idx].updatedAt = now
        return true
    }

    @discardableResult
    public mutating func cancel(id: UUID, now: Date = Date()) -> Bool {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return false }
        guard !jobs[idx].status.isTerminal else { return false }
        jobs[idx].status = .cancelled
        jobs[idx].updatedAt = now
        return true
    }

    @discardableResult
    public mutating func retry(id: UUID, now: Date = Date()) -> AVIRARenderJob? {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return nil }
        guard jobs[idx].status == .failed || jobs[idx].status == .cancelled else { return nil }
        jobs[idx].status = .pending
        jobs[idx].progress = 0
        jobs[idx].errorMessage = nil
        jobs[idx].startedAt = nil
        jobs[idx].updatedAt = now
        return jobs[idx]
    }

    @discardableResult
    public mutating func removeCompleted(id: UUID) -> Bool {
        guard let idx = jobs.firstIndex(where: { $0.id == id }),
              jobs[idx].status.isTerminal else { return false }
        jobs.remove(at: idx)
        return true
    }

    public mutating func clearCompleted() {
        jobs.removeAll { $0.status.isTerminal }
    }
}
