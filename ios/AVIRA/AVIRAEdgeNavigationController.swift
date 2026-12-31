import SwiftUI
import AVIRAStudioCore

// MARK: - Wallpaper Preview Mode

enum AVIRAWallpaperPreviewSurface: String, CaseIterable, Identifiable {
    case lockScreen
    case homeScreen

    var id: String { rawValue }

    var label: String {
        switch self {
        case .lockScreen: return "Lock Screen"
        case .homeScreen: return "Home Screen"
        }
    }

    var symbol: String {
        switch self {
        case .lockScreen: return "lock.fill"
        case .homeScreen: return "square.grid.2x2"
        }
    }
}

// MARK: - Render Queue Manager

@MainActor
final class AVIRARenderQueueManager: ObservableObject {
    @Published private(set) var state = AVIRARenderQueueState()
    private var retryHandlers: [UUID: () -> Void] = [:]
    private var cancelHandlers: [UUID: () -> Void] = [:]

    var jobs: [AVIRARenderJob] { state.jobs }
    var activeCount: Int { state.activeCount }

    @discardableResult
    func enqueue(
        title: String,
        mode: AVIRAStudioMode,
        outputType: AVIRARenderOutputType,
        onRetry: (() -> Void)? = nil,
        onCancel: (() -> Void)? = nil
    ) -> AVIRARenderJob {
        let job = state.enqueue(title: title, mode: mode, outputType: outputType)
        if let onRetry { retryHandlers[job.id] = onRetry }
        if let onCancel { cancelHandlers[job.id] = onCancel }
        return job
    }

    func markProcessing(id: UUID, progress: Double? = nil) {
        state.markProcessing(id: id, progress: progress)
    }

    func markCompleted(id: UUID, outputURL: URL?) {
        state.markCompleted(id: id, outputURL: outputURL)
        cancelHandlers.removeValue(forKey: id)
    }

    func markFailed(id: UUID, message: String) {
        state.markFailed(id: id, message: message)
        cancelHandlers.removeValue(forKey: id)
    }

    func cancel(id: UUID) {
        cancelHandlers[id]?()
        state.cancel(id: id)
        cancelHandlers.removeValue(forKey: id)
    }

    func retry(id: UUID) {
        guard state.retry(id: id) != nil else { return }
        retryHandlers[id]?()
    }

    func removeCompleted(id: UUID) {
        state.removeCompleted(id: id)
        retryHandlers.removeValue(forKey: id)
        cancelHandlers.removeValue(forKey: id)
    }

    func clearCompleted() {
        let terminalIDs = state.jobs.filter { $0.status.isTerminal }.map(\.id)
        state.clearCompleted()
        for id in terminalIDs {
            retryHandlers.removeValue(forKey: id)
            cancelHandlers.removeValue(forKey: id)
        }
    }
}

// MARK: - Centralized Edge Navigation Controller

@MainActor
final class AVIRAEdgeNavigationController: ObservableObject {
    @Published var nav = AVIRAEdgeNavigationState()
    @Published var createWorkflow = AVIRACreateWorkflowState()
    @Published var brushSettings = AVIRABrushSettings.default
    @Published var brushMask = AVIRABrushMaskState()
    @Published var isPhotoFavorite = false
    @Published var photoProjectName = "Photo Studio"
    @Published var wallpaperProjectName = "Wallpaper Studio"
    @Published var wallpaperPreviewSurface: AVIRAWallpaperPreviewSurface = .lockScreen

    // Active native video project metadata synchronized from real AVIRAProjectFileStore
    @Published var activeVideoProjectID: String?
    @Published var activeVideoProjectTitle = "Video Studio"
    @Published var activeVideoDurationLabel = "00:00"
    @Published var videoProjects: [AVIRADecodedProject] = []

    // Auxiliary modals
    @Published var isRenderQueuePresented = false
    @Published var isSearchPresented = false
    @Published var isRenameSheetPresented = false
    @Published var renameDraft = ""
    @Published var isProjectDetailsPresented = false
    @Published var statusToast: String?

