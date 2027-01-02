import SwiftUI
import UIKit
import Photos
import PhotosUI
import UniformTypeIdentifiers
import AVIRAStudioCore

// Native SwiftUI Photo Editor — complete end-to-end creative workflow:
// - Real media import via PhotosPicker, Files (.fileImporter), or explicit launch-arg fixture
// - Downscaled live Core Image preview (max 1280px) with full-resolution export
// - Non-destructive presets, adjustments (exposure, brightness, contrast, saturation, warmth),
//   crop presets, quarter-turn rotation, zoom, and bounded Undo/Redo history
// - Verified file export (JPEG/PNG) with ShareLink + Save to Photos with authorization check
// - Durable session persistence across editor dismissal and app backgrounding

// MARK: - Export format option

enum AVIRAPhotoExportFormatChoice: String, CaseIterable, Identifiable {
    case jpeg
    case png

    var id: String { rawValue }
    var label: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        }
    }

    var engineFormat: AVIRAPhotoExportFormat {
        switch self {
        case .jpeg: return .jpeg(quality: 0.92)
        case .png: return .png
        }
    }
}

// MARK: - Editor model

@MainActor
final class AVIRAPhotoEditorModel: ObservableObject {
    @Published var document = AVIRAPhotoDocument()
    @Published var sourceImage: UIImage?
    @Published var renderedImage: UIImage?
    @Published var isLoadingSource = false
    @Published var isRendering = false
    @Published var isExporting = false
    @Published var isSavingToPhotos = false
    @Published var exportFormat: AVIRAPhotoExportFormatChoice = .jpeg
    @Published var lastExport: AVIRAPhotoExportVerification?
    @Published var errorMessage: String?
    @Published var noticeMessage: String?
    @Published var showPhotoSettingsAlert = false
    @Published private(set) var history = AVIRAPhotoEditHistory(maxDepth: 50)

    /// Downscaled source image used for responsive live preview rendering.
    /// Full-resolution `sourceImage` is always used on Save / Export.
    private var previewSourceImage: UIImage?
    private var sourcePixelSize: (width: Int, height: Int)?

    private var importTask: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?

    /// Coalesces continuous slider drags into a single undo entry. The
    /// baseline snapshot is recorded lazily on the first *actual* value
    /// change of a drag, never on touch-down: a touch that only scrolls
    /// past (or taps) a slider without changing its value must not push a
    /// phantom undo entry that swallows the user's next Undo.
    private var isDraggingSlider = false
    private var sliderBaselineRecorded = false
    private let sessionStore: AVIRAPhotoSessionStore

    init(sessionStore: AVIRAPhotoSessionStore = .defaultStore()) {
        self.sessionStore = sessionStore
        restoreSessionIfAvailable()
    }

    deinit {
        importTask?.cancel()
        renderTask?.cancel()
        exportTask?.cancel()
    }

