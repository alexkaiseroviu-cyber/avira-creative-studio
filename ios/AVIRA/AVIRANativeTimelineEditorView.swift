import SwiftUI
import UIKit
import AVFoundation
import UniformTypeIdentifiers
import PhotosUI
import Photos
import AVIRAStudioCore

// Native SwiftUI timeline editor (issue #64, Phase 2 editor slice).
//
// Everything media-related is delegated to AVIRAStudioCore:
// - AVIRAProjectFileStore  — load/save the schema v4 project document.
// - AVIRAMediaFileStore    — durable copy-on-import of picked media.
// - AVIRAAssetProber       — duration/track probing for imported media.
// - AVIRAPlaybackEngine    — AVPlayer transport (play/pause, seek, scrub).
// - AVIRAExportEngine      — validated AVAssetExportSession export.
//
// The editor never builds a second project model: edits mutate the existing
// AVIRATimelineDocument and save it back with a bumped revision.

// MARK: - Media resolution

/// Resolves timeline clips to local playable files using the document's asset
/// table, falling back to the clip's own source URI. App-container paths change
/// across reinstalls and updates, so a stale absolute path is retried under the
/// current managed media root (<folder>/<file>).
struct AVIRAEditorMediaResolver: AVIRAMediaSourceResolving {
    let mediaRootURL: URL
    /// Playback prefers lightweight proxies; export always uses originals.
    let prefersProxies: Bool

    func resolvePlayableURL(for clip: AVIRATimelineClip, in document: AVIRATimelineDocument) -> URL? {
        var candidates: [String] = []
        if let assetID = clip.assetId, let asset = document.assets.first(where: { $0.id == assetID }) {
            if prefersProxies, let proxy = asset.proxyUri { candidates.append(proxy) }
            candidates.append(contentsOf: [asset.durableUri, asset.uri, asset.originalUri].compactMap { $0 })
        }
        if let sourceUri = clip.sourceUri { candidates.append(sourceUri) }
        for candidate in candidates {
            if let url = localFileURL(from: candidate) { return url }
        }
        return nil
    }

    private func localFileURL(from value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let url: URL
        if trimmed.hasPrefix("file://"), let parsed = URL(string: trimmed) {
            url = parsed
        } else if trimmed.hasPrefix("/") {
            url = URL(fileURLWithPath: trimmed)
        } else {
            // Remote or virtual URIs are never playable offline.
            return nil
        }
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: url.path) { return url }
        let components = url.pathComponents
        guard components.count >= 2 else { return nil }
        let relocated = mediaRootURL
            .appendingPathComponent(components[components.count - 2], isDirectory: true)
            .appendingPathComponent(components[components.count - 1], isDirectory: false)
        return fileManager.fileExists(atPath: relocated.path) ? relocated : nil
    }
}

// MARK: - Editor model

@MainActor
final class AVIRATimelineEditorModel: ObservableObject {

    enum ExportPhase: Equatable {
        case idle
        case preparing
        case exporting(Double)
        case finished(URL)
        case failed(String)
    }

    @Published private(set) var timelineState: AVIRATimelineState?
    var document: AVIRATimelineDocument? { timelineState?.document }
    @Published private(set) var isReadOnly = false
    @Published private(set) var playback = AVIRAPlaybackState()
    @Published private(set) var loadError: String?
    @Published private(set) var playbackIssue: String?
    @Published private(set) var isImporting = false
    @Published private(set) var exportPhase: ExportPhase = .idle
    @Published var errorMessage: String?
    @Published var noticeMessage: String?
    @Published var selectedClipID: String?
    @Published var canUndo: Bool = false
    @Published var canRedo: Bool = false
    @Published var snapEnabled: Bool = true
    @Published var timelineZoom: CGFloat = 1.0
    @Published private(set) var selectedTrackID: String?
    @Published private(set) var activeExportJobID: String?
    @Published var photoSaveNotice: String?
    @Published var showPhotoSettingsAlert: Bool = false
    @Published var exportCodec: AVIRAExportRequest.VideoCodec = .h264 {
        didSet {
            if exportCodec == .hevc, exportQuality == .medium || exportQuality == .compact {
                exportQuality = .high
            }
        }
    }
    @Published var exportQuality: AVIRAExportRequest.QualityProfile = .highest

    private let engine = AVIRAPlaybackEngine()
    private let exportEngine = AVIRAExportEngine()
    var projectID: String?
    var projectStore: AVIRAProjectFileStore?
    var mediaStore: AVIRAMediaFileStore?
    private var exportTask: Task<Void, Never>?

    init() {
        engine.onStateChange = { [weak self] state in
            self?.playback = state
        }
        engine.onError = { [weak self] error in
            self?.handlePlaybackError(error)
        }
    }

    /// The player rendered by the canvas' AVPlayerLayer.
    var player: AVPlayer { engine.playerForRendering }

    var selectedClip: AVIRATimelineClip? {
        guard let selectedClipID, let document else { return nil }
        for track in document.tracks {
            if let clip = track.clips.first(where: { $0.id == selectedClipID }) { return clip }
        }
        return nil
    }

    var hasMediaClips: Bool {
        document?.tracks.contains { track in
            track.clips.contains { AVIRATimelineMath.isPlayableMediaClip($0) }
        } ?? false
    }

    var isExportBusy: Bool {
        switch exportPhase {
        case .preparing, .exporting: return true
        case .idle, .finished, .failed: return false
        }
    }

    var canExport: Bool { hasMediaClips && !isExportBusy }

    var canSplitSelectedClip: Bool {
        guard let clip = selectedClip, let document else { return false }
        let playheadUs = playback.currentTimeUs
        let clipStart = clip.startUs
        let clipEnd = clipStart + clip.durationUs
        let minClipUs = max(1, Int64(document.projectTimebase.frameDurationUs.rounded()))
        return playheadUs > clipStart + minClipUs && playheadUs < clipEnd - minClipUs
    }

    // MARK: Lifecycle

