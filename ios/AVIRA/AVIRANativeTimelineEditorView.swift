import SwiftUI
import UIKit
import AVFoundation
import UniformTypeIdentifiers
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

    @Published private(set) var document: AVIRATimelineDocument?
    @Published private(set) var isReadOnly = false
    @Published private(set) var playback = AVIRAPlaybackState()
    @Published private(set) var loadError: String?
    @Published private(set) var playbackIssue: String?
    @Published private(set) var isImporting = false
    @Published private(set) var exportPhase: ExportPhase = .idle
    @Published var errorMessage: String?
    @Published var noticeMessage: String?
    @Published var selectedClipID: String?
    @Published var exportCodec: AVIRAExportRequest.VideoCodec = .h264 {
        didSet {
            // HEVC presets only exist at High and Highest quality.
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

    // MARK: Lifecycle

    func open(projectID: String) async {
        if self.projectID == projectID, document != nil { return }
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
            document = decoded.stored.document
            isReadOnly = decoded.isReadOnly
            await reloadPlayback(preservingPlayheadUs: decoded.stored.document.playheadUs)
        } catch {
            loadError = error.localizedDescription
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
            // Transport input before media is ready or past the end: the
            // disabled controls already communicate this state.
            break
        case .compositionFailed(let message), .itemFailed(let message):
            playbackIssue = message
        }
    }

    // MARK: Transport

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
    }

    func deleteSelectedClip() async {
        guard var updated = document, let clipID = selectedClipID, !isReadOnly else { return }
        for index in updated.tracks.indices {
            updated.tracks[index].clips.removeAll { $0.id == clipID }
        }
        selectedClipID = nil
        await commit(updated)
    }

    func importMedia(_ urls: [URL]) async {
        guard var updated = document, let mediaStore, !isReadOnly else { return }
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
        guard let projectStore else { return }
        var next = updated
        next.durationUs = AVIRATimelineMath.totalDurationUs(of: next)
        next.playheadUs = AVIRATimelineMath.clampedSeekTarget(playback.currentTimeUs, durationUs: next.durationUs)
        next.revision += 1
        do {
            try await projectStore.save(next)
            document = next
            await reloadPlayback(preservingPlayheadUs: next.playheadUs)
        } catch {
            errorMessage = "The project could not be saved: \(error.localizedDescription)"
        }
    }

    // MARK: Export

    func startExport() {
        guard exportTask == nil, let document, let mediaStore else { return }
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
        // Strong captures are intentional: the model outlives a running export
        // and `close()` cancels it when the editor goes away.
        let onProgress: @Sendable (Double) -> Void = { progress in
            Task { @MainActor in
                self.applyExportProgress(progress)
            }
        }
        exportTask = Task {
            do {
                let url = try await Self.runExport(
                    engine: exportEngine,
                    document: document,
                    resolver: resolver,
                    request: request,
                    onProgress: onProgress
                )
                self.exportPhase = .finished(url)
                AVIRADesignSystem.haptic(.medium)
            } catch is CancellationError {
                self.exportPhase = .idle
            } catch let error as AVIRAExportError {
                self.exportPhase = error == .cancelled ? .idle : .failed(Self.message(for: error))
            } catch {
                self.exportPhase = .failed(error.localizedDescription)
            }
            self.exportTask = nil
        }
    }

    private func applyExportProgress(_ progress: Double) {
        guard isExportBusy else { return }
        exportPhase = .exporting(progress)
    }

    func cancelExport() {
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
            return "Add media to the timeline before exporting."
        case .noPlayableSources:
            return "One or more media sources are missing from this device."
        case .cancelled:
            return "Export cancelled."
        case .exportFailed(let message):
            return message
        }
    }
}