    var hasSource: Bool { sourceImage != nil }
    var canRender: Bool { hasSource && !isLoadingSource && !isRendering }
    var canExport: Bool { hasSource && !isLoadingSource && !isExporting && !isSavingToPhotos }
    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }
    var hasAdjustments: Bool {
        !document.adjustments.isIdentity || document.crop != .default || !document.effects.isEmpty
    }

    // MARK: - Phase 12: effects, filter library

    /// Applies a filter-library preset as one undoable edit.
    func applyFilterPreset(_ preset: AVIRAFilterPreset, intensity: Int = 100) {
        history.record(document.editSnapshot)
        document.applyFilterPreset(preset, intensity: intensity)
        AVIRADesignSystem.haptic(.light)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    /// Re-blends the active filter preset to a new intensity (one undo entry
    /// per committed drag).
    func setFilterIntensity(_ value: Int) {
        history.record(document.editSnapshot)
        document.setFilterIntensity(to: value)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    func addEffect(_ kind: AVIRAPhotoEffectKind, intensity: Int = 50) {
        history.record(document.editSnapshot)
        document.addEffect(kind, intensity: intensity)
        AVIRADesignSystem.haptic(.light)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    func setEffectIntensity(id: String, to value: Int) {
        history.record(document.editSnapshot)
        document.setEffectIntensity(id: id, to: value)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    func setEffectEnabled(id: String, isEnabled: Bool) {
        history.record(document.editSnapshot)
        document.setEffectEnabled(id: id, isEnabled: isEnabled)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    func moveEffect(id: String, deltaSteps: Int) {
        history.record(document.editSnapshot)
        document.moveEffect(id: id, deltaSteps: deltaSteps)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    func removeEffect(id: String) {
        history.record(document.editSnapshot)
        document.removeEffect(id: id)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    /// Live output dimensions badge computed from the full-resolution source and current crop.
    var outputSummaryLabel: String? {
        guard let size = sourcePixelSize, size.width > 0, size.height > 0 else { return nil }
        let geo = aviraComputePhotoCrop(
            sourceWidth: size.width,
            sourceHeight: size.height,
            crop: document.crop
        )
        let rot = AVIRAPhotoCrop.normalizeRotation(document.crop.rotation)
        if rot != 0 {
            return "\(geo.outputWidth) × \(geo.outputHeight) • \(rot)°"
        }
        return "\(geo.outputWidth) × \(geo.outputHeight)"
    }

    // MARK: - Source import & validation

    func importPhotoItem(_ item: PhotosPickerItem?) {
        guard let item else { return }
        importTask?.cancel()
        isLoadingSource = true
        errorMessage = nil
        noticeMessage = nil

        importTask = Task { [weak self] in
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw AVIRAPhotoRenderError.unsupportedSource
                }
                guard !Task.isCancelled else { return }
                try await self?.decodeAndLoadImageData(data, sourceURI: "photopicker://\(UUID().uuidString)")
            } catch is CancellationError {
                await MainActor.run { self?.isLoadingSource = false }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.isLoadingSource = false
                    self?.errorMessage = "Could not load the selected photo: \(error.localizedDescription)"
                }
            }
        }
    }

    func importImage(from url: URL, requiresSecurityScope: Bool) {
        importTask?.cancel()
        isLoadingSource = true
        errorMessage = nil
        noticeMessage = nil

        importTask = Task { [weak self] in
            let accessed = requiresSecurityScope ? url.startAccessingSecurityScopedResource() : false
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    try Data(contentsOf: url)
                }.value
                guard !Task.isCancelled else { return }
                try await self?.decodeAndLoadImageData(data, sourceURI: url.absoluteString)
            } catch is CancellationError {
                await MainActor.run { self?.isLoadingSource = false }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.isLoadingSource = false
                    self?.errorMessage = "Could not import image: \(error.localizedDescription)"
                }
            }
        }
    }

    private func decodeAndLoadImageData(_ data: Data, sourceURI: String) async throws {
        guard !data.isEmpty else {
            throw AVIRAPhotoRenderError.unsupportedSource
        }
        let decoded: (full: UIImage, preview: UIImage, dims: (width: Int, height: Int)) = try await Task.detached(priority: .userInitiated) {
            guard let image = UIImage(data: data),
                  let dims = AVIRAPhotoRenderEngine.pixelDimensions(of: image),
                  dims.width > 0, dims.height > 0 else {
                throw AVIRAPhotoRenderError.unsupportedSource
            }
            let preview = AVIRAPhotoRenderEngine.makePreviewImage(from: image, maxDimension: 1280)
            return (image, preview, dims)
        }.value

        guard !Task.isCancelled else { return }
        sourceImage = decoded.full
        previewSourceImage = decoded.preview
        sourcePixelSize = decoded.dims
        document = AVIRAPhotoDocument()
        document.selectSource(sourceURI)
        history.clear()
        lastExport = nil
        errorMessage = nil
        noticeMessage = nil
        isLoadingSource = false

        persistSession(sourceData: data)
        scheduleRender(immediate: true)
    }

    func clearSource() {
        importTask?.cancel()
        renderTask?.cancel()
        exportTask?.cancel()
        sourceImage = nil
        previewSourceImage = nil
        sourcePixelSize = nil
        renderedImage = nil
        lastExport = nil
        document = AVIRAPhotoDocument()
        history.clear()
        isLoadingSource = false
        isRendering = false
        isExporting = false
        isSavingToPhotos = false
        errorMessage = nil
        noticeMessage = nil
        sessionStore.clear()
    }

    // MARK: - Adjustments & Undo/Redo

    func beginSliderEdit() {
        guard !isDraggingSlider else { return }
        isDraggingSlider = true
        sliderBaselineRecorded = false
    }

    func endSliderEdit() {
        isDraggingSlider = false
        sliderBaselineRecorded = false
        persistDocumentOnly()
    }

    /// Records the pre-edit snapshot exactly once per discrete edit or
    /// slider drag — on the first real value change, not before it.
    private func recordEditBaselineIfNeeded() {
        if isDraggingSlider && sliderBaselineRecorded { return }
        history.record(document.editSnapshot)
        if isDraggingSlider { sliderBaselineRecorded = true }
    }

    func setAdjustment(_ key: AVIRAPhotoAdjustmentKey, to value: Int) {
        guard document.adjustments[key] != value else { return }
        recordEditBaselineIfNeeded()
        document.setAdjustment(key, to: value)
        scheduleRender()
        if !isDraggingSlider {
            persistDocumentOnly()
        }
    }

    func applyPreset(_ preset: AVIRAPhotoPreset) {
        guard document.activePreset != preset || document.adjustments != preset.adjustments else { return }
        history.record(document.editSnapshot)
        document.applyPreset(preset)
        AVIRADesignSystem.haptic(.light)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    func setCropPreset(_ preset: AVIRAPhotoCropPreset) {
        guard document.crop.preset != preset else { return }
        history.record(document.editSnapshot)
        document.setCropPreset(preset)
        AVIRADesignSystem.haptic(.light)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    func rotate(direction: AVIRAPhotoDocument.RotationDirection) {
        history.record(document.editSnapshot)
        document.rotateCrop(direction: direction)
        AVIRADesignSystem.haptic(.light)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    func setZoom(_ value: Double) {
        let clamped = max(1.0, min(2.5, value))
        guard abs(document.crop.zoom - clamped) > 0.001 else { return }
        recordEditBaselineIfNeeded()
        document.setCropZoom(clamped)
        scheduleRender()
        if !isDraggingSlider {
            persistDocumentOnly()
        }
    }

    func undo() {
        guard let previous = history.undo(current: document.editSnapshot) else { return }
        document.applySnapshot(previous)
        AVIRADesignSystem.haptic(.light)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    func redo() {
        guard let next = history.redo(current: document.editSnapshot) else { return }
        document.applySnapshot(next)
        AVIRADesignSystem.haptic(.light)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    func resetAll() {
        guard hasAdjustments else { return }
        history.record(document.editSnapshot)
        document.reset()
        AVIRADesignSystem.haptic(.medium)
        persistDocumentOnly()
        scheduleRender(immediate: true)
    }

    // MARK: - Live Preview Rendering (downscaled proxy)

    func scheduleRender(immediate: Bool = false) {
        renderTask?.cancel()
        guard let fullSource = sourceImage else { return }
        if previewSourceImage == nil {
            previewSourceImage = AVIRAPhotoRenderEngine.makePreviewImage(from: fullSource, maxDimension: 1280)
        }
        guard let previewInput = previewSourceImage else { return }
        isRendering = true
        let doc = document
        renderTask = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(nanoseconds: 80_000_000) // 80ms debounce for slider drags
            }
            guard !Task.isCancelled else { return }
            do {
                let rendered = try await Task.detached(priority: .userInitiated) {
                    try AVIRAPhotoRenderEngine.render(document: doc, source: previewInput)
                }.value
                guard !Task.isCancelled, let self else { return }
                self.renderedImage = rendered
                self.isRendering = false
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.isRendering = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Full-Resolution Export & Independent Verification

    func exportToFile() {
        guard let source = sourceImage, !isExporting else { return }
        exportTask?.cancel()
        isExporting = true
        errorMessage = nil
        noticeMessage = nil

        let doc = document
        let format = exportFormat.engineFormat
        let destinationURL = Self.makeExportDestinationURL(fileExtension: format.fileExtension)

        exportTask = Task { [weak self] in
            do {
                let verification = try await Task.detached(priority: .userInitiated) {
                    try AVIRAPhotoRenderEngine.exportImage(
                        document: doc,
                        source: source,
                        format: format,
                        to: destinationURL
                    )
                }.value
                guard !Task.isCancelled, let self else { return }
                self.lastExport = verification
                self.isExporting = false
                AVIRADesignSystem.haptic(.medium)
                let kb = max(1, verification.byteCount / 1024)
                self.noticeMessage = "Exported \(verification.pixelWidth)×\(verification.pixelHeight) \(verification.formatLabel) (\(kb) KB)."
            } catch is CancellationError {
                await MainActor.run {
                    self?.isExporting = false
                    self?.noticeMessage = "Export cancelled."
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.isExporting = false
                self.errorMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    func cancelExport() {
        exportTask?.cancel()
        isExporting = false
    }

    private static func makeExportDestinationURL(fileExtension: String) -> URL {
        let dir: URL
        if let customDir = Self.launchArgumentValue(flag: "-AVIRAExportOutputDir")
            ?? ProcessInfo.processInfo.environment["AVIRA_EXPORT_OUTPUT_DIR"],
           !customDir.isEmpty {
            dir = URL(fileURLWithPath: customDir, isDirectory: true)
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            dir = docs.appendingPathComponent("AVIRAExports", isDirectory: true)
        }
        let stamp = Int(Date().timeIntervalSince1970)
        return dir.appendingPathComponent("AVIRA-Photo-\(stamp).\(fileExtension)")
    }

    // MARK: - Save to Photo Library

    func saveToPhotoLibrary() async {
        guard let source = sourceImage, !isSavingToPhotos else { return }
        isSavingToPhotos = true
        errorMessage = nil
        noticeMessage = nil
        showPhotoSettingsAlert = false

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        let aviraStatus: AVIRAPhotoLibraryStatus
        switch status {
        case .notDetermined: aviraStatus = .notDetermined
        case .authorized: aviraStatus = .authorized
        case .limited: aviraStatus = .limited
        case .denied: aviraStatus = .denied
        case .restricted: aviraStatus = .restricted
        @unknown default: aviraStatus = .denied
        }

        let decision = AVIRAPhotoLibraryPolicy.evaluate(status: aviraStatus, for: .addOnly)
        guard decision.canSave else {
            isSavingToPhotos = false
            errorMessage = decision.userMessage
            showPhotoSettingsAlert = decision.needsSettingsRedirect
            return
        }

        let doc = document
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try AVIRAPhotoRenderEngine.renderJPEG(document: doc, source: source)
            }.value
            try await Self.writeToPhotoLibrary(data)
            AVIRADesignSystem.haptic(.medium)
            var msg = "Saved full-resolution photo to your library."
            if decision.isLimited {
                msg += " (Limited photo library access: saved to selected items.)"
            }
            noticeMessage = msg
        } catch {
            errorMessage = "Save failed: \(error.localizedDescription)"
        }
        isSavingToPhotos = false
    }

    private nonisolated static func writeToPhotoLibrary(_ data: Data) async throws {
        guard let image = UIImage(data: data) else {
            throw AVIRAPhotoRenderError.saveFailed("Could not decode rendered image.")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }

    // MARK: - Persistence & Memory Lifecycle

    func persistDocumentOnly() {
        guard hasSource else { return }
        let doc = document
        let store = sessionStore
        Task.detached(priority: .utility) {
            try? store.saveDocument(doc)
        }
    }

    private func persistSession(sourceData: Data) {
        let doc = document
        let store = sessionStore
        Task.detached(priority: .utility) {
            try? store.saveSourceImageData(sourceData)
            try? store.saveDocument(doc)
        }
    }

    private func restoreSessionIfAvailable() {
        guard let restored = sessionStore.loadSession(),
              let full = UIImage(data: restored.sourceImageData),
              let dims = AVIRAPhotoRenderEngine.pixelDimensions(of: full) else {
            return
        }
        document = restored.document
        sourceImage = full
        sourcePixelSize = dims
        previewSourceImage = AVIRAPhotoRenderEngine.makePreviewImage(from: full, maxDimension: 1280)
        scheduleRender(immediate: true)
    }

    func handleMemoryWarning() {
        // Release cached downscaled proxy; it will be rebuilt lazily on next edit.
        previewSourceImage = nil
    }

    /// Optional real-file fixture path supplied via launch args/env for automated simulator verification.
    static var launchFixtureURL: URL? {
        guard let path = launchArgumentValue(flag: "-AVIRAPhotoFixturePath")
            ?? ProcessInfo.processInfo.environment["AVIRA_PHOTO_FIXTURE_PATH"],
              !path.isEmpty,
              FileManager.default.fileExists(atPath: path) else {
            return nil
        }
        return URL(fileURLWithPath: path)
    }

    static func launchArgumentValue(flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }
}

// MARK: - Editor view

struct AVIRAPhotoEditorView: View {
    @StateObject private var model = AVIRAPhotoEditorModel()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingFileImporter = false

    var body: some View {
        NavigationStack {
            ZStack {
                AVIRADesignSystem.background.ignoresSafeArea()
                if model.hasSource {
                    editorContent
                } else {
                    emptyState
                }
                if model.isLoadingSource {
                    loadingOverlay
                }
            }
            .navigationTitle("Photo Editor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") {
                        model.persistDocumentOnly()
                        dismiss()
                    }
                    .accessibilityIdentifier("photo-editor-close")
                }
                if model.hasSource {
                    ToolbarItemGroup(placement: .navigationBarTrailing) {
                        Button {
                            model.undo()
                        } label: {
                            Image(systemName: AVIRASymbol.editorUndo.symbolName)
                        }
                        .disabled(!model.canUndo)
                        .accessibilityLabel(AVIRASymbol.editorUndo.accessibilityLabel ?? "Undo")
                        .accessibilityIdentifier("photo-editor-undo")

                        Button {
                            model.redo()
                        } label: {
                            Image(systemName: AVIRASymbol.editorRedo.symbolName)
                        }
                        .disabled(!model.canRedo)
                        .accessibilityLabel(AVIRASymbol.editorRedo.accessibilityLabel ?? "Redo")
                        .accessibilityIdentifier("photo-editor-redo")

                        Button("Reset") {
                            model.resetAll()
                        }
                        .disabled(!model.hasAdjustments)
                        .accessibilityIdentifier("photo-editor-reset")
                    }
                }
            }
        }
        .onChange(of: selectedPhotoItem) { newItem in
            model.importPhotoItem(newItem)
            selectedPhotoItem = nil
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .inactive || newPhase == .background {
                model.persistDocumentOnly()
            }
        }
        .onDisappear {
            model.persistDocumentOnly()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            model.handleMemoryWarning()
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            handleFileImport(result)
        }
        .alert("Photo Library Access Required", isPresented: $model.showPhotoSettingsAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .accessibilityIdentifier("photo-editor-open-settings")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("AVIRA needs permission to save photos to your photo library. Open Settings to grant access.")
        }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            model.importImage(from: url, requiresSecurityScope: true)
        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError {
                model.errorMessage = error.localizedDescription
            }
        }
    }

    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .tint(AVIRADesignSystem.accent)
                    .scaleEffect(1.3)
                Text("Importing photo…")
                    .font(AVIRADesignSystem.bodyFont)
                    .foregroundStyle(AVIRADesignSystem.primaryText)
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(AVIRADesignSystem.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(AVIRADesignSystem.border, lineWidth: 1)
                    )
            )
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 24) {
            Spacer()
            AVIRAPrismMark(size: 72)
            Text("Edit a photo")
                .font(AVIRADesignSystem.sectionFont)
                .foregroundStyle(AVIRADesignSystem.primaryText)
            Text("Import a photo from your library or Files to adjust tone, crop, rotate, and export at full resolution.")
                .font(AVIRADesignSystem.bodyFont)
                .foregroundStyle(AVIRADesignSystem.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            VStack(spacing: 12) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    AVIRAPrimaryButtonLabel(title: "Choose Photo")
                }
                .accessibilityIdentifier("photo-editor-choose-photo")

                AVIRAGhostButton(title: "Import from Files") {
                    showingFileImporter = true
                }
                .accessibilityIdentifier("photo-editor-import-files")

                if let fixtureURL = AVIRAPhotoEditorModel.launchFixtureURL {
                    AVIRAGhostButton(title: "Import Sample Asset") {
                        model.importImage(from: fixtureURL, requiresSecurityScope: false)
                    }
                    .accessibilityIdentifier("photo-editor-import-fixture")
                }
            }
            .padding(.horizontal, 24)
            if let error = model.errorMessage {
                AVIRAStatusBanner(kind: .error(error))
                    .padding(.horizontal, 24)
            }
            Spacer()
        }
    }

    // MARK: - Editor content

    private var editorContent: some View {
        ScrollView {
            VStack(spacing: 20) {
                imagePreview
                if let error = model.errorMessage {
                    AVIRAStatusBanner(kind: .error(error))
                        .accessibilityIdentifier("photo-editor-error-banner")
                }
                if let notice = model.noticeMessage {
                    AVIRAStatusBanner(kind: .success(notice))
                        .accessibilityIdentifier("photo-editor-notice-banner")
                }
                filterLibrarySection
                presetsSection
                adjustmentsSection
                effectsSection
                cropSection
                saveSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
    }

    private var imagePreview: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(AVIRADesignSystem.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(AVIRADesignSystem.border, lineWidth: 1)
                    )
                if let image = model.renderedImage ?? model.sourceImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityIdentifier("photo-editor-preview-image")
                }
                if model.isRendering {
                    ProgressView()
                        .tint(AVIRADesignSystem.accent)
                        .scaleEffect(1.3)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 200)
            .overlay(alignment: .topTrailing) {
                Button {
                    model.clearSource()
                    selectedPhotoItem = nil
                } label: {
                    AVIRASymbolView(symbol: .editorClearSource, size: 22, weight: .regular, tint: AVIRADesignSystem.secondaryText)
                }
                .padding(12)
                .accessibilityLabel("Clear photo")
                .accessibilityIdentifier("photo-editor-clear-source")
            }

            if let summary = model.outputSummaryLabel {
                HStack {
                    Label(summary, systemImage: AVIRASymbol.editorOutputDimensions.symbolName)
                        .font(AVIRADesignSystem.captionFont)
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                        .monospacedDigit()
                        .accessibilityIdentifier("photo-editor-dimensions-label")
                    Spacer()
                    if model.hasAdjustments {
                        Text("Edited")
                            .font(AVIRADesignSystem.captionFont.weight(.semibold))
                            .foregroundStyle(AVIRADesignSystem.accent)
                            .accessibilityIdentifier("photo-editor-edited-badge")
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    // MARK: - Presets

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            AVIRASectionHeader(title: "Presets")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], spacing: 10) {
                ForEach(AVIRAPhotoPreset.allCases, id: \.self) { preset in
                    AVIRAPresetChip(
                        title: preset.label,
                        subtitle: preset.description,
                        isSelected: model.document.activePreset == preset
                    ) {
                        model.applyPreset(preset)
                    }
                    .accessibilityIdentifier("photo-preset-\(preset.rawValue)")
                }
            }
        }
    }

    // MARK: - Filter library (Phase 12)

    @State private var selectedFilterCategory: AVIRAFilterCategory = .cinematic

    private static let adjustmentLabels: [AVIRAPhotoAdjustmentKey: (label: String, detail: String)] = [
        .exposure: ("Exposure", "Overall light"),
        .brightness: ("Brightness", "Midtone lift"),
        .contrast: ("Contrast", "Depth & separation"),
        .highlights: ("Highlights", "Bright-area recovery"),
        .shadows: ("Shadows", "Dark-area lift"),
        .saturation: ("Saturation", "Colour intensity"),
        .vibrance: ("Vibrance", "Muted-colour boost"),
        .warmth: ("Warmth", "Temperature shift"),
        .tint: ("Tint", "Green–magenta shift"),
        .sharpness: ("Sharpness", "Edge definition"),
        .clarity: ("Clarity", "Local contrast"),
    ]

    private var filterLibrarySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            AVIRASectionHeader(title: "Looks")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AVIRAFilterCategory.allCases, id: \.self) { category in
                        Button {
                            selectedFilterCategory = category
                        } label: {
                            Text(category.label)
                                .font(AVIRADesignSystem.captionFont.weight(selectedFilterCategory == category ? .bold : .medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule().fill(
                                        selectedFilterCategory == category
                                            ? AVIRADesignSystem.accent
                                            : AVIRADesignSystem.raised
                                    )
                                )
                                .foregroundStyle(
                                    selectedFilterCategory == category
                                        ? Color.black.opacity(0.85)
                                        : AVIRADesignSystem.primaryText
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(category.label) filter category")
                        .accessibilityAddTraits(selectedFilterCategory == category ? [.isSelected] : [])
                    }
                }
                .padding(.horizontal, 2)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], spacing: 10) {
                ForEach(AVIRAFilterLibrary.presets(in: selectedFilterCategory)) { preset in
                    Button {
                        model.applyFilterPreset(preset, intensity: 100)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(preset.name)
                                .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                .foregroundStyle(
                                    model.document.activeFilterPresetID == preset.id
                                        ? .black.opacity(0.85)
                                        : AVIRADesignSystem.primaryText
                                )
                            Text(preset.category.label)
                                .font(AVIRADesignSystem.captionFont)
                                .foregroundStyle(
                                    model.document.activeFilterPresetID == preset.id
                                        ? .black.opacity(0.65)
                                        : AVIRADesignSystem.secondaryText
                                )
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(
                                    model.document.activeFilterPresetID == preset.id
                                        ? AVIRADesignSystem.accent
                                        : AVIRADesignSystem.raised
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Apply \(preset.name) look")
                    .accessibilityAddTraits(model.document.activeFilterPresetID == preset.id ? [.isSelected] : [])
                    .accessibilityIdentifier("photo-look-\(preset.id)")
                }
            }
            if let presetID = model.document.activeFilterPresetID,
               let preset = AVIRAFilterLibrary.preset(id: presetID) {
                HStack {
                    Text("\(preset.name) intensity")
                        .font(AVIRADesignSystem.captionFont)
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                    Slider(
                        value: Binding(
                            get: { Double(model.document.filterIntensity) },
                            set: { newValue in
                                let committed = Int(newValue.rounded())
                                guard committed != model.document.filterIntensity else { return }
                                model.setFilterIntensity(committed)
                            }
                        ),
                        in: 0...100
                    )
                    .tint(AVIRADesignSystem.accent)
                    .accessibilityLabel("\(preset.name) intensity")
                    Text("\(model.document.filterIntensity)%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(AVIRADesignSystem.accent)
                        .frame(width: 36)
                        .monospacedDigit()
                }
                .accessibilityIdentifier("photo-look-intensity")
            }
        }
    }

    // MARK: - Adjustments (grouped: Light / Colour / Detail)

    private var adjustmentsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(AVIRAPhotoAdjustmentGroup.allCases, id: \.self) { group in
                VStack(alignment: .leading, spacing: 14) {
                    AVIRASectionHeader(title: group.rawValue == "color" ? "Colour" : group.rawValue.capitalized)
                    ForEach(group.keys, id: \.self) { key in
                        if let labels = Self.adjustmentLabels[key] {
                            adjustmentSlider(key, label: labels.label, detail: labels.detail)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Creative effects stack (Phase 12)

    private var effectsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            AVIRASectionHeader(title: "Effects")
            if model.document.effects.isEmpty {
                Text("Add film grain, vignette, bloom, glow, blur, halation or chromatic aberration. Effects stack in order and stay editable.")
                    .font(AVIRADesignSystem.captionFont)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
            }
            ForEach(model.document.effects) { effect in
                PhotoEffectRow(
                    effect: effect,
                    onIntensity: { intensity in
                        model.setEffectIntensity(id: effect.id, to: intensity)
                    },
                    onToggle: { enabled in
                        model.setEffectEnabled(id: effect.id, isEnabled: enabled)
                    },
                    onMove: { steps in
                        model.moveEffect(id: effect.id, deltaSteps: steps)
                    },
                    onRemove: {
                        model.removeEffect(id: effect.id)
                    }
                )
            }
            Menu {
                ForEach(AVIRAPhotoEffectKind.allCases, id: \.self) { kind in
                    Button(kind.label) {
                        model.addEffect(kind)
                    }
                }
            } label: {
                Label("Add Effect", systemImage: AVIRASymbol.actionCreate.symbolName)
                    .font(AVIRADesignSystem.captionFont.weight(.medium))
                    .foregroundStyle(AVIRADesignSystem.accent)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(AVIRADesignSystem.raised)
                    )
            }
            .accessibilityIdentifier("photo-add-effect")
        }
    }

    private func adjustmentSlider(_ key: AVIRAPhotoAdjustmentKey, label: String, detail: String) -> some View {
        let value = model.document.adjustments[key]
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                    Text(detail)
                        .font(AVIRADesignSystem.captionFont)
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                }
                Spacer()
                Text("\(value)")
                    .font(AVIRADesignSystem.captionFont)
                    .foregroundStyle(AVIRADesignSystem.accent)
                    .monospacedDigit()
                    .accessibilityIdentifier("photo-adjustment-value-\(key.rawValue)")
            }
            Slider(
                value: Binding(
                    get: { Double(value) },
                    set: { model.setAdjustment(key, to: Int($0.rounded())) }
                ),
                in: -100...100,
                onEditingChanged: { editing in
                    if editing {
                        model.beginSliderEdit()
                    } else {
                        model.endSliderEdit()
                    }
                }
            )
            .tint(AVIRADesignSystem.accent)
            .accessibilityIdentifier("photo-adjustment-slider-\(key.rawValue)")
        }
        .padding(.vertical, 4)
    }

    // MARK: - Crop & Rotate

    private var cropSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            AVIRASectionHeader(title: "Crop & Rotate")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 8) {
                ForEach(AVIRAPhotoCropPreset.allCases, id: \.self) { preset in
                    Button {
                        model.setCropPreset(preset)
                    } label: {
                        VStack(spacing: 2) {
                            Text(preset.label)
                                .font(AVIRADesignSystem.captionFont.weight(.semibold))
                                .foregroundStyle(
                                    model.document.crop.preset == preset
                                        ? .black.opacity(0.85)
                                        : AVIRADesignSystem.primaryText
                                )
                            Text(preset.ratioLabel)
                                .font(AVIRADesignSystem.captionFont)
                                .foregroundStyle(
                                    model.document.crop.preset == preset
                                        ? .black.opacity(0.65)
                                        : AVIRADesignSystem.secondaryText
                                )
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(model.document.crop.preset == preset
                                    ? AVIRADesignSystem.accent
                                    : AVIRADesignSystem.raised)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("photo-crop-\(preset.rawValue)")
                }
            }
            HStack(spacing: 12) {
                AVIRAGhostButton(title: "Rotate Left", symbol: .photoRotateLeft) {
                    model.rotate(direction: .counterClockwise)
                }
                .accessibilityIdentifier("photo-rotate-left")

                AVIRAGhostButton(title: "Rotate Right", symbol: .photoRotateRight) {
                    model.rotate(direction: .clockwise)
                }
                .accessibilityIdentifier("photo-rotate-right")
            }
            if model.document.crop.preset != .free && model.document.crop.preset != .original {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Zoom")
                            .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                            .foregroundStyle(AVIRADesignSystem.primaryText)
                        Spacer()
                        Text(String(format: "%.2fx", model.document.crop.zoom))
                            .font(AVIRADesignSystem.captionFont)
                            .foregroundStyle(AVIRADesignSystem.accent)
                            .monospacedDigit()
                    }
                    Slider(
                        value: Binding(
                            get: { model.document.crop.zoom },
                            set: { model.setZoom($0) }
                        ),
                        in: 1...2.5,
                        onEditingChanged: { editing in
                            if editing {
                                model.beginSliderEdit()
                            } else {
                                model.endSliderEdit()
                            }
                        }
                    )
                    .tint(AVIRADesignSystem.accent)
                    .accessibilityIdentifier("photo-crop-zoom")
                }
            }
        }
    }

    // MARK: - Save & Export

    private var saveSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            AVIRASectionHeader(title: "Export")
            Picker("Format", selection: $model.exportFormat) {
                ForEach(AVIRAPhotoExportFormatChoice.allCases) { choice in
                    Text(choice.label).tag(choice)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("photo-export-format")

            AVIRAPrimaryButton(title: "Export Image", isLoading: model.isExporting) {
                model.exportToFile()
            }
            .disabled(!model.canExport)
            .accessibilityIdentifier("photo-editor-export-file")

            if model.isExporting {
                AVIRAGhostButton(title: "Cancel Export") {
                    model.cancelExport()
                }
                .accessibilityIdentifier("photo-editor-cancel-export")
            }

            if let exported = model.lastExport {
                ShareLink(item: exported.fileURL) {
                    AVIRAGhostButtonLabel(title: "Share Exported \(exported.formatLabel)")
                }
                .accessibilityIdentifier("photo-editor-share-export")
            }

            AVIRAGhostButton(title: model.isSavingToPhotos ? "Saving to Photos…" : "Save to Photos") {
                Task { await model.saveToPhotoLibrary() }
            }
            .disabled(!model.canExport)
            .accessibilityIdentifier("photo-editor-save-photos")

            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                AVIRAGhostButtonLabel(title: "Choose Different Photo")
            }
            .accessibilityIdentifier("photo-editor-choose-different")
        }
    }
}

