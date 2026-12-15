import Foundation

// MARK: - Diagnostics

/// Severity of a shell diagnostic event.
public enum AVIRALogLevel: String, CaseIterable, Codable, Sendable {
    case debug
    case info
    case warning
    case error
}

/// A single structured diagnostic event.
public struct AVIRALogEvent: Equatable, Sendable {
    public let level: AVIRALogLevel
    public let category: String
    public let message: String
    public let timestamp: Date

    public init(
        level: AVIRALogLevel,
        category: String,
        message: String,
        timestamp: Date = Date()
    ) {
        self.level = level
        self.category = category
        self.message = message
        self.timestamp = timestamp
    }
}

/// Consumes diagnostic events. The shell never prints directly; it emits to a
/// sink so tests can assert on behaviour and the app can forward to `os.Logger`.
public protocol AVIRALogSink: Sendable {
    func record(_ event: AVIRALogEvent)
}

/// The default production sink. `print` is intentional: the iOS app swaps in an
/// `os.Logger`-backed sink, and this keeps the package free of platform imports.
public struct AVIRAConsoleLogSink: AVIRALogSink {
    public init() {}

    public func record(_ event: AVIRALogEvent) {
        print("[AVIRA][\(event.level.rawValue)] \(event.category): \(event.message)")
    }
}

/// A sink that keeps a bounded, in-memory ring of recent events for the
/// in-app diagnostics surface. Thread-safe via a lock; deliberately small.
public final class AVIRAMemoryLogSink: AVIRALogSink, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [AVIRALogEvent] = []
    private let capacity: Int

    public init(capacity: Int = 200) {
        self.capacity = max(1, capacity)
    }

    public func record(_ event: AVIRALogEvent) {
        lock.lock()
        defer { lock.unlock() }
        storage.append(event)
        if storage.count > capacity {
            storage.removeFirst(storage.count - capacity)
        }
    }

    public func recentEvents() -> [AVIRALogEvent] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

// MARK: - Application errors

/// Errors the shell surfaces to the user.
///
/// Each case carries enough context to render a recovery action, which is what
/// the design system's error state needs; a bare `LocalizedError` string would
/// lose that.
public enum AVIRAAppError: Error, Equatable, Sendable {
    case projectNotFound(String)
    case projectReadOnly(String)
    case persistenceFailed(String)
    case invalidProjectDocument(String)
    case importFailed(String)
    case cancelled
    case unknown(String)

    /// Short headline for the error state.
    public var title: String {
        switch self {
        case .projectNotFound: return "Project unavailable"
        case .projectReadOnly: return "Read-only project"
        case .persistenceFailed: return "Couldn’t save"
        case .invalidProjectDocument: return "Damaged project"
        case .importFailed: return "Import failed"
        case .cancelled: return "Cancelled"
        case .unknown: return "Something went wrong"
        }
    }

    /// Full message, safe to show beneath the headline.
    public var message: String {
        switch self {
        case .projectNotFound(let id):
            return "AVIRA has no stored project with the identifier \(id)."
        case .projectReadOnly(let id):
            return "Project \(id) was saved by a newer version of AVIRA and cannot be edited here."
        case .persistenceFailed(let detail):
            return "The change was not written to disk. \(detail)"
        case .invalidProjectDocument(let detail):
            return "The stored project could not be read. \(detail)"
        case .importFailed(let detail):
            return "The selected media could not be imported. \(detail)"
        case .cancelled:
            return "The operation was cancelled before it finished."
        case .unknown(let detail):
            return detail
        }
    }

    /// Whether retrying the same operation could succeed.
    public var isRetryable: Bool {
        switch self {
        case .persistenceFailed, .importFailed, .unknown:
            return true
        case .projectNotFound, .projectReadOnly, .invalidProjectDocument, .cancelled:
            return false
        }
    }

