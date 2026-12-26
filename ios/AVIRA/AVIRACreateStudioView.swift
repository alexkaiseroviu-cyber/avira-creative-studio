import SwiftUI
import PhotosUI
import AVIRAStudioCore

/// Four-stage Create Studio workflow (Prompt -> Style -> Preview -> Export)
/// plus Quick Create entry points wired directly to real Photo, Video, and Wallpaper workflows.
struct AVIRACreateStudioView: View {
    @ObservedObject var edgeNav: AVIRAEdgeNavigationController
    @ObservedObject var shell: AVIRAShellModel
    @State private var selectedPhotoItem: PhotosPickerItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                stageIndicatorBar
                stageContentCard
                quickCreateSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 72)
            .padding(.bottom, 176)
        }
        .background(AVIRADesignSystem.canvas.ignoresSafeArea())
        .accessibilityIdentifier("create-studio-view")
        .onChange(of: selectedPhotoItem) { newItem in
            guard let newItem else { return }
            edgeNav.photoModel.importPhotoItem(newItem)
            edgeNav.createWorkflow.sourceAssetURI = "photos://selected"
            selectedPhotoItem = nil
        }
    }

    // MARK: - Stage Indicator

    private var stageIndicatorBar: some View {
        HStack(spacing: 6) {
            ForEach(AVIRACreateStage.allCases) { stage in
                let isCurrent = edgeNav.createWorkflow.currentStage == stage
                let isCompleted = edgeNav.createWorkflow.completedStages.contains(stage)
                Button {
                    edgeNav.createWorkflow.selectStage(stage)
                } label: {
                    VStack(spacing: 4) {
                        HStack(spacing: 4) {
                            if isCompleted && !isCurrent {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .bold))
                            } else {
                                Text("\(stage.rawValue)")
                                    .font(.system(size: 11, weight: .bold))
                            }
                            Text(stage.title.aviraLocalized)
                                .font(.system(size: 12, weight: isCurrent ? .semibold : .medium))
                        }
                        .foregroundStyle(isCurrent ? .black : AVIRADesignSystem.primaryText)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isCurrent ? AVIRADesignSystem.primaryText : AVIRADesignSystem.elevatedSurface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(isCompleted ? AVIRADesignSystem.positive : AVIRADesignSystem.divider, lineWidth: 1)
                                )
                        )
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("create-stage-\(stage.rawValue)")
                .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : [.isButton])
            }
        }
    }

    // MARK: - Active Stage Content

    @ViewBuilder
    private var stageContentCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch edgeNav.createWorkflow.currentStage {
            case .prompt:
                promptStage
            case .style:
                styleStage
            case .preview:
                previewStage
            case .export:
                exportStage
            }

            HStack {
                if let prev = edgeNav.createWorkflow.currentStage.previous {
                    Button("Back to \(prev.title)") {
                        edgeNav.createWorkflow.selectStage(prev)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                    .frame(minHeight: AVIRADesignSystem.minTouchTarget)
                }
                Spacer()
                if let next = edgeNav.createWorkflow.currentStage.next {
                    Button("Continue to \(next.title)") {
                        edgeNav.createWorkflow.advance()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .frame(minHeight: AVIRADesignSystem.minTouchTarget)
                    .background(
                        Capsule().fill(edgeNav.createWorkflow.canAdvance ? AVIRADesignSystem.primaryText : AVIRADesignSystem.divider)
                    )
                    .disabled(!edgeNav.createWorkflow.canAdvance)
                    .accessibilityIdentifier("create-next-stage")
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AVIRADesignSystem.oledSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(AVIRADesignSystem.divider, lineWidth: 1)
                )
        )
    }

    private var promptStage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("1. PROMPT & SOURCE")
                .font(.system(size: 11, weight: .bold))
                .tracking(2)
                .foregroundStyle(AVIRADesignSystem.secondaryText)
            TextField(String(localized: "Describe your look, grade, or composition note…"), text: $edgeNav.createWorkflow.promptText, axis: .vertical)
                .lineLimit(3...5)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(AVIRADesignSystem.elevatedSurface))
                .foregroundStyle(AVIRADesignSystem.primaryText)
                .accessibilityIdentifier("create-prompt-input")

            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                HStack {
                    Image(systemName: "photo.badge.plus")
                    Text((edgeNav.photoModel.hasSource ? "Source Photo Loaded · Tap to Replace" : "Select Source Photo from Library").aviraLocalized)
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(AVIRADesignSystem.primaryText)
                .frame(maxWidth: .infinity, minHeight: AVIRADesignSystem.minTouchTarget)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(AVIRADesignSystem.elevatedSurface)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(AVIRADesignSystem.divider, lineWidth: 1))
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var styleStage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("2. STYLE & ASPECT RATIO")
                .font(.system(size: 11, weight: .bold))
                .tracking(2)
                .foregroundStyle(AVIRADesignSystem.secondaryText)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AVIRAPhotoPreset.allCases, id: \.self) { preset in
                        let selected = edgeNav.createWorkflow.selectedPreset == preset
                        Button(preset.label.aviraLocalized) {
                            edgeNav.createWorkflow.selectedPreset = preset
                            if edgeNav.photoModel.hasSource {
                                edgeNav.photoModel.applyPreset(preset)
                            }
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? .black : AVIRADesignSystem.primaryText)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background(Capsule().fill(selected ? AVIRADesignSystem.primaryText : AVIRADesignSystem.elevatedSurface))
                        .buttonStyle(.plain)
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AVIRAPhotoCropPreset.allCases, id: \.self) { crop in
                        let selected = edgeNav.createWorkflow.aspectRatio == crop
                        Button("\(crop.label) (\(crop.ratioLabel))") {
                            edgeNav.createWorkflow.aspectRatio = crop
                            if edgeNav.photoModel.hasSource {
                                edgeNav.photoModel.setCropPreset(crop)
                            }
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(selected ? .black : AVIRADesignSystem.primaryText)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(selected ? AVIRADesignSystem.primaryText : AVIRADesignSystem.elevatedSurface))
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var previewStage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("3. PREVIEW & VARIANT")
                .font(.system(size: 11, weight: .bold))
                .tracking(2)
                .foregroundStyle(AVIRADesignSystem.secondaryText)

            if let image = edgeNav.photoModel.renderedImage ?? edgeNav.photoModel.sourceImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 220)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                VStack(spacing: 6) {
                    Text(edgeNav.createWorkflow.promptText.isEmpty ? "No prompt entered" : edgeNav.createWorkflow.promptText)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                    Text("Style: \(edgeNav.createWorkflow.selectedPreset.label) · Aspect: \(edgeNav.createWorkflow.aspectRatio.label)")
                        .font(.system(size: 12))
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 12).fill(AVIRADesignSystem.elevatedSurface))
            }

            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { index in
                    let active = edgeNav.createWorkflow.selectedVariantIndex == index
                    Button("Variant \(index + 1)") {
                        edgeNav.createWorkflow.selectedVariantIndex = index
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(active ? .black : AVIRADesignSystem.primaryText)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(RoundedRectangle(cornerRadius: 10).fill(active ? AVIRADesignSystem.primaryText : AVIRADesignSystem.elevatedSurface))
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var exportStage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("4. EXPORT CONFIGURATION")
                .font(.system(size: 11, weight: .bold))
                .tracking(2)
                .foregroundStyle(AVIRADesignSystem.secondaryText)

            Picker("Format", selection: $edgeNav.createWorkflow.exportFormat) {
                Text("JPEG").tag("JPEG")
                Text("PNG").tag("PNG")
                if AVIRAExportFormatPreference.isHEICSupported {
                    Text("HEIC").tag("HEIC")
                }
            }
            .pickerStyle(.segmented)

            Button {
                if edgeNav.photoModel.hasSource {
                    edgeNav.photoModel.exportFormat = AVIRAPhotoExportFormatChoice(rawValue: edgeNav.createWorkflow.exportFormat.lowercased()) ?? .jpeg
                    edgeNav.photoModel.applyPreset(edgeNav.createWorkflow.selectedPreset)
                    edgeNav.photoModel.setCropPreset(edgeNav.createWorkflow.aspectRatio)
                    edgeNav.photoModel.exportToFile(brushMask: edgeNav.brushMask)
                    edgeNav.showToast(String(localized: "Export started · Track in Render Queue"))
                } else {
                    edgeNav.openMode(.photo)
                }
            } label: {
                Text((edgeNav.photoModel.hasSource ? "Export via Core Image Pipeline" : "Open Photo Studio to Import Source").aviraLocalized)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: AVIRADesignSystem.minTouchTarget)
                    .background(RoundedRectangle(cornerRadius: 12).fill(AVIRADesignSystem.primaryText))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Quick Create

    private var quickCreateSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("QUICK CREATE")
                .font(.system(size: 11, weight: .bold))
                .tracking(2)
                .foregroundStyle(AVIRADesignSystem.secondaryText)

            HStack(spacing: 10) {
                quickCard("New Photo", symbol: "photo", id: "create-quick-photo") {
                    edgeNav.openMode(.photo)
                }
                quickCard("New Video", symbol: "film", id: "create-quick-video") {
                    edgeNav.createQuickVideoProject(title: "Studio Cut")
                }
                quickCard("New Wallpaper", symbol: "iphone.gen3", id: "create-quick-wallpaper") {
                    edgeNav.openMode(.wallpaper)
                }
            }
        }
    }

    private func quickCard(_ title: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                Text(title.aviraLocalized)
                    .font(.system(size: 12, weight: .semibold))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(AVIRADesignSystem.primaryText)
            .frame(maxWidth: .infinity, minHeight: 82)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(AVIRADesignSystem.oledSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(AVIRADesignSystem.divider, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
