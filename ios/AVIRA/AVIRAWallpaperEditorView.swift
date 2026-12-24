import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import AVIRAStudioCore

// Native SwiftUI wallpaper studio (issue #64, migration slice 6).
//
// Replaces the React Native `/editor/wallpaper` screen with a native
// implementation:
// - Image import via PhotosPicker (PhotoKit)
// - Device selection (iPhone / Tablet) with panel aspect preview
// - Safe-zone and parallax toggles
// - Export renders a center-crop to the device panel aspect at the exact
//   panel pixel size (never upscaled) and saves to the photo library
//
// The document model (AVIRAWallpaperDocument) mirrors the RN
// `features/wallpaper/model.ts` contract so saved documents remain
// restorable. The render plan reuses the crop-geometry math from
// AVIRAPhotoDocument — no duplicate pipeline.

// MARK: - Editor model

@MainActor
final class AVIRAWallpaperEditorModel: ObservableObject {
    @Published var document = AVIRAWallpaperDocument()
    @Published var sourceImage: UIImage?
    @Published var previewImage: UIImage?
    @Published var isRendering = false
    @Published var isExporting = false
    @Published var errorMessage: String?
    @Published var noticeMessage: String?
    var onRenderQueueEvent: ((AVIRAStudioExportEvent) -> Void)?

    private var renderTask: Task<Void, Never>?

    var hasSource: Bool { sourceImage != nil }
    var canExport: Bool { hasSource && !isRendering && !isExporting }

    var exportSize: AVIRAWallpaperExportSize {
        aviraWallpaperExportSize(for: document)
    }

    // MARK: - Source selection

    func selectImage(_ image: UIImage) {
        sourceImage = image
        document.selectSource("photopicker://\(document.id)")
        errorMessage = nil
        noticeMessage = nil
        schedulePreview()
    }

    func clearSource() {
        sourceImage = nil
        previewImage = nil
        document = AVIRAWallpaperDocument()
        renderTask?.cancel()
    }

    // MARK: - Settings

    func setDevice(_ device: AVIRAWallpaperDevice) {
        document.setDevice(device)
        AVIRADesignSystem.haptic(.light)
        schedulePreview()
    }

    func toggleSafeZones() {
        document.toggleSafeZones()
        AVIRADesignSystem.haptic(.light)
    }

    func toggleParallax() {
        document.toggleParallax()
        AVIRADesignSystem.haptic(.light)
        schedulePreview()
    }

    // MARK: - Preview