    // Shared studio session models — preserved across mode switches
    let photoModel = AVIRAPhotoEditorModel()
    let wallpaperModel = AVIRAWallpaperEditorModel()
    let renderQueue = AVIRARenderQueueManager()

    private let projectStore: AVIRAProjectFileStore?
    private let videoExportEngine = AVIRAExportEngine()

    init() {
        self.projectStore = try? AVIRAProjectFileStore()
        self.createWorkflow.exportFormat = AVIRAAppPreferences.shared.exportFormat.displayName
        photoModel.onRenderQueueEvent = { [weak self] event in
            self?.handlePhotoExportEvent(event)
        }
        wallpaperModel.onRenderQueueEvent = { [weak self] event in
            self?.handleWallpaperExportEvent(event)
        }
    }

    // MARK: - Mode & Surface Transitions

    /// Snapshots the project currently in the workspace before the mode changes,
    /// so Recent Projects reopens it with its latest edits.
    private func snapshotOutgoingProject() {
        guard nav.isWorkspaceActive else { return }
        switch nav.activeMode {
        case .photo, .create:
            photoModel.snapshotProjectCopy()
        case .wallpaper:
            wallpaperModel.snapshotProjectCopy()
        case .video:
            break
        }
    }

    func openMode(_ mode: AVIRAStudioMode) {
        snapshotOutgoingProject()
        AVIRADesignSystem.haptic(.light)
        nav.switchMode(to: mode, enterWorkspace: true)
        if mode == .video {
            refreshVideoProjects()
        }
        recordCurrentSession()
    }

    func switchMode(_ mode: AVIRAStudioMode) {
        snapshotOutgoingProject()
        AVIRADesignSystem.haptic(.light)
        nav.switchMode(to: mode, enterWorkspace: true)
        if mode == .video {
            refreshVideoProjects()
        }
        recordCurrentSession()
    }

    func closeWorkspace() {
        snapshotOutgoingProject()
        photoModel.persistDocumentOnly()
        wallpaperModel.persistSession()
        AVIRAAppPreferences.shared.clearLastSession()
        nav.closeWorkspace()
    }

    func recordCurrentSession() {
        // Snapshot photo/wallpaper projects by id so Recent Projects can reopen them.
        switch nav.activeMode {
        case .photo, .create:
            photoModel.snapshotProjectCopy()
        case .wallpaper:
            wallpaperModel.snapshotProjectCopy()
        case .video:
            break
        }
        let pill = currentProjectPill
        let projectID = pill.projectID ?? "\(nav.activeMode.rawValue)-session"
        AVIRAAppPreferences.shared.recordRecentProject(
            id: projectID,
            title: pill.title,
            mode: nav.activeMode
        )
        AVIRAAppPreferences.shared.recordLastSession(
            projectID: pill.projectID,
            title: pill.title,
            mode: nav.activeMode
        )
    }

    func restoreLastSession(_ session: AVIRALastOpenedSession) {
        switch session.mode {
        case .photo:
            photoProjectName = session.projectTitle
            if let id = session.projectID, id != photoModel.document.id {
                _ = photoModel.loadProjectCopy(id: id)
            }
            nav.setProject(id: photoModel.document.id, title: photoProjectName, for: .photo)
            openMode(.photo)
        case .wallpaper:
            wallpaperProjectName = session.projectTitle
            if let id = session.projectID, id != wallpaperModel.document.id {
                _ = wallpaperModel.loadProjectCopy(id: id)
            }
            nav.setProject(id: wallpaperModel.document.id, title: wallpaperProjectName, for: .wallpaper)
            openMode(.wallpaper)
        case .video:
            activeVideoProjectID = session.projectID
            activeVideoProjectTitle = session.projectTitle
            nav.setProject(id: session.projectID, title: session.projectTitle, for: .video)
            openMode(.video)
        case .create:
            openMode(.create)
        }
    }

