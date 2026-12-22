import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import AVIRAStudioCore

// Native SwiftUI photo editor (issue #64, migration slice 6).
//
// Replaces the React Native `/editor/photo` screen with a native implementation:
// - Image import via PhotosPicker (PhotoKit)
// - Non-destructive adjustments rendered live through Core Image
//   (AVIRAPhotoRenderEngine in AVIRAStudioCore)
// - Presets, crop presets, rotation, and zoom
// - Full-resolution JPEG render and save to the photo library
//
// The document model (AVIRAPhotoDocument) mirrors the RN
// `features/photo/model.ts` contract so data compatibility is preserved.

// MARK: - Editor model

@MainActor
final class AVIRAPhotoEditorModel: ObservableObject {
    @Published var document = AVIRAPhotoDocument()
    @Published var sourceImage: UIImage?
    @Published var renderedImage: UIImage?
    @Published var isRendering = false
    @Published var isSaving = false
    @Published var errorMessage: String?
    @Published var noticeMessage: String?

    /// Debounce token for live preview rendering.
    private var renderTask: Task<Void, Never>?

    var hasSource: Bool { sourceImage != nil }
    var canRender: Bool { hasSource && !isRendering }
    var hasAdjustments: Bool { !document.adjustments.isIdentity || document.crop != .default }

    // MARK: - Source selection

    func selectImage(_ image: UIImage) {
        sourceImage = image
        document.selectSource("photopicker://\(document.id)")
        errorMessage = nil
        noticeMessage = nil
        scheduleRender()
    }

    func clearSource() {
        sourceImage = nil
        renderedImage = nil
        document = AVIRAPhotoDocument()
        renderTask?.cancel()
    }

    // MARK: - Adjustments

    func setAdjustment(_ key: AVIRAPhotoAdjustmentKey, to value: Int) {
        document.setAdjustment(key, to: value)
        scheduleRender()
    }

    func applyPreset(_ preset: AVIRAPhotoPreset) {
        document.applyPreset(preset)
        AVIRADesignSystem.haptic(.light)
        scheduleRender()
    }

    func resetAll() {
        document.reset()
        AVIRADesignSystem.haptic(.medium)
        scheduleRender()
    }

    // MARK: - Crop

    func setCropPreset(_ preset: AVIRAPhotoCropPreset) {
        document.setCropPreset(preset)
        AVIRADesignSystem.haptic(.light)
        scheduleRender()
    }

    func rotate(direction: AVIRAPhotoDocument.RotationDirection) {
        document.rotateCrop(direction: direction)
        AVIRADesignSystem.haptic(.light)
        scheduleRender()
    }

    func setZoom(_ value: Double) {
        document.setCropZoom(value)
        scheduleRender()
    }

    // MARK: - Rendering

    /// Debounced live preview render. Called on every edit.
    /// Rendering happens on a detached task so Core Image work never
    /// blocks the main actor.
    func scheduleRender() {
        renderTask?.cancel()
        guard let source = sourceImage else { return }
        isRendering = true
        let doc = document
        renderTask = Task { [weak self] in
            // Small debounce so slider drags don't render every frame.
            try? await Task.sleep(nanoseconds: 120_000_000) // 0.12s
            guard !Task.isCancelled else { return }
            do {
                let rendered = try await Task.detached(priority: .userInitiated) {
                    try AVIRAPhotoRenderEngine.render(document: doc, source: source)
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

    // MARK: - Save

    func saveToPhotoLibrary() async {
        guard let source = sourceImage, !isSaving else { return }
        isSaving = true
        errorMessage = nil
        noticeMessage = nil
        let doc = document
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try AVIRAPhotoRenderEngine.renderJPEG(document: doc, source: source)
            }.value
            try await Self.writeToPhotoLibrary(data)
            AVIRADesignSystem.haptic(.medium)
            noticeMessage = "Saved to your photo library."
        } catch {
            errorMessage = "Save failed: \(error.localizedDescription)"
        }
        isSaving = false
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

struct AVIRAPhotoEditorView: View {
    @StateObject private var model = AVIRAPhotoEditorModel()
    @Environment(\.dismiss) private var dismiss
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
            }
            .navigationTitle("Photo Editor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("photo-editor-close")
                }
                if model.hasSource {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Reset") { model.resetAll() }
                            .disabled(!model.hasAdjustments)
                    }
                }
            }
        }
        .onChange(of: selectedPhotoItem) { newItem in
            loadPhotoItem(newItem)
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
            Text("Edit a photo")
                .font(AVIRADesignSystem.sectionFont)
                .foregroundStyle(AVIRADesignSystem.primaryText)
            Text("Import a photo from your library to start adjusting, filtering, and cropping.")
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
            }
            .padding(.horizontal, 24)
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
                }
                if let notice = model.noticeMessage {
                    AVIRAStatusBanner(kind: .success(notice))
                }
                presetsSection
                adjustmentsSection
                cropSection
                saveSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
    }

    private var imagePreview: some View {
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
                    .frame(maxHeight: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            if model.isRendering {
                ProgressView()
                    .tint(AVIRADesignSystem.accent)
                    .scaleEffect(1.5)
            }
        }
        .frame(maxWidth: .infinity)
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
                }
            }
        }
    }

    // MARK: - Adjustments

    private var adjustmentsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            AVIRASectionHeader(title: "Adjust")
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
            }
            Slider(value: Binding(
                get: { Double(value) },
                set: { model.setAdjustment(key, to: Int($0.rounded())) }
            ), in: -100...100)
            .tint(AVIRADesignSystem.accent)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Crop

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
                }
            }
            HStack(spacing: 12) {
                AVIRAGhostButton(title: "Rotate Left") {
                    model.rotate(direction: .counterClockwise)
                }
                AVIRAGhostButton(title: "Rotate Right") {
                    model.rotate(direction: .clockwise)
                }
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
                    Slider(value: Binding(
                        get: { model.document.crop.zoom },
                        set: { model.setZoom($0) }
                    ), in: 1...2.5)
                    .tint(AVIRADesignSystem.accent)
                }
            }
        }
    }

    // MARK: - Save

    private var saveSection: some View {
        VStack(spacing: 10) {
            AVIRAPrimaryButton(title: "Save to Photos", isLoading: model.isSaving) {
                Task { await model.saveToPhotoLibrary() }
            }
            .disabled(!model.canRender)
            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                AVIRAGhostButton(title: "Choose Different Photo") {}
            }
        }
    }
}