    /// Debounced preview render: center-crops the source to the device
    /// aspect ratio on a detached task so the main actor never blocks.
    func schedulePreview() {
        renderTask?.cancel()
        guard let source = sourceImage else { return }
        isRendering = true
        let doc = document
        renderTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000) // 0.12s debounce
            guard !Task.isCancelled else { return }
            do {
                let preview = try await Task.detached(priority: .userInitiated) {
                    try Self.renderPreview(document: doc, source: source)
                }.value
                guard !Task.isCancelled, let self else { return }
                self.previewImage = preview
                self.isRendering = false
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.isRendering = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private nonisolated static func renderPreview(document: AVIRAWallpaperDocument, source: UIImage) throws -> UIImage {
        guard let plan = aviraPlanWallpaperRender(
            document: document,
            sourceWidth: Int(source.size.width * source.scale),
            sourceHeight: Int(source.size.height * source.scale)
        ), let cgImage = source.cgImage else {
            throw AVIRAPhotoRenderError.missingSource
        }
        let cropRect = CGRect(x: plan.cropX, y: plan.cropY, width: plan.cropWidth, height: plan.cropHeight)
        guard let cropped = cgImage.cropping(to: cropRect) else {
            throw AVIRAPhotoRenderError.renderFailed("Could not crop source image")
        }
        return UIImage(cgImage: cropped, scale: source.scale, orientation: source.imageOrientation)
    }

    // MARK: - Export

    func exportWallpaper() async {
        guard let source = sourceImage, !isExporting else { return }
        isExporting = true
        errorMessage = nil
        noticeMessage = nil
        let doc = document
        onRenderQueueEvent?(.started(title: "Wallpaper (\(doc.device.label))", outputType: .wallpaperPNG))
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try Self.renderExport(document: doc, source: source)
            }.value
            try await Self.writeToPhotoLibrary(result.data)
            AVIRADesignSystem.haptic(.medium)
            onRenderQueueEvent?(.completed(nil))
            if result.plan.belowPanelResolution {
                noticeMessage = "Rendered at \(result.plan.outputWidth)×\(result.plan.outputHeight) — your source is below the \(result.plan.targetWidth)×\(result.plan.targetHeight) panel size, and AVIRA does not upscale. Saved to your photo library."
            } else {
                noticeMessage = "Rendered at \(result.plan.outputWidth)×\(result.plan.outputHeight), the \(doc.device.label) panel size. Saved to your photo library — set it as wallpaper from Photos."
            }
        } catch {
            errorMessage = "Export failed: \(error.localizedDescription)"
            onRenderQueueEvent?(.failed(error.localizedDescription))
        }
        isExporting = false
    }

    private nonisolated static func renderExport(document: AVIRAWallpaperDocument, source: UIImage) throws -> (data: Data, plan: AVIRAWallpaperRenderPlan) {
        guard let plan = aviraPlanWallpaperRender(
            document: document,
            sourceWidth: Int(source.size.width * source.scale),
            sourceHeight: Int(source.size.height * source.scale)
        ), let cgImage = source.cgImage else {
            throw AVIRAPhotoRenderError.missingSource
        }
        let cropRect = CGRect(x: plan.cropX, y: plan.cropY, width: plan.cropWidth, height: plan.cropHeight)
        guard var cropped = cgImage.cropping(to: cropRect) else {
            throw AVIRAPhotoRenderError.renderFailed("Could not crop source image")
        }
        // Scale down to the exact output size if needed (never upscale).
        if cropped.width != plan.outputWidth || cropped.height != plan.outputHeight {
            guard let scaled = cropped.scaled(to: CGSize(width: plan.outputWidth, height: plan.outputHeight)) else {
                throw AVIRAPhotoRenderError.renderFailed("Could not scale cropped image")
            }
            cropped = scaled
        }
        guard let data = UIImage(cgImage: cropped).jpegData(compressionQuality: 0.92) else {
            throw AVIRAPhotoRenderError.renderFailed("Could not encode JPEG data")
        }
        return (data, plan)
    }

    private nonisolated static func writeToPhotoLibrary(_ data: Data) async throws {
        guard let image = UIImage(data: data) else {
            throw AVIRAPhotoRenderError.saveFailed("Could not decode rendered image")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }
}

// MARK: - Editor view

struct AVIRAWallpaperEditorView: View {
    @ObservedObject var model: AVIRAWallpaperEditorModel
    var edgeNav: AVIRAEdgeNavigationController?
    var onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingFileImporter = false