    func open(projectID: String) async {
        if self.projectID == projectID, timelineState != nil { return }
        self.projectID = projectID
        loadError = nil
        do {
            let projectStore = try AVIRAProjectFileStore()
            let mediaStore = try AVIRAMediaFileStore()
            self.projectStore = projectStore
            self.mediaStore = mediaStore
            guard let decoded = try await projectStore.load(projectID: projectID) else {
                loadError = "This project is no longer available."
                return
            }
            let document = decoded.stored.document
            isReadOnly = decoded.isReadOnly
            timelineState = AVIRATimelineState(document: document)
            updateUndoRedoState()
            await reloadPlayback(preservingPlayheadUs: document.playheadUs)

            if document.tracks.flatMap(\.clips).isEmpty {
                await maybeSeedVideoFromLaunchArgument(into: document)
            }
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func maybeSeedVideoFromLaunchArgument(into document: AVIRATimelineDocument) async {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-avira-seed-video"), idx + 1 < args.count else { return }
        let seedPath = args[idx + 1]
        let seedURL = URL(fileURLWithPath: seedPath)
        guard FileManager.default.fileExists(atPath: seedURL.path) else { return }
        guard let mediaStore, !isReadOnly else { return }
        var updated = document
        do {
            let file = try await mediaStore.importFile(from: seedURL, kind: .video, preferredName: seedURL.lastPathComponent)
            let probe = try await AVIRAAssetProber.probe(url: file.url)
            guard probe.durationUs > 0 else { return }
            Self.append(file: file, probe: probe, clipKind: .video, to: &updated)
            await commit(updated)
        } catch {
            errorMessage = "Seed video import failed: \(error.localizedDescription)"
        }
    }

    /// Stops playback and removes every engine observer. Called when the
    /// editor leaves the screen.
    func close() {
        if isExportBusy { cancelExport() }
        engine.shutdown()
        projectID = nil
    }

    private func reloadPlayback(preservingPlayheadUs playheadUs: Int64) async {
        guard let document, let mediaStore else { return }
        playbackIssue = nil
        let resolver = AVIRAEditorMediaResolver(
            mediaRootURL: mediaStore.storageRootURL,
            prefersProxies: true
        )
        let total = AVIRATimelineMath.totalDurationUs(of: document)
        let playhead = AVIRATimelineMath.clampedSeekTarget(playheadUs, durationUs: total)
        await engine.load(document: document, resolver: resolver, preservePlayheadUs: playhead)
    }

    private func handlePlaybackError(_ error: AVIRAPlaybackError) {
        switch error {
        case .notPrepared, .seekOutsideTimeline:
            break
        case .compositionFailed(let message), .itemFailed(let message):
            playbackIssue = message
        }
    }

    private func updateUndoRedoState() {
        canUndo = !(timelineState?.undo.isEmpty ?? true)
        canRedo = !(timelineState?.redo.isEmpty ?? true)
    }

    // MARK: Transport

    func handleScenePhaseChange(_ phase: ScenePhase) {
        if phase != .active {
            engine.handleAppWillResignActive()
        }
    }

    func togglePlayPause() {
        AVIRADesignSystem.haptic(.light)
        engine.togglePlayPause()
    }

    func beginScrub() { engine.beginScrub() }

    func scrub(toUs: Int64) { engine.scrub(toUs: toUs) }

    func endScrub() {
        Task { await engine.endScrub() }
    }

    func seek(toUs: Int64) {
        Task { await engine.seek(toUs: toUs) }
    }

    func seekToNextEditPoint() {
        guard let document else { return }
        let target = AVIRATimelineMath.nextBoundary(after: playback.currentTimeUs, in: document)
            ?? playback.durationUs
        seek(toUs: AVIRATimelineMath.clampedSeekTarget(target, durationUs: playback.durationUs))
    }

    /// Drag/tap scrubbing from the timeline ruler.
    func rulerScrub(toUs: Int64) {
        guard playback.isPrepared else { return }
        if !playback.isScrubbing { engine.beginScrub() }
        engine.scrub(toUs: toUs)
    }

    func rulerScrubEnded() {
        guard playback.isScrubbing else { return }
        endScrub()
    }

    // MARK: Editing

    func toggleSelection(_ clipID: String) {
        selectedClipID = selectedClipID == clipID ? nil : clipID
        if selectedClipID != nil {
            selectedTrackID = document?.tracks.first(where: { $0.clips.contains { $0.id == clipID } })?.id
        } else {
            selectedTrackID = nil
        }
    }

    func selectTrack(_ trackID: String) {
        selectedTrackID = trackID
    }

    func deleteSelectedClip() async {
        guard let clipID = selectedClipID else { return }
        if await perform(.clipRemoved(clipId: clipID)) {
            selectedClipID = nil
            selectedTrackID = nil
        }
    }

    /// Applies a timeline action through the shared Swift reducer so frame
    /// snapping, duration derivation, and revision bumps match every other
    /// AVIRA client. Returns true when the document changed and was saved.
    @discardableResult
    private func perform(_ action: AVIRATimelineAction) async -> Bool {
        guard var state = timelineState, let projectStore, !isReadOnly else { return false }
        var base = state.document
        base.playheadUs = AVIRATimelineMath.clampedSeekTarget(
            playback.currentTimeUs,
            durationUs: state.document.durationUs
        )
        state = AVIRATimelineState(
            document: base,
            undo: state.undo,
            redo: state.redo,
            lastTextEditClipId: state.lastTextEditClipId
        )
        let reduced = AVIRATimelineReducer.reduce(state, action)
        guard reduced.document.revision > state.document.revision else { return false }
        do {
            try await projectStore.save(reduced.document)
            timelineState = reduced
            updateUndoRedoState()
            await reloadPlayback(preservingPlayheadUs: reduced.document.playheadUs)
            return true
        } catch {
            errorMessage = "The project could not be saved: \(error.localizedDescription)"
            return false
        }
    }

    func undo() async {
        _ = await perform(.undo)
    }

    func redo() async {
        _ = await perform(.redo)
    }

    func splitSelectedClipAtPlayhead() async {
        guard let clip = selectedClip, canSplitSelectedClip else { return }
        _ = await perform(.clipSplit(clipId: clip.id, atUs: playback.currentTimeUs))
    }

    func moveSelectedClip(byDeltaUs deltaUs: Int64) async {
        guard let clip = selectedClip, let document, deltaUs != 0 else { return }
        var finalDelta = deltaUs
        if snapEnabled {
            let targetUs = clip.startUs + deltaUs
            let snappedUs = AVIRATimelineMath.snapPositionUs(
                targetUs,
                excludingClipId: clip.id,
                in: document,
                playheadUs: playback.currentTimeUs
            )
            finalDelta = snappedUs - clip.startUs
        }
        guard finalDelta != 0 else { return }
        _ = await perform(.clipMoved(clipId: clip.id, deltaUs: finalDelta))
    }

    func reorderSelectedClip(_ direction: AVIRATimelineAction.ReorderDirection) async {
        guard let clip = selectedClip else { return }
        _ = await perform(.clipReordered(clipId: clip.id, direction: direction))
    }

    func trimSelectedClip(edge: AVIRATimelineAction.Edge, deltaUs: Int64) async {
        guard let clip = selectedClip, deltaUs != 0 else { return }
        _ = await perform(.clipTrimmed(clipId: clip.id, edge: edge, deltaUs: deltaUs))
    }

    // MARK: Phase 12 — color grade, transitions, effects, keyframes

    /// Applies a color-grade patch to the selected clip through the shared
    /// reducer (frame-snapped, revision-bumped, undoable).
    func setGrade(_ patch: AVIRAClipColorGradePatch) async {
        guard let clip = selectedClip else { return }
        _ = await perform(.clipGradeSet(clipId: clip.id, grade: patch))
    }

    func clearGrade() async {
        guard let clip = selectedClip else { return }
        let cleared = AVIRAClipColorGradePatch(exposure: 0, contrast: 0, saturation: 0, temperature: 0)
        _ = await perform(.clipGradeSet(clipId: clip.id, grade: cleared))
    }

    func setTransition(edge: AVIRATimelineAction.TransitionEdge, _ transition: AVIRAClipTransition?) async {
        guard let clip = selectedClip else { return }
        _ = await perform(.clipTransitionSet(clipId: clip.id, edge: edge, transition: transition))
    }

    func upsertEffect(_ effect: AVIRAClipEffect) async {
        guard let clip = selectedClip else { return }
        _ = await perform(.clipEffectUpsert(clipId: clip.id, effect: effect))
    }

    func removeEffect(id: String) async {
        guard let clip = selectedClip else { return }
        _ = await perform(.clipEffectRemoved(clipId: clip.id, effectId: id))
    }

    func moveEffect(id: String, deltaSteps: Int) async {
        guard let clip = selectedClip, deltaSteps != 0 else { return }
        _ = await perform(.clipEffectMoved(clipId: clip.id, effectId: id, deltaSteps: deltaSteps))
    }

    /// Adds a keyframe for `parameter` at the playhead, value taken from the
    /// clip's current static property (or the given explicit value).
    func addKeyframe(parameter: AVIRAKeyframeParameter, value: Double? = nil) async {
        guard let clip = selectedClip, let document else { return }
        let localTimeUs = max(0, min(playback.currentTimeUs - clip.startUs, clip.durationUs))
        let resolved = value ?? AVIRAKeyframeEvaluation.baseValue(for: clip, parameter: parameter)
        let keyframe = AVIRAKeyframe(
            id: "kf-\(UUID().uuidString.lowercased())",
            parameter: parameter,
            timeUs: document.projectTimebase.snapToFrameUs(localTimeUs),
            value: resolved
        )
        _ = await perform(.keyframeAdded(clipId: clip.id, keyframe: keyframe))
    }

    func removeKeyframe(id: String) async {
        guard let clip = selectedClip else { return }
        _ = await perform(.keyframeRemoved(clipId: clip.id, keyframeId: id))
    }

    /// Static transform properties of the selected clip (scale/rotation/volume).
    func setClipProperties(scale: Double? = nil, rotation: Double? = nil, volume: Double? = nil) async {
        guard let clip = selectedClip else { return }
        _ = await perform(.clipPropertiesSet(clipId: clip.id, scale: scale, rotation: rotation, volume: volume))
    }

    func importMedia(_ urls: [URL]) async {
        guard let mediaStore, !isReadOnly, var updated = document else { return }
        isImporting = true
        var failures: [String] = []
        var photoCount = 0
        var addedCount = 0
        for url in urls {
            do {
                let kind = Self.mediaKind(for: url)
                switch kind {
                case .video, .audio:
                    let file = try await importFile(url, kind: kind, into: mediaStore)
                    let probe = try await AVIRAAssetProber.probe(url: file.url)
                    guard probe.durationUs > 0 else {
                        failures.append("\(url.lastPathComponent): the media has no duration.")
                        continue
                    }
                    let clipKind: AVIRAClipKind = (kind == .video && probe.hasVideo) ? .video : .audio
                    Self.append(file: file, probe: probe, clipKind: clipKind, to: &updated)
                    addedCount += 1
                case .photo:
                    _ = try await importFile(url, kind: .photo, into: mediaStore)
                    photoCount += 1
                case .other:
                    failures.append("\(url.lastPathComponent): unsupported media type.")
                }
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if addedCount > 0 {
            await commit(updated)
        }
        isImporting = false
        if photoCount > 0 {
            noticeMessage = photoCount == 1
                ? "The photo was saved to Assets. Still images can’t be placed on the native timeline yet."
                : "\(photoCount) photos were saved to Assets. Still images can’t be placed on the native timeline yet."
        }
        if !failures.isEmpty {
            errorMessage = failures.joined(separator: "\n")
        }
    }

    func importPhotoPickerItem(_ item: PhotosPickerItem?) async {
        guard let item, let mediaStore, !isReadOnly, var updated = document else { return }
        isImporting = true
        do {
            let kind: AVIRAMediaKind
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) || $0.conforms(to: .video) }) {
                kind = .video
            } else if item.supportedContentTypes.contains(where: { $0.conforms(to: .audio) }) {
                kind = .audio
            } else if item.supportedContentTypes.contains(where: { $0.conforms(to: .image) }) {
                kind = .photo
            } else {
                kind = .other
            }
            let data = try await item.loadTransferable(type: Data.self)
            guard let data else { return }
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(kind == .video ? "mov" : kind == .audio ? "m4a" : "jpg")")
            try data.write(to: tempURL)
            defer { try? FileManager.default.removeItem(at: tempURL) }
            let file = try await mediaStore.importFile(from: tempURL, kind: kind, preferredName: item.itemIdentifier ?? "Imported")
            if kind == .video || kind == .audio {
                let probe = try await AVIRAAssetProber.probe(url: file.url)
                guard probe.durationUs > 0 else { return }
                let clipKind: AVIRAClipKind = (kind == .video && probe.hasVideo) ? .video : .audio
                Self.append(file: file, probe: probe, clipKind: clipKind, to: &updated)
                await commit(updated)
            } else if kind == .photo {
                photoSaveNotice = "Photo saved to Assets. Still images can't be placed on the timeline yet."
            }
        } catch {
            errorMessage = "Import failed: \(error.localizedDescription)"
        }
        isImporting = false
    }

    private func importFile(_ url: URL, kind: AVIRAMediaKind, into store: AVIRAMediaFileStore) async throws -> AVIRAMediaFile {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try await store.importFile(from: url, kind: kind, preferredName: url.lastPathComponent)
    }

    private static func mediaKind(for url: URL) -> AVIRAMediaKind {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
            ?? UTType(filenameExtension: url.pathExtension)
            ?? .data
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .image) { return .photo }
        return .other
    }