    func openRecentProject(_ recent: AVIRARecentProject) {
        nav.dismissActiveSurface()
        switch recent.mode {
        case .photo:
            photoProjectName = recent.title
            if recent.id != photoModel.document.id {
                _ = photoModel.loadProjectCopy(id: recent.id)
            }
            nav.setProject(id: recent.id, title: recent.title, for: .photo)
            openMode(.photo)
        case .wallpaper:
            wallpaperProjectName = recent.title
            if recent.id != wallpaperModel.document.id {
                _ = wallpaperModel.loadProjectCopy(id: recent.id)
            }
            nav.setProject(id: recent.id, title: recent.title, for: .wallpaper)
            openMode(.wallpaper)
        case .video:
            activeVideoProjectID = recent.id
            activeVideoProjectTitle = recent.title
            nav.setProject(id: recent.id, title: recent.title, for: .video)
            openMode(.video)
        case .create:
            openMode(.create)
        }
    }

    func expandDrawer() {
        AVIRADesignSystem.haptic(.light)
        nav.expandDrawer()
    }

    func collapseDrawer() {
        nav.collapseDrawer()
    }

    func toggleDrawer() {
        AVIRADesignSystem.haptic(.light)
        nav.toggleDrawer()
    }

    func toggleStudioMenu() {
        AVIRADesignSystem.haptic(.light)
        nav.toggleStudioMenu()
    }

    func toggleProjectPill() {
        AVIRADesignSystem.haptic(.light)
        nav.toggleProjectPill()
    }

    func dismissActiveSurface() {
        nav.dismissActiveSurface()
    }

    func selectToolGroup(_ group: AVIRAContextualToolGroup) {
        AVIRADesignSystem.haptic(.light)
        nav.selectToolGroup(group)
    }

    // MARK: - Real Project Pill Metadata

    var currentProjectPill: AVIRAProjectPillSnapshot {
        switch nav.activeMode {
        case .photo:
            let dims = photoModel.outputSummaryLabel ?? "No photo"
            let preset = photoModel.document.activePreset.label
            let summary = photoModel.hasSource ? "\(dims) · \(preset)" : "Ready to import"
            return AVIRAProjectPillSnapshot(
                projectID: photoModel.document.id,
                title: photoProjectName,
                mode: .photo,
                metadataSummary: summary,
                saveState: photoModel.isExporting ? .saving : .saved
            )

        case .video:
            let summary = activeVideoProjectID != nil ? activeVideoDurationLabel : String(localized: "\(videoProjects.count) projects")
            return AVIRAProjectPillSnapshot(
                projectID: activeVideoProjectID,
                title: activeVideoProjectTitle,
                mode: .video,
                metadataSummary: summary,
                saveState: .saved
            )

        case .wallpaper:
            let device = wallpaperModel.document.device
            let res = AVIRAFormatters.dimensions(width: device.pixelSize.width, height: device.pixelSize.height)
            let summary = "\(device.label) · \(res)"
            return AVIRAProjectPillSnapshot(
                projectID: wallpaperModel.document.id,
                title: wallpaperProjectName,
                mode: .wallpaper,
                metadataSummary: summary,
                saveState: wallpaperModel.isExporting ? .saving : .saved
            )

        case .create:
            let stage = createWorkflow.currentStage
            return AVIRAProjectPillSnapshot(
                projectID: "create-session",
                title: "Create Studio",
                mode: .create,
                metadataSummary: "Stage \(stage.rawValue)/4 · \(stage.title)",
                saveState: .saved
            )
        }
    }

    // MARK: - Project Pill Real Actions

    func beginRename() {
        nav.dismissActiveSurface()
        renameDraft = currentProjectPill.title
        isRenameSheetPresented = true
    }

