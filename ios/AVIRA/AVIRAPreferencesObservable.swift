import SwiftUI
import AVIRAStudioCore

/// MainActor observable wrapper around `AVIRAUserPreferencesStore` so SwiftUI views
/// immediately react to appearance, haptics, export defaults, recent projects, and
/// launch restoration settings.
@MainActor
final class AVIRAAppPreferences: ObservableObject {
    static let shared = AVIRAAppPreferences()

    private let store: AVIRAUserPreferencesStore

    @Published var appearance: AVIRAAppearancePreference {
        didSet { store.appearance = appearance }
    }

    @Published var hapticsEnabled: Bool {
        didSet { store.hapticsEnabled = hapticsEnabled }
    }

    @Published var exportFormat: AVIRAExportFormatPreference {
        didSet { store.exportFormat = exportFormat }
    }

    @Published var exportQuality: Double {
        didSet { store.exportQuality = exportQuality }
    }

    @Published var autoSaveToPhotos: Bool {
        didSet { store.autoSaveToPhotos = autoSaveToPhotos }
    }

    @Published var reopenLastProjectOnLaunch: Bool {
        didSet { store.reopenLastProjectOnLaunch = reopenLastProjectOnLaunch }
    }

    @Published private(set) var recentProjects: [AVIRARecentProject]
    @Published private(set) var lastOpenedSession: AVIRALastOpenedSession?

    init(store: AVIRAUserPreferencesStore = AVIRAUserPreferencesStore()) {
        self.store = store
        self.appearance = store.appearance
        self.hapticsEnabled = store.hapticsEnabled
        self.exportFormat = store.exportFormat
        self.exportQuality = store.exportQuality
        self.autoSaveToPhotos = store.autoSaveToPhotos
        self.reopenLastProjectOnLaunch = store.reopenLastProjectOnLaunch
        self.recentProjects = store.recentProjects.items
        self.lastOpenedSession = store.lastOpenedSession
    }

    var preferredColorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var resolvedPhotoExportFormat: AVIRAPhotoExportFormat {
        exportFormat.engineFormat(quality: exportQuality)
    }

    func recordRecentProject(id: String, title: String, mode: AVIRAStudioMode, openedAt: Date = Date()) {
        store.recordRecentProject(id: id, title: title, mode: mode, openedAt: openedAt)
        recentProjects = store.recentProjects.items
    }

    func recordLastSession(projectID: String?, title: String, mode: AVIRAStudioMode) {
        let session = AVIRALastOpenedSession(projectID: projectID, projectTitle: title, mode: mode)
        store.lastOpenedSession = session
        lastOpenedSession = session
    }

    func clearLastSession() {
        store.lastOpenedSession = nil
        lastOpenedSession = nil
    }

    func resetTips() {
        store.resetTips()
    }

    func resetSettings() {
        store.resetSettings()
        appearance = store.appearance
        hapticsEnabled = store.hapticsEnabled
        exportFormat = store.exportFormat
        exportQuality = store.exportQuality
        autoSaveToPhotos = store.autoSaveToPhotos
        reopenLastProjectOnLaunch = store.reopenLastProjectOnLaunch
    }
}

// MARK: - Localized Labels for Core Enums

extension AVIRAAppearancePreference {
    var localizedTitle: String {
        switch self {
        case .system: return String(localized: "System")
        case .light: return String(localized: "Light")
        case .dark: return String(localized: "Dark")
        }
    }
}

extension AVIRAStudioMode {
    var localizedDisplayName: String {
        switch self {
        case .photo: return String(localized: "Photo")
        case .video: return String(localized: "Video")
        case .wallpaper: return String(localized: "Wallpaper")
        case .create: return String(localized: "Create")
        }
    }
}

extension AVIRAContextualToolGroup {
    var localizedTitle: String {
        switch self {
        case .photoAdjust: return String(localized: "Adjust")
        case .photoPresets: return String(localized: "Presets")
        case .photoCrop: return String(localized: "Crop")
        case .photoBrush: return String(localized: "Brush")
        case .photoExport: return String(localized: "Export")
        case .videoTransport: return String(localized: "Transport")
        case .videoTimeline: return String(localized: "Timeline")
        case .videoRenderQueue: return String(localized: "Queue")
        case .wallpaperPreview: return String(localized: "Preview")
        case .wallpaperLayout: return String(localized: "Layout")
        case .wallpaperExport: return String(localized: "Export")
        case .createPrompt: return String(localized: "Prompt")
        case .createStyle: return String(localized: "Style")
        case .createPreview: return String(localized: "Preview")
        case .createExport: return String(localized: "Export")
        }
    }
}
