import Foundation

// MARK: - Studio Mode

/// The four primary creative modes exposed by the edge Mode Dock and Studio Drawer.
public enum AVIRAStudioMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case photo
    case video
    case wallpaper
    case create

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .photo: return "Photo"
        case .video: return "Video"
        case .wallpaper: return "Wallpaper"
        case .create: return "Create"
        }
    }

    public var shortBadge: String {
        switch self {
        case .photo: return "PHOTO"
        case .video: return "VIDEO"
        case .wallpaper: return "WALL"
        case .create: return "CREATE"
        }
    }

    public var symbolName: String {
        switch self {
        case .photo: return "photo"
        case .video: return "film"
        case .wallpaper: return "iphone.gen3"
        case .create: return "sparkles"
        }
    }

    /// Secondary non-color active indicator symbol used alongside selection shape/border.
    public var activeSymbolName: String {
        switch self {
        case .photo: return "photo.fill"
        case .video: return "film.fill"
        case .wallpaper: return "iphone.gen3"
        case .create: return "sparkles"
        }
    }

    public var defaultToolGroup: AVIRAContextualToolGroup {
        switch self {
        case .photo: return .photoAdjust
        case .video: return .videoTransport
        case .wallpaper: return .wallpaperPreview
        case .create: return .createPrompt
        }
    }

    public var supportedToolGroups: [AVIRAContextualToolGroup] {
        switch self {
        case .photo:
            return [.photoAdjust, .photoPresets, .photoCrop, .photoBrush, .photoExport]
        case .video:
            return [.videoTransport, .videoTimeline, .videoRenderQueue]
        case .wallpaper:
            return [.wallpaperPreview, .wallpaperLayout, .wallpaperExport]
        case .create:
            return [.createPrompt, .createStyle, .createPreview, .createExport]
        }
    }
}

// MARK: - Navigation Surfaces

/// Floating navigation surfaces managed by the centralized edge-navigation controller.
/// Only one primary overlay surface can be active at a time to prevent incompatible
/// surfaces from obstructing each other or the creative canvas.
public enum AVIRAEdgeSurface: String, Codable, Equatable, Sendable {
    case none
    case studioDrawer
    case studioMenu
    case projectPillExpanded
}

/// Destinations exposed inside the secondary Studio Menu surface.
public enum AVIRAStudioMenuDestination: String, Codable, CaseIterable, Identifiable, Sendable {
    case library
    case search
    case projects
    case renderQueue
    case profile

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .library: return "Library"
        case .search: return "Search"
        case .projects: return "Projects"
        case .renderQueue: return "Render Queue"
        case .profile: return "Profile"
        }
    }

    public var symbolName: String {
        switch self {
        case .library: return "photo.on.rectangle"
        case .search: return "magnifyingglass"
        case .projects: return "square.stack.3d.up"
        case .renderQueue: return "tray.and.arrow.down"
        case .profile: return "person.crop.circle"
        }
    }
}

// MARK: - Contextual Tool Groups

public enum AVIRAContextualToolGroup: String, Codable, CaseIterable, Identifiable, Sendable {
    // Photo
    case photoAdjust
    case photoPresets
    case photoCrop
    case photoBrush
    case photoExport
    // Video
    case videoTransport
    case videoTimeline
    case videoRenderQueue
    // Wallpaper
    case wallpaperPreview
    case wallpaperLayout
    case wallpaperExport
    // Create
    case createPrompt
    case createStyle
    case createPreview
    case createExport

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .photoAdjust: return "Adjust"
        case .photoPresets: return "Presets"
        case .photoCrop: return "Crop"
        case .photoBrush: return "Brush"
        case .photoExport: return "Export"
        case .videoTransport: return "Transport"
        case .videoTimeline: return "Timeline"
        case .videoRenderQueue: return "Queue"
        case .wallpaperPreview: return "Preview"
        case .wallpaperLayout: return "Layout"
        case .wallpaperExport: return "Export"
        case .createPrompt: return "Prompt"
        case .createStyle: return "Style"
        case .createPreview: return "Preview"
        case .createExport: return "Export"
        }
    }

    public var symbolName: String {
        switch self {
        case .photoAdjust: return "slider.horizontal.3"
        case .photoPresets: return "camera.filters"
        case .photoCrop: return "crop.rotate"
        case .photoBrush: return "paintbrush.pointed"
        case .photoExport: return "square.and.arrow.up"
        case .videoTransport: return "play.rectangle"
        case .videoTimeline: return "timeline.selection"
        case .videoRenderQueue: return "tray.and.arrow.down"
        case .wallpaperPreview: return "iphone.gen3"
        case .wallpaperLayout: return "rectangle.dashed"
        case .wallpaperExport: return "square.and.arrow.up"
        case .createPrompt: return "text.cursor"
        case .createStyle: return "paintpalette"
        case .createPreview: return "eye"
        case .createExport: return "square.and.arrow.up"
        }
    }

    public var ownerMode: AVIRAStudioMode {
        switch self {
        case .photoAdjust, .photoPresets, .photoCrop, .photoBrush, .photoExport:
            return .photo
        case .videoTransport, .videoTimeline, .videoRenderQueue:
            return .video
        case .wallpaperPreview, .wallpaperLayout, .wallpaperExport:
            return .wallpaper
        case .createPrompt, .createStyle, .createPreview, .createExport:
            return .create
        }
    }
}