    func commitRename() {
        let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        switch nav.activeMode {
        case .photo:
            photoProjectName = trimmed
            nav.setProject(id: photoModel.document.id, title: trimmed, for: .photo)
        case .wallpaper:
            wallpaperProjectName = trimmed
            nav.setProject(id: wallpaperModel.document.id, title: trimmed, for: .wallpaper)
        case .video:
            activeVideoProjectTitle = trimmed
            if let id = activeVideoProjectID, let store = projectStore {
                nav.setProject(id: id, title: trimmed, for: .video)
                Task {
                    if let decoded = try? await store.load(projectID: id), !decoded.isReadOnly {
                        var doc = decoded.stored.document
                        doc.title = trimmed
                        try? await store.save(doc)
                        refreshVideoProjects()
                    }
                }
            }
        case .create:
            break
        }
        isRenameSheetPresented = false
        showToast(String(localized: "Renamed to \(trimmed)"))
    }

    func duplicateCurrentProject() {
        nav.dismissActiveSurface()
        switch nav.activeMode {
        case .video:
            guard let id = activeVideoProjectID, let store = projectStore else {
                showToast(String(localized: "Select a video project first"))
                return
            }
            Task {
                guard let decoded = try? await store.load(projectID: id) else {
                    showToast(String(localized: "Select a video project first"))
                    return
                }
                var copy = decoded.stored.document
                copy.id = UUID().uuidString.lowercased()
                copy.title = String(localized: "\(copy.title) Copy")
                do {
                    try await store.save(copy)
                    activeVideoProjectID = copy.id
                    activeVideoProjectTitle = copy.title
                    nav.setProject(id: copy.id, title: copy.title, for: .video)
                    refreshVideoProjects()
                    recordCurrentSession()
                    showToast(String(localized: "Duplicated \(copy.title)"))
                } catch {
                    showToast(String(localized: "Duplicate failed: \(error.localizedDescription)"))
                }
            }
        case .photo:
            let copyTitle = String(localized: "\(photoProjectName) Copy")
            let copyDoc = photoModel.duplicateCurrentSession(newTitle: copyTitle)
            photoProjectName = copyTitle
            nav.setProject(id: copyDoc.id, title: copyTitle, for: .photo)
            recordCurrentSession()
            showToast(String(localized: "Duplicated \(copyTitle)"))
        case .wallpaper:
            let copyTitle = String(localized: "\(wallpaperProjectName) Copy")
            let copyDoc = wallpaperModel.duplicateCurrentSession(newTitle: copyTitle)
            wallpaperProjectName = copyTitle
            nav.setProject(id: copyDoc.id, title: copyTitle, for: .wallpaper)
            recordCurrentSession()
            showToast(String(localized: "Duplicated \(copyTitle)"))
        case .create:
            showToast(String(localized: "Create session preserved"))
        }
    }

    func saveCurrentProject() {
        nav.dismissActiveSurface()
        switch nav.activeMode {
        case .photo:
            photoModel.persistDocumentOnly()
            recordCurrentSession()
            showToast(String(localized: "Photo session saved"))
        case .wallpaper:
            wallpaperModel.persistSession()
            recordCurrentSession()
            showToast(String(localized: "Wallpaper project saved"))
        case .video:
            guard let store = projectStore else {
                showToast(String(localized: "Project storage unavailable"))
                return
            }
            Task {
                if let id = activeVideoProjectID, let decoded = try? await store.load(projectID: id) {
                    var doc = decoded.stored.document
                    doc.title = activeVideoProjectTitle
                    do {
                        try await store.save(doc)
                        refreshVideoProjects()
                        recordCurrentSession()
                        showToast(String(localized: "Video project saved"))
                    } catch {
                        showToast(String(localized: "Save failed: \(error.localizedDescription)"))
                    }
                } else {
                    createQuickVideoProject(title: activeVideoProjectTitle)
                    showToast(String(localized: "Video project saved"))
                }
            }
        case .create:
            photoModel.persistDocumentOnly()
            showToast(String(localized: "Create workflow saved"))
        }
    }

