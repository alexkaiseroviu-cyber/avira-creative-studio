import Foundation

/// AVIRA's centralized SF Symbol catalog (Phase 11).
///
/// Every SF Symbol used by the native SwiftUI interface resolves through this
/// catalog. Cases are semantic identifiers — what the glyph *means* — and each
/// case maps to a verified Apple SF Symbol name. No raw `"systemName"` string
/// literals are scattered across views, and no invented or third-party icon
/// names are permitted.
///
/// Verification rules (see docs/AVIRA_ICONOGRAPHY_STANDARD.md):
/// - Names are checked against Apple's SF Symbols release data. The app's
///   minimum deployment target is iOS 16.4 (SF Symbols 4.1), so every name in
///   this catalog must have been introduced in SF Symbols 4.1 or earlier,
///   except names that declare an explicit availability fallback.
/// - At runtime `AVIRASymbolResolver` (app target) resolves each case and
///   falls back to `fallbackSymbolName` when the primary name is unavailable
///   on the running OS, and to *nothing* (never a broken glyph) when neither
///   resolves. Unresolved cases are surfaced by the symbol diagnostics screen
///   and the `AVIRASymbolAudit`.
///
/// AVIRA brand artwork is intentionally NOT in this catalog: the kinetic
/// prism mark is original vector artwork (`AVIRAKineticPrismArtwork`), not an
/// SF Symbol.
public enum AVIRASymbol: CaseIterable, Sendable, Hashable {

    // MARK: Navigation

    case navigationHome
    case navigationProjects
    case navigationCreate
    case navigationAssets
    case navigationProfile

    // MARK: Tool cards (Home / Create)

    case toolVideoProjects
    case toolPhotoEditor
    case toolWallpaperStudio

    // MARK: Common actions

    case actionCreate
    case actionImportFromFiles
    case actionImportFromPhotos
    case actionDelete
    case actionRevealDetail
    case actionEditControls

    // MARK: Media kinds

    case mediaKindPhoto
    case mediaKindVideo
    case mediaKindAudio
    case mediaKindDocument

    // MARK: Media jobs (Assets)

    case jobKindPreview
    case jobKindExport
    case jobKindProxy
    case jobFailure
    case jobQueueIdle
    case assetsEmptyHero

    // MARK: Status

    case statusSuccess
    case statusError

    // MARK: Editor chrome

    case editorUndo
    case editorRedo
    case editorClearSource
    case editorOutputDimensions

    // MARK: Wallpaper studio

    case wallpaperDeviceIPhone
    case wallpaperDeviceIPad
    case wallpaperOptionSelected
    case wallpaperOptionDeselected

    // MARK: Timeline editor

    case timelineSnap
    case timelineZoomOut
    case timelineZoomIn
    case timelineVideoTrack
    case timelineVideoClip
    case timelineAudioClip
    case timelineSplit
    case timelineReorderEarlier
    case timelineReorderLater
    case timelineMoveBackward
    case timelineMoveForward
    case timelineTrimStart
    case timelineTrimEnd
    case timelineNoClips

    // MARK: Playback

    case playbackJumpToStart
    case playbackPlay
    case playbackPause
    case playbackNextEditPoint

    // MARK: Photo editor

    case photoRotateLeft
    case photoRotateRight

    // MARK: Export

    case exportAction
    case exportVerified
    case exportShare
    case exportSaveToPhotos
    case exportReopenTimeline

    /// The verified Apple SF Symbol name for this semantic identifier.
    public var symbolName: String {
        switch self {
        case .navigationHome: return "house"
        case .navigationProjects: return "square.stack.3d.up"
        case .navigationCreate: return "plus.circle"
        case .navigationAssets: return "photo.on.rectangle"
        case .navigationProfile: return "person.crop.circle"

        case .toolVideoProjects: return "film"
        case .toolPhotoEditor: return "photo"
        case .toolWallpaperStudio: return "iphone.gen3"

        case .actionCreate: return "plus"
        case .actionImportFromFiles: return "folder"
        case .actionImportFromPhotos: return "photo.on.rectangle"
        case .actionDelete: return "trash"
        case .actionRevealDetail: return "chevron.right"
        case .actionEditControls: return "slider.horizontal.3"

        case .mediaKindPhoto: return "photo"
        case .mediaKindVideo: return "video"
        case .mediaKindAudio: return "waveform"
        case .mediaKindDocument: return "doc"

        case .jobKindPreview: return "eye"
        case .jobKindExport: return "square.and.arrow.up"
        case .jobKindProxy: return "film.stack"
        case .jobFailure: return "exclamationmark.triangle.fill"
        case .jobQueueIdle: return "checkmark.circle"
        case .assetsEmptyHero: return "photo.on.rectangle.angled"

        case .statusSuccess: return "checkmark.circle.fill"
        case .statusError: return "exclamationmark.triangle.fill"

        case .editorUndo: return "arrow.uturn.backward"
        case .editorRedo: return "arrow.uturn.forward"
        case .editorClearSource: return "xmark.circle.fill"
        case .editorOutputDimensions: return "aspectratio"

        case .wallpaperDeviceIPhone: return "iphone"
        case .wallpaperDeviceIPad: return "ipad"
        case .wallpaperOptionSelected: return "checkmark.circle.fill"
        case .wallpaperOptionDeselected: return "circle"

        case .timelineSnap: return "ruler"
        case .timelineZoomOut: return "minus.magnifyingglass"
        case .timelineZoomIn: return "plus.magnifyingglass"
        case .timelineVideoTrack: return "video.fill"
        case .timelineVideoClip: return "film"
        case .timelineAudioClip: return "waveform"
        case .timelineSplit: return "scissors"
        // Reorder means "earlier/later in time"; the timeline runs
        // left-to-right, so horizontal arrows communicate the direction.
        // Previously these were arrow.up / arrow.down, which read as track
        // reordering rather than time reordering.
        case .timelineReorderEarlier: return "arrow.left"
        case .timelineReorderLater: return "arrow.right"
        case .timelineMoveBackward: return "backward.frame"
        case .timelineMoveForward: return "forward.frame"
        case .timelineTrimStart: return "arrow.right.to.line"
        case .timelineTrimEnd: return "arrow.left.to.line"
        case .timelineNoClips: return "film.stack"

        case .playbackJumpToStart: return "backward.end.fill"
        case .playbackPlay: return "play.circle.fill"
        case .playbackPause: return "pause.circle.fill"
        case .playbackNextEditPoint: return "forward.end.fill"

        case .photoRotateLeft: return "rotate.left"
        case .photoRotateRight: return "rotate.right"

        case .exportAction: return "square.and.arrow.up"
        case .exportVerified: return "checkmark.seal.fill"
        case .exportShare: return "square.and.arrow.up"
        // SF Symbols 5.0 (iOS 17). On iOS 16.4 the catalog falls back to
        // photo.on.rectangle instead of rendering nothing.
        case .exportSaveToPhotos: return "photo.badge.plus"
        case .exportReopenTimeline: return "plus.rectangle.on.rectangle"
        }
    }