// MARK: - Project Pill Metadata

public enum AVIRAProjectSaveState: String, Codable, Equatable, Sendable {
    case saved
    case unsaved
    case saving
    case readOnly

    public var label: String {
        switch self {
        case .saved: return "Saved"
        case .unsaved: return "Unsaved"
        case .saving: return "Saving"
        case .readOnly: return "Read Only"
        }
    }
}

public struct AVIRAProjectPillSnapshot: Equatable, Sendable {
    public var projectID: String?
    public var title: String
    public var mode: AVIRAStudioMode
    public var metadataSummary: String
    public var saveState: AVIRAProjectSaveState

    public init(
        projectID: String? = nil,
        title: String,
        mode: AVIRAStudioMode,
        metadataSummary: String,
        saveState: AVIRAProjectSaveState = .saved
    ) {
        self.projectID = projectID
        self.title = title
        self.mode = mode
        self.metadataSummary = metadataSummary
        self.saveState = saveState
    }

    public var accessibilitySummary: String {
        "\(title), \(mode.title), \(metadataSummary), \(saveState.label)"
    }
}

// MARK: - Create Studio Workflow State

public enum AVIRACreateStage: Int, Codable, CaseIterable, Identifiable, Sendable {
    case prompt = 1
    case style = 2
    case preview = 3
    case export = 4

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .prompt: return "Prompt"
        case .style: return "Style"
        case .preview: return "Preview"
        case .export: return "Export"
        }
    }

    public var next: AVIRACreateStage? {
        AVIRACreateStage(rawValue: rawValue + 1)
    }

    public var previous: AVIRACreateStage? {
        AVIRACreateStage(rawValue: rawValue - 1)
    }
}

public struct AVIRACreateWorkflowState: Codable, Equatable, Sendable {
    public var currentStage: AVIRACreateStage
    public var completedStages: Set<AVIRACreateStage>
    public var promptText: String
    public var sourceAssetURI: String?
    public var selectedPreset: AVIRAPhotoPreset
    public var aspectRatio: AVIRAPhotoCropPreset
    public var intensity: Int
    public var selectedVariantIndex: Int
    public var exportFormat: String

    public init(
        currentStage: AVIRACreateStage = .prompt,
        completedStages: Set<AVIRACreateStage> = [],
        promptText: String = "",
        sourceAssetURI: String? = nil,
        selectedPreset: AVIRAPhotoPreset = .cinema,
        aspectRatio: AVIRAPhotoCropPreset = .original,
        intensity: Int = 75,
        selectedVariantIndex: Int = 0,
        exportFormat: String = "JPEG"
    ) {
        self.currentStage = currentStage
        self.completedStages = completedStages
        self.promptText = promptText
        self.sourceAssetURI = sourceAssetURI
        self.selectedPreset = selectedPreset
        self.aspectRatio = aspectRatio
        self.intensity = max(0, min(100, intensity))
        self.selectedVariantIndex = max(0, min(2, selectedVariantIndex))
        self.exportFormat = exportFormat
    }

    /// Whether the user can advance past the current stage.
    public var canAdvance: Bool {
        switch currentStage {
        case .prompt:
            return !promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sourceAssetURI != nil
        case .style, .preview:
            return true
        case .export:
            return false
        }
    }

