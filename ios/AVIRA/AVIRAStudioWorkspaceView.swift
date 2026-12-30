import SwiftUI
import AVIRAStudioCore

/// Unified active studio workspace hosting the real Photo, Video, Wallpaper, and Create
/// editors beneath the centralized Edge & Notch Navigation System.
struct AVIRAStudioWorkspaceView: View {
    @ObservedObject var edgeNav: AVIRAEdgeNavigationController
    @ObservedObject var shell: AVIRAShellModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            AVIRADesignSystem.canvas.ignoresSafeArea()

          // Collapsed dock takes a trailing column so the editor is laid out beside it.
          HStack(spacing: 0) {
            // Active Creative Canvas (preserved across mode switches)
            Group {
                switch edgeNav.nav.activeMode {
                case .photo:
                    AVIRAPhotoEditorView(
                        model: edgeNav.photoModel,
                        edgeNav: edgeNav,
                        onClose: { edgeNav.closeWorkspace() }
                    )
                case .video:
                    videoModeContent
                case .wallpaper:
                    AVIRAWallpaperEditorView(
                        model: edgeNav.wallpaperModel,
                        edgeNav: edgeNav,
                        onClose: { edgeNav.closeWorkspace() }
                    )
                case .create:
                    AVIRACreateStudioView(edgeNav: edgeNav, shell: shell)
                }
            }

            AVIRACollapsedEdgeDockSlot(edgeNav: edgeNav, background: AVIRADesignSystem.canvas)
          }

            // Dismiss backdrop when an overlay surface is open
            if edgeNav.nav.activeSurface != .none {
                Color.black.opacity(0.42)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                            edgeNav.dismissActiveSurface()
                        }
                    }
                    .accessibilityHidden(true)
            }

            // Notch-aware Top Project Pill
            VStack {
                // Sit below the hosted editor's inline navigation bar so the pill never
                // covers Close / Undo / Redo / Reset.
                AVIRANotchProjectPillView(edgeNav: edgeNav)
                    .padding(.top, 52)
                    .padding(.horizontal, 16)
                Spacer()
            }

            // Expanded Studio Drawer / Studio Menu stay trailing overlays
            HStack {
                Spacer()
                if edgeNav.nav.isMenuPresented {
                    AVIRAStudioMenuOverlayView(edgeNav: edgeNav, shell: shell)
                        .padding(.trailing, 10)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                } else if edgeNav.nav.isDrawerExpanded {
                    AVIRAStudioDrawerView(edgeNav: edgeNav)
                        .padding(.trailing, 10)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }

            // Contextual Bottom Toolbar + Toast
            VStack(spacing: 8) {
                Spacer()
                if let toast = edgeNav.statusToast {
                    Text(toast)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(AVIRADesignSystem.elevatedSurface)
                                .overlay(Capsule().strokeBorder(AVIRADesignSystem.divider, lineWidth: 1))
                        )
                        .transition(.opacity)
                }
                if edgeNav.nav.isContextualToolbarVisible {
                    AVIRAContextualToolbarView(edgeNav: edgeNav)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $edgeNav.isRenderQueuePresented) {
            AVIRARenderQueueSheetView(renderQueue: edgeNav.renderQueue)
        }
        .sheet(isPresented: $edgeNav.isSearchPresented) {
            AVIRAStudioSearchSheetView(edgeNav: edgeNav, shell: shell)
        }
        .sheet(isPresented: $edgeNav.isProjectDetailsPresented) {
            projectDetailsSheet
        }
        .alert(String(localized: "Rename Project"), isPresented: $edgeNav.isRenameSheetPresented) {
            TextField(String(localized: "Project Name"), text: $edgeNav.renameDraft)
            Button("Save") { edgeNav.commitRename() }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var videoModeContent: some View {
        if let projectID = edgeNav.activeVideoProjectID {
            AVIRANativeTimelineEditorView(projectID: projectID)
        } else {
            NavigationStack {
                ZStack {
                    AVIRADesignSystem.canvas.ignoresSafeArea()
                    VStack(spacing: 16) {
                        Image(systemName: "film")
                            .font(.system(size: 36))
                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                        Text("Video Studio")
                            .font(AVIRADesignSystem.sectionFont)
                            .foregroundStyle(AVIRADesignSystem.primaryText)
                        Text("Select an existing native timeline project or create a new one.")
                            .font(AVIRADesignSystem.bodyFont)
                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)

                        Button {
                            edgeNav.createQuickVideoProject(title: "Studio Video")
                        } label: {
                            Text("New Native Video Project")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 20)
                                .frame(minHeight: AVIRADesignSystem.minTouchTarget)
                                .background(Capsule().fill(AVIRADesignSystem.primaryText))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("video-studio-create-project")

                        if !edgeNav.videoProjects.isEmpty {
                            VStack(spacing: 8) {
                                ForEach(edgeNav.videoProjects.prefix(4), id: \.stored.document.id) { proj in
                                    Button {
                                        edgeNav.selectVideoProject(proj)
                                    } label: {
                                        HStack {
                                            Image(systemName: "film")
                                            Text(proj.stored.document.title)
                                                .font(.system(size: 14, weight: .medium))
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 12))
                                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        }
                                        .foregroundStyle(AVIRADesignSystem.primaryText)
                                        .padding(12)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(AVIRADesignSystem.elevatedSurface))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 24)
                        }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Close") { edgeNav.closeWorkspace() }
                            .accessibilityIdentifier("video-studio-close")
                    }
                }
            }
            .task { edgeNav.refreshVideoProjects() }
        }
    }

    private var projectDetailsSheet: some View {
        let pill = edgeNav.currentProjectPill
        return NavigationStack {
            ZStack {
                AVIRADesignSystem.canvas.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 14) {
                    detailRow("Title", pill.title)
                    detailRow("Mode", pill.mode.title.aviraLocalized)
                    detailRow("Metadata", pill.metadataSummary.aviraLocalized)
                    detailRow("Status", pill.saveState.label.aviraLocalized)
                    if let id = pill.projectID {
                        detailRow("Identifier", id)
                    }
                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle("Project Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { edgeNav.isProjectDetailsPresented = false }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.aviraLocalized.uppercased())
                .font(.system(size: 11, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(AVIRADesignSystem.secondaryText)
            Text(value)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AVIRADesignSystem.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(AVIRADesignSystem.oledSurface))
    }
}
