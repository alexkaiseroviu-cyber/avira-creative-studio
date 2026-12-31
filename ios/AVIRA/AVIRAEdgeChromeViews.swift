import SwiftUI
import AVIRAStudioCore

// MARK: - Notch-Aware Project Pill

struct AVIRANotchProjectPillView: View {
    @ObservedObject var edgeNav: AVIRAEdgeNavigationController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pill = edgeNav.currentProjectPill
        VStack(spacing: 8) {
            Button {
                withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                    edgeNav.toggleProjectPill()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: pill.mode.activeSymbolName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AVIRADesignSystem.primaryText)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(pill.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AVIRADesignSystem.primaryText)
                            .lineLimit(1)
                        Text(pill.metadataSummary.aviraLocalized)
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                            .lineLimit(1)
                    }

                    Circle()
                        .fill(saveStateColor(pill.saveState))
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)

                    Image(systemName: edgeNav.nav.isProjectPillExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: AVIRADesignSystem.minTouchTarget)
                .background(
                    Capsule()
                        .fill(AVIRADesignSystem.elevatedSurface)
                        .overlay(
                            Capsule()
                                .strokeBorder(AVIRADesignSystem.divider, lineWidth: 1)
                        )
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("edge-project-pill")
            .accessibilityLabel(pill.accessibilitySummary)
            .accessibilityHint(edgeNav.nav.isProjectPillExpanded ? String(localized: "Collapses project actions") : String(localized: "Expands project actions"))
            .accessibilityAddTraits(edgeNav.nav.isProjectPillExpanded ? [.isButton, .isSelected] : [.isButton])

            if edgeNav.nav.isProjectPillExpanded {
                expandedActionsCard(pill: pill)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
    }

    private func expandedActionsCard(pill: AVIRAProjectPillSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(pill.mode.shortBadge)
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                Spacer()
                Text(pill.saveState.label.aviraLocalized)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(saveStateColor(pill.saveState))
            }

            Divider().overlay(AVIRADesignSystem.divider)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                pillAction(String(localized: "Rename"), symbol: "pencil", id: "edge-pill-rename") {
                    edgeNav.beginRename()
                }
                pillAction("Details", symbol: "info.circle", id: "edge-pill-details") {
                    edgeNav.dismissActiveSurface()
                    edgeNav.isProjectDetailsPresented = true
                }
                pillAction(String(localized: "Duplicate"), symbol: "plus.square.on.square", id: "edge-pill-duplicate") {
                    edgeNav.duplicateCurrentProject()
                }
                pillAction(String(localized: "Save"), symbol: "tray.and.arrow.down", id: "edge-pill-save") {
                    edgeNav.saveCurrentProject()
                }
                pillAction(String(localized: "Export"), symbol: "square.and.arrow.up", id: "edge-pill-export") {
                    edgeNav.exportCurrentProject()
                }
                pillAction(String(localized: "Close"), symbol: "xmark.circle", id: "edge-pill-close", isDestructive: true) {
                    edgeNav.closeWorkspace()
                }
            }
        }
        .padding(14)
        .frame(maxWidth: 320)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AVIRADesignSystem.oledSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(AVIRADesignSystem.divider, lineWidth: 1)
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edge-project-pill-expanded")
    }

    private func pillAction(
        _ title: String,
        symbol: String,
        id: String,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isDestructive ? AVIRADesignSystem.error : AVIRADesignSystem.primaryText)
            .frame(maxWidth: .infinity, minHeight: AVIRADesignSystem.minTouchTarget)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(AVIRADesignSystem.elevatedSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(AVIRADesignSystem.divider, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func saveStateColor(_ state: AVIRAProjectSaveState) -> Color {
        switch state {
        case .saved: return AVIRADesignSystem.positive
        case .unsaved, .saving: return AVIRADesignSystem.warning
        case .readOnly: return AVIRADesignSystem.secondaryText
        }
    }
}


/// Trailing column that gives the collapsed Edge Mode Dock real layout space.
/// While the dock is collapsed it hosts the dock itself; while the Studio Drawer or
/// Studio Menu is open it keeps the same width as a clear placeholder, and those
/// surfaces stay overlays. Being the last child of an HStack, it sits on the trailing
/// side, which is the right edge in LTR and the left edge in RTL.
struct AVIRACollapsedEdgeDockSlot: View {
    @ObservedObject var edgeNav: AVIRAEdgeNavigationController
    var background: Color

    private var showsCollapsedDock: Bool {
        !edgeNav.nav.isMenuPresented && !edgeNav.nav.isDrawerExpanded
    }

    var body: some View {
        ZStack {
            if showsCollapsedDock {
                AVIRAEdgeModeDockView(edgeNav: edgeNav)
                    .padding(.trailing, AVIRADesignSystem.collapsedEdgeDockEdgePadding)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(width: AVIRADesignSystem.collapsedEdgeDockReservedWidth, alignment: .trailing)
        .frame(maxHeight: .infinity)
        .background(background.ignoresSafeArea())
    }
}

// MARK: - Compact Edge Mode Dock

struct AVIRAEdgeModeDockView: View {
    @ObservedObject var edgeNav: AVIRAEdgeNavigationController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            Button {
                withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                    edgeNav.toggleDrawer()
                }
            } label: {
                Image(systemName: edgeNav.nav.isDrawerExpanded ? "chevron.forward" : "chevron.backward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                    .frame(width: AVIRADesignSystem.minTouchTarget, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("edge-drawer-toggle")
            .accessibilityLabel(edgeNav.nav.isDrawerExpanded ? String(localized: "Collapse Studio Drawer") : String(localized: "Expand Studio Drawer"))

            Divider()
                .frame(width: 24)
                .overlay(AVIRADesignSystem.divider)

            ForEach(AVIRAStudioMode.allCases) { mode in
                let isSelected = edgeNav.nav.activeMode == mode && edgeNav.nav.isWorkspaceActive
                Button {
                    withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                        edgeNav.switchMode(mode)
                    }
                } label: {
                    ZStack(alignment: .leading) {
                        if isSelected {
                            Capsule()
                                .fill(AVIRADesignSystem.primaryText)
                                .frame(width: 3, height: 20)
                                .offset(x: 2)
                        }
                        Image(systemName: isSelected ? mode.activeSymbolName : mode.symbolName)
                            .font(.system(size: 16, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? AVIRADesignSystem.primaryText : AVIRADesignSystem.secondaryText)
                            .frame(width: AVIRADesignSystem.minTouchTarget, height: AVIRADesignSystem.minTouchTarget)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isSelected ? AVIRADesignSystem.elevatedSurface : Color.clear)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(isSelected ? AVIRADesignSystem.primaryText.opacity(0.45) : Color.clear, lineWidth: 1)
                                    )
                            )
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("edge-mode-\(mode.rawValue)")
                .accessibilityLabel(String(localized: "\(mode.localizedDisplayName) mode"))
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
            }

            Divider()
                .frame(width: 24)
                .overlay(AVIRADesignSystem.divider)

            Button {
                withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                    edgeNav.toggleStudioMenu()
                }
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(edgeNav.nav.isMenuPresented ? AVIRADesignSystem.primaryText : AVIRADesignSystem.secondaryText)
                        .frame(width: AVIRADesignSystem.minTouchTarget, height: AVIRADesignSystem.minTouchTarget)
                    if edgeNav.renderQueue.activeCount > 0 {
                        Circle()
                            .fill(AVIRADesignSystem.warning)
                            .frame(width: 7, height: 7)
                            .offset(x: -8, y: 10)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("edge-menu-toggle")
            .accessibilityLabel(String(localized: "Studio Menu"))
            .accessibilityAddTraits(edgeNav.nav.isMenuPresented ? [.isButton, .isSelected] : [.isButton])
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(AVIRADesignSystem.oledSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(AVIRADesignSystem.divider, lineWidth: 1)
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edge-mode-dock")
        .gesture(
            DragGesture(minimumDistance: 16)
                .onEnded { value in
                    if edgeNav.nav.gestureContext.allowsEdgeDrawerGesture,
                       value.translation.width < -24 {
                        withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                            edgeNav.expandDrawer()
                        }
                    }
                }
        )
    }
}

// MARK: - Expanded Studio Drawer

struct AVIRAStudioDrawerView: View {
    @ObservedObject var edgeNav: AVIRAEdgeNavigationController
    @ObservedObject private var prefs = AVIRAAppPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(String(localized: "STUDIO"))
                    .font(.system(size: 11, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                Spacer()
                Button {
                    withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                        edgeNav.collapseDrawer()
                    }
                } label: {
                    Image(systemName: "chevron.forward")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                        .frame(width: AVIRADesignSystem.minTouchTarget, height: AVIRADesignSystem.minTouchTarget)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("edge-drawer-collapse")
                .accessibilityLabel(String(localized: "Collapse Studio Drawer"))
            }

            Divider().overlay(AVIRADesignSystem.divider)

            ForEach(AVIRAStudioMode.allCases) { mode in
                let isSelected = edgeNav.nav.activeMode == mode && edgeNav.nav.isWorkspaceActive
                Button {
                    withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                        edgeNav.switchMode(mode)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: isSelected ? mode.activeSymbolName : mode.symbolName)
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode.localizedDisplayName)
                                .font(.system(size: 14, weight: .semibold))
                            Text(modeSubtitle(mode))
                                .font(.system(size: 11))
                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                        }
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(AVIRADesignSystem.positive)
                        }
                    }
                    .foregroundStyle(AVIRADesignSystem.primaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: AVIRADesignSystem.minTouchTarget)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isSelected ? AVIRADesignSystem.elevatedSurface : Color.clear)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(isSelected ? AVIRADesignSystem.primaryText.opacity(0.4) : AVIRADesignSystem.divider, lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("edge-drawer-mode-\(mode.rawValue)")
                .accessibilityLabel(String(localized: "\(mode.localizedDisplayName) mode"))
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
            }

            Divider().overlay(AVIRADesignSystem.divider)

            Button {
                withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                    edgeNav.toggleStudioMenu()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "line.3.horizontal")
                    Text(String(localized: "Studio Menu"))
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if edgeNav.renderQueue.activeCount > 0 {
                        Text("\(edgeNav.renderQueue.activeCount)")
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(AVIRADesignSystem.warning))
                            .foregroundStyle(.black)
                    }
                }
                .foregroundStyle(AVIRADesignSystem.primaryText)
                .padding(.horizontal, 12)
                .frame(minHeight: AVIRADesignSystem.minTouchTarget)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AVIRADesignSystem.elevatedSurface)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("edge-drawer-open-menu")

            if !prefs.recentProjects.isEmpty {
                Divider().overlay(AVIRADesignSystem.divider)
                Text(String(localized: "RECENT"))
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(prefs.recentProjects.prefix(10)) { recent in
                            Button {
                                withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                                    edgeNav.openRecentProject(recent)
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: recent.mode.symbolName)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(AVIRADesignSystem.accent)
                                        .frame(width: 18)
                                    Text(recent.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(AVIRADesignSystem.primaryText)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 8)
                                .frame(minHeight: 36)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(AVIRADesignSystem.elevatedSurface.opacity(0.75))
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("drawer-recent-project-\(recent.id)")
                            .accessibilityLabel(String(localized: "Open recent project \(recent.title)"))
                        }
                    }
                }
                .frame(maxHeight: 150)
            }
        }
        .padding(14)
        .frame(width: 230)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(AVIRADesignSystem.oledSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(AVIRADesignSystem.divider, lineWidth: 1)
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edge-studio-drawer")
        .gesture(
            DragGesture(minimumDistance: 16)
                .onEnded { value in
                    if edgeNav.nav.gestureContext.shouldCollapseDrawerOnDrag(translationX: value.translation.width) {
                        withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                            edgeNav.collapseDrawer()
                        }
                    }
                }
        )
    }

    private func modeSubtitle(_ mode: AVIRAStudioMode) -> String {
        switch mode {
        case .photo: return "Core Image & Retouch"
        case .video: return "Native Timeline"
        case .wallpaper: return "Lock & Home Preview"
        case .create: return "4-Stage Workflow"
        }
    }
}