    init(
        model: AVIRAWallpaperEditorModel = AVIRAWallpaperEditorModel(),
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
            }
            .navigationTitle("Wallpaper Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") {
                        if let onClose { onClose() } else { dismiss() }
                    }
                    .accessibilityIdentifier("wallpaper-editor-close")
                }
            }
        }
        .onChange(of: selectedPhotoItem) { newItem in
            loadPhotoItem(newItem)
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
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                model.selectImage(image)
            } else {
                model.errorMessage = "Could not decode the selected image file."
            }
        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError {
                model.errorMessage = error.localizedDescription
            }
        }
    }

    private func loadPhotoItem(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                await MainActor.run {
                    model.selectImage(image)
                }
            } else {
                await MainActor.run {
                    model.errorMessage = "Could not load the selected photo."
                }
            }
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 24) {
            Spacer()
            AVIRAPrismMark(size: 72)
            Text("Create a wallpaper")
                .font(AVIRADesignSystem.sectionFont)
                .foregroundStyle(AVIRADesignSystem.primaryText)
            Text("Import a photo and AVIRA will render it at your device's exact panel size.")
                .font(AVIRADesignSystem.bodyFont)
                .foregroundStyle(AVIRADesignSystem.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            VStack(spacing: 12) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    AVIRAPrimaryButtonLabel(title: "Choose Photo")
                }
                .accessibilityIdentifier("wallpaper-editor-choose-photo")
                AVIRAGhostButton(title: "Import from Files") {
                    showingFileImporter = true
                }
                .accessibilityIdentifier("wallpaper-editor-import-files")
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
                devicePreview
                if let error = model.errorMessage {
                    AVIRAStatusBanner(kind: .error(error))
                }
                if let notice = model.noticeMessage {
                    AVIRAStatusBanner(kind: .success(notice))
                }
                deviceSection
                optionsSection
                exportSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
    }

    // MARK: - Device preview

    private var devicePreview: some View {
        let device = model.document.device
        let aspect = Double(device.previewSize.width) / Double(device.previewSize.height)
        return VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(AVIRADesignSystem.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(AVIRADesignSystem.border, lineWidth: 1)
                    )
                if let image = model.previewImage ?? model.sourceImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 180, height: 180 / aspect)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                } else {
                    Color.black.frame(width: 180, height: 180 / aspect)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                // Safe zone overlay
                if model.document.showSafeZones {
                    SafeZoneOverlay()
                        .frame(width: 180, height: 180 / aspect)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                if model.isRendering {
                    ProgressView()
                        .tint(AVIRADesignSystem.accent)
                        .scaleEffect(1.5)
                }
            }
            .frame(width: 180, height: 180 / aspect)
            Text("\(device.label) · \(device.ratioLabel) · Export \(model.exportSize.width)×\(model.exportSize.height) px")
                .font(AVIRADesignSystem.captionFont)
                .foregroundStyle(AVIRADesignSystem.secondaryText)
        }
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
        }
    }

    // MARK: - Device selection

    private var deviceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            AVIRASectionHeader(title: "Device")
            HStack(spacing: 12) {
                ForEach(AVIRAWallpaperDevice.allCases, id: \.self) { device in
                    Button {
                        model.setDevice(device)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: device == .iphone ? "iphone" : "ipad")
                                .font(.title2)
                                .foregroundStyle(
                                    model.document.device == device
                                        ? .black.opacity(0.85)
                                        : AVIRADesignSystem.primaryText
                                )
                            Text(device.label)
                                .font(AVIRADesignSystem.captionFont.weight(.semibold))
                                .foregroundStyle(
                                    model.document.device == device
                                        ? .black.opacity(0.85)
                                        : AVIRADesignSystem.primaryText
                                )
                            Text(device.ratioLabel)
                                .font(AVIRADesignSystem.captionFont)
                                .foregroundStyle(
                                    model.document.device == device
                                        ? .black.opacity(0.65)
                                        : AVIRADesignSystem.secondaryText
                                )
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(model.document.device == device
                                    ? AVIRADesignSystem.accent
                                    : AVIRADesignSystem.raised)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Options

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            AVIRASectionHeader(title: "Options")
            AVIRACard {
                VStack(spacing: 0) {
                    ToggleRow(
                        title: "Show safe zones",
                        detail: "Overlay home-screen safe area guides on the preview.",
                        isOn: model.document.showSafeZones
                    ) {
                        model.toggleSafeZones()
                    }
                    Divider()
                        .background(AVIRADesignSystem.border)
                    ToggleRow(
                        title: "Parallax overscan",
                        detail: "Render extra width so home-screen scrolling has image to reveal.",
                        isOn: model.document.parallaxEnabled
                    ) {
                        model.toggleParallax()
                    }
                }
            }
        }
    }

    // MARK: - Export

    private var exportSection: some View {
        VStack(spacing: 10) {
            AVIRAPrimaryButton(title: "Export Wallpaper", isLoading: model.isExporting) {
                Task { await model.exportWallpaper() }
            }
            .disabled(!model.canExport)
            Text("Apps cannot set the system wallpaper directly. The rendered image is saved to Photos — set it from there.")
                .font(AVIRADesignSystem.captionFont)
                .foregroundStyle(AVIRADesignSystem.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                AVIRAGhostButtonLabel(title: "Choose Different Photo")
            }
        }
    }
}

// MARK: - Supporting views

private struct ToggleRow: View {
    let title: String
    let detail: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                    Text(detail)
                        .font(AVIRADesignSystem.captionFont)
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                }
                Spacer()
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOn ? AVIRADesignSystem.accent : AVIRADesignSystem.border)
                    .font(.title3)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}

private struct SafeZoneOverlay: View {
    var body: some View {
        ZStack {
            // Top safe area
            Rectangle()
                .fill(Color.black.opacity(0.25))
                .frame(height: 60)
                .frame(maxHeight: .infinity, alignment: .top)
            // Bottom safe area
            Rectangle()
                .fill(Color.black.opacity(0.25))
                .frame(height: 80)
                .frame(maxHeight: .infinity, alignment: .bottom)
            // Notch/dynamic island indicator
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.black.opacity(0.5))
                .frame(width: 80, height: 24)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 12)
        }
    }
}

// MARK: - CGImage scaling helper

private extension CGImage {
    func scaled(to size: CGSize) -> CGImage? {
        let width = Int(size.width)
        let height = Int(size.height)
        guard width > 0, height > 0,
              let colorSpace = self.colorSpace,
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.interpolationQuality = .high
        context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
