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

    init() {
        self.projectStore = try? AVIRAProjectFileStore()
        photoModel.onRenderQueueEvent = { [weak self] event in
            self?.handlePhotoExportEvent(event)
        }
        wallpaperModel.onRenderQueueEvent = { [weak self] event in
            self?.handleWallpaperExportEvent(event)
        }
    }

    // MARK: - Mode & Surface Transitions

    func openMode(_ mode: AVIRAStudioMode) {
        AVIRADesignSystem.haptic(.light)
        nav.switchMode(to: mode, enterWorkspace: true)
        if mode == .video {
            refreshVideoProjects()
        }
    }

    func switchMode(_ mode: AVIRAStudioMode) {
        AVIRADesignSystem.haptic(.light)
        nav.switchMode(to: mode, enterWorkspace: true)
        if mode == .video {
            refreshVideoProjects()
        }
    }

    func closeWorkspace() {
        photoModel.persistDocumentOnly()
        nav.closeWorkspace()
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
            let preset = photoModel.document.activePreset?.label ?? "Custom"
            let summary = photoModel.hasSource ? "\(dims) · \(preset)" : "Ready to import"
            return AVIRAProjectPillSnapshot(
                projectID: photoModel.document.id,
                title: photoProjectName,
                mode: .photo,
                metadataSummary: summary,
                saveState: photoModel.isExporting ? .saving : .saved
            )

        case .video:
            let summary = activeVideoProjectID != nil ? activeVideoDurationLabel : "\(videoProjects.count) projects"
            return AVIRAProjectPillSnapshot(
                projectID: activeVideoProjectID,
                title: activeVideoProjectTitle,
                mode: .video,
                metadataSummary: summary,
                saveState: .saved
            )

        case .wallpaper:
            let device = wallpaperModel.document.device
            let res = "\(device.pixelSize.width)×\(device.pixelSize.height)"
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
        showToast("Renamed to \(trimmed)")
    }

    func duplicateCurrentProject() {
        nav.dismissActiveSurface()
        switch nav.activeMode {
        case .video:
            guard let id = activeVideoProjectID, let store = projectStore else {
                showToast("Select a video project first")
                return
            }
            Task {
                guard let decoded = try? await store.load(projectID: id) else {
                    showToast("Select a video project first")
                    return
                }
                var copy = decoded.stored.document
                copy.id = UUID().uuidString.lowercased()
                copy.title = "\(copy.title) Copy"
                do {
                    try await store.save(copy)
                    activeVideoProjectID = copy.id
                    activeVideoProjectTitle = copy.title
                    nav.setProject(id: copy.id, title: copy.title, for: .video)
                    refreshVideoProjects()
                    showToast("Duplicated \(copy.title)")
                } catch {
                    showToast("Duplicate failed: \(error.localizedDescription)")
                }
            }
        case .photo:
            photoProjectName = "\(photoProjectName) Copy"
            photoModel.persistDocumentOnly()
            showToast("Saved photo session copy")
        case .wallpaper:
            wallpaperProjectName = "\(wallpaperProjectName) Copy"
            showToast("Duplicated wallpaper setup")
        case .create:
            showToast("Create session preserved")
        }
    }

    func saveCurrentProject() {
        nav.dismissActiveSurface()
        switch nav.activeMode {
        case .photo:
            photoModel.persistDocumentOnly()
            showToast("Photo session saved")
        case .wallpaper:
            showToast("Wallpaper settings saved")
        case .video:
            showToast("Video project auto-saved")
        case .create:
            showToast("Create workflow preserved")
        }
    }

    func exportCurrentProject() {
        nav.dismissActiveSurface()
        switch nav.activeMode {
        case .photo:
            guard photoModel.hasSource else {
                showToast("Import a photo before exporting")
                return
            }
            photoModel.exportToFile()
        case .wallpaper:
            guard wallpaperModel.hasSource else {
                showToast("Import a wallpaper image before exporting")
                return
            }
            Task { await wallpaperModel.exportWallpaper() }
        case .video:
            isRenderQueuePresented = true
        case .create:
            if photoModel.hasSource {
                photoModel.applyPreset(createWorkflow.selectedPreset)
                photoModel.setCropPreset(createWorkflow.aspectRatio)
                photoModel.exportToFile()
            } else {
                showToast("Select a source asset in Stage 1 to export")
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
                onRetry: { [weak self] in self?.photoModel.exportToFile() },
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
