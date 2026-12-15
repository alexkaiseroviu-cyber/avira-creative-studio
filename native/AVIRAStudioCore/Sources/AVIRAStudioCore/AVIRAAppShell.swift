import Foundation

// MARK: - Runtime mode

/// Which application shell the process should present.
///
/// The native SwiftUI shell and the legacy React Native host coexist while the
/// migration in issue #64 is in progress. Issue #64's approved decision record
/// requires the legacy shell to stay intact and runnable until every native
/// replacement has passed tests, so the default is deliberately `.legacy`:
/// flipping the default is a product decision gated on migration completion,
/// not a code convenience.
public enum AVIRAShellRuntime: String, CaseIterable, Sendable {
    /// The existing React Native host remains the application's entry point.
    case legacy
    /// The native SwiftUI shell owns the application's entry point.
    case native

    /// Launch argument that selects the native shell (`-AVIRAShell native`).
    public static let launchArgumentKey = "-AVIRAShell"

    /// Environment variable that selects the native shell.
    public static let environmentVariableKey = "AVIRA_SHELL"

    /// Resolves the shell for a process, reading only the explicit override.
    ///
    /// Precedence is launch argument, then environment variable, then
    /// `.legacy`. `unknownSelection` records a value that was supplied but not
    /// recognised so the caller can surface the mistake rather than silently
    /// ignoring the operator's intent.
    public static func resolve(
        arguments: [String],
        environment: [String: String]
    ) -> (runtime: AVIRAShellRuntime, unknownSelection: String?) {
        let raw: String?
        if let index = arguments.firstIndex(of: launchArgumentKey), index + 1 < arguments.count {
            raw = arguments[index + 1]
        } else if let inline = arguments.first(where: { $0.hasPrefix(launchArgumentKey + "=") }) {
            raw = String(inline.dropFirst(launchArgumentKey.count + 1))
        } else {
            raw = environment[environmentVariableKey]
        }

        guard let raw, !raw.isEmpty else { return (.legacy, nil) }
        guard let runtime = AVIRAShellRuntime(rawValue: raw.lowercased()) else {
            return (.legacy, raw)
        }
        return (runtime, nil)
    }
}

// MARK: - Navigation

/// The seven primary destinations required by the native milestone.
///
/// Raw values are stable, lowercase identifiers. They are the deep-link
/// contract: `/home`, `/projects`, `/wallpaper`, `/photo`, `/video`,
/// `/library`, `/settings`. They are persisted into restoration state and must
/// not be renamed without a migration.
public enum AVIRADestination: String, CaseIterable, Codable, Sendable, Identifiable {
    case home
    case projects
    case wallpaperStudio
    case photoStudio
    case videoStudio
    case mediaLibrary
    case settings

    public var id: String { rawValue }

    /// URL path component for this destination, without a leading slash.
    public var routePath: String {
        switch self {
        case .home: return "home"
        case .projects: return "projects"
        case .wallpaperStudio: return "wallpaper"
        case .photoStudio: return "photo"
        case .videoStudio: return "video"
        case .mediaLibrary: return "library"
        case .settings: return "settings"
        }
    }

    /// Resolves a deep-link path back to a destination.
    ///
    /// Accepts an optional leading slash and ignores a trailing slash and any
    /// query string, so `/photo`, `photo/` and `avira://photo?project=x` all
    /// resolve. Returns `nil` for an unknown path; the caller decides whether
    /// that is an error or a no-op.
    public static func resolve(path: String) -> AVIRADestination? {
        var candidate = path
        if let queryIndex = candidate.firstIndex(of: "?") {
            candidate = String(candidate[candidate.startIndex..<queryIndex])
        }
        if let fragmentIndex = candidate.firstIndex(of: "#") {
            candidate = String(candidate[candidate.startIndex..<fragmentIndex])
        }
        candidate = candidate.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !candidate.isEmpty else { return .home }
        if let exact = AVIRADestination(rawValue: candidate) { return exact }
        return allCases.first { $0.routePath.caseInsensitiveCompare(candidate) == .orderedSame }
    }