// MARK: - Studio Menu Overlay

struct AVIRAStudioMenuOverlayView: View {
    @ObservedObject var edgeNav: AVIRAEdgeNavigationController
    @ObservedObject var shell: AVIRAShellModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("STUDIO MENU")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                Spacer()
                Button {
                    withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                        edgeNav.dismissActiveSurface()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                        .frame(width: AVIRADesignSystem.minTouchTarget, height: AVIRADesignSystem.minTouchTarget)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("edge-menu-close")
                .accessibilityLabel(String(localized: "Close Studio Menu"))
            }

            Divider().overlay(AVIRADesignSystem.divider)

            menuRow(.library, detail: "Local imported media files", id: "edge-menu-library") {
                edgeNav.nav.selectMenuDestination(.library)
                edgeNav.closeWorkspace()
                shell.selectedTab = .assets
            }
            menuRow(.search, detail: "Find local projects and media", id: "edge-menu-search") {
                edgeNav.nav.selectMenuDestination(.search)
                edgeNav.isSearchPresented = true
            }
            menuRow(.projects, detail: "All native projects on device", id: "edge-menu-projects") {
                edgeNav.nav.selectMenuDestination(.projects)
                edgeNav.closeWorkspace()
                shell.selectedTab = .projects
            }
            menuRow(.renderQueue, detail: "\(edgeNav.renderQueue.jobs.count) jobs · \(edgeNav.renderQueue.activeCount) active", id: "edge-menu-render-queue") {
                edgeNav.nav.selectMenuDestination(.renderQueue)
                edgeNav.isRenderQueuePresented = true
            }
            menuRow(.profile, detail: "Account session & haptics", id: "edge-menu-profile") {
                edgeNav.nav.selectMenuDestination(.profile)
                edgeNav.closeWorkspace()
                shell.selectedTab = .profile
            }
        }
        .padding(14)
        .frame(width: 260)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(AVIRADesignSystem.oledSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(AVIRADesignSystem.divider, lineWidth: 1)
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edge-studio-menu")
    }

    private func menuRow(
        _ destination: AVIRAStudioMenuDestination,
        detail: String,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: destination.symbolName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AVIRADesignSystem.primaryText)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(destination.title.aviraLocalized)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                    Text(detail.aviraLocalized)
                        .font(.system(size: 11))
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: AVIRADesignSystem.minTouchTarget)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AVIRADesignSystem.elevatedSurface)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