    /// Appends the imported media as a new clip at the end of the first
    /// unlocked track of the matching kind, creating that track if needed.
    private static func append(
        file: AVIRAMediaFile,
        probe: AVIRAAssetProbe,
        clipKind: AVIRAClipKind,
        to document: inout AVIRATimelineDocument
    ) {
        let trackIndex: Int
        if let existing = document.tracks.firstIndex(where: { $0.kind == clipKind && !$0.locked }) {
            trackIndex = existing
        } else {
            let sameKindCount = document.tracks.filter { $0.kind == clipKind }.count
            let track = AVIRATimelineTrack(
                id: "track-\(UUID().uuidString.lowercased())",
                name: "\(clipKind == .video ? "Video" : "Audio") \(sameKindCount + 1)",
                kind: clipKind
            )
            if clipKind == .video {
                document.tracks.insert(track, at: 0)
                trackIndex = 0
            } else {
                document.tracks.append(track)
                trackIndex = document.tracks.count - 1
            }
        }

        let uri = file.url.absoluteString
        if !document.assets.contains(where: { $0.id == file.id }) {
            document.assets.append(AVIRATimelineAsset(
                id: file.id,
                kind: clipKind == .video ? .video : .audio,
                uri: uri,
                name: file.name,
                durationUs: probe.durationUs,
                originalUri: uri,
                durableUri: uri,
                status: .ready,
                sizeBytes: file.sizeBytes,
                lastSeenAt: ISO8601DateFormatter().string(from: Date())
            ))
        }

        let startUs = document.tracks[trackIndex].clips
            .map { AVIRATimelineMath.clipEndUs($0) }
            .max() ?? 0
        document.tracks[trackIndex].clips.append(AVIRATimelineClip(
            id: "clip-\(UUID().uuidString.lowercased())",
            kind: clipKind,
            name: file.name,
            assetId: file.id,
            sourceUri: uri,
            sourceKind: clipKind == .video ? .video : .audio,
            sourceStartUs: 0,
            startUs: startUs,
            durationUs: probe.durationUs,
            color: clipKind == .video ? "#38BDF8" : "#38D494"
        ))
    }

    /// Saves through the existing project store with a bumped revision, then
    /// rebuilds playback while preserving the playhead.
    func commit(_ updated: AVIRATimelineDocument) async {
        guard let projectStore, var state = timelineState else { return }
        var next = updated
        next.durationUs = AVIRATimelineMath.recomputeDurationUs(of: next)
        next.playheadUs = AVIRATimelineMath.clampedSeekTarget(playback.currentTimeUs, durationUs: next.durationUs)
        next.revision += 1
        state = AVIRATimelineState(
            document: next,
            undo: state.undo + [state.document],
            redo: [],
            lastTextEditClipId: state.lastTextEditClipId
        )
        do {
            try await projectStore.save(state.document)
            timelineState = state
            updateUndoRedoState()
            await reloadPlayback(preservingPlayheadUs: next.playheadUs)
        } catch {
            errorMessage = "The project could not be saved: \(error.localizedDescription)"
        }
    }

    /// Replaces the in-memory document with one reloaded from the project store
    /// (used by missing-media recovery after reconcile). Does not save.
    func applyReloadedDocument(_ reloaded: AVIRATimelineDocument) async {
        if var state = timelineState {
            state = AVIRATimelineState(
                document: reloaded,
                undo: state.undo,
                redo: state.redo,
                lastTextEditClipId: state.lastTextEditClipId
            )
            timelineState = state
            updateUndoRedoState()
        } else {
            timelineState = AVIRATimelineState(document: reloaded)
            updateUndoRedoState()
        }
        await reloadPlayback(preservingPlayheadUs: reloaded.playheadUs)
    }

    // MARK: Export

    func startExport() {
        guard exportTask == nil, let document, let mediaStore, let projectID else { return }
        engine.pause()
        exportPhase = .preparing
        let request = AVIRAExportRequest(
            fileName: Self.exportFileName(for: document.title),
            codec: exportCodec,
            quality: exportQuality,
            destinationDirectory: mediaStore.storageRootURL.appendingPathComponent("exports", isDirectory: true)
        )
        let resolver = AVIRAEditorMediaResolver(mediaRootURL: mediaStore.storageRootURL, prefersProxies: false)
        let exportEngine = self.exportEngine
        let onProgress: @MainActor (Double) -> Void = { progress in
            self.applyExportProgress(progress)
        }
        let onFinished: @MainActor (Result<URL, Error>) -> Void = { result in
            self.exportTask = nil
            switch result {
            case .success(let url):
                self.exportPhase = .finished(url)
                self.activeExportJobID = nil
                AVIRADesignSystem.haptic(.medium)
            case .failure(let error):
                if let jobError = error as? AVIRAMediaJobError, case .cancelled = jobError {
                    self.exportPhase = .idle
                } else if let exportError = error as? AVIRAExportError, exportError == .cancelled {
                    self.exportPhase = .idle
                } else {
                    self.exportPhase = .failed(error.localizedDescription)
                }
                self.activeExportJobID = nil
            }
        }
        Task {
            let jobID = await AVIRAMediaJobCenter.shared.enqueueVideoExport(
                projectID: projectID,
                projectTitle: document.title,
                document: document,
                resolver: resolver,
                request: request,
                engine: exportEngine,
                onProgress: onProgress,
                onFinished: onFinished
            )
            self.activeExportJobID = jobID
        }
    }

    private func applyExportProgress(_ progress: Double) {
        guard isExportBusy else { return }
        exportPhase = .exporting(progress)
    }

