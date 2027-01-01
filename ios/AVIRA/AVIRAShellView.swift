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
        case .home: return "Home"
        case .projects: return "Projects"
        case .create: return "Create"
        case .assets: return "Assets"
        case .profile: return "Profile"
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public var body: some View {
        ZStack {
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

            AVIRAShellProfileView(shell: shell)
                .tabItem { Label(AVIRAShellTab.profile.title, systemImage: AVIRAShellTab.profile.symbol) }
                .tag(AVIRAShellTab.profile)
        }
        .tint(AVIRADesignSystem.accent)
        .preferredColorScheme(.dark)
        .onOpenURL { AVIRANativeURLRouter.shared.handle($0) }
        .onAppear { AVIRANativeURLRouter.shared.attachShell(shell) }
        .task {
            await navigateHomeIfAuthenticated()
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

            // Edge Mode Dock / Studio Drawer / Studio Menu mounted on the App Tab Bar shell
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
                    } else {
                        AVIRAEdgeModeDockView(edgeNav: edgeNav)
                            .padding(.trailing, 6)
                    }
                }
            }
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { edgeNav.nav.isWorkspaceActive },
                set: { if !$0 { edgeNav.closeWorkspace() } }
            )
        ) {
            AVIRAStudioWorkspaceView(edgeNav: edgeNav, shell: shell)
        }
        .sheet(isPresented: $edgeNav.isRenderQueuePresented) {
            AVIRARenderQueueSheetView(renderQueue: edgeNav.renderQueue)
        }
        .sheet(isPresented: $edgeNav.isSearchPresented) {
            AVIRAStudioSearchSheetView(edgeNav: edgeNav, shell: shell)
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
            Text("Photo, video, and wallpaper tools in one focused studio.")
                .font(AVIRADesignSystem.bodyFont)
                .foregroundStyle(AVIRADesignSystem.secondaryText)
        }
        .padding(.top, 16)
    }

    private var toolSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            AVIRASectionHeader(title: "Tools")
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
            AVIRASectionHeader(title: "Your projects")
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
                AVIRAPrimaryButton(title: "Continue") {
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
                    Text(title)
                        .font(AVIRADesignSystem.sectionFont)
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                }
                Text(detail)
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
                                AVIRAPrimaryButton(title: "Open in editor") {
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
            Text(title)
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
                            AVIRASectionHeader(title: "Start something")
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
                        AVIRAPrimaryButton(title: "Import media") { showingImporter = true }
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

// MARK: - Profile

struct AVIRAShellProfileView: View {
    @ObservedObject var shell: AVIRAShellModel
    @ObservedObject private var auth = AVIRAOAuthService.shared

    private var versionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "Version \(version) (\(build))"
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
                            Text(versionLabel)
                                .font(AVIRADesignSystem.captionFont)
                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            AVIRASectionHeader(title: "Account")
                            AVIRACard {
                                VStack(alignment: .leading, spacing: 12) {
                                    if auth.isSigningIn {
                                        HStack(spacing: 10) {
                                            ProgressView().tint(AVIRADesignSystem.accent)
                                            Text("Completing sign in...")
                                                .font(AVIRADesignSystem.bodyFont)
                                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        }
                                    } else if auth.isSignedIn {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(auth.currentUser?.name ?? auth.currentUser?.openId ?? "Signed in")
                                                .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                                .foregroundStyle(AVIRADesignSystem.primaryText)
                                            if let email = auth.currentUser?.email {
                                                Text(email)
                                                    .font(AVIRADesignSystem.captionFont)
                                                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                                            }
                                        }
                                        AVIRAGhostButton(title: "Sign out") {
                                            auth.signOut()
                                        }
                                    } else {
                                        Text("Sign in with your Manus account to use your studio session on this device.")
                                            .font(AVIRADesignSystem.captionFont)
                                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        AVIRAPrimaryButton(title: "Sign in") {
                                            auth.startSignIn()
                                        }
                                    }
                                    if let message = auth.lastErrorMessage {
                                        AVIRAStatusBanner(kind: .error(message))
                                    }
                                }
                            }
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            AVIRASectionHeader(title: "Studio")
                            VStack(spacing: 12) {
                                NavigationLink {
                                    AVIRAShellFeedbackSettingsView()
                                } label: {
                                    AVIRACard {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text("Feedback and interaction")
                                                    .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                                    .foregroundStyle(AVIRADesignSystem.primaryText)
                                                Text("Haptics for every native surface.")
                                                    .font(AVIRADesignSystem.captionFont)
                                                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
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
                                                Text("The intelligence layer of the studio.")
                                                    .font(AVIRADesignSystem.captionFont)
                                                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.large)
        }
        .sheet(isPresented: $shell.isVectraPresented) {
            AVIRAShellVectraView()
        }
    }
}

struct AVIRAShellFeedbackSettingsView: View {
    @AppStorage("AVIRAHapticsEnabled") private var hapticsEnabled = true

    var body: some View {
        ZStack {
            AVIRADesignSystem.background.ignoresSafeArea()
            List {
                Section {
                    Toggle(isOn: $hapticsEnabled) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Haptic feedback")
                                .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                                .foregroundStyle(AVIRADesignSystem.primaryText)
                            Text("Light impact feedback when you create, import, and delete.")
                                .font(AVIRADesignSystem.captionFont)
                                .foregroundStyle(AVIRADesignSystem.secondaryText)
                        }
                    }
                    .tint(AVIRADesignSystem.accent)
                    .listRowBackground(AVIRADesignSystem.surface)
                } footer: {
                    Text("Applies to every surface of the native shell.")
                        .font(AVIRADesignSystem.captionFont)
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Feedback")
        .navigationBarTitleDisplayMode(.inline)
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
                Text("Vectra is the intelligence layer of A.V.I.R.A. It will bring assisted creation to the native studio in a later migration slice.")
                    .font(AVIRADesignSystem.bodyFont)
                    .foregroundStyle(AVIRADesignSystem.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                Spacer()
                AVIRAGhostButton(title: "Close") { dismiss() }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
            }
        }
        .preferredColorScheme(.dark)
    }
}

#Preview {
    AVIRAShellView()
}