    /// An availability-safe fallback symbol used when `symbolName` is not
    /// available on the running OS. Returns nil for names available at the
    /// app's minimum deployment target (iOS 16.4 / SF Symbols 4.1).
    public var fallbackSymbolName: String? {
        switch self {
        case .exportSaveToPhotos: return "photo.on.rectangle"
        default: return nil
        }
    }

    /// The VoiceOver label for an interactive or informative symbol.
    /// Returns nil for decorative symbols: they must not create duplicate
    /// VoiceOver announcements when their parent control already exposes its
    /// action.
    public var accessibilityLabel: String? {
        switch self {
        case .editorUndo: return "Undo"
        case .editorRedo: return "Redo"
        case .timelineSnap: return "Snap"
        case .timelineZoomOut: return "Zoom out"
        case .timelineZoomIn: return "Zoom in"
        case .playbackJumpToStart: return "Jump to start"
        case .playbackPlay: return "Play"
        case .playbackPause: return "Pause"
        case .playbackNextEditPoint: return "Next edit point"
        case .timelineSplit: return "Split at playhead"
        case .timelineReorderEarlier: return "Move earlier"
        case .timelineReorderLater: return "Move later"
        case .timelineMoveBackward: return "Move clip backward"
        case .timelineMoveForward: return "Move clip forward"
        case .timelineTrimStart: return "Trim start"
        case .timelineTrimEnd: return "Trim end"
        case .actionCreate: return "Create"
        case .actionDelete: return "Delete"
        case .actionImportFromFiles: return "Import from Files"
        case .actionImportFromPhotos: return "Import from Photos"
        case .actionEditControls: return "Open in editor"
        default: return nil
        }
    }

    /// True when the symbol carries no VoiceOver announcement of its own and
    /// is purely visual reinforcement of an adjacent label or control.
    public var isDecorative: Bool { accessibilityLabel == nil }

    /// What part of the interface the symbol belongs to. Used by the
    /// diagnostics screen to group the catalog.
    public var category: Category {
        switch self {
        case .navigationHome, .navigationProjects, .navigationCreate,
             .navigationAssets, .navigationProfile:
            return .navigation
        case .toolVideoProjects, .toolPhotoEditor, .toolWallpaperStudio,
             .actionEditControls:
            return .tools
        case .actionCreate, .actionImportFromFiles, .actionImportFromPhotos,
             .actionDelete, .actionRevealDetail:
            return .actions
        case .mediaKindPhoto, .mediaKindVideo, .mediaKindAudio,
             .mediaKindDocument:
            return .media
        case .jobKindPreview, .jobKindExport, .jobKindProxy, .jobFailure,
             .jobQueueIdle, .assetsEmptyHero:
            return .jobs
        case .statusSuccess, .statusError:
            return .status
        case .editorUndo, .editorRedo, .editorClearSource,
             .editorOutputDimensions, .photoRotateLeft, .photoRotateRight,
             .timelineSnap, .timelineZoomOut,
             .timelineZoomIn, .timelineVideoTrack, .timelineVideoClip,
             .timelineAudioClip, .timelineSplit, .timelineReorderEarlier,
             .timelineReorderLater, .timelineMoveBackward,
             .timelineMoveForward, .timelineTrimStart, .timelineTrimEnd,
             .timelineNoClips:
            return .editor
        case .playbackJumpToStart, .playbackPlay, .playbackPause,
             .playbackNextEditPoint:
            return .playback
        case .exportAction, .exportVerified, .exportShare,
             .exportSaveToPhotos, .exportReopenTimeline:
            return .export
        case .wallpaperDeviceIPhone, .wallpaperDeviceIPad,
             .wallpaperOptionSelected, .wallpaperOptionDeselected:
            return .wallpaper
        }
    }

    public enum Category: String, Sendable, CaseIterable {
        case navigation
        case tools
        case actions
        case media
        case jobs
        case status
        case editor
        case playback
        case wallpaper
        case export
    }
}