    func cancelExport() {
        if let jobID = activeExportJobID {
            AVIRAMediaJobCenter.shared.cancel(jobID: jobID)
            activeExportJobID = nil
        }
        exportTask?.cancel()
        let exportEngine = self.exportEngine
        Task { await exportEngine.cancelActiveExport() }
    }

    func resetExport() {
        guard !isExportBusy else { return }
        exportPhase = .idle
    }

    /// Plans and encodes off the main actor; the non-Sendable plan never
    /// leaves this function.
    private nonisolated static func runExport(
        engine: AVIRAExportEngine,
        document: AVIRATimelineDocument,
        resolver: AVIRAEditorMediaResolver,
        request: AVIRAExportRequest,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let plan = try await engine.makePlan(document: document, resolver: resolver, request: request)
        try Task.checkCancellation()
        onProgress(0)
        return try await engine.export(plan: plan, onProgress: onProgress)
    }

    nonisolated static func exportFileName(for title: String) -> String {
        let cleaned = title
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let withoutLeadingDots = String(cleaned.drop(while: { $0 == "." }))
        return withoutLeadingDots.isEmpty ? "AVIRA Export" : String(withoutLeadingDots.prefix(120))
    }

    nonisolated static func message(for error: AVIRAExportError) -> String {
        switch error {
        case .invalidRequest(let message):
            return message
        case .emptyTimeline:
            return "Add video or audio to the timeline before exporting."
        case .missingSources(let ids):
            return ids.count == 1
                ? "One media file used by this timeline is missing from this device."
                : "\(ids.count) media files used by this timeline are missing from this device."
        case .insufficientStorage(let needed, let available):
            let formatter = ByteCountFormatter()
            return "Not enough free space: about \(formatter.string(fromByteCount: needed)) is needed, \(formatter.string(fromByteCount: available)) is available."
        case .destinationUnwritable(let message):
            return "The export folder is not writable. \(message)"
        case .exportAlreadyRunning:
            return "An export is already running."
        case .cancelled:
            return "The export was cancelled."
        case .exportFailed(let message), .outputValidationFailed(let message):
            return message
        }
    }

    // MARK: Photo Library

    func saveExportedVideoToPhotos(_ url: URL) async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        let aviraStatus: AVIRAPhotoLibraryStatus
        switch status {
        case .notDetermined: aviraStatus = .notDetermined
        case .restricted: aviraStatus = .restricted
        case .denied: aviraStatus = .denied
        case .authorized: aviraStatus = .authorized
        case .limited: aviraStatus = .limited
        @unknown default: aviraStatus = .restricted
        }
        let policy = AVIRAPhotoLibraryPolicy.evaluate(status: aviraStatus, for: .addOnly)
        switch (policy.canSave, policy.needsSettingsRedirect, policy.isLimited) {
        case (true, _, false):
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                }
                photoSaveNotice = "Video saved to Photos."
            } catch {
                errorMessage = "Failed to save to Photos: \(error.localizedDescription)"
            }
        case (true, _, true):
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                }
                photoSaveNotice = "Video saved to Photos (limited library access)."
            } catch {
                errorMessage = "Failed to save to Photos: \(error.localizedDescription)"
            }
        case (_, true, _):
            showPhotoSettingsAlert = true
        default:
            errorMessage = policy.userMessage ?? "Cannot save to Photos."
        }
    }

    func reopenExportedVideo(_ url: URL) async {
        guard let mediaStore, let projectID, !isReadOnly, var updated = document else { return }
        do {
            let file = try await mediaStore.importFile(from: url, kind: .video, preferredName: url.lastPathComponent)
            let probe = try await AVIRAAssetProber.probe(url: file.url)
            guard probe.durationUs > 0 else { return }
            Self.append(file: file, probe: probe, clipKind: .video, to: &updated)
            await commit(updated)

            if let newClip = updated.tracks.flatMap(\.clips).last(where: { $0.assetId == file.id }) {
                selectedClipID = newClip.id
                selectedTrackID = updated.tracks.first(where: { $0.clips.contains { $0.id == newClip.id } })?.id
            }
            await reloadPlayback(preservingPlayheadUs: updated.playheadUs)
        } catch {
            errorMessage = "Failed to reopen exported video: \(error.localizedDescription)"
        }
    }
}

// MARK: - Editor view

struct AVIRANativeTimelineEditorView: View {
    let projectID: String

    @StateObject private var model = AVIRATimelineEditorModel()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingImporter = false
    @State private var showingPhotoPicker = false
    @State private var photoPickerItems: [PhotosPickerItem] = []
    @State private var showingExport = false
    @State private var showingMissingMedia = false
    @State private var showingInspector = false

    init(projectID: String) {
        self.projectID = projectID
    }

