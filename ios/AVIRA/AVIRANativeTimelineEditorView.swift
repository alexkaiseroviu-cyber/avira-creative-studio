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
    }

    func deleteSelectedClip() async {
        guard let clipID = selectedClipID else { return }
        if await perform(.clipRemoved(clipId: clipID)) {
            selectedClipID = nil
        }
    }

    /// Applies a timeline action through the shared Swift reducer so frame
    /// snapping, duration derivation, and revision bumps match every other
    /// AVIRA client. Returns true when the document changed and was saved.
    @discardableResult
    private func perform(_ action: AVIRATimelineAction) async -> Bool {
        guard let document, let projectStore, !isReadOnly else { return false }
        var base = document
        base.playheadUs = AVIRATimelineMath.clampedSeekTarget(
            playback.currentTimeUs,
            durationUs: document.durationUs
        )
        let reduced = AVIRATimelineReducer.reduce(
            AVIRATimelineState(document: base),
            action
        ).document
        guard reduced.revision > document.revision else { return false }
        do {
            try await projectStore.save(reduced)
            self.document = reduced
            await reloadPlayback(preservingPlayheadUs: reduced.playheadUs)
            return true
        } catch {
            errorMessage = "The project could not be saved: \(error.localizedDescription)"
            return false
        }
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
        next.durationUs = AVIRATimelineMath.recomputeDurationUs(of: next)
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

    /// Replaces the in-memory document with one reloaded from the project store
    /// (used by missing-media recovery after reconcile). Does not save.
    func applyReloadedDocument(_ reloaded: AVIRATimelineDocument) async {
        document = reloaded
        await reloadPlayback(preservingPlayheadUs: reloaded.playheadUs)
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
}

// MARK: - Editor view

struct AVIRANativeTimelineEditorView: View {
    let projectID: String

    @StateObject private var model = AVIRATimelineEditorModel()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingImporter = false
    @State private var showingExport = false
    @State private var showingMissingMedia = false

    init(projectID: String) {
        self.projectID = projectID
    }

    var body: some View {
        ZStack {
            AVIRADesignSystem.background.ignoresSafeArea()
            if let loadError = model.loadError {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(AVIRADesignSystem.danger)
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
                    showingImporter = true
                } label: {
                    if model.isImporting {
                        ProgressView().tint(AVIRADesignSystem.accent)
                    } else {
                        Image(systemName: "plus")
                    }
                }
                .disabled(model.document == nil || model.isReadOnly || model.isImporting)
                .accessibilityLabel("Import media")
                .accessibilityIdentifier("timeline-editor-import")

                Button {
                    showingExport = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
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
        .sheet(isPresented: $showingExport) {
            AVIRAEditorExportSheet(model: model)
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

            AVIRAEditorTimelineStrip(model: model, document: document)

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
                        Image(systemName: model.hasMediaClips ? "exclamationmark.triangle" : "film.stack")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(AVIRADesignSystem.accent)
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
        HStack(spacing: 12) {
            Image(systemName: clip.kind == .audio ? "waveform" : "film")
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
            Button(role: .destructive) {
                Task { await model.deleteSelectedClip() }
            } label: {
                Image(systemName: "trash")
            }
            .disabled(model.isReadOnly)
            .accessibilityLabel("Delete \(clip.name)")
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AVIRADesignSystem.surface)
        )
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
                    Image(systemName: "backward.end.fill")
                }
                .accessibilityLabel("Jump to start")

                Button {
                    model.togglePlayPause()
                } label: {
                    Image(systemName: model.playback.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 40))
                }
                .accessibilityLabel(model.playback.isPlaying ? "Pause" : "Play")

                Button {
                    model.seekToNextEditPoint()
                } label: {
                    Image(systemName: "forward.end.fill")
                }
                .accessibilityLabel("Next edit point")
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

    private let rulerHeight: CGFloat = 22
    private let rowHeight: CGFloat = 34
    private let rowSpacing: CGFloat = 6

    var body: some View {
        let durationUs = max(model.playback.durationUs, AVIRATimelineMath.totalDurationUs(of: document), 1)
        let contentHeight = rulerHeight + CGFloat(document.tracks.count) * (rowHeight + rowSpacing)
        ScrollView(.vertical, showsIndicators: false) {
            GeometryReader { geometry in
                let width = max(geometry.size.width, 1)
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
            .frame(height: contentHeight)
        }
        .frame(height: min(contentHeight, 200))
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
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(AVIRADesignSystem.raised)
            .frame(width: width, height: rulerHeight)
            .overlay(alignment: .leading) {
                Text("SCRUB")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                    .padding(.leading, 8)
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

    private func trackRow(_ track: AVIRATimelineTrack, width: CGFloat, durationUs: Int64) -> some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(AVIRADesignSystem.surface)
                .frame(width: width, height: rowHeight)
            ForEach(track.clips, id: \.id) { clip in
                clipView(clip, track: track)
                    .frame(width: clipWidth(clip, width: width, durationUs: durationUs), height: rowHeight - 6)
                    .offset(x: clipOffset(clip, width: width, durationUs: durationUs))
            }
        }
        .frame(width: width, height: rowHeight, alignment: .leading)
        .opacity(track.hidden || track.muted ? 0.5 : 1)
    }

    private func clipWidth(_ clip: AVIRATimelineClip, width: CGFloat, durationUs: Int64) -> CGFloat {
        max(4, width * CGFloat(Double(max(0, clip.durationUs)) / Double(durationUs)))
    }

    private func clipOffset(_ clip: AVIRATimelineClip, width: CGFloat, durationUs: Int64) -> CGFloat {
        width * CGFloat(Double(max(0, clip.startUs)) / Double(durationUs))
    }

    private func clipView(_ clip: AVIRATimelineClip, track: AVIRATimelineTrack) -> some View {
        let isSelected = model.selectedClipID == clip.id
        let isActive = model.playback.activeClipIDs.contains(clip.id)
        let base: Color
        switch clip.kind {
        case .video: base = AVIRADesignSystem.accent
        case .audio: base = AVIRADesignSystem.success
        case .text: base = AVIRADesignSystem.secondaryText
        }
        return RoundedRectangle(cornerRadius: 5, style: .continuous)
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
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { model.toggleSelection(clip.id) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(clip.kind.rawValue) clip \(clip.name)")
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
                Label("Export video", systemImage: "square.and.arrow.up")
            }
            .disabled(!model.canExport)
            if !model.hasMediaClips {
                Text("Add video or audio to the timeline first.")
                    .font(AVIRADesignSystem.captionFont)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
            }
        case .preparing:
            HStack(spacing: 10) {
                ProgressView()
                Text("Validating timeline and storage…")
            }
            Button("Cancel", role: .destructive) { model.cancelExport() }
        case .exporting(let progress):
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: min(max(progress, 0), 1))
                    .tint(AVIRADesignSystem.accent)
                Text("Encoding · \(Int((min(max(progress, 0), 1) * 100).rounded()))%")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
            }
            Button("Cancel", role: .destructive) { model.cancelExport() }
        case .finished(let url):
            Label(url.lastPathComponent, systemImage: "checkmark.seal.fill")
                .foregroundStyle(AVIRADesignSystem.success)
            ShareLink(item: url) {
                Label("Share or save to Photos", systemImage: "square.and.arrow.up")
            }
            Button("Export again") { model.resetExport() }
        case .failed(let message):
            Text(message)
                .foregroundStyle(AVIRADesignSystem.danger)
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