    /// Maps a thrown error from the core stores onto a user-facing error.
    public static func map(_ error: Error) -> AVIRAAppError {
        if let appError = error as? AVIRAAppError { return appError }
        if let projectError = error as? AVIRAProjectError {
            switch projectError {
            case .invalidProjectID:
                return .invalidProjectDocument("The project identifier is not valid.")
            case .unsupportedSchema(let version):
                return .invalidProjectDocument("Schema version \(version) is not supported.")
            case .futureSchemaIsReadOnly(let version):
                return .projectReadOnly("schema v\(version)")
            case .invalidDocument:
                return .invalidProjectDocument("The document is malformed.")
            }
        }
        if let mediaError = error as? AVIRAMediaFileStoreError {
            switch mediaError {
            case .invalidIdentifier:
                return .importFailed("The media identifier is not valid.")
            case .sourceMissing:
                return .importFailed("The source file is no longer available.")
            case .emptyFile:
                return .importFailed("The source file is empty.")
            case .fileNotFound:
                return .importFailed("The stored media file is missing.")
            case .unsupportedDestination:
                return .importFailed("That destination is not writable.")
            case .mediaTypeMismatch:
                return .importFailed("The file doesn’t match the expected media type.")
            }
        }
        if error is CancellationError { return .cancelled }
        return .unknown(String(describing: error))
    }
}

// MARK: - Import lifecycle

public enum AVIRAImportPhase: String, Equatable, Sendable {
    case idle
    case validating
    case copying
    case persisted
    case failed
    case cancelled
}

/// Progress for a single media import. `fractionCompleted` is `nil` when the
/// total size is unknown, which the UI renders as indeterminate rather than 0.
public struct AVIRAImportProgress: Equatable, Sendable {
    public var phase: AVIRAImportPhase
    public var completedUnits: Int64
    public var totalUnits: Int64?
    public var detail: String?

    public init(
        phase: AVIRAImportPhase,
        completedUnits: Int64 = 0,
        totalUnits: Int64? = nil,
        detail: String? = nil
    ) {
        self.phase = phase
        self.completedUnits = completedUnits
        self.totalUnits = totalUnits
        self.detail = detail
    }

    public var fractionCompleted: Double? {
        guard let totalUnits, totalUnits > 0 else { return nil }
        return min(1, max(0, Double(completedUnits) / Double(totalUnits)))
    }
}

// MARK: - Media import error surface

/// Errors specific to importing media through the library.
public enum AVIRAImportError: Error, Equatable, Sendable {
    case unsupportedFormat(String)
    case permissionDenied
    case emptyFile
    case cancelled
    case persistenceFailed(String)

    public var appError: AVIRAAppError {
        switch self {
        case .unsupportedFormat(let format):
            return .importFailed("AVIRA can’t read \(format) files.")
        case .permissionDenied:
            return .importFailed("AVIRA doesn’t have permission to read that location.")
        case .emptyFile:
            return .importFailed("The file is empty.")
        case .cancelled:
            return .cancelled
        case .persistenceFailed(let detail):
            return .persistenceFailed(detail)
        }
    }
}

/// Determines the media kind for a file URL without touching disk.
///
/// Extension-based classification is what the import surface needs before it
/// starts a coordinated read; the authoritative check remains the file store's
/// own extension/kind agreement test.
public enum AVIRAMediaClassifier {
    public static let photoExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "tiff", "tif", "gif", "bmp", "webp", "dng", "raw"
    ]
    public static let videoExtensions: Set<String> = [
        "mov", "mp4", "m4v", "avi", "hevc", "mkv"
    ]
    public static let audioExtensions: Set<String> = [
        "wav", "aif", "aiff", "caf", "mp3", "m4a", "aac", "flac"
    ]

    public static func kind(for url: URL) -> AVIRAMediaKind {
        let ext = url.pathExtension.lowercased()
        if photoExtensions.contains(ext) { return .photo }
        if videoExtensions.contains(ext) { return .video }
        if audioExtensions.contains(ext) { return .audio }
        return .other
    }

    public static func isSupported(_ url: URL) -> Bool {
        kind(for: url) != .other
    }
}