    var body: some View {
        ZStack {
            AVIRADesignSystem.background.ignoresSafeArea()
            if let loadError = model.loadError {
                VStack(spacing: 14) {
                    AVIRASymbolView(symbol: .statusError, size: 34, weight: .light, tint: AVIRADesignSystem.danger)
                    Text(loadError)
                        .font(AVIRADesignSystem.bodyFont)
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                        .multilineTextAlignment(.center)
                }
                .padding(28)
            } else if let document = model.document {
                editor(document: document)
            } else {
                ProgressView().tint(AVIRADesignSystem.accent)
            }
        }
        .navigationTitle(model.document?.title ?? "Editor")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Close") {
                    model.close()
                    dismiss()
                }
                .accessibilityIdentifier("timeline-editor-close")
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    if model.canUndo { Task { await model.undo() } }
                } label: {
                    Image(systemName: AVIRASymbol.editorUndo.symbolName)
                }
                .disabled(!model.canUndo)
                .accessibilityLabel(AVIRASymbol.editorUndo.accessibilityLabel ?? "Undo")
                .accessibilityIdentifier("timeline-editor-undo")

                Button {
                    if model.canRedo { Task { await model.redo() } }
                } label: {
                    Image(systemName: AVIRASymbol.editorRedo.symbolName)
                }
                .disabled(!model.canRedo)
                .accessibilityLabel(AVIRASymbol.editorRedo.accessibilityLabel ?? "Redo")
                .accessibilityIdentifier("timeline-editor-redo")

                Menu {
                    Button {
                        showingImporter = true
                    } label: {
                        Label("Import from Files", systemImage: AVIRASymbol.actionImportFromFiles.symbolName)
                    }
                    Button {
                        showingPhotoPicker = true
                    } label: {
                        Label("Import from Photos", systemImage: AVIRASymbol.actionImportFromPhotos.symbolName)
                    }
                } label: {
                    if model.isImporting {
                        ProgressView().tint(AVIRADesignSystem.accent)
                    } else {
                        Image(systemName: AVIRASymbol.actionCreate.symbolName)
                    }
                }
                .disabled(model.document == nil || model.isReadOnly || model.isImporting)
                .accessibilityLabel("Import media")
                .accessibilityIdentifier("timeline-editor-import")

                Button {
                    showingExport = true
                } label: {
                    Image(systemName: AVIRASymbol.exportAction.symbolName)
                }
                .disabled(model.document == nil)
                .accessibilityLabel("Export")
                .accessibilityIdentifier("timeline-editor-export")
            }
        }
        .tint(AVIRADesignSystem.accent)
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.movie, .audio, .image],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                Task { await model.importMedia(urls) }
            case .failure(let error):
                model.errorMessage = error.localizedDescription
            }
        }
        .photosPicker(isPresented: $showingPhotoPicker, selection: $photoPickerItems, matching: .any(of: [.images, .videos, .livePhotos]))
        .onChange(of: photoPickerItems) { newItems in
            guard !newItems.isEmpty else { return }
            Task {
                for item in newItems {
                    await model.importPhotoPickerItem(item)
                }
            }
            photoPickerItems = []
        }
        .sheet(isPresented: $showingExport) {
            AVIRAEditorExportSheet(model: model)
        }
        .sheet(isPresented: $showingInspector) {
            AVIRAClipInspectorView(model: model)
        }
        .sheet(isPresented: $showingMissingMedia) {
            NavigationStack {
                ZStack {
                    AVIRADesignSystem.background.ignoresSafeArea()
                    ScrollView {
                        AVIRAMissingMediaRecoveryView(model: model)
                            .padding(.horizontal, 16)
                    }
                }
                .navigationTitle("Missing Media")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Done") { showingMissingMedia = false }
                    }
                }
                .preferredColorScheme(.dark)
            }
        }
        .alert("Editor", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert("Import", isPresented: Binding(
            get: { model.noticeMessage != nil },
            set: { if !$0 { model.noticeMessage = nil } }
        )) {
            Button("OK", role: .cancel) { model.noticeMessage = nil }
        } message: {
            Text(model.noticeMessage ?? "")
        }
        .alert("Photos Access", isPresented: $model.showPhotoSettingsAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("AVIRA needs access to Photos to save exported videos. Enable it in Settings.")
        }
        .alert("Photo Saved", isPresented: Binding(
            get: { model.photoSaveNotice != nil },
            set: { if !$0 { model.photoSaveNotice = nil } }
        )) {
            Button("OK", role: .cancel) { model.photoSaveNotice = nil }
        } message: {
            Text(model.photoSaveNotice ?? "")
        }
        .task { await model.open(projectID: projectID) }
        .onChange(of: scenePhase) { newPhase in
            model.handleScenePhaseChange(newPhase)
        }
        .onDisappear { model.close() }
        .preferredColorScheme(.dark)
    }

    private func editor(document: AVIRATimelineDocument) -> some View {
        VStack(spacing: 14) {
            canvas(document: document)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)

            if model.integrityReport?.hasMissingMedia == true {
                Button {
                    showingMissingMedia = true
                } label: {
                    AVIRAStatusBanner(kind: .error("Missing media detected — tap to relink."))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("timeline-editor-missing-media-banner")
            }

            AVIRAEditorTransportBar(model: model)

            timelineHeaderBar(document: document)

            AVIRAEditorTimelineStrip(model: model, document: document, timelineZoom: model.timelineZoom)

            if let clip = model.selectedClip {
                selectedClipBar(clip)
            }

            if model.isReadOnly {
                Text("Future-schema project · read only")
                    .font(AVIRADesignSystem.captionFont)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func timelineHeaderBar(document: AVIRATimelineDocument) -> some View {
        HStack(spacing: 12) {
            Toggle(isOn: $model.snapEnabled) {
                Label("Snap", systemImage: AVIRASymbol.timelineSnap.symbolName)
                    .font(AVIRADesignSystem.captionFont.weight(.medium))
                    .foregroundStyle(AVIRADesignSystem.primaryText)
            }
            .toggleStyle(.button)
            .tint(AVIRADesignSystem.accent)
            .accessibilityIdentifier("timeline-editor-snap")

            Divider().frame(height: 20)

            Button {
                model.timelineZoom = max(0.5, model.timelineZoom / 1.5)
            } label: {
                Label("Zoom Out", systemImage: AVIRASymbol.timelineZoomOut.symbolName)
                    .font(AVIRADesignSystem.captionFont.weight(.medium))
            }
            .accessibilityLabel("Zoom out")
            .disabled(model.timelineZoom <= 0.5)

            Text("\(String(format: "%.1f", model.timelineZoom))x")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(AVIRADesignSystem.secondaryText)
                .frame(width: 40)

            Button {
                model.timelineZoom = min(3.0, model.timelineZoom * 1.5)
            } label: {
                Label("Zoom In", systemImage: AVIRASymbol.timelineZoomIn.symbolName)
                    .font(AVIRADesignSystem.captionFont.weight(.medium))
            }
            .accessibilityLabel("Zoom in")
            .disabled(model.timelineZoom >= 3.0)

            Divider().frame(height: 20)

            if let trackID = model.selectedTrackID,
               let track = document.tracks.first(where: { $0.id == trackID }) {
                HStack(spacing: 6) {
                    Image(systemName: (track.kind == .video
                        ? AVIRASymbol.timelineVideoTrack
                        : AVIRASymbol.timelineAudioClip).symbolName)
                        .foregroundStyle(track.kind == .video ? AVIRADesignSystem.accent : AVIRADesignSystem.success)
                    Text(track.name)
                        .font(AVIRADesignSystem.captionFont.weight(.medium))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(AVIRADesignSystem.raised)
                        .overlay(Capsule().strokeBorder(AVIRADesignSystem.border, lineWidth: 1))
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(AVIRADesignSystem.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(AVIRADesignSystem.border, lineWidth: 1)
                )
        )
    }

    private func canvas(document: AVIRATimelineDocument) -> some View {
        let width = CGFloat(document.settings?.canvas.width ?? 1080)
        let height = CGFloat(max(1, document.settings?.canvas.height ?? 1920))
        return AVIRAEditorPlayerSurface(player: model.player)
            .aspectRatio(width / height, contentMode: .fit)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(AVIRADesignSystem.border, lineWidth: 1)
            )
            .overlay {
                if !model.playback.isPrepared {
                    VStack(spacing: 10) {
                        AVIRASymbolView(
                            symbol: model.hasMediaClips ? .statusError : .timelineNoClips,
                            size: 30,
                            weight: .light,
                            tint: AVIRADesignSystem.accent
                        )
                        Text(model.playbackIssue ?? (model.hasMediaClips
                            ? "Preparing playback…"
                            : "Import video or audio to start editing."))
                            .font(AVIRADesignSystem.captionFont)
                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                } else if model.playback.isBuffering {
                    ProgressView().tint(.white)
                }
            }
            .onTapGesture {
                if model.playback.isPrepared { model.togglePlayPause() }
            }
            .accessibilityLabel("Preview canvas")
            .accessibilityHint("Double-tap to play or pause.")
    }

    private func selectedClipBar(_ clip: AVIRATimelineClip) -> some View {
        HStack(spacing: 8) {
            Image(systemName: (clip.kind == .audio
                ? AVIRASymbol.timelineAudioClip
                : AVIRASymbol.timelineVideoClip).symbolName)
                .foregroundStyle(AVIRADesignSystem.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(clip.name)
                    .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                    .foregroundStyle(AVIRADesignSystem.primaryText)
                    .lineLimit(1)
                Text("\(AVIRATimelineMath.timecodeString(microseconds: clip.startUs)) · \(AVIRATimelineMath.timecodeString(microseconds: clip.durationUs))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
            }
            Spacer()
            HStack(spacing: 8) {
                Button {
                    showingInspector = true
                } label: {
                    Image(systemName: AVIRASymbol.actionEditControls.symbolName)
                }
                .disabled(model.isReadOnly)
                .accessibilityLabel("Clip adjustments")
                .accessibilityIdentifier("timeline-editor-inspect")

                Button {
                    Task { await model.splitSelectedClipAtPlayhead() }
                } label: {
                    Image(systemName: AVIRASymbol.timelineSplit.symbolName)
                }
                .disabled(!model.canSplitSelectedClip || model.isReadOnly)
                .accessibilityLabel(AVIRASymbol.timelineSplit.accessibilityLabel ?? "Split at playhead")
                .accessibilityIdentifier("timeline-editor-split")

                Button {
                    Task { await model.reorderSelectedClip(.earlier) }
                } label: {
                    Image(systemName: AVIRASymbol.timelineReorderEarlier.symbolName)
                }
                .disabled(model.isReadOnly)
                .accessibilityLabel(AVIRASymbol.timelineReorderEarlier.accessibilityLabel ?? "Move earlier")
                .accessibilityIdentifier("timeline-editor-reorder-earlier")

                Button {
                    Task { await model.reorderSelectedClip(.later) }
                } label: {
                    Image(systemName: AVIRASymbol.timelineReorderLater.symbolName)
                }
                .disabled(model.isReadOnly)
                .accessibilityLabel(AVIRASymbol.timelineReorderLater.accessibilityLabel ?? "Move later")
                .accessibilityIdentifier("timeline-editor-reorder-later")

                Button {
                    Task { await model.moveSelectedClip(byDeltaUs: -500_000) }
                } label: {
                    Image(systemName: AVIRASymbol.timelineMoveBackward.symbolName)
                }
                .disabled(model.isReadOnly)
                .accessibilityLabel("Move -0.5s")
                .accessibilityIdentifier("timeline-editor-move-left")

                Button {
                    Task { await model.moveSelectedClip(byDeltaUs: 500_000) }
                } label: {
                    Image(systemName: AVIRASymbol.timelineMoveForward.symbolName)
                }
                .disabled(model.isReadOnly)
                .accessibilityLabel("Move +0.5s")
                .accessibilityIdentifier("timeline-editor-move-right")

                Button {
                    Task { await model.trimSelectedClip(edge: .start, deltaUs: 166_667) }
                } label: {
                    Image(systemName: AVIRASymbol.timelineTrimStart.symbolName)
                }
                .disabled(model.isReadOnly)
                .accessibilityLabel(AVIRASymbol.timelineTrimStart.accessibilityLabel ?? "Trim start")
                .accessibilityIdentifier("timeline-editor-trim-start")

                Button {
                    Task { await model.trimSelectedClip(edge: .end, deltaUs: 166_667) }
                } label: {
                    Image(systemName: AVIRASymbol.timelineTrimEnd.symbolName)
                }
                .disabled(model.isReadOnly)
                .accessibilityLabel(AVIRASymbol.timelineTrimEnd.accessibilityLabel ?? "Trim end")
                .accessibilityIdentifier("timeline-editor-trim-end")

                Button(role: .destructive) {
                    Task { await model.deleteSelectedClip() }
                } label: {
                    Image(systemName: AVIRASymbol.actionDelete.symbolName)
                }
                .disabled(model.isReadOnly)
                .accessibilityLabel("Delete \(clip.name)")
                .accessibilityIdentifier("timeline-editor-delete")
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AVIRADesignSystem.surface)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("selected-clip-bar")
    }
}

// MARK: - Clip inspector (Phase 12)

/// Per-clip creative controls: color grade, ordered effect stack, transitions,
/// and keyframes. Every change routes through the shared
/// `AVIRATimelineReducer`, so undo/redo, persistence, revision bumps, and
/// preview/export rendering stay consistent with the rest of the editor.
struct AVIRAClipInspectorView: View {
    @ObservedObject var model: AVIRATimelineEditorModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let clip = model.selectedClip {
                    gradeSection(clip)
                    effectsSection(clip)
                    transitionSection(clip)
                    keyframeSection(clip)
                } else {
                    Text("Select a clip on the timeline first.")
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AVIRADesignSystem.background)
            .navigationTitle("Clip Adjustments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: Color grade

    @ViewBuilder
    private func gradeSection(_ clip: AVIRATimelineClip) -> some View {
        Section("Color Grade") {
            gradeSlider("Exposure", value: grade?.exposure ?? 0) { newValue in
                Task { await model.setGrade(AVIRAClipColorGradePatch(exposure: newValue)) }
            }
            gradeSlider("Contrast", value: grade?.contrast ?? 0) { newValue in
                Task { await model.setGrade(AVIRAClipColorGradePatch(contrast: newValue)) }
            }
            gradeSlider("Saturation", value: grade?.saturation ?? 0) { newValue in
                Task { await model.setGrade(AVIRAClipColorGradePatch(saturation: newValue)) }
            }
            gradeSlider("Temperature", value: grade?.temperature ?? 0) { newValue in
                Task { await model.setGrade(AVIRAClipColorGradePatch(temperature: newValue)) }
            }
            if clip.colorGrade != nil {
                Button("Reset Grade", role: .destructive) {
                    Task { await model.clearGrade() }
                }
            }
        }
    }

    private var grade: AVIRAClipColorGrade? { model.selectedClip?.colorGrade }

    private func gradeSlider(_ title: String, value: Double, onCommit: @escaping (Double) -> Void) -> some View {
        GradeSliderRow(
            title: title,
            value: value,
            onCommit: onCommit
        )
    }

    // MARK: Effects

    @ViewBuilder
    private func effectsSection(_ clip: AVIRATimelineClip) -> some View {
        Section("Effects") {
            let stack = clip.effects ?? []
            if stack.isEmpty {
                Text("No effects on this clip.")
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
            }
            ForEach(Array(stack.enumerated()), id: \.element.id) { index, effect in
                ClipEffectRow(
                    effect: effect,
                    isFirst: index == 0,
                    isLast: index == stack.count - 1,
                    onToggle: { enabled in
                        var updated = effect
                        updated.isEnabled = enabled
                        Task { await model.upsertEffect(updated) }
                    },
                    onIntensity: { intensity in
                        var updated = effect
                        updated.intensity = intensity
                        Task { await model.upsertEffect(updated) }
                    },
                    onMove: { steps in
                        Task { await model.moveEffect(id: effect.id, deltaSteps: steps) }
                    },
                    onRemove: {
                        Task { await model.removeEffect(id: effect.id) }
                    }
                )
            }
            Menu("Add Effect") {
                ForEach(AVIRAClipEffectKind.allCases, id: \.self) { kind in
                    Button(kind.rawValue.capitalized) {
                        let effect = AVIRAClipEffect(kind: kind, intensity: 0.5)
                        Task { await model.upsertEffect(effect) }
                    }
                }
            }
        }
    }

    // MARK: Transitions

    @ViewBuilder
    private func transitionSection(_ clip: AVIRATimelineClip) -> some View {
        Section("Transitions") {
            TransitionRow(
                title: "Incoming",
                transition: clip.transitionIn
            ) { transition in
                Task { await model.setTransition(edge: .incoming, transition) }
            }
            TransitionRow(
                title: "Outgoing",
                transition: clip.transitionOut
            ) { transition in
                Task { await model.setTransition(edge: .outgoing, transition) }
            }
        }
    }

    // MARK: Keyframes

    @ViewBuilder
    private func keyframeSection(_ clip: AVIRATimelineClip) -> some View {
        Section("Keyframes") {
            if clip.keyframes.isEmpty {
                Text("No keyframes. Add one at the playhead to animate this clip.")
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
            }
            ForEach(clip.keyframes, id: \.id) { keyframe in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(keyframe.parameter.rawValue)
                            .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                            .foregroundStyle(AVIRADesignSystem.primaryText)
                        Text("\(AVIRATimelineMath.timecodeString(microseconds: keyframe.timeUs)) · \(String(format: "%.2f", keyframe.value))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        Task { await model.removeKeyframe(id: keyframe.id) }
                    } label: {
                        Image(systemName: AVIRASymbol.actionDelete.symbolName)
                    }
                    .accessibilityLabel("Delete \(keyframe.parameter.rawValue) keyframe")
                }
            }
            HStack(spacing: 10) {
                Button("Opacity") { Task { await model.addKeyframe(parameter: .opacity) } }
                Button("Scale") { Task { await model.addKeyframe(parameter: .scale) } }
                Button("Rotation") { Task { await model.addKeyframe(parameter: .rotation) } }
            }
            .font(AVIRADesignSystem.captionFont.weight(.medium))
            .foregroundStyle(AVIRADesignSystem.accent)
        }
    }
}

/// One entry of a clip's effect stack: enable toggle, drag-committed
/// intensity, stack reordering, and removal.
private struct ClipEffectRow: View {
    let effect: AVIRAClipEffect
    let isFirst: Bool
    let isLast: Bool
    let onToggle: (Bool) -> Void
    let onIntensity: (Double) -> Void
    let onMove: (Int) -> Void
    let onRemove: () -> Void

    @State private var dragIntensity: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(effect.kind.rawValue.capitalized)
                    .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                    .foregroundStyle(effect.isEnabled ? AVIRADesignSystem.primaryText : AVIRADesignSystem.secondaryText)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { effect.isEnabled },
                    set: { onToggle($0) }
                ))
                .labelsHidden()
                .tint(AVIRADesignSystem.accent)
            }
            HStack {
                Slider(
                    value: Binding(
                        get: { dragIntensity ?? effect.intensity },
                        set: { dragIntensity = $0 }
                    ),
                    in: 0...1
                ) { editing in
                    if !editing, let committed = dragIntensity {
                        dragIntensity = nil
                        onIntensity(committed)
                    }
                }
                .tint(AVIRADesignSystem.accent)
                .disabled(!effect.isEnabled)
                Text("\(Int(((dragIntensity ?? effect.intensity) * 100).rounded()))%")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                    .frame(width: 40)
                    .monospacedDigit()
            }
            HStack(spacing: 12) {
                Button {
                    onMove(-1)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(isFirst)
                .accessibilityLabel("Move \(effect.kind.rawValue) earlier in the stack")
                Button {
                    onMove(1)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .disabled(isLast)
                .accessibilityLabel("Move \(effect.kind.rawValue) later in the stack")
                Spacer()
                Button("Remove", role: .destructive) {
                    onRemove()
                }
                .font(AVIRADesignSystem.captionFont)
            }
        }
    }
}

/// Commits a grade slider only when the drag ends, so a drag is one undo
/// entry and one playback reload instead of one per step.
private struct GradeSliderRow: View {
    let title: String
    let value: Double
    let onCommit: (Double) -> Void
    @State private var dragValue: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                    .foregroundStyle(AVIRADesignSystem.primaryText)
                Spacer()
                Text("\(Int((dragValue ?? value).rounded()))")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(AVIRADesignSystem.accent)
                    .monospacedDigit()
            }
            Slider(
                value: Binding(
                    get: { dragValue ?? value },
                    set: { dragValue = $0 }
                ),
                in: -100...100
            ) { editing in
                if !editing, let committed = dragValue {
                    dragValue = nil
                    onCommit(committed)
                }
            }
            .tint(AVIRADesignSystem.accent)
        }
    }
}

