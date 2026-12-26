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
    case heic

    var id: String { rawValue }
    var label: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .heic: return "HEIC"
        }
    }

    static var supportedCases: [AVIRAPhotoExportFormatChoice] {
        allCases.filter { $0 != .heic || AVIRAExportFormatPreference.isHEICSupported }
    }

    init(preference: AVIRAExportFormatPreference) {
        switch preference {
        case .jpeg: self = .jpeg
        case .png: self = .png
        case .heic: self = AVIRAExportFormatPreference.isHEICSupported ? .heic : .jpeg
        }
    }

    var preference: AVIRAExportFormatPreference {
        switch self {
        case .jpeg: return .jpeg
        case .png: return .png
        case .heic: return .heic
        }
    }

    func engineFormat(quality: Double) -> AVIRAPhotoExportFormat {
        preference.engineFormat(quality: quality)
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
    @Published private(set) var history = AVIRAPhotoEditHistory(maxDepth: 50)
    var onRenderQueueEvent: ((AVIRAStudioExportEvent) -> Void)?

    /// Downscaled source image used for responsive live preview rendering.
    /// Full-resolution `sourceImage` is always used on Save / Export.
    private var previewSourceImage: UIImage?
    private var sourcePixelSize: (width: Int, height: Int)?
    private var sourceImageData: Data?

    private var importTask: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?

    /// Coalesces continuous slider drags into a single undo entry.
    private var isDraggingSlider = false
    private let sessionStore: AVIRAPhotoSessionStore

    init(sessionStore: AVIRAPhotoSessionStore = .defaultStore()) {
        self.sessionStore = sessionStore
        self.exportFormat = AVIRAPhotoExportFormatChoice(preference: AVIRAAppPreferences.shared.exportFormat)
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
    var hasAdjustments: Bool { !document.adjustments.isIdentity || document.crop != .default }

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
        history.record(document.editSnapshot)
    }

    func endSliderEdit() {
        isDraggingSlider = false
        persistDocumentOnly()
    }

    func setAdjustment(_ key: AVIRAPhotoAdjustmentKey, to value: Int) {
        guard document.adjustments[key] != value else { return }
        if !isDraggingSlider {
            history.record(document.editSnapshot)
        }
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
        if !isDraggingSlider {
            history.record(document.editSnapshot)
        }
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

    func exportToFile(brushMask: AVIRABrushMaskState? = nil) {
        guard let source = sourceImage, !isExporting else { return }
        exportTask?.cancel()
        isExporting = true
        errorMessage = nil
        noticeMessage = nil

        let doc = document
        let prefs = AVIRAAppPreferences.shared
        let format = exportFormat.engineFormat(quality: prefs.exportQuality)
        let autoSave = prefs.autoSaveToPhotos
        let destinationURL = Self.makeExportDestinationURL(fileExtension: format.fileExtension)
        let queueOutput: AVIRARenderOutputType = exportFormat == .png ? .photoPNG : .photoJPEG
        onRenderQueueEvent?(.started(title: String(localized: "Photo Export"), outputType: queueOutput))

        exportTask = Task { [weak self] in
            do {
                let verification = try await Task.detached(priority: .userInitiated) {
                    try AVIRAPhotoRenderEngine.exportImage(
                        document: doc,
                        source: source,
                        format: format,
                        brushMask: brushMask,
                        to: destinationURL
                    )
                }.value
                guard !Task.isCancelled, let self else { return }
                self.lastExport = verification
                if autoSave {
                    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                    if status == .authorized || status == .limited,
                       let data = try? Data(contentsOf: verification.fileURL) {
                        try? await Self.writeToPhotoLibrary(data)
                    }
                }
                self.isExporting = false
                AVIRADesignSystem.haptic(.medium)
                let dimsText = AVIRAFormatters.dimensions(width: verification.pixelWidth, height: verification.pixelHeight)
                let sizeText = AVIRAFormatters.fileSize(bytes: verification.byteCount)
                self.noticeMessage = String(localized: "Exported \(dimsText) \(verification.formatLabel) (\(sizeText)).")
                self.onRenderQueueEvent?(.completed(verification.fileURL))
            } catch is CancellationError {
                await MainActor.run {
                    self?.isExporting = false
                    self?.noticeMessage = String(localized: "Export cancelled.")
                    self?.onRenderQueueEvent?(.cancelled)
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.isExporting = false
                self.errorMessage = String(localized: "Export failed: \(error.localizedDescription)")
                self.onRenderQueueEvent?(.failed(error.localizedDescription))
            }
        }
    }

    func cancelExport() {
        exportTask?.cancel()
        isExporting = false
        onRenderQueueEvent?(.cancelled)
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

    func saveToPhotoLibrary(brushMask: AVIRABrushMaskState? = nil) async {
        guard let source = sourceImage, !isSavingToPhotos else { return }
        isSavingToPhotos = true
        errorMessage = nil
        noticeMessage = nil

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            isSavingToPhotos = false
            errorMessage = String(localized: "Photo Library access is denied. Enable Photos access in Settings or use Export Image.")
            return
        }

        let doc = document
        let quality = AVIRAAppPreferences.shared.exportQuality
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try AVIRAPhotoRenderEngine.renderJPEG(document: doc, source: source, quality: quality, brushMask: brushMask)
            }.value
            try await Self.writeToPhotoLibrary(data)
            AVIRADesignSystem.haptic(.medium)
            noticeMessage = String(localized: "Saved full-resolution photo to your library.")
        } catch {
            errorMessage = String(localized: "Save failed: \(error.localizedDescription)")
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
        let data = sourceImageData ?? sourceImage?.jpegData(compressionQuality: 0.95)
        Task.detached(priority: .utility) {
            try? store.saveDocument(doc)
            try? store.saveProjectCopy(doc, sourceImageData: data)
        }
    }

    /// Writes the current photo project (document + source) under its own id so
    /// Recent Projects and reopen-on-launch can restore this exact project later.
    func snapshotProjectCopy() {
        guard hasSource else { return }
        let data = sourceImageData ?? sourceImage?.jpegData(compressionQuality: 0.95)
        try? sessionStore.saveProjectCopy(document, sourceImageData: data)
    }

    @discardableResult
    func duplicateCurrentSession(newTitle: String) -> AVIRAPhotoDocument {
        // Keep the original project retrievable from Recent Projects.
        snapshotProjectCopy()
        var copy = document
        copy.id = UUID().uuidString.lowercased()
        document = copy
        let store = sessionStore
        let data = sourceImageData ?? sourceImage?.jpegData(compressionQuality: 0.95)
        Task.detached(priority: .utility) {
            try? store.saveProjectCopy(copy, sourceImageData: data)
            try? store.saveDocument(copy)
            if let data {
                try? store.saveSourceImageData(data)
            }
        }
        return copy
    }

    @discardableResult
    func loadProjectCopy(id: String) -> Bool {
        guard let restored = sessionStore.loadProjectCopy(id: id) else { return false }
        document = restored.document
        if let data = restored.sourceImageData,
           let full = UIImage(data: data),
           let dims = AVIRAPhotoRenderEngine.pixelDimensions(of: full) {
            sourceImageData = data
            sourceImage = full
            sourcePixelSize = dims
            previewSourceImage = AVIRAPhotoRenderEngine.makePreviewImage(from: full, maxDimension: 1280)
            history = AVIRAPhotoEditHistory(maxDepth: 50)
            scheduleRender(immediate: true)
        }
        return true
    }

    private func persistSession(sourceData: Data) {
        sourceImageData = sourceData
        let doc = document
        let store = sessionStore
        Task.detached(priority: .utility) {
            try? store.saveSourceImageData(sourceData)
            try? store.saveDocument(doc)
            try? store.saveProjectCopy(doc, sourceImageData: sourceData)
        }
    }

    private func restoreSessionIfAvailable() {
        guard let restored = sessionStore.loadSession(),
              let full = UIImage(data: restored.sourceImageData),
              let dims = AVIRAPhotoRenderEngine.pixelDimensions(of: full) else {
            return
        }
        sourceImageData = restored.sourceImageData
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
    @ObservedObject var model: AVIRAPhotoEditorModel
    var edgeNav: AVIRAEdgeNavigationController?
    var onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingFileImporter = false

    init(
        model: AVIRAPhotoEditorModel,
        edgeNav: AVIRAEdgeNavigationController? = nil,
        onClose: (() -> Void)? = nil
    ) {
        self.model = model
        self.edgeNav = edgeNav
        self.onClose = onClose
    }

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
                        if let onClose { onClose() } else { dismiss() }
                    }
                    .accessibilityIdentifier("photo-editor-close")
                }
                if model.hasSource {
                    ToolbarItemGroup(placement: .navigationBarTrailing) {
                        Button {
                            model.undo()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .disabled(!model.canUndo)
                        .accessibilityLabel(String(localized: "Undo"))
                        .accessibilityIdentifier("photo-editor-undo")

                        Button {
                            model.redo()
                        } label: {
                            Image(systemName: "arrow.uturn.forward")
                        }
                        .disabled(!model.canRedo)
                        .accessibilityLabel(String(localized: "Redo"))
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
                    AVIRAPrimaryButtonLabel(title: String(localized: "Choose Photo"))
                }
                .accessibilityIdentifier("photo-editor-choose-photo")

                AVIRAGhostButton(title: String(localized: "Import from Files")) {
                    showingFileImporter = true
                }
                .accessibilityIdentifier("photo-editor-import-files")

                if let fixtureURL = AVIRAPhotoEditorModel.launchFixtureURL {
                    AVIRAGhostButton(title: String(localized: "Import Sample Asset")) {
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
                presetsSection
                adjustmentsSection
                cropSection
                saveSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, edgeNav != nil ? 176 : 32)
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
                // Brush canvas sits over the image only, beneath the clear-photo control,
                // so an active Brush tool never swallows taps on "Clear photo".
                if let edgeNav {
                    AVIRABrushOverlayView(
                        mask: Binding(
                            get: { edgeNav.brushMask },
                            set: { edgeNav.brushMask = $0 }
                        ),
                        settings: edgeNav.brushSettings,
                        zoomScale: model.document.crop.zoom,
                        panOffset: .zero,
                        isInteractive: edgeNav.nav.activeToolGroup == .photoBrush
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 200)
            .overlay(alignment: .topTrailing) {
                Button {
                    model.clearSource()
                    selectedPhotoItem = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                        .font(.title3)
                }
                .padding(12)
                .accessibilityLabel(String(localized: "Clear photo"))
                .accessibilityIdentifier("photo-editor-clear-source")
            }

            if let summary = model.outputSummaryLabel {
                HStack {
                    Label(summary, systemImage: "aspectratio")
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
            AVIRASectionHeader(title: String(localized: "Presets"))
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

    // MARK: - Adjustments

    private var adjustmentsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            AVIRASectionHeader(title: String(localized: "Adjust"))
            adjustmentSlider(.exposure, label: "Exposure", detail: "Overall light")
            adjustmentSlider(.brightness, label: "Brightness", detail: "Midtone lift")
            adjustmentSlider(.contrast, label: "Contrast", detail: "Depth & separation")
            adjustmentSlider(.saturation, label: "Saturation", detail: "Colour intensity")
            adjustmentSlider(.warmth, label: "Warmth", detail: "Temperature shift")
        }
    }

    private func adjustmentSlider(_ key: AVIRAPhotoAdjustmentKey, label: String, detail: String) -> some View {
        let value = model.document.adjustments[key]
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label.aviraLocalized)
                        .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                    Text(detail.aviraLocalized)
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
            AVIRASectionHeader(title: String(localized: "Crop & Rotate"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 8) {
                ForEach(AVIRAPhotoCropPreset.allCases, id: \.self) { preset in
                    Button {
                        model.setCropPreset(preset)
                    } label: {
                        VStack(spacing: 2) {
                            Text(preset.label.aviraLocalized)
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
                AVIRAGhostButton(title: String(localized: "Rotate Left")) {
                    model.rotate(direction: .counterClockwise)
                }
                .accessibilityIdentifier("photo-rotate-left")

                AVIRAGhostButton(title: String(localized: "Rotate Right")) {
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
            AVIRASectionHeader(title: String(localized: "Export"))
            Picker(String(localized: "Format"), selection: $model.exportFormat) {
                ForEach(AVIRAPhotoExportFormatChoice.supportedCases) { choice in
                    Text(choice.label).tag(choice)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("photo-export-format")

            AVIRAPrimaryButton(title: String(localized: "Export Image"), isLoading: model.isExporting) {
                model.exportToFile(brushMask: edgeNav?.brushMask)
            }
            .disabled(!model.canExport)
            .accessibilityIdentifier("photo-editor-export-file")

            if model.isExporting {
                AVIRAGhostButton(title: String(localized: "Cancel Export")) {
                    model.cancelExport()
                }
                .accessibilityIdentifier("photo-editor-cancel-export")
            }

            if let exported = model.lastExport {
                ShareLink(item: exported.fileURL) {
                    AVIRAGhostButtonLabel(title: String(localized: "Share Exported \(exported.formatLabel)"))
                }
                .accessibilityIdentifier("photo-editor-share-export")
            }

            AVIRAGhostButton(title: model.isSavingToPhotos ? String(localized: "Saving to Photos…") : String(localized: "Save to Photos")) {
                Task { await model.saveToPhotoLibrary(brushMask: edgeNav?.brushMask) }
            }
            .disabled(!model.canExport)
            .accessibilityIdentifier("photo-editor-save-photos")

            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                AVIRAGhostButtonLabel(title: String(localized: "Choose Different Photo"))
            }
            .accessibilityIdentifier("photo-editor-choose-different")
        }
    }
}
