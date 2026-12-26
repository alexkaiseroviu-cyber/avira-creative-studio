import SwiftUI
import UniformTypeIdentifiers
import AVIRAStudioCore

/// Native SwiftUI missing-media recovery surface.
///
/// Displays the current project's integrity report and allows the user to
/// relink a missing asset via fileImporter. Relinking copies the selected
/// file into the durable media store (so the reference survives app restarts)
/// and updates the asset's durableUri / status. Shared assets restore every
/// clip that references them.
struct AVIRAMissingMediaRecoveryView: View {
    @ObservedObject var model: AVIRATimelineEditorModel
    @State private var report: AVIRAProjectIntegrityReport?
    @State private var isShowingImporter = false
    @State private var assetBeingRelinked: String?
    @State private var recoveryMessage: String?
    @State private var recoveryError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            AVIRASectionHeader(title: String(localized: "Media Integrity"))

            if let report, report.hasMissingMedia {
                AVIRAStatusBanner(kind: .error("\(report.missingClipIDs.count) clip\(report.missingClipIDs.count == 1 ? "" : "s") cannot play because media is missing."))

                ForEach(Array(report.missingAssetIDs), id: \.self) { assetID in
                    if let asset = model.document?.assets.first(where: { $0.id == assetID }) {
                        AVIRACard {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(asset.name)
                                    .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                    .foregroundStyle(AVIRADesignSystem.primaryText)
                                Text("Referenced by \(clips(for: assetID).count) clip\(clips(for: assetID).count == 1 ? "" : "s")")
                                    .font(AVIRADesignSystem.captionFont)
                                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                                AVIRAPrimaryButton(title: String(localized: "Relink")) {
                                    assetBeingRelinked = assetID
                                    isShowingImporter = true
                                }
                            }
                        }
                    }
                }
            } else if report?.isHealthy == true {
                AVIRAStatusBanner(kind: .success("All media sources are available."))
            }

            if let recoveryMessage {
                AVIRAStatusBanner(kind: .success(recoveryMessage))
            }
            if let recoveryError {
                AVIRAStatusBanner(kind: .error(recoveryError))
            }
        }
        .padding(.vertical, 8)
        .onAppear { refresh() }
        .fileImporter(
            isPresented: $isShowingImporter,
            allowedContentTypes: [.movie, .video, .audio, .image],
            allowsMultipleSelection: false
        ) { result in
            handleImporterResult(result)
        }
    }

    private func clips(for assetID: String) -> [AVIRATimelineClip] {
        guard let document = model.document else { return [] }
        return document.tracks.flatMap { $0.clips }.filter { $0.assetId == assetID }
    }

    private func refresh() {
        Task {
            await model.refreshIntegrity()
            report = model.integrityReport
        }
    }

    private func handleImporterResult(_ result: Result<[URL], Error>) {
        guard let assetID = assetBeingRelinked else { return }
        switch result {
        case .success(let urls):
            guard let url = urls.first else {
                recoveryError = "No file was selected."
                return
            }
            Task {
                do {
                    try await model.relink(assetID: assetID, to: url)
                    recoveryMessage = "Media restored."
                    recoveryError = nil
                    refresh()
                } catch {
                    recoveryError = error.localizedDescription
                    recoveryMessage = nil
                }
            }
        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError {
                recoveryError = error.localizedDescription
            }
        }
        assetBeingRelinked = nil
    }
}

// MARK: - Model support

extension AVIRATimelineEditorModel {

    var integrityReport: AVIRAProjectIntegrityReport? {
        // Stored via associated object or published property; for simplicity
        // we recompute on demand. In production this would be @Published.
        guard let document, let mediaStore else { return nil }
        let resolver = AVIRAEditorMediaResolver(
            mediaRootURL: mediaStore.storageRootURL,
            prefersProxies: false
        )
        return AVIRAProjectIntegrity.audit(document: document, resolver: resolver)
    }

    func refreshIntegrity() async {
        // Force a reconcile on open / after relink so statuses stay truthful.
        guard let projectID, let projectStore, let mediaStore else { return }
        let resolver = AVIRAEditorMediaResolver(
            mediaRootURL: mediaStore.storageRootURL,
            prefersProxies: false
        )
        _ = try? await projectStore.reconcileMedia(projectID: projectID, resolver: resolver)
        if let decoded = try? await projectStore.load(projectID: projectID) {
            // `document` is private(set); go through the model's own mutator.
            await applyReloadedDocument(decoded.stored.document)
        }
    }

    func relink(assetID: String, to sourceURL: URL) async throws {
        guard var updated = document, let mediaStore, !isReadOnly else {
            throw AVIRAProjectError.invalidDocument
        }
        guard let index = updated.assets.firstIndex(where: { $0.id == assetID }) else {
            throw AVIRAProjectError.invalidDocument
        }

        let access = sourceURL.startAccessingSecurityScopedResource()
        defer { if access { sourceURL.stopAccessingSecurityScopedResource() } }

        let kind: AVIRAMediaKind
        switch updated.assets[index].kind {
        case .video: kind = .video
        case .audio: kind = .audio
        case .image: kind = .photo
        case .font: kind = .other
        }

        let file = try await mediaStore.importFile(
            from: sourceURL,
            kind: kind,
            preferredName: sourceURL.lastPathComponent,
            identifier: assetID
        )

        let uri = file.url.absoluteString
        updated.assets[index].uri = uri
        updated.assets[index].durableUri = uri
        updated.assets[index].originalUri = uri
        updated.assets[index].status = .ready
        updated.assets[index].sizeBytes = file.sizeBytes
        updated.assets[index].lastSeenAt = ISO8601DateFormatter().string(from: Date())

        // Clip timing, IDs, and track placement are left untouched.
        await commit(updated)
        await refreshIntegrity()
    }
}