/// Transition type picker + duration for one edge of the selected clip.
private struct TransitionRow: View {
    let title: String
    let transition: AVIRAClipTransition?
    let onChange: (AVIRAClipTransition?) -> Void

    private static let types = [
        "crossDissolve", "dipToBlack", "dipToWhite",
        "wipeLeft", "wipeRight", "wipeUp", "wipeDown", "zoom", "blur",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                    .foregroundStyle(AVIRADesignSystem.primaryText)
                Spacer()
                if transition != nil {
                    Button("Remove", role: .destructive) {
                        onChange(nil)
                    }
                    .font(AVIRADesignSystem.captionFont)
                }
            }
            Picker(title, selection: Binding(
                get: { transition?.type ?? "none" },
                set: { newValue in
                    guard newValue != "none" else {
                        onChange(nil)
                        return
                    }
                    onChange(AVIRAClipTransition(
                        type: newValue,
                        durationUs: transition?.durationUs ?? 500_000,
                        easing: transition?.easing
                    ))
                }
            )) {
                Text("None").tag("none")
                ForEach(Self.types, id: \.self) { type in
                    Text(type.replacingOccurrences(of: "D", with: " D").capitalized).tag(type)
                }
            }
            if let transition {
                HStack {
                    Slider(
                        value: Binding(
                            get: { Double(transition.durationUs) },
                            set: { newValue in
                                onChange(AVIRAClipTransition(
                                    type: transition.type,
                                    durationUs: Int64(newValue.rounded()),
                                    easing: transition.easing
                                ))
                            }
                        ),
                        in: 100_000...2_000_000
                    )
                    .tint(AVIRADesignSystem.accent)
                    Text("\(String(format: "%.1f", Double(transition.durationUs) / 1_000_000))s")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                        .frame(width: 40)
                }
            }
        }
    }
}

