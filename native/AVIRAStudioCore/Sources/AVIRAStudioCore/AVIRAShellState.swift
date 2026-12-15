import Foundation

// MARK: - Shell state

/// The navigation state the SwiftUI shell renders.
///
/// A value type: navigation changes produce a new state, which is what lets the
/// shell diff, animate transitions, and persist restoration without any view
/// holding a mutable reference to shared state.
public struct AVIRAShellState: Equatable, Sendable {
    /// Destination currently presented by the detail column or tab.
    public private(set) var selection: AVIRADestination
    /// Per-destination navigation path, keyed by destination.
    public private(set) var paths: [AVIRADestination: [AVIRADestination]]
    /// Project bound to the current destination, when the route carries one.
    public private(set) var activeProjectID: String?
    /// Ordered log of the requests that produced this state.
    public private(set) var history: [AVIRANavigationEntry]
    /// Whether restoration may write this state back to disk.
    public private(set) var restorationEnabled: Bool
    /// Bounded so a long session cannot grow the history without limit.
    public static let historyLimit = 50

    public init(
        selection: AVIRADestination = .home,
        paths: [AVIRADestination: [AVIRADestination]] = [:],
        activeProjectID: String? = nil,
        history: [AVIRANavigationEntry] = [],
        restorationEnabled: Bool = true
    ) {
        self.selection = selection
        self.paths = paths
        self.activeProjectID = activeProjectID
        self.history = history
        self.restorationEnabled = restorationEnabled
    }

    /// The navigation stack for a destination; empty when never pushed.
    public func path(for destination: AVIRADestination) -> [AVIRADestination] {
        paths[destination] ?? []
    }
}

// MARK: - State machine

/// The single reducer over navigation state.
///
/// Keeping the reducer separate from the coordinator means navigation can be
/// tested — and the legacy shell's route contract asserted — without constructing
/// file stores, an actor, or any platform dependency.
public final class AVIRAShellStateMachine: @unchecked Sendable {
    private let lock = NSLock()
    private var state: AVIRAShellState

    public init(initial: AVIRAShellState = AVIRAShellState()) {
        self.state = initial
    }

    public func snapshot() -> AVIRAShellState {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    /// Applies a navigation request and returns the resulting state.
    ///
    /// Selecting a destination clears that destination's path, so re-tapping a
    /// tab returns to its root — the standard platform behaviour. A deep link
    /// or restoration request preserves the existing path, because the caller is
    /// restoring a known position rather than starting a new one.
    @discardableResult
    public func reduce(_ request: AVIRANavigationRequest, now: Date = Date()) -> AVIRAShellState {
        lock.lock()
        defer { lock.unlock() }

        var next = state
        switch request.origin {
        case .selection:
            next.paths[request.destination] = []
        case .deepLink, .restoration:
            if next.paths[request.destination] == nil {
                next.paths[request.destination] = []
            }
        }
        next.selection = request.destination
        if let projectID = request.projectID {
            next.activeProjectID = projectID
        }
        next.history.append(AVIRANavigationEntry(request: request, at: now))
        if next.history.count > AVIRAShellState.historyLimit {
            next.history.removeFirst(next.history.count - AVIRAShellState.historyLimit)
        }
        state = next
        return next
    }

    /// Switches the base selection without recording history.
    ///
    /// Used by the wide layout's sidebar, where changing columns is a layout
    /// concern rather than a user navigation event.
    @discardableResult
    public func setSelection(_ destination: AVIRADestination) -> AVIRAShellState {
        lock.lock()
        defer { lock.unlock() }
        state.selection = destination
        return state
    }

    @discardableResult
    public func setRestorationEnabled(_ enabled: Bool) -> AVIRAShellState {
        lock.lock()
        defer { lock.unlock() }
        state.restorationEnabled = enabled
        return state
    }

    /// Restores a prior state, keeping the current history.
    ///
    /// History is preserved deliberately: after a cold launch the user can still
    /// see how they arrived, and restoring must not fabricate navigation events.
    @discardableResult
    public func restore(
        selection: AVIRADestination,
        projectID: String?,
        paths: [AVIRADestination: [AVIRADestination]]
    ) -> AVIRAShellState {
        lock.lock()
        defer { lock.unlock() }
        state.selection = selection
        state.activeProjectID = projectID
        state.paths = paths
        return state
    }

    /// Pushes a destination onto a column's path.
    @discardableResult
    public func push(_ destination: AVIRADestination, in column: AVIRADestination) -> AVIRAShellState {
        lock.lock()
        defer { lock.unlock() }
        var path = state.paths[column] ?? []
        path.append(destination)
        state.paths[column] = path
        return state
    }

    /// Pops the last entry from a column's path.
    @discardableResult
    public func pop(in column: AVIRADestination) -> AVIRAShellState {
        lock.lock()
        defer { lock.unlock() }
        var path = state.paths[column] ?? []
        if !path.isEmpty { path.removeLast() }
        state.paths[column] = path
        return state
    }
}

// MARK: - Restoration record

/// The persisted shape of navigation state.
///
/// Versioned so a future shell can migrate rather than discard a stored record,
/// matching how the project format treats its own schema.
public struct AVIRARestorationRecord: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var selection: AVIRADestination
    public var activeProjectID: String?
    public var paths: [String: [AVIRADestination]]

