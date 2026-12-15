import Foundation

// MARK: - Coordinator

/// The shell's single owner of navigation and library state.
///
/// One coordinated actor rather than a store per screen: the dashboard, the
/// project list and the editors all read the same project set, and duplicating
/// that state is how the surfaces drift apart. All mutation is serialized by
/// the actor, so callers cannot interleave a save with a reload.
///
/// The coordinator holds the file stores rather than repositories of its own,
/// keeping `AVIRAProjectFileStore` and `AVIRAMediaFileStore` the single writers
/// to disk — the same durability contract the legacy repository honours.
public actor AVIRAAppCoordinator {
    // MARK: Dependencies

    public struct Dependencies: Sendable {
        public let projectStore: AVIRAProjectFileStore
        public let mediaStore: AVIRAMediaFileStore
        public let log: AVIRALogSink
        public let clock: @Sendable () -> Date

        public init(
            projectStore: AVIRAProjectFileStore,
            mediaStore: AVIRAMediaFileStore,
            log: AVIRALogSink = AVIRAConsoleLogSink(),
            clock: @escaping @Sendable () -> Date = { Date() }
        ) {
            self.projectStore = projectStore
            self.mediaStore = mediaStore
            self.log = log
            self.clock = clock
        }

        /// Builds the default dependency graph rooted in Application Support.
        public static func live(log: AVIRALogSink = AVIRAConsoleLogSink()) throws -> Dependencies {
            Dependencies(
                projectStore: try AVIRAProjectFileStore(),
                mediaStore: try AVIRAMediaFileStore(),
                log: log
            )
        }
    }

    private let dependencies: Dependencies
    private let stateMachine = AVIRAShellStateMachine()

    private var projects: [AVIRAProjectSummary] = []
    private var mediaFiles: [AVIRAMediaFile] = []
    private var hasLoadedLibrary = false
    private var lastError: AVIRAAppError?

    public init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    // MARK: - Reads

    public func projectSummaries() -> [AVIRAProjectSummary] { projects }

    /// Projects sorted newest-first for the dashboard's recent list.
    ///
    /// Projects whose `savedAt` could not be parsed sort last rather than
    /// being dropped: an unreadable timestamp must not hide a user's work.
    public func recentProjects(limit: Int = 6) -> [AVIRAProjectSummary] {
        let sorted = projects.sorted { lhs, rhs in
            switch (lhs.savedAt, rhs.savedAt) {
            case let (l?, r?): return l > r
            case (.some, .none): return true
            case (.none, .some): return false
            case (.none, .none): return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
        return Array(sorted.prefix(max(0, limit)))
    }

    /// The most recently saved project, used by Home's "continue editing".
    public func mostRecentlyEditedProject() -> AVIRAProjectSummary? {
        recentProjects(limit: 1).first
    }

    public func mediaLibrary() -> [AVIRAMediaFile] { mediaFiles }

    public func isLibraryLoaded() -> Bool { hasLoadedLibrary }

    public func currentError() -> AVIRAAppError? { lastError }

    public func navigationState() -> AVIRAShellState { stateMachine.snapshot() }

    // MARK: - Lifecycle

    /// Loads both stores. Returns the count of projects read so the caller can
    /// distinguish an empty library from a failed load.
    @discardableResult
    public func start() async -> Int {
        await reloadLibrary()
        return projects.count
    }

    /// Re-reads projects and media from disk.
    public func reloadLibrary() async {
        do {
            let decoded = try await dependencies.projectStore.list()
            projects = decoded.map(AVIRAProjectSummary.init(decoded:))
            lastError = nil
            record(.info, "library", "Loaded \(projects.count) project(s).")
        } catch {
            let mapped = AVIRAAppError.map(error)
            lastError = mapped
            record(.error, "library", "Project load failed: \(mapped.message)")
        }

        do {
            mediaFiles = try await dependencies.mediaStore.list()
            hasLoadedLibrary = true
            record(.info, "library", "Loaded \(mediaFiles.count) media file(s).")
        } catch {
            let mapped = AVIRAAppError.map(error)
            lastError = mapped
            record(.error, "library", "Media load failed: \(mapped.message)")
        }
    }

    public func clearError() { lastError = nil }

    // MARK: - Navigation

    public func navigate(to request: AVIRANavigationRequest) -> AVIRAShellState {
        let state = stateMachine.reduce(request, now: dependencies.clock())
        record(.debug, "navigation", "\(request.origin.rawValue) → \(request.destination.rawValue)")
        return state
    }

    public func navigate(to destination: AVIRADestination, projectID: String? = nil) -> AVIRAShellState {
        navigate(to: AVIRANavigationRequest(destination: destination, projectID: projectID))
    }

    /// Handles an inbound deep link. Unknown paths log and are ignored rather
    /// than resetting navigation to Home, which would lose the user's place.
    @discardableResult
    public func handleDeepLink(path: String) -> AVIRAShellState? {
        guard let destination = AVIRADestination.resolve(path: path) else {
            record(.warning, "deeplink", "Ignored unrecognized path: \(path)")
            return nil
        }
        return navigate(to: AVIRANavigationRequest(destination: destination, origin: .deepLink))
    }

    public func setRestorationEnabled(_ enabled: Bool) -> AVIRAShellState {
        stateMachine.setRestorationEnabled(enabled)
    }

    public func setSelection(_ destination: AVIRADestination) -> AVIRAShellState {
        stateMachine.setSelection(destination)
    }

    // MARK: - Project commands

    /// Creates a project with schema-v4 defaults, saves it, and returns its summary.
    ///
    /// The document is written through `AVIRAProjectFileStore.save`, so the
    /// atomic-write and file-protection guarantees apply unchanged. The in-memory
    /// list is only updated after the write succeeds — a failed save must not
    /// leave a phantom project on screen.
    @discardableResult
    public func createProject(
        title: String,
        canvas: AVIRACanvas = AVIRACanvas(width: 1080, height: 1920),
        frameRate: Int = 30
    ) async throws -> AVIRAProjectSummary {
        let document = AVIRAProjectFactory.makeDocument(
            title: title,
            canvas: canvas,
            frameRate: frameRate,
            now: dependencies.clock()
        )
        do {
            try await dependencies.projectStore.save(document, savedAt: dependencies.clock())
        } catch {
            let mapped = AVIRAAppError.map(error)
            lastError = mapped
            record(.error, "project", "Create failed: \(mapped.message)")
            throw mapped
        }
        let summary = AVIRAProjectSummary(
            id: document.id,
            title: document.title,
            canvasWidth: canvas.width,
            canvasHeight: canvas.height,
            frameRate: frameRate,
            trackCount: document.tracks.count,
            clipCount: 0,
            durationUs: document.durationUs,
            revision: document.revision,
            savedAt: dependencies.clock(),
            isReadOnly: false
        )
        projects.insert(summary, at: 0)
        lastError = nil
        record(.info, "project", "Created \(summary.id).")
        return summary
    }

    /// Loads the full document for editing.
    public func loadProject(projectID: String) async throws -> AVIRADecodedProject {
        do {
            guard let decoded = try await dependencies.projectStore.load(projectID: projectID) else {
                throw AVIRAAppError.projectNotFound(projectID)
            }
            return decoded
        } catch {
            let mapped = AVIRAAppError.map(error)
            lastError = mapped
            record(.error, "project", "Load failed for \(projectID): \(mapped.message)")
            throw mapped
        }
    }

    /// Persists an edited document and refreshes its list entry.
    ///
    /// Rejects read-only documents before writing so a future-schema project is
    /// never downgraded, matching `AVIRAProjectCodec.encode`'s own guard. The
    /// thrown error is the app-level case so callers get a recovery action.
    public func saveProject(_ document: AVIRATimelineDocument) async throws -> AVIRAProjectSummary {
        guard !document.readOnly else {
            let error = AVIRAAppError.projectReadOnly(document.id)
            lastError = error
            record(.warning, "project", "Refused to save read-only \(document.id).")
            throw error
        }
        do {
            try await dependencies.projectStore.save(document, savedAt: dependencies.clock())
        } catch {
            let mapped = AVIRAAppError.map(error)
            lastError = mapped
            record(.error, "project", "Save failed for \(document.id): \(mapped.message)")
            throw mapped
        }
        if let decoded = try? await dependencies.projectStore.load(projectID: document.id) {
            let summary = AVIRAProjectSummary(decoded: decoded)
            projects.removeAll { $0.id == summary.id }
            projects.insert(summary, at: 0)
            lastError = nil
            record(.info, "project", "Saved \(summary.id) at revision \(summary.revision).")
            return summary
        }
        // The write succeeded but the confirming read failed; report the write
        // that actually happened rather than a load error the user can't act on.
        let fallback = AVIRAProjectSummary(
            id: document.id,
            title: document.title,
            canvasWidth: document.settings?.canvas.width ?? 1080,
            canvasHeight: document.settings?.canvas.height ?? 1920,
            frameRate: document.settings?.frameRate ?? 30,
            trackCount: document.tracks.count,
            clipCount: document.tracks.reduce(0) { $0 + $1.clips.count },
            durationUs: document.durationUs,
            revision: document.revision,
            savedAt: dependencies.clock(),
            isReadOnly: false
        )
        projects.removeAll { $0.id == fallback.id }
        projects.insert(fallback, at: 0)
        return fallback
    }

    /// Removes a project and its sync-outbox entries via the store's own delete.
    public func deleteProject(projectID: String) async throws {
        do {
            try await dependencies.projectStore.delete(projectID: projectID)
        } catch {
            let mapped = AVIRAAppError.map(error)
            lastError = mapped
            record(.error, "project", "Delete failed for \(projectID): \(mapped.message)")
            throw mapped
        }
        projects.removeAll { $0.id == projectID }
        record(.info, "project", "Deleted \(projectID).")
    }

    // MARK: - Media commands

    /// Copies a media file into durable app-owned storage and refreshes the library.
    ///
    /// Security-scoped access is handled inside `AVIRAMediaFileStore.importFile`,
    /// so no caller needs to remember to balance it.
    public func importMedia(
        sourceURL: URL,
        identifier: String,
        kind: AVIRAMediaKind? = nil
    ) async throws -> AVIRAMediaFile {
        let resolvedKind = kind ?? AVIRAMediaClassifier.kind(for: sourceURL)
        guard resolvedKind != .other else {
            throw AVIRAImportError.unsupportedFormat(sourceURL.pathExtension)
        }
        do {
            let file = try await dependencies.mediaStore.importFile(
                sourceURL: sourceURL,
                identifier: identifier,
                kind: resolvedKind,
                fileExtension: sourceURL.pathExtension
            )
            mediaFiles.removeAll { $0.id == file.id }
            mediaFiles.append(file)
            record(.info, "media", "Imported \(file.id).")
            return file
        } catch {
            let mapped = AVIRAAppError.map(error)
            lastError = mapped
            record(.error, "media", "Import failed: \(mapped.message)")
            throw mapped
        }
    }

    // MARK: - Diagnostics

    private func record(_ level: AVIRALogLevel, _ category: String, _ message: String) {
        dependencies.log.record(
            AVIRALogEvent(
                level: level,
                category: category,
                message: message,
                timestamp: dependencies.clock()
            )
        )
    }
}

// MARK: - Project factory

/// Builds new project documents with the same defaults the legacy repository uses.
public enum AVIRAProjectFactory {
    public static let defaultCanvas = AVIRACanvas(width: 1080, height: 1920)

    /// Creates a schema-v4 document with one video and one audio track.
    ///
    /// `id` is passed in rather than generated so tests are deterministic; the
    /// app supplies `makeProjectID()`.
    public static func makeDocument(
        id: String = makeProjectID(),
        title: String,
        canvas: AVIRACanvas = defaultCanvas,
        frameRate: Int = 30,
        now: Date = Date()
    ) -> AVIRATimelineDocument {
        let timebase = AVIRATimebase.forFrameRate(frameRate)
        let tracks = [
            AVIRATimelineTrack(id: "track-video-1", name: "Video", kind: .video),
            AVIRATimelineTrack(id: "track-audio-1", name: "Audio", kind: .audio)
        ]
        let settings = AVIRAProjectSettings(
            canvas: canvas,
            frameRate: frameRate,
            timebase: timebase,
            workingColorSpace: "rec709",
            audioSampleRate: 48_000,
            audioChannels: 2
        )
        return AVIRATimelineDocument(
            id: id,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Untitled project"
                : title,
            durationUs: 0,
            playheadUs: 0,
            tracks: tracks,
            assets: [],
            markers: [],
            selection: AVIRATimelineSelection(),
            revision: 0,
            settings: settings
        )
    }

    /// Generates an identifier matching the legacy `project-<timestamp>-<suffix>` shape.
    public static func makeProjectID(now: Date = Date()) -> String {
        let millis = Int(now.timeIntervalSince1970 * 1000)
        let suffix = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()
        return "project-\(millis)-\(suffix)"
    }
}

extension AVIRATimebase {
    /// Maps a nominal frame rate to its timebase, including NTSC rates.
    public static func forFrameRate(_ frameRate: Int) -> AVIRATimebase {
        switch frameRate {
        case 24: return .fps24
        case 25: return (try? AVIRATimebase(num: 25, den: 1)) ?? .fps24
        case 30: return .fps30
        case 50: return (try? AVIRATimebase(num: 50, den: 1)) ?? .fps30
        case 60: return .fps60
        case 23, 24_000: return .fps23976
        case 29, 30_000: return .fps2997
        case 59, 60_000: return .fps5994
        default: return .fps30
        }
    }
}