    @discardableResult
    public mutating func advance() -> Bool {
        guard canAdvance, let next = currentStage.next else { return false }
        completedStages.insert(currentStage)
        currentStage = next
        return true
    }

    /// Navigates to any completed stage, the current stage, or the immediate next stage if ready.
    @discardableResult
    public mutating func selectStage(_ target: AVIRACreateStage) -> Bool {
        if target == currentStage { return true }
        if completedStages.contains(target) || target.rawValue < currentStage.rawValue {
            currentStage = target
            return true
        }
        if target == currentStage.next && canAdvance {
            return advance()
        }
        return false
    }
}

// MARK: - Gesture Conflict Guard

/// Centralized gesture-arbitration context so edge navigation gestures never interfere
/// with brush drawing, timeline scrubbing, canvas zoom/pan, or iOS system edge regions.
public struct AVIRAGestureContext: Equatable, Sendable {
    public var isBrushActive: Bool
    public var isTimelineScrubbing: Bool
    public var isCanvasZooming: Bool

    public init(
        isBrushActive: Bool = false,
        isTimelineScrubbing: Bool = false,
        isCanvasZooming: Bool = false
    ) {
        self.isBrushActive = isBrushActive
        self.isTimelineScrubbing = isTimelineScrubbing
        self.isCanvasZooming = isCanvasZooming
    }

    public var allowsEdgeDrawerGesture: Bool {
        !isBrushActive && !isTimelineScrubbing && !isCanvasZooming
    }

    /// Evaluates whether a trailing-edge drag should expand the Studio Drawer.
    /// Rejects drags that start inside the top status/notch band or bottom home-indicator band,
    /// or when another canvas interaction owns the gesture.
    public func shouldExpandDrawerOnDrag(
        startX: Double,
        startY: Double,
        translationX: Double,
        containerWidth: Double,
        containerHeight: Double,
        topSafeInset: Double,
        bottomSafeInset: Double,
        edgeActivationWidth: Double = 56,
        minHorizontalThreshold: Double = 24
    ) -> Bool {
        guard allowsEdgeDrawerGesture, containerWidth > 0, containerHeight > 0 else { return false }
        let safeTop = topSafeInset + 16
        let safeBottom = containerHeight - bottomSafeInset - 24
        guard startY >= safeTop && startY <= safeBottom else { return false }
        let isNearTrailingEdge = startX >= (containerWidth - edgeActivationWidth)
        return isNearTrailingEdge && translationX <= -minHorizontalThreshold
    }

    /// Evaluates whether a rightward drag on the open drawer should collapse it back to the compact dock.
    public func shouldCollapseDrawerOnDrag(
        translationX: Double,
        minHorizontalThreshold: Double = 28
    ) -> Bool {
        translationX >= minHorizontalThreshold
    }
}

// MARK: - Centralized Edge Navigation State Machine

/// Single source of truth for the Edge & Notch Navigation System.
/// Guarantees mutually exclusive overlay surfaces and preserves per-mode project
/// and tool state across mode switches.
public struct AVIRAEdgeNavigationState: Equatable, Sendable {
    public var activeMode: AVIRAStudioMode
    public var isWorkspaceActive: Bool
    public var activeSurface: AVIRAEdgeSurface
    public var isContextualToolbarVisible: Bool
    public var selectedToolGroupByMode: [AVIRAStudioMode: AVIRAContextualToolGroup]
    public var preservedProjectIDByMode: [AVIRAStudioMode: String]
    public var activeProjectTitleByMode: [AVIRAStudioMode: String]
    public var gestureContext: AVIRAGestureContext
    public var lastMenuDestination: AVIRAStudioMenuDestination?