    /// Destinations shown in the compact tab bar, in product order.
    public static let primaryTabs: [AVIRADestination] = [
        .home, .projects, .photoStudio, .mediaLibrary, .settings
    ]

    /// Creative studios, surfaced from Home and the wider sidebar layouts.
    public static let studios: [AVIRADestination] = [
        .wallpaperStudio, .photoStudio, .videoStudio
    ]
}

/// How a destination was reached. Used for restoration and analytics-free
/// diagnostics; the shell only distinguishes an explicit deep link from
/// ordinary in-app selection.
public enum AVIRARequestOrigin: String, Codable, Sendable {
    case selection
    case deepLink
    case restoration
}

/// A single navigation request travelling through the shell.
public struct AVIRANavigationRequest: Equatable, Sendable {
    public var destination: AVIRADestination
    public var projectID: String?
    public var origin: AVIRARequestOrigin

    public init(
        destination: AVIRADestination,
        projectID: String? = nil,
        origin: AVIRARequestOrigin = .selection
    ) {
        self.destination = destination
        self.projectID = projectID
        self.origin = origin
    }
}

// MARK: - Navigation log

public struct AVIRANavigationEntry: Equatable, Sendable {
    public let request: AVIRANavigationRequest
    public let at: Date

    public init(request: AVIRANavigationRequest, at: Date = Date()) {
        self.request = request
        self.at = at
    }
}

// MARK: - Project summary

/// A lightweight, value-type view of a stored project for list surfaces.
///
/// Deliberately does not carry the full timeline document: dashboards and
/// libraries only need identity and metadata, and passing documents around
/// encourages whole-document copies through SwiftUI view bodies.
public struct AVIRAProjectSummary: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let canvasWidth: Int
    public let canvasHeight: Int
    public let frameRate: Int
    public let trackCount: Int
    public let clipCount: Int
    public let durationUs: Int64
    public let revision: Int
    public let savedAt: Date?
    public let isReadOnly: Bool

    public init(
        id: String,
        title: String,
        canvasWidth: Int,
        canvasHeight: Int,
        frameRate: Int,
        trackCount: Int,
        clipCount: Int,
        durationUs: Int64,
        revision: Int,
        savedAt: Date?,
        isReadOnly: Bool
    ) {
        self.id = id
        self.title = title
        self.canvasWidth = canvasWidth
        self.canvasHeight = canvasHeight
        self.frameRate = frameRate
        self.trackCount = trackCount
        self.clipCount = clipCount
        self.durationUs = durationUs
        self.revision = revision
        self.savedAt = savedAt
        self.isReadOnly = isReadOnly
    }

    public var canvasDescription: String {
        "\(canvasWidth) × \(canvasHeight) · \(frameRate) fps"
    }

    public var durationDescription: String {
        let totalSeconds = max(0, durationUs / 1_000_000)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    /// Derives list metadata from a decoded project without copying clips.
    public init(decoded: AVIRADecodedProject) {
        let document = decoded.stored.document
        let settings = document.settings
        self.init(
            id: document.id,
            title: document.title,
            canvasWidth: settings?.canvas.width ?? 1080,
            canvasHeight: settings?.canvas.height ?? 1920,
            frameRate: settings?.frameRate ?? 30,
            trackCount: document.tracks.count,
            clipCount: document.tracks.reduce(0) { $0 + $1.clips.count },
            durationUs: document.durationUs,
            revision: document.revision,
            savedAt: AVIRAISODate.parse(decoded.stored.savedAt),
            isReadOnly: decoded.isReadOnly
        )
    }
}

/// Parses the ISO-8601 `savedAt` stamp written by the project codec.
///
/// The codec writes `ISO8601DateFormatter()`'s default output, which omits
/// fractional seconds; `AVIRATimelineProject` accepts a wider set of legacy
/// stamps, so this tries each shape rather than assuming one.
enum AVIRAISODate {
    private static let withFractionalSeconds: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func parse(_ value: String) -> Date? {
        withFractionalSeconds.date(from: value) ?? plain.date(from: value)
    }
}