    public init(
        version: Int = AVIRARestorationRecord.currentVersion,
        selection: AVIRADestination,
        activeProjectID: String?,
        paths: [String: [AVIRADestination]]
    ) {
        self.version = version
        self.selection = selection
        self.activeProjectID = activeProjectID
        self.paths = paths
    }

    public init(state: AVIRAShellState) {
        self.init(
            selection: state.selection,
            activeProjectID: state.activeProjectID,
            paths: Dictionary(
                uniqueKeysWithValues: state.paths.map { ($0.key.rawValue, $0.value) }
            )
        )
    }

    /// Rebuilds navigation state, discarding unknown destination keys.
    ///
    /// A record written by a newer shell may name destinations this build does
    /// not have; those are dropped rather than failing the whole restore, so a
    /// downgrade degrades to Home instead of losing the session.
    public func toShellState() -> (state: AVIRAShellState, discardedKeys: [String]) {
        var paths: [AVIRADestination: [AVIRADestination]] = [:]
        var discarded: [String] = []
        for (key, value) in self.paths {
            guard let destination = AVIRADestination(rawValue: key) else {
                discarded.append(key)
                continue
            }
            paths[destination] = value
        }
        return (
            AVIRAShellState(
                selection: selection,
                paths: paths,
                activeProjectID: activeProjectID
            ),
            discarded
        )
    }
}

/// Reads and writes the restoration record.
///
/// Writes are atomic and failures are swallowed to a log: losing a navigation
/// position is never worth failing a launch over.
public actor AVIRARestorationStore {
    private let fileURL: URL
    private let fileManager: FileManager
    private let log: AVIRALogSink

    public init(
        directoryURL: URL? = nil,
        fileManager: FileManager = .default,
        log: AVIRALogSink = AVIRAConsoleLogSink()
    ) throws {
        self.fileManager = fileManager
        self.log = log
        if let directoryURL {
            self.fileURL = directoryURL.appendingPathComponent("restoration.json")
        } else {
            let support = try fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let directory = support.appendingPathComponent("AVIRA/Shell", isDirectory: true)
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            self.fileURL = directory.appendingPathComponent("restoration.json")
        }
    }

    public func save(_ state: AVIRAShellState) {
        guard state.restorationEnabled else { return }
        do {
            let record = AVIRARestorationRecord(state: state)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(record)
            let directory = fileURL.deletingLastPathComponent()
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            log.record(
                AVIRALogEvent(
                    level: .warning,
                    category: "restoration",
                    message: "Could not persist navigation state: \(error)"
                )
            )
        }
    }

    /// Loads a stored record, returning `nil` when absent or unusable.
    public func load() -> AVIRAShellState? {
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: fileURL)
            let record = try JSONDecoder().decode(AVIRARestorationRecord.self, from: data)
            let result = record.toShellState()
            if !result.discardedKeys.isEmpty {
                log.record(
                    AVIRALogEvent(
                        level: .info,
                        category: "restoration",
                        message: "Discarded unknown destinations: \(result.discardedKeys.joined(separator: ", "))"
                    )
                )
            }
            return result.state
        } catch {
            log.record(
                AVIRALogEvent(
                    level: .warning,
                    category: "restoration",
                    message: "Ignoring unreadable navigation state: \(error)"
                )
            )
            return nil
        }
    }

    public func clear() {
        try? fileManager.removeItem(at: fileURL)
    }
}