    func exportCurrentProject() {
        nav.dismissActiveSurface()
        switch nav.activeMode {
        case .photo:
            guard photoModel.hasSource else {
                showToast(String(localized: "Import a photo before exporting"))
                return
            }
            photoModel.exportToFile(brushMask: brushMask)
        case .wallpaper:
            guard wallpaperModel.hasSource else {
                showToast(String(localized: "Import a wallpaper image before exporting"))
                return
            }
            Task { await wallpaperModel.exportWallpaper() }
        case .video:
            exportActiveVideoProject()
        case .create:
            if photoModel.hasSource {
                photoModel.exportFormat = AVIRAPhotoExportFormatChoice(rawValue: createWorkflow.exportFormat.lowercased()) ?? photoModel.exportFormat
                photoModel.applyPreset(createWorkflow.selectedPreset)
                photoModel.setCropPreset(createWorkflow.aspectRatio)
                photoModel.exportToFile(brushMask: brushMask)
            } else {
                showToast(String(localized: "Select a source asset in Stage 1 to export"))
            }
        }
    }

    private func exportActiveVideoProject() {
        guard let id = activeVideoProjectID, let store = projectStore else {
            showToast(String(localized: "Select a video project first"))
            isRenderQueuePresented = true
            return
        }
        isRenderQueuePresented = true
        Task {
            guard let decoded = try? await store.load(projectID: id) else {
                showToast(String(localized: "Could not load video project"))
                return
            }
            let doc = decoded.stored.document
            let hasClips = doc.tracks.contains { !$0.clips.isEmpty }
            guard hasClips else {
                showToast(String(localized: "Add at least one clip before exporting"))
                return
            }
            let mediaRoot: URL
            if let mediaStore = try? AVIRAMediaFileStore() {
                mediaRoot = mediaStore.storageRootURL
            } else {
                mediaRoot = FileManager.default.temporaryDirectory
            }
            let resolver = AVIRAEditorMediaResolver(mediaRootURL: mediaRoot, prefersProxies: false)
            let exportDir: URL
            if let customDir = ProcessInfo.processInfo.environment["AVIRA_EXPORT_OUTPUT_DIR"], !customDir.isEmpty {
                exportDir = URL(fileURLWithPath: customDir, isDirectory: true)
            } else {
                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                    ?? FileManager.default.temporaryDirectory
                exportDir = docs.appendingPathComponent("AVIRAExports", isDirectory: true)
            }
            let request = AVIRAExportRequest(
                fileName: doc.title.isEmpty ? "AVIRA-Video" : doc.title,
                codec: .h264,
                quality: .high,
                destinationDirectory: exportDir
            )
            let job = renderQueue.enqueue(
                title: doc.title,
                mode: .video,
                outputType: .videoMP4,
                onRetry: { [weak self] in self?.exportActiveVideoProject() },
                onCancel: { [weak self] in
                    guard let self else { return }
                    Task { await self.videoExportEngine.cancelActiveExport() }
                }
            )
            renderQueue.markProcessing(id: job.id, progress: 0.05)
            do {
                let plan = try await videoExportEngine.makePlan(document: doc, resolver: resolver, request: request)
                let outputURL = try await videoExportEngine.export(plan: plan) { [weak self] progress in
                    Task { @MainActor in
                        self?.renderQueue.markProcessing(id: job.id, progress: progress)
                    }
                }
                renderQueue.markCompleted(id: job.id, outputURL: outputURL)
                AVIRADesignSystem.haptic(.medium)
                showToast(String(localized: "Video exported"))
            } catch {
                renderQueue.markFailed(id: job.id, message: error.localizedDescription)
                showToast(String(localized: "Video export failed"))
            }
        }
    }

    func refreshVideoProjects() {
        guard let store = projectStore else { return }
        Task {
            if let list = try? await store.list() {
                videoProjects = list
                if activeVideoProjectID == nil, let first = list.first {
                    selectVideoProject(first)
                }
            }
        }
    }

    func selectVideoProject(_ project: AVIRADecodedProject) {
        activeVideoProjectID = project.stored.document.id
        activeVideoProjectTitle = project.stored.document.title
        nav.setProject(id: project.stored.document.id, title: project.stored.document.title, for: .video)
    }

