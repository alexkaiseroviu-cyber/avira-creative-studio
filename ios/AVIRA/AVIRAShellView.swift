import SwiftUI
import UniformTypeIdentifiers
import AVIRAStudioCore

// MARK: - Tabs

enum AVIRAShellTab: String, CaseIterable, Identifiable {
    case home
    case projects
    case create
    case assets
    case profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return String(localized: "Home")
        case .projects: return String(localized: "Projects")
        case .create: return String(localized: "Create")
        case .assets: return String(localized: "Assets")
        case .profile: return String(localized: "Profile")
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house"
        case .projects: return "square.stack.3d.up"
        case .create: return "plus.circle"
        case .assets: return "photo.on.rectangle"
        case .profile: return "person.crop.circle"
        }
    }
}

// MARK: - Shell model

/// Shell-level navigation state. Deep links use the same URL scheme the
/// React Native workspace already registers, so existing links keep working.
@MainActor
final class AVIRAShellModel: ObservableObject {
    static let urlScheme = "manus109812631863021"

    @Published var selectedTab: AVIRAShellTab = .home
    @Published var openedProjectID: String?
    @Published var isVectraPresented = false
    @Published var isPhotoEditorPresented = false
    @Published var isWallpaperEditorPresented = false

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == Self.urlScheme else { return }
        let target = url.host?.lowercased() ?? url.pathComponents.dropFirst().first?.lowercased()
        switch target {
        case "home": selectedTab = .home
        case "projects": selectedTab = .projects
        case "create": selectedTab = .create
        case "assets": selectedTab = .assets
        case "profile": selectedTab = .profile
        case "photo-edit":
            selectedTab = .create
            isPhotoEditorPresented = true
        case "wallpaper":
            selectedTab = .create
            isWallpaperEditorPresented = true
        case "vectra":
            selectedTab = .profile
            isVectraPresented = true
        default: break
        }
        if target == "projects", url.pathComponents.count > 1 {
            openedProjectID = url.pathComponents.last
        }
    }
}

// MARK: - Root view