// MARK: - Contextual Bottom Toolbar

struct AVIRAContextualToolbarView: View {
    @ObservedObject var edgeNav: AVIRAEdgeNavigationController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let groups = edgeNav.nav.activeMode.supportedToolGroups
        VStack(spacing: 8) {
            if edgeNav.nav.activeMode == .photo && edgeNav.nav.activeToolGroup == .photoBrush {
                brushControlsStrip
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            HStack(spacing: 6) {
                ForEach(groups) { group in
                    let isSelected = edgeNav.nav.activeToolGroup == group
                    Button {
                        withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                            edgeNav.selectToolGroup(group)
                            if group == .videoRenderQueue {
                                edgeNav.isRenderQueuePresented = true
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: group.symbolName)
                                .font(.system(size: 13, weight: .semibold))
                            Text(group.localizedTitle)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? .black : AVIRADesignSystem.primaryText)
                        .padding(.horizontal, 12)
                        .frame(minHeight: AVIRADesignSystem.minTouchTarget - 4)
                        .background(
                            Capsule()
                                .fill(isSelected ? AVIRADesignSystem.primaryText : AVIRADesignSystem.elevatedSurface)
                                .overlay(
                                    Capsule()
                                        .strokeBorder(isSelected ? Color.clear : AVIRADesignSystem.divider, lineWidth: 1)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("edge-tool-\(group.rawValue)")
                    .accessibilityLabel(String(localized: "\(group.localizedTitle) tool"))
                    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(AVIRADesignSystem.oledSurface)
                    .overlay(
                        Capsule()
                            .strokeBorder(AVIRADesignSystem.divider, lineWidth: 1)
                    )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edge-contextual-toolbar")
    }

    private var brushControlsStrip: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(["#F2F4F7", "#34D399", "#F59E0B", "#EF4444", "#38BDF8"], id: \.self) { hex in
                    let active = !edgeNav.brushSettings.isEraser && edgeNav.brushSettings.colorHex == hex
                    Button {
                        edgeNav.brushSettings.isEraser = false
                        edgeNav.brushSettings.colorHex = hex
                    } label: {
                        Circle()
                            .fill(Color(aviraHex: hex))
                            .frame(width: 24, height: 24)
                            .overlay(
                                Circle()
                                    .strokeBorder(active ? Color.white : AVIRADesignSystem.divider, lineWidth: active ? 2.5 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Brush color \(hex)")
                }

                Spacer()

                Button {
                    edgeNav.brushSettings.isEraser.toggle()
                } label: {
                    Label((edgeNav.brushSettings.isEraser ? "Eraser On" : "Eraser").aviraLocalized, systemImage: "eraser")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(edgeNav.brushSettings.isEraser ? .black : AVIRADesignSystem.primaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(edgeNav.brushSettings.isEraser ? AVIRADesignSystem.primaryText : AVIRADesignSystem.elevatedSurface))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("brush-eraser-toggle")

                Button {
                    edgeNav.brushMask.undoStroke()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32)
                }
                .disabled(!edgeNav.brushMask.canUndo)
                .accessibilityLabel(String(localized: "Undo brush stroke"))
                .accessibilityIdentifier("brush-undo")

                Button {
                    edgeNav.brushMask.clearMask()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AVIRADesignSystem.error)
                        .frame(width: 32, height: 32)
                }
                .disabled(edgeNav.brushMask.isEmpty)
                .accessibilityLabel(String(localized: "Clear brush mask"))
                .accessibilityIdentifier("brush-clear")
            }

            HStack(spacing: 12) {
                compactSlider("Size", value: $edgeNav.brushSettings.size, range: 2...80)
                compactSlider("Opacity", value: $edgeNav.brushSettings.opacity, range: 0.1...1.0)
                compactSlider("Feather", value: $edgeNav.brushSettings.feathering, range: 0.0...1.0)
            }
        }
        .padding(12)
        .frame(maxWidth: 360)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AVIRADesignSystem.oledSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(AVIRADesignSystem.divider, lineWidth: 1)
                )
        )
    }

    private func compactSlider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.aviraLocalized)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(AVIRADesignSystem.secondaryText)
            Slider(value: value, in: range)
                .tint(AVIRADesignSystem.primaryText)
        }
    }
}