    func createQuickVideoProject(title: String = "Untitled Video") {
        guard let store = projectStore else { return }
        Task {
            let videoTrack = AVIRATimelineTrack(id: UUID().uuidString.lowercased(), name: "Video 1", kind: .video)
            let audioTrack = AVIRATimelineTrack(id: UUID().uuidString.lowercased(), name: "Audio 1", kind: .audio)
            guard let timebase = try? AVIRATimebase(num: 30, den: 1) else { return }
            let settings = AVIRAProjectSettings(
                canvas: AVIRACanvas(width: 1920, height: 1080),
                frameRate: 30,
                timebase: timebase,
                workingColorSpace: "rec709",
                audioSampleRate: 48_000,
                audioChannels: 2
            )
            let doc = AVIRATimelineDocument(
                id: UUID().uuidString.lowercased(),
                title: title,
                durationUs: 1_000_000,
                playheadUs: 0,
                tracks: [videoTrack, audioTrack],
                assets: [],
                markers: [],
                selection: AVIRATimelineSelection(),
                revision: 0,
                settings: settings
            )
            if (try? await store.save(doc)) != nil {
                activeVideoProjectID = doc.id
                activeVideoProjectTitle = doc.title
                nav.setProject(id: doc.id, title: doc.title, for: .video)
                refreshVideoProjects()
                openMode(.video)
            }
        }
    }

    func showToast(_ message: String) {
        statusToast = message
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self.statusToast == message {
                self.statusToast = nil
            }
        }
    }

    // MARK: - Render Queue Event Wiring

    private var activePhotoJobID: UUID?
    private var activeWallpaperJobID: UUID?

    private func handlePhotoExportEvent(_ event: AVIRAStudioExportEvent) {
        switch event {
        case .started(let title, let outputType):
            let job = renderQueue.enqueue(
                title: title,
                mode: .photo,
                outputType: outputType,
                onRetry: { [weak self] in self?.photoModel.exportToFile(brushMask: self?.brushMask) },
                onCancel: { [weak self] in self?.photoModel.cancelExport() }
            )
            activePhotoJobID = job.id
            renderQueue.markProcessing(id: job.id, progress: 0.25)
        case .completed(let url):
            if let id = activePhotoJobID {
                renderQueue.markCompleted(id: id, outputURL: url)
                activePhotoJobID = nil
            }
        case .failed(let message):
            if let id = activePhotoJobID {
                renderQueue.markFailed(id: id, message: message)
                activePhotoJobID = nil
            }
        case .cancelled:
            if let id = activePhotoJobID {
                renderQueue.cancel(id: id)
                activePhotoJobID = nil
            }
        }
    }

    private func handleWallpaperExportEvent(_ event: AVIRAStudioExportEvent) {
        switch event {
        case .started(let title, let outputType):
            let job = renderQueue.enqueue(
                title: title,
                mode: .wallpaper,
                outputType: outputType,
                onRetry: { [weak self] in
                    guard let self else { return }
                    Task { await self.wallpaperModel.exportWallpaper() }
                }
            )
            activeWallpaperJobID = job.id
            renderQueue.markProcessing(id: job.id, progress: 0.3)
        case .completed(let url):
            if let id = activeWallpaperJobID {
                renderQueue.markCompleted(id: id, outputURL: url)
                activeWallpaperJobID = nil
            }
        case .failed(let message):
            if let id = activeWallpaperJobID {
                renderQueue.markFailed(id: id, message: message)
                activeWallpaperJobID = nil
            }
        case .cancelled:
            if let id = activeWallpaperJobID {
                renderQueue.cancel(id: id)
                activeWallpaperJobID = nil
            }
        }
    }
}

/// Shared export lifecycle callback bridged from existing studio models into the real Render Queue.
enum AVIRAStudioExportEvent {
    case started(title: String, outputType: AVIRARenderOutputType)
    case completed(URL?)
    case failed(String)
    case cancelled
}