    public init(
        activeMode: AVIRAStudioMode = .photo,
        isWorkspaceActive: Bool = false,
        activeSurface: AVIRAEdgeSurface = .none,
        isContextualToolbarVisible: Bool = true,
        selectedToolGroupByMode: [AVIRAStudioMode: AVIRAContextualToolGroup] = [:],
        preservedProjectIDByMode: [AVIRAStudioMode: String] = [:],
        activeProjectTitleByMode: [AVIRAStudioMode: String] = [:],
        gestureContext: AVIRAGestureContext = AVIRAGestureContext(),
        lastMenuDestination: AVIRAStudioMenuDestination? = nil
    ) {
        self.activeMode = activeMode
        self.isWorkspaceActive = isWorkspaceActive
        self.activeSurface = activeSurface
        self.isContextualToolbarVisible = isContextualToolbarVisible
        self.selectedToolGroupByMode = selectedToolGroupByMode
        self.preservedProjectIDByMode = preservedProjectIDByMode
        self.activeProjectTitleByMode = activeProjectTitleByMode
        self.gestureContext = gestureContext
        self.lastMenuDestination = lastMenuDestination
    }

    public var isDrawerExpanded: Bool { activeSurface == .studioDrawer }
    public var isMenuPresented: Bool { activeSurface == .studioMenu }
    public var isProjectPillExpanded: Bool { activeSurface == .projectPillExpanded }

    public var activeToolGroup: AVIRAContextualToolGroup {
        selectedToolGroupByMode[activeMode] ?? activeMode.defaultToolGroup
    }

    // MARK: - Surface Transitions (Mutually Exclusive)

    public mutating func expandDrawer() {
        activeSurface = .studioDrawer
    }

    public mutating func collapseDrawer() {
        if activeSurface == .studioDrawer {
            activeSurface = .none
        }
    }

    public mutating func toggleDrawer() {
        activeSurface = (activeSurface == .studioDrawer) ? .none : .studioDrawer
    }

    public mutating func openStudioMenu() {
        activeSurface = .studioMenu
    }

    public mutating func toggleStudioMenu() {
        activeSurface = (activeSurface == .studioMenu) ? .none : .studioMenu
    }

    public mutating func toggleProjectPill() {
        activeSurface = (activeSurface == .projectPillExpanded) ? .none : .projectPillExpanded
    }

    public mutating func dismissActiveSurface() {
        activeSurface = .none
    }

    // MARK: - Mode Switching (Preserves Project & Tool State)

    /// Switches creative mode without discarding any preserved project ID, title,
    /// or per-mode contextual tool selection. Collapses transient overlays.
    public mutating func switchMode(to mode: AVIRAStudioMode, enterWorkspace: Bool = true) {
        activeMode = mode
        if enterWorkspace {
            isWorkspaceActive = true
        }
        activeSurface = .none
        if selectedToolGroupByMode[mode] == nil {
            selectedToolGroupByMode[mode] = mode.defaultToolGroup
        }
        // Reset brush/scrubbing flags when leaving a mode so gestures stay coherent
        gestureContext.isBrushActive = (mode == .photo && activeToolGroup == .photoBrush)
        gestureContext.isTimelineScrubbing = false
    }

    public mutating func closeWorkspace() {
        isWorkspaceActive = false
        activeSurface = .none
        gestureContext.isBrushActive = false
        gestureContext.isTimelineScrubbing = false
        gestureContext.isCanvasZooming = false
    }

    /// Selects a contextual tool group if it belongs to the active mode.
    @discardableResult
    public mutating func selectToolGroup(_ group: AVIRAContextualToolGroup) -> Bool {
        guard group.ownerMode == activeMode else { return false }
        selectedToolGroupByMode[activeMode] = group
        gestureContext.isBrushActive = (group == .photoBrush)
        return true
    }

    public mutating func setProject(id: String?, title: String?, for mode: AVIRAStudioMode) {
        if let id {
            preservedProjectIDByMode[mode] = id
        } else {
            preservedProjectIDByMode.removeValue(forKey: mode)
        }
        if let title {
            activeProjectTitleByMode[mode] = title
        } else {
            activeProjectTitleByMode.removeValue(forKey: mode)
        }
    }

    public mutating func selectMenuDestination(_ destination: AVIRAStudioMenuDestination) {
        lastMenuDestination = destination
        activeSurface = .none
    }

    /// VoiceOver announcement helper for state changes.
    public var accessibilityStateAnnouncement: String {
        switch activeSurface {
        case .studioDrawer:
            return "Studio Drawer expanded. Active mode: \(activeMode.title)."
        case .studioMenu:
            return "Studio Menu opened."
        case .projectPillExpanded:
            return "Project actions expanded for \(activeMode.title)."
        case .none:
            return "\(activeMode.title) mode active. \(activeToolGroup.title) tool selected."
        }
    }
}