// MARK: - Player surface

/// UIView whose backing layer is the AVPlayerLayer rendering the engine's player.
final class AVIRAEditorPlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        // layerClass guarantees the backing layer type.
        layer as! AVPlayerLayer
    }
}

struct AVIRAEditorPlayerSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> AVIRAEditorPlayerLayerView {
        let view = AVIRAEditorPlayerLayerView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: AVIRAEditorPlayerLayerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }

    static func dismantleUIView(_ uiView: AVIRAEditorPlayerLayerView, coordinator: ()) {
        uiView.playerLayer.player = nil
    }
}

// MARK: - Transport

struct AVIRAEditorTransportBar: View {
    @ObservedObject var model: AVIRATimelineEditorModel

    var body: some View {
        VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { Double(model.playback.currentTimeUs) },
                    set: { model.scrub(toUs: Int64($0.rounded())) }
                ),
                in: 0...Double(max(model.playback.durationUs, 1)),
                onEditingChanged: { editing in
                    if editing {
                        model.beginScrub()
                    } else {
                        model.endScrub()
                    }
                }
            )
            .tint(AVIRADesignSystem.accent)
            .disabled(!model.playback.isPrepared)
            .accessibilityLabel("Playhead")

            HStack(spacing: 18) {
                Text(AVIRATimelineMath.timecodeString(microseconds: model.playback.currentTimeUs))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(AVIRADesignSystem.primaryText)
                Spacer()
                Button {
                    model.seek(toUs: 0)
                } label: {
                    Image(systemName: AVIRASymbol.playbackJumpToStart.symbolName)
                }
                .accessibilityLabel(AVIRASymbol.playbackJumpToStart.accessibilityLabel ?? "Jump to start")

                Button {
                    model.togglePlayPause()
                } label: {
                    Image(systemName: (model.playback.isPlaying
                        ? AVIRASymbol.playbackPause
                        : AVIRASymbol.playbackPlay).symbolName)
                        .font(.system(size: 40))
                }
                .accessibilityLabel(model.playback.isPlaying
                    ? (AVIRASymbol.playbackPause.accessibilityLabel ?? "Pause")
                    : (AVIRASymbol.playbackPlay.accessibilityLabel ?? "Play"))

                Button {
                    model.seekToNextEditPoint()
                } label: {
                    Image(systemName: AVIRASymbol.playbackNextEditPoint.symbolName)
                }
                .accessibilityLabel(AVIRASymbol.playbackNextEditPoint.accessibilityLabel ?? "Next edit point")
                Spacer()
                Text(AVIRATimelineMath.timecodeString(microseconds: model.playback.durationUs))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
            }
            .buttonStyle(.plain)
            .foregroundStyle(AVIRADesignSystem.accent)
            .disabled(!model.playback.isPrepared)
        }
    }
}

// MARK: - Timeline strip

struct AVIRAEditorTimelineStrip: View {
    @ObservedObject var model: AVIRATimelineEditorModel
    let document: AVIRATimelineDocument
    let timelineZoom: CGFloat

    private let rulerHeight: CGFloat = 28
    private let rowHeight: CGFloat = 40
    private let rowSpacing: CGFloat = 6

    var body: some View {
        let durationUs = max(model.playback.durationUs, AVIRATimelineMath.totalDurationUs(of: document), 1)
        let contentHeight = rulerHeight + CGFloat(document.tracks.count) * (rowHeight + rowSpacing)
        let scaledWidth = max(UIScreen.main.bounds.width * timelineZoom, durationUs > 0 ? CGFloat(durationUs) / 1_000_000 * 120 * timelineZoom : UIScreen.main.bounds.width)

        ScrollView(.horizontal, showsIndicators: true) {
            ScrollView(.vertical, showsIndicators: false) {
                GeometryReader { geometry in
                    let width = max(scaledWidth, geometry.size.width)
                    VStack(alignment: .leading, spacing: rowSpacing) {
                        ruler(width: width, durationUs: durationUs)
                        ForEach(document.tracks, id: \.id) { track in
                            trackRow(track, width: width, durationUs: durationUs)
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: 2, height: contentHeight)
                            .offset(x: playheadX(width: width, durationUs: durationUs) - 1)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: scaledWidth, height: contentHeight)
            }
        }
        .frame(height: min(contentHeight, 220))
        .overlay {
            if !model.hasMediaClips {
                Text("No clips yet — tap + to import video or audio.")
                    .font(AVIRADesignSystem.captionFont)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                    .allowsHitTesting(false)
            }
        }
    }

    private func playheadX(width: CGFloat, durationUs: Int64) -> CGFloat {
        let fraction = Double(model.playback.currentTimeUs) / Double(durationUs)
        return width * CGFloat(min(max(fraction, 0), 1))
    }

    private func ruler(width: CGFloat, durationUs: Int64) -> some View {
        let seconds = Int(max(1, durationUs / 1_000_000))
        let tickInterval = max(1, seconds / 10)
        
        return RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(AVIRADesignSystem.raised)
            .frame(width: width, height: rulerHeight)
            .overlay(alignment: .leading) {
                HStack(spacing: 0) {
                    ForEach(0...seconds, id: \.self) { sec in
                        if sec % tickInterval == 0 {
                            VStack(spacing: 2) {
                                Rectangle()
                                    .fill(AVIRADesignSystem.secondaryText)
                                    .frame(width: 1, height: sec % (tickInterval * 2) == 0 ? 16 : 8)
                                Text(timecodeString(seconds: sec))
                                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                            }
                            .frame(width: width / CGFloat(max(1, seconds)), alignment: .center)
                        } else {
                            Rectangle()
                                .fill(AVIRADesignSystem.secondaryText.opacity(0.3))
                                .frame(width: 1, height: 4)
                                .frame(width: width / CGFloat(max(1, seconds)), alignment: .center)
                        }
                    }
                }
                .padding(.leading, 4)
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = Double(min(max(value.location.x / width, 0), 1))
                        model.rulerScrub(toUs: Int64((fraction * Double(durationUs)).rounded()))
                    }
                    .onEnded { _ in
                        model.rulerScrubEnded()
                    }
            )
            .accessibilityLabel("Timeline ruler")
            .accessibilityHint("Drag to scrub the playhead.")
    }