// MARK: - Effect stack row (Phase 12)

/// One entry of the photo editor's ordered effect stack: enable toggle,
/// committed-on-drag-end intensity slider, reorder controls, and removal.
/// A slider drag is one undo entry, matching the adjustment sliders.
private struct PhotoEffectRow: View {
    let effect: AVIRAPhotoEffect
    let onIntensity: (Int) -> Void
    let onToggle: (Bool) -> Void
    let onMove: (Int) -> Void
    let onRemove: () -> Void

    @State private var dragIntensity: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(effect.kind.label)
                    .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                    .foregroundStyle(effect.isEnabled ? AVIRADesignSystem.primaryText : AVIRADesignSystem.secondaryText)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { effect.isEnabled },
                    set: { onToggle($0) }
                ))
                .labelsHidden()
                .tint(AVIRADesignSystem.accent)
                .accessibilityLabel("\(effect.kind.label) enabled")
            }
            HStack {
                Slider(
                    value: Binding(
                        get: { Double(dragIntensity ?? effect.intensity) },
                        set: { dragIntensity = Int($0.rounded()) }
                    ),
                    in: 0...100
                ) { editing in
                    if !editing, let committed = dragIntensity {
                        dragIntensity = nil
                        onIntensity(committed)
                    }
                }
                .tint(AVIRADesignSystem.accent)
                .disabled(!effect.isEnabled)
                .accessibilityLabel("\(effect.kind.label) intensity")
                Text("\(dragIntensity ?? effect.intensity)%")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AVIRADesignSystem.accent)
                    .frame(width: 36)
                    .monospacedDigit()
            }
            HStack(spacing: 14) {
                Button {
                    onMove(-1)
                } label: {
                    Image(systemName: AVIRASymbol.actionRevealDetail.symbolName)
                        .rotationEffect(.degrees(-90))
                }
                .accessibilityLabel("Move \(effect.kind.label) earlier in the stack")
                Button {
                    onMove(1)
                } label: {
                    Image(systemName: AVIRASymbol.actionRevealDetail.symbolName)
                        .rotationEffect(.degrees(90))
                }
                .accessibilityLabel("Move \(effect.kind.label) later in the stack")
                Spacer()
                Button("Remove", role: .destructive) {
                    onRemove()
                }
                .font(AVIRADesignSystem.captionFont)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AVIRADesignSystem.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(AVIRADesignSystem.border, lineWidth: 1)
                )
        )
    }
}