// MARK: - Render Queue Sheet

struct AVIRARenderQueueSheetView: View {
    @ObservedObject var renderQueue: AVIRARenderQueueManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                AVIRADesignSystem.canvas.ignoresSafeArea()
                if renderQueue.jobs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "tray")
                            .font(.system(size: 32))
                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                        Text("No render jobs yet")
                            .font(AVIRADesignSystem.sectionFont)
                            .foregroundStyle(AVIRADesignSystem.primaryText)
                        Text("Export a Photo, Wallpaper, or Video timeline to track live jobs here.")
                            .font(AVIRADesignSystem.bodyFont)
                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(renderQueue.jobs) { job in
                                jobCard(job)
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle("Render Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("render-queue-close")
                }
                if renderQueue.jobs.contains(where: { $0.status.isTerminal }) {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Clear Done") { renderQueue.clearCompleted() }
                            .accessibilityIdentifier("render-queue-clear")
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("render-queue-sheet")
    }

    private func jobCard(_ job: AVIRARenderJob) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                    Text("\(job.outputType.label) · ID \(job.id.uuidString.prefix(8))")
                        .font(.system(size: 11))
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                }
                Spacer()
                Text(job.status.label.aviraLocalized)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(statusColor(job.status))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(AVIRADesignSystem.elevatedSurface))
            }

            if job.status == .processing, let progress = job.progress {
                ProgressView(value: progress)
                    .tint(AVIRADesignSystem.primaryText)
                if let eta = job.estimatedSecondsRemaining() {
                    Text("Est. \(Int(eta.rounded()))s remaining")
                        .font(.system(size: 11))
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                }
            }

            if let error = job.errorMessage {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(AVIRADesignSystem.error)
            }

            if let url = job.outputURL {
                Text(url.lastPathComponent)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AVIRADesignSystem.positive)
                    .lineLimit(1)
            }

            HStack(spacing: 10) {
                if !job.status.isTerminal {
                    Button("Cancel") { renderQueue.cancel(id: job.id) }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AVIRADesignSystem.error)
                }
                if job.status == .failed || job.status == .cancelled {
                    Button("Retry") { renderQueue.retry(id: job.id) }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                }
                if job.status.isTerminal {
                    Button("Remove") { renderQueue.removeCompleted(id: job.id) }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AVIRADesignSystem.oledSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(AVIRADesignSystem.divider, lineWidth: 1)
                )
        )
    }

    private func statusColor(_ status: AVIRARenderJobStatus) -> Color {
        switch status {
        case .pending: return AVIRADesignSystem.secondaryText
        case .processing: return AVIRADesignSystem.warning
        case .completed: return AVIRADesignSystem.positive
        case .failed: return AVIRADesignSystem.error
        case .cancelled: return AVIRADesignSystem.secondaryText
        }
    }
}