    private func timecodeString(seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    private func trackRow(_ track: AVIRATimelineTrack, width: CGFloat, durationUs: Int64) -> some View {
        let isSelected = model.selectedTrackID == track.id
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? AVIRADesignSystem.accent.opacity(0.15) : AVIRADesignSystem.surface)
                .frame(width: width, height: rowHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isSelected ? AVIRADesignSystem.accent : AVIRADesignSystem.border, lineWidth: isSelected ? 2 : 1)
                )
            ForEach(track.clips, id: \.id) { clip in
                clipView(clip, track: track, width: width, durationUs: durationUs)
                    .frame(width: clipWidth(clip, width: width, durationUs: durationUs), height: rowHeight - 6)
                    .offset(x: clipOffset(clip, width: width, durationUs: durationUs))
            }
        }
        .frame(width: width, height: rowHeight, alignment: .leading)
        .opacity(track.hidden || track.muted ? 0.5 : 1)
        .onTapGesture {
            model.selectTrack(track.id)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Track \(track.name), \(track.clips.count) clips")
    }

    private func clipWidth(_ clip: AVIRATimelineClip, width: CGFloat, durationUs: Int64) -> CGFloat {
        max(20, width * CGFloat(Double(max(0, clip.durationUs)) / Double(durationUs)))
    }

    private func clipOffset(_ clip: AVIRATimelineClip, width: CGFloat, durationUs: Int64) -> CGFloat {
        width * CGFloat(Double(max(0, clip.startUs)) / Double(durationUs))
    }

    private func clipView(_ clip: AVIRATimelineClip, track: AVIRATimelineTrack, width: CGFloat, durationUs: Int64) -> some View {
        let isSelected = model.selectedClipID == clip.id
        let isActive = model.playback.activeClipIDs.contains(clip.id)
        let base: Color
        switch clip.kind {
        case .video: base = AVIRADesignSystem.accent
        case .audio: base = AVIRADesignSystem.success
        case .text: base = AVIRADesignSystem.secondaryText
        }
        
        let clipWidth = clipWidth(clip, width: width, durationUs: durationUs)
        let showTrimHandles = isSelected && clipWidth > 40
        
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(base.opacity(isActive ? 0.55 : 0.32))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(isSelected ? Color.white : base.opacity(0.7), lineWidth: isSelected ? 2 : 1)
                )
                .overlay(alignment: .leading) {
                    Text(clip.name)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                }
            
            if showTrimHandles {
                HStack {
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 4, height: rowHeight - 6)
                        .overlay(Rectangle().fill(AVIRADesignSystem.accent).frame(width: 2))
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let deltaUs = Int64((value.translation.width / width) * Double(durationUs))
                                    if model.snapEnabled {
                                        // Visual feedback only during drag
                                    }
                                }
                                .onEnded { value in
                                    let deltaUs = Int64((value.translation.width / width) * Double(durationUs))
                                    if deltaUs != 0 {
                                        Task { await model.trimSelectedClip(edge: .start, deltaUs: deltaUs) }
                                    }
                                }
                        )
                        .accessibilityLabel("Trim start handle")
                        .accessibilityHint("Drag to trim clip start")
                    
                    Spacer()
                    
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 4, height: rowHeight - 6)
                        .overlay(Rectangle().fill(AVIRADesignSystem.accent).frame(width: 2))
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let deltaUs = Int64((value.translation.width / width) * Double(durationUs))
                                }
                                .onEnded { value in
                                    let deltaUs = Int64((value.translation.width / width) * Double(durationUs))
                                    if deltaUs != 0 {
                                        Task { await model.trimSelectedClip(edge: .end, deltaUs: deltaUs) }
                                    }
                                }
                        )
                        .accessibilityLabel("Trim end handle")
                        .accessibilityHint("Drag to trim clip end")
                }
                .allowsHitTesting(true)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .gesture(
            isSelected ? DragGesture(minimumDistance: 2)
                .onChanged { value in
                    let deltaUs = Int64((value.translation.width / width) * Double(durationUs))
                }
                .onEnded { value in
                    let deltaUs = Int64((value.translation.width / width) * Double(durationUs))
                    if deltaUs != 0 {
                        Task { await model.moveSelectedClip(byDeltaUs: deltaUs) }
                    }
                } : nil
        )
        .onTapGesture { model.toggleSelection(clip.id) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(clip.kind.rawValue) clip \(clip.name)")
        .accessibilityIdentifier("timeline-clip-\(clip.id)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }
}

// MARK: - Export sheet

struct AVIRAEditorExportSheet: View {
    @ObservedObject var model: AVIRATimelineEditorModel
    @Environment(\.dismiss) private var dismiss

    private var qualities: [AVIRAExportRequest.QualityProfile] {
        model.exportCodec == .hevc ? [.highest, .high] : [.highest, .high, .medium, .compact]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Format") {
                    Picker("Codec", selection: $model.exportCodec) {
                        Text("H.264 · MP4").tag(AVIRAExportRequest.VideoCodec.h264)
                        Text("HEVC · MOV").tag(AVIRAExportRequest.VideoCodec.hevc)
                    }
                    Picker("Quality", selection: $model.exportQuality) {
                        ForEach(qualities, id: \.self) { quality in
                            Text(label(for: quality)).tag(quality)
                        }
                    }
                }
                .disabled(model.isExportBusy)

                Section("Export") {
                    status
                }
            }
            .scrollContentBackground(.hidden)
            .background(AVIRADesignSystem.background)
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var status: some View {
        switch model.exportPhase {
        case .idle:
            Button {
                model.startExport()
            } label: {
                Label("Export video", systemImage: AVIRASymbol.exportAction.symbolName)
            }
            .disabled(!model.canExport)
            if !model.hasMediaClips {
                Text("Add video or audio to the timeline first.")
                    .font(AVIRADesignSystem.captionFont)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
            }
        case .preparing:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Preparing export…")
                }
                Text("Phase: Preparing")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(AVIRADesignSystem.accent)
            }
            Button("Cancel", role: .destructive) { model.cancelExport() }
        case .exporting(let progress):
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: min(max(progress, 0), 1))
                    .tint(AVIRADesignSystem.accent)
                HStack {
                    Text("Encoding · \(Int((min(max(progress, 0), 1) * 100).rounded()))%")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                    Spacer()
                    Text("Phase: Processing")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(AVIRADesignSystem.accent)
                }
            }
            Button("Cancel", role: .destructive) { model.cancelExport() }
        case .finished(let url):
            VStack(alignment: .leading, spacing: 12) {
                Label(url.lastPathComponent, systemImage: AVIRASymbol.exportVerified.symbolName)
                    .foregroundStyle(AVIRADesignSystem.success)
                Text("Phase: Completed")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(AVIRADesignSystem.success)

                HStack(spacing: 12) {
                    ShareLink(item: url) {
                        Label("Share", systemImage: AVIRASymbol.exportShare.symbolName)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AVIRADesignSystem.accent)

                    Button {
                        Task { await model.saveExportedVideoToPhotos(url) }
                    } label: {
                        Label("Save to Photos", systemImage: AVIRASymbol.exportSaveToPhotos.symbolName)
                    }
                    .buttonStyle(.bordered)
                    .tint(AVIRADesignSystem.success)
                    .accessibilityIdentifier("timeline-export-save-photos")

                    Button {
                        Task {
                            await model.reopenExportedVideo(url)
                            dismiss()
                        }
                    } label: {
                        Label("Reopen in Timeline", systemImage: AVIRASymbol.exportReopenTimeline.symbolName)
                    }
                    .buttonStyle(.bordered)
                    .tint(AVIRADesignSystem.accent)
                    .accessibilityIdentifier("timeline-export-reopen")
                }

                Button("Export again") { model.resetExport() }
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .foregroundStyle(AVIRADesignSystem.danger)
                Text("Phase: Failed")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(AVIRADesignSystem.danger)
            }
            Button("Retry") {
                model.resetExport()
                model.startExport()
            }
        }
    }

    private func label(for quality: AVIRAExportRequest.QualityProfile) -> String {
        switch quality {
        case .highest: return model.exportCodec == .hevc ? "Highest · 4K" : "Highest · 1080p"
        case .high: return model.exportCodec == .hevc ? "High · 1080p" : "High · 720p"
        case .medium: return "Medium · 540p"
        case .compact: return "Compact · 480p"
        }
    }
}