public struct AVIRAShellView: View {
    @StateObject private var shell = AVIRAShellModel()
    @StateObject private var edgeNav = AVIRAEdgeNavigationController()
    @ObservedObject private var auth = AVIRAOAuthService.shared
    @ObservedObject private var prefs = AVIRAAppPreferences.shared
    @State private var didAttemptAutoReopen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public var body: some View {
        ZStack {
          // The collapsed dock owns a trailing column, so tab content is laid out beside it
          // instead of underneath it. HStack order follows the layout direction (RTL-safe).
          HStack(spacing: 0) {
            TabView(selection: $shell.selectedTab) {
            AVIRAShellHomeView(shell: shell)
                .tabItem { Label(AVIRAShellTab.home.title, systemImage: AVIRAShellTab.home.symbol) }
                .tag(AVIRAShellTab.home)

            AVIRAShellProjectsView(shell: shell)
                .tabItem { Label(AVIRAShellTab.projects.title, systemImage: AVIRAShellTab.projects.symbol) }
                .tag(AVIRAShellTab.projects)

            AVIRAShellCreateView(shell: shell)
                .tabItem { Label(AVIRAShellTab.create.title, systemImage: AVIRAShellTab.create.symbol) }
                .tag(AVIRAShellTab.create)

            AVIRAShellAssetsView()
                .tabItem { Label(AVIRAShellTab.assets.title, systemImage: AVIRAShellTab.assets.symbol) }
                .tag(AVIRAShellTab.assets)

            AVIRAShellProfileView(shell: shell, edgeNav: edgeNav)
                .tabItem { Label(AVIRAShellTab.profile.title, systemImage: AVIRAShellTab.profile.symbol) }
                .tag(AVIRAShellTab.profile)
        }
        .tint(AVIRADesignSystem.accent)
        .onOpenURL { AVIRANativeURLRouter.shared.handle($0) }
        .onAppear { AVIRANativeURLRouter.shared.attachShell(shell) }
        .task {
            await navigateHomeIfAuthenticated()
            if !didAttemptAutoReopen {
                didAttemptAutoReopen = true
                if prefs.reopenLastProjectOnLaunch, let session = prefs.lastOpenedSession {
                    edgeNav.restoreLastSession(session)
                }
            }
        }
        .onChange(of: auth.state) { _ in
            Task {
                await navigateHomeIfAuthenticated()
            }
        }
        .onChange(of: shell.isPhotoEditorPresented) { presented in
            if presented {
                shell.isPhotoEditorPresented = false
                edgeNav.openMode(.photo)
            }
        }
        .onChange(of: shell.isWallpaperEditorPresented) { presented in
            if presented {
                shell.isWallpaperEditorPresented = false
                edgeNav.openMode(.wallpaper)
            }
        }

            if !edgeNav.nav.isWorkspaceActive {
                AVIRACollapsedEdgeDockSlot(edgeNav: edgeNav, background: AVIRADesignSystem.background)
            }
          }

            // Dismiss backdrop for shell-level edge overlays
            if !edgeNav.nav.isWorkspaceActive && edgeNav.nav.activeSurface != .none {
                Color.black.opacity(0.42)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(AVIRADesignSystem.edgeAnimation(reduceMotion: reduceMotion)) {
                            edgeNav.dismissActiveSurface()
                        }
                    }
                    .accessibilityHidden(true)
            }

            // Expanded Studio Drawer / Studio Menu stay overlays on the App Tab Bar shell
            if !edgeNav.nav.isWorkspaceActive {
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
            }
        }
        .preferredColorScheme(prefs.preferredColorScheme)
        .fullScreenCover(
            isPresented: Binding(
                get: { edgeNav.nav.isWorkspaceActive },
                set: { if !$0 { edgeNav.closeWorkspace() } }
            )
        ) {
            AVIRAStudioWorkspaceView(edgeNav: edgeNav, shell: shell)
                .preferredColorScheme(prefs.preferredColorScheme)
        }
        .sheet(isPresented: $edgeNav.isRenderQueuePresented) {
            AVIRARenderQueueSheetView(renderQueue: edgeNav.renderQueue)
                .preferredColorScheme(prefs.preferredColorScheme)
        }
        .sheet(isPresented: $edgeNav.isSearchPresented) {
            AVIRAStudioSearchSheetView(edgeNav: edgeNav, shell: shell)
                .preferredColorScheme(prefs.preferredColorScheme)
        }
    }

    /// After a successful authentication the shell returns home. The request
    /// is consumed once, so a cold-start callback that finished before the
    /// interface appeared still navigates (issue #64 slice 7).
    private func navigateHomeIfAuthenticated() async {
        if await auth.consumeNavigationRequest() {
            shell.selectedTab = .home
        }
    }
}

// MARK: - Home

@MainActor
final class AVIRAShellHomeModel: ObservableObject {
    @Published private(set) var projects: [AVIRADecodedProject] = []
    @Published var errorMessage: String?
    private let store: AVIRAProjectFileStore?

    init() {
        do { store = try AVIRAProjectFileStore() }
        catch { store = nil; errorMessage = error.localizedDescription }
    }