// MARK: - Local Search Sheet

struct AVIRAStudioSearchSheetView: View {
    @ObservedObject var edgeNav: AVIRAEdgeNavigationController
    @ObservedObject var shell: AVIRAShellModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var projects: [AVIRADecodedProject] = []
    @State private var mediaFiles: [AVIRAMediaFile] = []

    var body: some View {
        NavigationStack {
            ZStack {
                AVIRADesignSystem.canvas.ignoresSafeArea()
                List {
                    if !filteredProjects.isEmpty {
                        Section("Projects") {
                            ForEach(filteredProjects, id: \.stored.document.id) { project in
                                Button {
                                    edgeNav.selectVideoProject(project)
                                    dismiss()
                                    edgeNav.openMode(.video)
                                } label: {
                                    Label(project.stored.document.title, systemImage: "film")
                                }
                            }
                        }
                    }
                    if !filteredMedia.isEmpty {
                        Section("Media Library") {
                            ForEach(filteredMedia, id: \.id) { file in
                                HStack {
                                    Image(systemName: file.kind == .photo ? "photo" : "film")
                                    Text(file.name)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    if filteredProjects.isEmpty && filteredMedia.isEmpty {
                        Text(query.isEmpty ? String(localized: "No local projects or media yet.") : String(localized: "No results for \"\(query)\"."))
                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Search Studio")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Search local projects and assets")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("studio-search-close")
                }
            }
            .task {
                if let pStore = try? AVIRAProjectFileStore() {
                    projects = (try? await pStore.list()) ?? []
                }
                if let mStore = try? AVIRAMediaFileStore() {
                    mediaFiles = (try? await mStore.list()) ?? []
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var filteredProjects: [AVIRADecodedProject] {
        guard !query.isEmpty else { return projects }
        return projects.filter { $0.stored.document.title.localizedCaseInsensitiveContains(query) }
    }

    private var filteredMedia: [AVIRAMediaFile] {
        guard !query.isEmpty else { return mediaFiles }
        return mediaFiles.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }
}