    func reload() async {
        guard let store else { return }
        do {
            projects = try await store.list()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct AVIRAShellHomeView: View {
    @ObservedObject var shell: AVIRAShellModel
    @StateObject private var model = AVIRAShellHomeModel()
    @AppStorage("AVIRAShellLaunchIntroShown") private var launchIntroShown = false

    var body: some View {
        NavigationStack {
            ZStack {
                AVIRADesignSystem.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        hero
                        toolSection
                        recentSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
            .overlay { if !launchIntroShown { launchIntro } }
        }
        .task { await model.reload() }
        .refreshable { await model.reload() }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            AVIRAPrismMark(size: 54)
            Text("MAKE SOMETHING UNMISTAKABLE.")
                .font(AVIRADesignSystem.titleFont)
                .foregroundStyle(AVIRADesignSystem.primaryText)
                .accessibilityIdentifier("home-hero-title")
            Text("Photo, video, and wallpaper tools in one focused studio.")
                .font(AVIRADesignSystem.bodyFont)
                .accessibilityIdentifier("home-hero-subtitle")
                .foregroundStyle(AVIRADesignSystem.secondaryText)
        }
        .padding(.top, 16)
    }

    private var toolSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            AVIRASectionHeader(title: String(localized: "Tools"))
            VStack(spacing: 12) {
                AVIRAShellToolCard(
                    title: "Video projects",
                    detail: "Native timeline projects stored on this device. Create and open them in the Projects tab.",
                    symbol: "film",
                    actionTitle: "Open Projects"
                ) {
                    AVIRADesignSystem.haptic(.medium)
                    shell.selectedTab = .projects
                }
                AVIRAShellToolCard(
                    title: "Photo editor",
                    detail: "Native SwiftUI editor with Core Image adjustments, presets, crop, and save to Photos.",
                    symbol: "photo",
                    actionTitle: "Open Editor"
                ) {
                    AVIRADesignSystem.haptic(.medium)
                    shell.isPhotoEditorPresented = true
                }
                AVIRAShellToolCard(
                    title: "Wallpaper studio",
                    detail: "Native SwiftUI wallpaper renderer with device panel presets, safe zones, and parallax overscan.",
                    symbol: "iphone.gen3",
                    actionTitle: "Open Studio"
                ) {
                    AVIRADesignSystem.haptic(.medium)
                    shell.isWallpaperEditorPresented = true
                }
            }
        }
    }

    @ViewBuilder
    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            AVIRASectionHeader(title: String(localized: "Your projects"))
            if let errorMessage = model.errorMessage {
                AVIRAStatusBanner(kind: .error(errorMessage))
            } else if model.projects.isEmpty {
                AVIRACard {
                    Text("No projects yet. Create one in the Projects tab.")
                        .font(AVIRADesignSystem.bodyFont)
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(model.projects.prefix(3), id: \.stored.document.id) { project in
                        Button {
                            AVIRADesignSystem.haptic(.light)
                            shell.openedProjectID = project.stored.document.id
                            shell.selectedTab = .projects
                        } label: {
                            AVIRACard {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(project.stored.document.title)
                                        .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                        .foregroundStyle(AVIRADesignSystem.primaryText)
                                        .lineLimit(1)
                                    Text(Self.summary(for: project))
                                        .font(AVIRADesignSystem.captionFont)
                                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private static func summary(for project: AVIRADecodedProject) -> String {
        var parts: [String] = []
        if let settings = project.stored.document.settings {
            parts.append("\(settings.canvas.width) × \(settings.canvas.height) · \(settings.frameRate) FPS")
        }
        parts.append("\(project.stored.document.tracks.count) tracks")
        return parts.joined(separator: " · ")
    }

    private var launchIntro: some View {
        ZStack {
            AVIRADesignSystem.background.ignoresSafeArea()
            VStack(spacing: 20) {
                Spacer()
                AVIRAPrismMark(size: 84)
                Text("A.V.I.R.A.")
                    .font(AVIRADesignSystem.titleFont)
                    .foregroundStyle(AVIRADesignSystem.primaryText)
                Text("Adaptive Visual Intelligence for Reactive Artistry.")
                    .font(AVIRADesignSystem.bodyFont)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
                Spacer()
                AVIRAPrimaryButton(title: String(localized: "Continue")) {
                    withAnimation(.easeOut(duration: 0.25)) { launchIntroShown = true }
                }
                .accessibilityIdentifier("launch-intro-continue")
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
        .transition(.opacity)
        .zIndex(10)
    }
}

struct AVIRAShellToolCard: View {
    let title: String
    let detail: String
    let symbol: String
    let actionTitle: String?
    let action: () -> Void

    var body: some View {
        AVIRACard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: symbol)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(AVIRADesignSystem.accent)
                        .frame(width: 42, height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(AVIRADesignSystem.raised)
                        )
                    Text(title.aviraLocalized)
                        .font(AVIRADesignSystem.sectionFont)
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                }
                Text(detail.aviraLocalized)
                    .font(AVIRADesignSystem.captionFont)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                if let actionTitle {
                    AVIRAGhostButton(title: actionTitle, action: action)
                }
            }
        }
    }
}

// MARK: - Projects
// MARK: - Projects

struct AVIRAShellProjectsView: View {
    @ObservedObject var shell: AVIRAShellModel

    var body: some View {
        AVIRANativeProjectsView(onOpenProject: { id in
            shell.openedProjectID = id
        })
        .sheet(item: projectRoute) { route in
            AVIRAShellProjectOverview(projectID: route.id)
        }
    }

    private var projectRoute: Binding<AVIRAShellProjectRoute?> {
        Binding(
            get: { shell.openedProjectID.map { AVIRAShellProjectRoute(id: $0) } },
            set: { shell.openedProjectID = $0?.id }
        )
    }
}

struct AVIRAShellProjectRoute: Identifiable {
    let id: String
}

struct AVIRAShellProjectOverview: View {
    let projectID: String
    @Environment(\.dismiss) private var dismiss
    @State private var project: AVIRADecodedProject?
    @State private var errorMessage: String?
    @State private var showingEditor = false

    var body: some View {
        NavigationStack {
            ZStack {
                AVIRADesignSystem.background.ignoresSafeArea()
                if let project {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            Text(project.stored.document.title)
                                .font(AVIRADesignSystem.sectionFont)
                                .foregroundStyle(AVIRADesignSystem.primaryText)
                            if let settings = project.stored.document.settings {
                                metric("CANVAS", "\(settings.canvas.width) × \(settings.canvas.height)")
                                metric("FRAME RATE", "\(settings.frameRate) FPS")
                            } else {
                                metric("CANVAS", "NOT CONFIGURED")
                                metric("FRAME RATE", "NOT CONFIGURED")
                            }
                            metric("TIMELINE", "\(project.stored.document.tracks.count) TRACKS")
                            metric("MEDIA", "\(project.stored.document.assets.count) ASSETS")
                            Text(project.isReadOnly ? "Future-schema project · read only" : "Native project stored on this device")
                                .font(AVIRADesignSystem.captionFont)
                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                            if !project.isReadOnly {
                                AVIRAPrimaryButton(title: String(localized: "Open in editor")) {
                                    showingEditor = true
                                }
                                .accessibilityHint("Opens the native timeline editor with playback, import, and export.")
                                .accessibilityIdentifier("project-overview-open-editor")
                            }
                        }
                        .padding(22)
                    }
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(AVIRADesignSystem.bodyFont)
                        .foregroundStyle(AVIRADesignSystem.danger)
                        .padding()
                } else {
                    ProgressView().tint(AVIRADesignSystem.accent)
                }
            }
            .navigationTitle("Project Overview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                do {
                    let store = try AVIRAProjectFileStore()
                    project = try await store.load(projectID: projectID)
                    if project == nil { errorMessage = "This project is no longer available." }
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            .fullScreenCover(isPresented: $showingEditor, onDismiss: reloadProject) {
                NavigationStack {
                    AVIRANativeTimelineEditorView(projectID: projectID)
                }
            }
        }
    }

    /// Refreshes the overview metrics after the editor saved changes.
    private func reloadProject() {
        Task {
            do {
                let store = try AVIRAProjectFileStore()
                if let refreshed = try await store.load(projectID: projectID) {
                    project = refreshed
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.aviraLocalized)
                .font(AVIRADesignSystem.captionFont)
                .tracking(1.4)
                .foregroundStyle(AVIRADesignSystem.secondaryText)
            Text(value)
                .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                .foregroundStyle(AVIRADesignSystem.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(AVIRADesignSystem.surface)
        )
    }
}

// MARK: - Create

struct AVIRAShellCreateView: View {
    @ObservedObject var shell: AVIRAShellModel

    var body: some View {
        NavigationStack {
            ZStack {
                AVIRADesignSystem.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(alignment: .leading, spacing: 12) {
                            AVIRASectionHeader(title: String(localized: "Start something"))
                            Text("Create a video project, edit a photo, or render a device wallpaper natively.")
                                .font(AVIRADesignSystem.bodyFont)
                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                        }
                        VStack(spacing: 12) {
                            AVIRAShellToolCard(
                                title: "Video project",
                                detail: "Create a native timeline project with a canvas preset and frame rate, then edit it in the Projects tab.",
                                symbol: "film",
                                actionTitle: "Create in Projects"
                            ) {
                                AVIRADesignSystem.haptic(.medium)
                                shell.selectedTab = .projects
                            }
                            AVIRAShellToolCard(
                                title: "Photo edit",
                                detail: "Native SwiftUI editor with Core Image adjustments, presets, crop, and save to Photos.",
                                symbol: "photo",
                                actionTitle: "Open Editor"
                            ) {
                                AVIRADesignSystem.haptic(.medium)
                                shell.isPhotoEditorPresented = true
                            }
                            AVIRAShellToolCard(
                                title: "Wallpaper",
                                detail: "Native SwiftUI wallpaper renderer with device panel presets, safe zones, and parallax overscan.",
                                symbol: "iphone.gen3",
                                actionTitle: "Open Studio"
                            ) {
                                AVIRADesignSystem.haptic(.medium)
                                shell.isWallpaperEditorPresented = true
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Create")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}

// MARK: - Assets

@MainActor
final class AVIRAShellAssetsModel: ObservableObject {
    @Published private(set) var files: [AVIRAMediaFile] = []
    @Published var errorMessage: String?
    private let store: AVIRAMediaFileStore?

    init() {
        do { store = try AVIRAMediaFileStore() }
        catch { store = nil; errorMessage = error.localizedDescription }
    }

    func reload() async {
        guard let store else { return }
        do { files = try await store.list(); errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }

    func importFiles(_ urls: [URL]) async {
        guard let store else { return }
        var failures: [String] = []
        for url in urls {
            do { try await importFile(url, into: store) }
            catch { failures.append("\(url.lastPathComponent): \(error.localizedDescription)") }
        }
        await reload()
        if !failures.isEmpty { errorMessage = failures.joined(separator: "\n") }
    }

    private func importFile(_ url: URL, into store: AVIRAMediaFileStore) async throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
            ?? UTType(filenameExtension: url.pathExtension)
            ?? .data
        let kind: AVIRAMediaKind
        if type.conforms(to: .image) { kind = .photo }
        else if type.conforms(to: .movie) || type.conforms(to: .video) { kind = .video }
        else if type.conforms(to: .audio) { kind = .audio }
        else { kind = .other }
        _ = try await store.importFile(from: url, kind: kind, preferredName: url.lastPathComponent)
        AVIRADesignSystem.haptic(.light)
    }

    func delete(_ file: AVIRAMediaFile) async {
        guard let store else { return }
        do {
            try await store.delete(identifier: file.id, kind: file.kind, fileExtension: file.fileExtension)
            AVIRADesignSystem.haptic(.medium)
            await reload()
        } catch { errorMessage = error.localizedDescription }
    }
}

struct AVIRAShellAssetsView: View {
    @StateObject private var model = AVIRAShellAssetsModel()
    @State private var showingImporter = false
    @State private var fileToDelete: AVIRAMediaFile?

    var body: some View {
        NavigationStack {
            ZStack {
                AVIRADesignSystem.background.ignoresSafeArea()
                if model.files.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 42, weight: .light))
                            .foregroundStyle(AVIRADesignSystem.accent)
                        Text("Your media, ready to create.")
                            .font(AVIRADesignSystem.sectionFont)
                            .foregroundStyle(AVIRADesignSystem.primaryText)
                        Text("Import photos, videos, and audio. AVIRA stores a durable app-managed copy.")
                            .font(AVIRADesignSystem.captionFont)
                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 300)
                        AVIRAPrimaryButton(title: String(localized: "Import media")) { showingImporter = true }
                            .frame(maxWidth: 240)
                    }
                    .padding(28)
                } else {
                    List {
                        Section {
                            ForEach(model.files, id: \.id) { file in
                                HStack(spacing: 12) {
                                    Image(systemName: Self.icon(for: file.kind))
                                        .foregroundStyle(AVIRADesignSystem.accent)
                                        .frame(width: 36, height: 36)
                                        .background(AVIRADesignSystem.background, in: RoundedRectangle(cornerRadius: 9))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(file.name)
                                            .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                            .foregroundStyle(AVIRADesignSystem.primaryText)
                                            .lineLimit(1)
                                        Text("\(file.kind.rawValue.uppercased()) · \(ByteCountFormatter.string(fromByteCount: file.sizeBytes, countStyle: .file))")
                                            .font(AVIRADesignSystem.captionFont)
                                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                                    }
                                    Spacer()
                                    Button(role: .destructive) { fileToDelete = file } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Delete \(file.name)")
                                }
                                .padding(.vertical, 4)
                                .listRowBackground(AVIRADesignSystem.surface)
                            }
                        } header: {
                            Text("APP-MANAGED MEDIA · \(model.files.count)")
                                .font(AVIRADesignSystem.captionFont)
                                .tracking(1.3)
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Assets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingImporter = true } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(AVIRADesignSystem.accent)
                    }
                    .accessibilityLabel("Import media")
                }
            }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): Task { await model.importFiles(urls) }
                case .failure(let error): model.errorMessage = error.localizedDescription
                }
            }
            .confirmationDialog(
                "Delete this media file?",
                isPresented: Binding(
                    get: { fileToDelete != nil },
                    set: { if !$0 { fileToDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete Media", role: .destructive) {
                    guard let file = fileToDelete else { return }
                    Task { await model.delete(file) }
                    fileToDelete = nil
                }
                Button("Cancel", role: .cancel) { fileToDelete = nil }
            } message: {
                Text("Only AVIRA's app-managed copy is deleted. The original remains unchanged.")
            }
            .alert("Assets", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { model.errorMessage = nil }
            } message: {
                Text(model.errorMessage ?? "")
            }
            .task { await model.reload() }
            .refreshable { await model.reload() }
        }
    }

    private static func icon(for kind: AVIRAMediaKind) -> String {
        switch kind {
        case .photo: return "photo"
        case .video: return "video"
        case .audio: return "waveform"
        case .other: return "doc"
        }
    }
}

// MARK: - Profile & Settings

struct AVIRAShellProfileView: View {
    @ObservedObject var shell: AVIRAShellModel
    @ObservedObject var edgeNav: AVIRAEdgeNavigationController
    @ObservedObject private var auth = AVIRAOAuthService.shared
    @ObservedObject private var prefs = AVIRAAppPreferences.shared
    @Environment(\.openURL) private var openURL
    @State private var showingResetConfirmation = false
    @State private var settingsNotice: String?

    private var versionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return String(localized: "Version \(version) (\(build))")
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AVIRADesignSystem.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(alignment: .leading, spacing: 12) {
                            AVIRAPrismMark(size: 54)
                            Text("A.V.I.R.A. Creative Studio")
                                .font(AVIRADesignSystem.sectionFont)
                                .foregroundStyle(AVIRADesignSystem.primaryText)
                                .accessibilityIdentifier("settings-app-title")
                            Text(versionLabel)
                                .font(AVIRADesignSystem.captionFont)
                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                        }

                        if let settingsNotice {
                            AVIRAStatusBanner(kind: .success(settingsNotice))
                                .accessibilityIdentifier("settings-notice-banner")
                        }

                        // MARK: Language
                        VStack(alignment: .leading, spacing: 12) {
                            AVIRASectionHeader(title: String(localized: "Language"))
                            AVIRACard {
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(String(localized: "App Language"))
                                                .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                                .foregroundStyle(AVIRADesignSystem.primaryText)
                                            Text(AVIRASupportedLocalization.currentLanguageDisplayName())
                                                .font(AVIRADesignSystem.captionFont)
                                                .foregroundStyle(AVIRADesignSystem.accent)
                                                .accessibilityIdentifier("settings-current-language-label")
                                        }
                                        Spacer()
                                        Image(systemName: "globe")
                                            .font(.title3)
                                            .foregroundStyle(AVIRADesignSystem.accent)
                                            .accessibilityHidden(true)
                                    }
                                    Text(String(localized: "A.V.I.R.A. follows your iOS system language by default. You can choose a per-app language in iOS Settings."))
                                        .font(AVIRADesignSystem.captionFont)
                                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .accessibilityIdentifier("settings-language-description")
                                    AVIRAGhostButton(title: String(localized: "Change Language in iOS Settings")) {
                                        if let url = URL(string: UIApplication.openSettingsURLString) {
                                            openURL(url)
                                        }
                                    }
                                    .accessibilityIdentifier("settings-open-ios-language")
                                }
                            }
                        }

                        // MARK: Appearance & Haptics
                        VStack(alignment: .leading, spacing: 12) {
                            AVIRASectionHeader(title: String(localized: "Appearance & Feedback"))
                            AVIRACard {
                                VStack(alignment: .leading, spacing: 16) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(String(localized: "Appearance"))
                                            .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                            .foregroundStyle(AVIRADesignSystem.primaryText)
                                        Picker(String(localized: "Appearance"), selection: $prefs.appearance) {
                                            ForEach(AVIRAAppearancePreference.allCases) { option in
                                                Text(option.localizedTitle).tag(option)
                                            }
                                        }
                                        .pickerStyle(.segmented)
                                        .accessibilityIdentifier("settings-appearance-picker")
                                    }

                                    Divider().overlay(AVIRADesignSystem.divider)

                                    Toggle(isOn: $prefs.hapticsEnabled) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(String(localized: "Haptic feedback"))
                                                .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                                .foregroundStyle(AVIRADesignSystem.primaryText)
                                            Text(String(localized: "Tactile feedback across tools, gestures, and exports."))
                                                .font(AVIRADesignSystem.captionFont)
                                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        }
                                    }
                                    .tint(AVIRADesignSystem.accent)
                                    .accessibilityIdentifier("settings-haptics-toggle")
                                }
                            }
                        }

                        // MARK: Export Defaults
                        VStack(alignment: .leading, spacing: 12) {
                            AVIRASectionHeader(title: String(localized: "Export Defaults"))
                            AVIRACard {
                                VStack(alignment: .leading, spacing: 16) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(String(localized: "Default Format"))
                                            .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                            .foregroundStyle(AVIRADesignSystem.primaryText)
                                        Picker(String(localized: "Default Format"), selection: $prefs.exportFormat) {
                                            ForEach(AVIRAExportFormatPreference.supportedFormats) { fmt in
                                                Text(fmt.displayName).tag(fmt)
                                            }
                                        }
                                        .pickerStyle(.segmented)
                                        .accessibilityIdentifier("settings-export-format-picker")
                                    }

                                    if prefs.exportFormat != .png {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack {
                                                Text(String(localized: "Quality"))
                                                    .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                                    .foregroundStyle(AVIRADesignSystem.primaryText)
                                                Spacer()
                                                Text(AVIRAFormatters.percentage(prefs.exportQuality))
                                                    .font(AVIRADesignSystem.captionFont)
                                                    .foregroundStyle(AVIRADesignSystem.accent)
                                                    .monospacedDigit()
                                            }
                                            Slider(value: $prefs.exportQuality, in: 0.5...1.0, step: 0.05)
                                                .tint(AVIRADesignSystem.accent)
                                                .accessibilityIdentifier("settings-export-quality-slider")
                                        }
                                    }

                                    Divider().overlay(AVIRADesignSystem.divider)

                                    Toggle(isOn: $prefs.autoSaveToPhotos) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(String(localized: "Save to Photos automatically"))
                                                .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                                .foregroundStyle(AVIRADesignSystem.primaryText)
                                            Text(String(localized: "Also save exported images to your iOS Photo Library."))
                                                .font(AVIRADesignSystem.captionFont)
                                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        }
                                    }
                                    .tint(AVIRADesignSystem.accent)
                                    .accessibilityIdentifier("settings-autosave-photos-toggle")
                                }
                            }
                        }

                        // MARK: Workspace & Recent Projects
                        VStack(alignment: .leading, spacing: 12) {
                            AVIRASectionHeader(title: String(localized: "Workspace"))
                            AVIRACard {
                                VStack(alignment: .leading, spacing: 16) {
                                    Toggle(isOn: $prefs.reopenLastProjectOnLaunch) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(String(localized: "Reopen last project on launch"))
                                                .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                                .foregroundStyle(AVIRADesignSystem.primaryText)
                                            Text(String(localized: "Automatically restore your last active mode and project."))
                                                .font(AVIRADesignSystem.captionFont)
                                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        }
                                    }
                                    .tint(AVIRADesignSystem.accent)
                                    .accessibilityIdentifier("settings-reopen-last-project-toggle")

                                    if !prefs.recentProjects.isEmpty {
                                        Divider().overlay(AVIRADesignSystem.divider)
                                        VStack(alignment: .leading, spacing: 8) {
                                            Text(String(localized: "Recent Projects"))
                                                .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                                .foregroundStyle(AVIRADesignSystem.primaryText)
                                            ForEach(prefs.recentProjects) { recent in
                                                Button {
                                                    AVIRADesignSystem.haptic(.light)
                                                    edgeNav.openRecentProject(recent)
                                                } label: {
                                                    HStack(spacing: 10) {
                                                        Image(systemName: recent.mode.symbolName)
                                                            .foregroundStyle(AVIRADesignSystem.accent)
                                                            .frame(width: 24)
                                                        VStack(alignment: .leading, spacing: 2) {
                                                            Text(recent.title)
                                                                .font(AVIRADesignSystem.bodyFont.weight(.medium))
                                                                .foregroundStyle(AVIRADesignSystem.primaryText)
                                                                .lineLimit(1)
                                                            Text("\(recent.mode.localizedDisplayName) · \(AVIRAFormatters.shortDate(recent.lastOpenedAt))")
                                                                .font(AVIRADesignSystem.captionFont)
                                                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                                                                .lineLimit(1)
                                                        }
                                                        Spacer()
                                                        Image(systemName: "chevron.forward")
                                                            .font(.caption.weight(.semibold))
                                                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                                                    }
                                                    .padding(.vertical, 6)
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityIdentifier("settings-recent-project-\(recent.id)")
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // MARK: Account
                        VStack(alignment: .leading, spacing: 12) {
                            AVIRASectionHeader(title: String(localized: "Account"))
                            AVIRACard {
                                VStack(alignment: .leading, spacing: 12) {
                                    if auth.isSigningIn {
                                        HStack(spacing: 10) {
                                            ProgressView().tint(AVIRADesignSystem.accent)
                                            Text(String(localized: "Completing sign in..."))
                                                .font(AVIRADesignSystem.bodyFont)
                                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        }
                                    } else if auth.isSignedIn {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(auth.currentUser?.name ?? auth.currentUser?.openId ?? String(localized: "Signed in"))
                                                .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                                .foregroundStyle(AVIRADesignSystem.primaryText)
                                            if let email = auth.currentUser?.email {
                                                Text(email)
                                                    .font(AVIRADesignSystem.captionFont)
                                                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                                            }
                                        }
                                        AVIRAGhostButton(title: String(localized: "Sign out")) {
                                            auth.signOut()
                                        }
                                    } else {
                                        Text(String(localized: "Sign in with your Manus account to use your studio session on this device."))
                                            .font(AVIRADesignSystem.captionFont)
                                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        AVIRAPrimaryButton(title: String(localized: "Sign in")) {
                                            auth.startSignIn()
                                        }
                                    }
                                    if let message = auth.lastErrorMessage {
                                        AVIRAStatusBanner(kind: .error(message))
                                    }
                                }
                            }
                        }

                        // MARK: Studio & Reset
                        VStack(alignment: .leading, spacing: 12) {
                            AVIRASectionHeader(title: String(localized: "Studio"))
                            VStack(spacing: 12) {
                                Button {
                                    AVIRADesignSystem.haptic(.light)
                                    shell.isVectraPresented = true
                                } label: {
                                    AVIRACard {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text("Vectra")
                                                    .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                                    .foregroundStyle(AVIRADesignSystem.primaryText)
                                                Text(String(localized: "The intelligence layer of the studio."))
                                                    .font(AVIRADesignSystem.captionFont)
                                                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.forward")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)

                                AVIRACard {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text(String(localized: "Reset"))
                                            .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                            .foregroundStyle(AVIRADesignSystem.primaryText)
                                        Text(String(localized: "Restore default tips or settings without affecting your saved projects."))
                                            .font(AVIRADesignSystem.captionFont)
                                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        HStack(spacing: 10) {
                                            AVIRAGhostButton(title: String(localized: "Reset Tips")) {
                                                prefs.resetTips()
                                                settingsNotice = String(localized: "Tips reset to defaults.")
                                            }
                                            .accessibilityIdentifier("settings-reset-tips-button")

                                            AVIRAGhostButton(title: String(localized: "Reset Settings")) {
                                                showingResetConfirmation = true
                                            }
                                            .accessibilityIdentifier("settings-reset-settings-button")
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle(String(localized: "Profile"))
            .navigationBarTitleDisplayMode(.large)
            .alert(String(localized: "Reset Settings?"), isPresented: $showingResetConfirmation) {
                Button(String(localized: "Cancel"), role: .cancel) {}
                Button(String(localized: "Reset Settings"), role: .destructive) {
                    prefs.resetSettings()
                    settingsNotice = String(localized: "Settings restored to defaults. Your projects were not modified.")
                }
            } message: {
                Text(String(localized: "This restores Appearance, Haptics, Export defaults, and Tips to their defaults without touching your projects."))
            }
        }
        .sheet(isPresented: $shell.isVectraPresented) {
            AVIRAShellVectraView()
                .preferredColorScheme(prefs.preferredColorScheme)
        }
    }
}

struct AVIRAShellVectraView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AVIRADesignSystem.background.ignoresSafeArea()
            VStack(spacing: 20) {
                Spacer()
                AVIRAPrismMark(size: 84)
                Text("VECTRA")
                    .font(AVIRADesignSystem.titleFont)
                    .foregroundStyle(AVIRADesignSystem.primaryText)
                Text(String(localized: "Vectra is the intelligence layer of A.V.I.R.A. It will bring assisted creation to the native studio in a later migration slice."))
                    .font(AVIRADesignSystem.bodyFont)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                Spacer()
                AVIRAGhostButton(title: String(localized: "Close")) { dismiss() }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
            }
        }
    }
}

#Preview {
    AVIRAShellView()
}
