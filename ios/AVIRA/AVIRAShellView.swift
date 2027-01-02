import SwiftUI
import UniformTypeIdentifiers
import PhotosUI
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

    var symbol: AVIRASymbol {
        switch self {
        case .home: return .navigationHome
        case .projects: return .navigationProjects
        case .create: return .navigationCreate
        case .assets: return .navigationAssets
        case .profile: return .navigationProfile
        }
    }
}

// MARK: - Media Job Center

@MainActor
final class AVIRAMediaJobCenter: ObservableObject {
    static let shared = AVIRAMediaJobCenter()

    @Published private(set) var jobs: [AVIRAMediaJobSnapshot] = []

    private let queue = AVIRAMediaJobQueue()
    private let fileStore = AVIRAMediaJobFileStore()

    private init() {
        Task {
            await queue.setOnChange { [weak self] snapshots in
                Task { @MainActor in
                    self?.jobs = snapshots
                    try? self?.fileStore.save(snapshots)
                }
            }
            let restorable = fileStore.loadRestorable()
            await queue.restore(restorable)
        }
    }

    private func makeProxyRunner(for file: AVIRAMediaFile, store: AVIRAMediaFileStore) -> AVIRAMediaJobQueue.Runner {
        { [weak self] context in
            guard let self else { return }
            context.setPhase(.preparing)
            context.setPhase(.processing)

            let proxyEngine = AVIRAProxyEngine(cacheDirectory: store.storageRootURL.appendingPathComponent("proxies", isDirectory: true))
            let preset = AVIRAProxyPreset.light

            do {
                let record = try await proxyEngine.generate(
                    assetID: file.id,
                    sourceURL: file.url,
                    preset: preset,
                    onProgress: { p in context.report(p) }
                )
                context.report(1.0)
                _ = record
            } catch is CancellationError {
                throw AVIRAMediaJobError.cancelled
            } catch let error as AVIRAProxyError {
                throw AVIRAMediaJobError.failed(code: .nativeProxyFailed, message: error.localizedDescription)
            } catch {
                throw AVIRAMediaJobError.failed(code: .nativeProxyFailed, message: error.localizedDescription)
            }
        }
    }

    func enqueueProxy(for file: AVIRAMediaFile, store: AVIRAMediaFileStore) {
        let dedupeKey = "proxy:\(file.id)"
        let descriptor = AVIRAMediaJobDescriptor(
            assetID: file.id,
            name: file.name,
            dedupeKey: dedupeKey
        )
        let runner = makeProxyRunner(for: file, store: store)
        Task {
            _ = await queue.enqueue(kind: .proxy, descriptor: descriptor, run: runner)
        }
    }

    func enqueueVideoExport(
        projectID: String,
        projectTitle: String,
        document: AVIRATimelineDocument,
        resolver: AVIRAEditorMediaResolver,
        request: AVIRAExportRequest,
        engine: AVIRAExportEngine,
        onProgress: @escaping @MainActor (Double) -> Void,
        onFinished: @escaping @MainActor (Result<URL, Error>) -> Void
    ) async -> String {
        let dedupeKey = "export:\(projectID)"
        let fileExtension = request.codec == .hevc ? "mov" : "mp4"
        let outputURL = request.destinationDirectory.appendingPathComponent("\(request.fileName).\(fileExtension)")
        let descriptor = AVIRAMediaJobDescriptor(
            name: projectTitle,
            projectID: projectID,
            dedupeKey: dedupeKey,
            outputPath: outputURL.path
        )
        let runner: AVIRAMediaJobQueue.Runner = { [weak self] context in
            guard let self else { return }
            context.setPhase(.preparing)
            context.setPhase(.processing)

            do {
                let plan = try await engine.makePlan(document: document, resolver: resolver, request: request)
                try Task.checkCancellation()
                context.report(0)

                let url = try await engine.export(plan: plan, onProgress: { progress in
                    Task { @MainActor in onProgress(progress) }
                    context.report(progress)
                })
                context.report(1.0)
                await MainActor.run { onFinished(.success(url)) }
            } catch is CancellationError {
                await MainActor.run { onFinished(.failure(AVIRAMediaJobError.cancelled)) }
                throw AVIRAMediaJobError.cancelled
            } catch let error as AVIRAExportError {
                await MainActor.run { onFinished(.failure(error)) }
                throw AVIRAMediaJobError.failed(code: .nativeExportFailed, message: error.localizedDescription)
            } catch {
                await MainActor.run { onFinished(.failure(error)) }
                throw AVIRAMediaJobError.failed(code: .unknown, message: error.localizedDescription)
            }
        }
        let snapshot = await queue.enqueue(kind: .export, descriptor: descriptor, run: runner)
        return snapshot.id
    }

    func cancel(jobID: String) {
        Task { await queue.cancel(id: jobID) }
    }

    func retry(job: AVIRAMediaJobSnapshot) {
        guard job.kind == .proxy, let assetID = job.descriptor.assetID else { return }
        Task { [weak self] in
            guard let self, let store = try? AVIRAMediaFileStore() else { return }
            let files = (try? await store.list()) ?? []
            guard let file = files.first(where: { $0.id == assetID }) else { return }
            let runner = makeProxyRunner(for: file, store: store)
            _ = await queue.retry(id: job.id, run: runner)
        }
    }

    func pruneCompleted() {
        Task { await queue.pruneCompleted() }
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
    @ObservedObject private var auth = AVIRAOAuthService.shared

    public init() {}

    public var body: some View {
        if AVIRASymbolDiagnosticsView.isEnabled {
            // Development-only iconography audit screen, launched with
            // -AVIRASymbolDiagnostics; the simulator UI test drives it.
            AVIRASymbolDiagnosticsView()
        } else {
            shellBody
        }
    }

    private var shellBody: some View {
        TabView(selection: $shell.selectedTab) {
            AVIRAShellHomeView(shell: shell)
                .tabItem { Label(AVIRAShellTab.home.title, systemImage: AVIRAShellTab.home.symbol.symbolName) }
                .tag(AVIRAShellTab.home)

            AVIRAShellProjectsView(shell: shell)
                .tabItem { Label(AVIRAShellTab.projects.title, systemImage: AVIRAShellTab.projects.symbol.symbolName) }
                .tag(AVIRAShellTab.projects)

            AVIRAShellCreateView(shell: shell)
                .tabItem { Label(AVIRAShellTab.create.title, systemImage: AVIRAShellTab.create.symbol.symbolName) }
                .tag(AVIRAShellTab.create)

            AVIRAShellAssetsView()
                .tabItem { Label(AVIRAShellTab.assets.title, systemImage: AVIRAShellTab.assets.symbol.symbolName) }
                .tag(AVIRAShellTab.assets)

            AVIRAShellProfileView(shell: shell)
                .tabItem { Label(AVIRAShellTab.profile.title, systemImage: AVIRAShellTab.profile.symbol.symbolName) }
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
        .fullScreenCover(isPresented: $shell.isPhotoEditorPresented) {
            AVIRAPhotoEditorView()
        }
        .fullScreenCover(isPresented: $shell.isWallpaperEditorPresented) {
            AVIRAWallpaperEditorView()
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
                    symbol: .toolVideoProjects,
                    actionTitle: "Open Projects"
                ) {
                    AVIRADesignSystem.haptic(.medium)
                    shell.selectedTab = .projects
                }
                AVIRAShellToolCard(
                    title: "Photo editor",
                    detail: "Native SwiftUI editor with Core Image adjustments, presets, crop, and save to Photos.",
                    symbol: .toolPhotoEditor,
                    actionTitle: "Open Editor"
                ) {
                    AVIRADesignSystem.haptic(.medium)
                    shell.isPhotoEditorPresented = true
                }
                AVIRAShellToolCard(
                    title: "Wallpaper studio",
                    detail: "Native SwiftUI wallpaper renderer with device panel presets, safe zones, and parallax overscan.",
                    symbol: .toolWallpaperStudio,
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
    let symbol: AVIRASymbol
    let actionTitle: String?
    let action: () -> Void

    var body: some View {
        AVIRACard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    AVIRASymbolView(symbol: symbol, size: 20, weight: .medium, tint: AVIRADesignSystem.accent)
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
                                symbol: .toolVideoProjects,
                                actionTitle: "Create in Projects"
                            ) {
                                AVIRADesignSystem.haptic(.medium)
                                shell.selectedTab = .projects
                            }
                            AVIRAShellToolCard(
                                title: "Photo edit",
                                detail: "Native SwiftUI editor with Core Image adjustments, presets, crop, and save to Photos.",
                                symbol: .toolPhotoEditor,
                                actionTitle: "Open Editor"
                            ) {
                                AVIRADesignSystem.haptic(.medium)
                                shell.isPhotoEditorPresented = true
                            }
                            AVIRAShellToolCard(
                                title: "Wallpaper",
                                detail: "Native SwiftUI wallpaper renderer with device panel presets, safe zones, and parallax overscan.",
                                symbol: .toolWallpaperStudio,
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
    @ObservedObject private var jobCenter = AVIRAMediaJobCenter.shared
    @State private var showingImporter = false
    @State private var showingPhotoPicker = false
    @State private var photoPickerItems: [PhotosPickerItem] = []
    @State private var fileToDelete: AVIRAMediaFile?
    @State private var jobToCancel: AVIRAMediaJobSnapshot?
    @State private var jobToRetry: AVIRAMediaJobSnapshot?
    @State private var showingClearCompleted = false

    var body: some View {
        NavigationStack {
            ZStack {
                AVIRADesignSystem.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 20) {
                        mediaJobsSection

                        if model.files.isEmpty {
                            emptyAssetsView
                        } else {
                            assetsListView
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Assets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button { showingImporter = true } label: {
                            Label("Import from Files", systemImage: AVIRASymbol.actionImportFromFiles.symbolName)
                        }
                        Button { showingPhotoPicker = true } label: {
                            Label("Import from Photos", systemImage: AVIRASymbol.actionImportFromPhotos.symbolName)
                        }
                    } label: {
                        Image(systemName: AVIRASymbol.actionCreate.symbolName)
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
            .photosPicker(isPresented: $showingPhotoPicker, selection: $photoPickerItems, matching: .any(of: [.images, .videos, .livePhotos]))
            .onChange(of: photoPickerItems) { newItems in
                guard !newItems.isEmpty else { return }
                Task { await importPhotoPickerItems(newItems) }
                photoPickerItems = []
            }
            .refreshable { await model.reload() }
            .modifier(AVIRAAssetsDialogsModifier(
                model: model,
                jobCenter: jobCenter,
                fileToDelete: $fileToDelete,
                jobToCancel: $jobToCancel,
                jobToRetry: $jobToRetry,
                showingClearCompleted: $showingClearCompleted
            ))
        }
    }

    private var mediaJobsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                AVIRASectionHeader(title: "Media Jobs")
                Spacer()
                if jobCenter.jobs.contains(where: { $0.state.isTerminal }) {
                    Button("Clear Completed") { showingClearCompleted = true }
                        .font(AVIRADesignSystem.captionFont)
                        .foregroundStyle(AVIRADesignSystem.accent)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("assets-media-jobs-section")

            let activeJobs = jobCenter.jobs.filter { $0.state.isActive }
            let recentTerminalJobs = jobCenter.jobs.filter { $0.state.isTerminal }.prefix(5)

            if jobCenter.jobs.isEmpty {
                VStack(spacing: 10) {
                    AVIRASymbolView(symbol: .jobQueueIdle, size: 32, weight: .light, tint: AVIRADesignSystem.secondaryText)
                    Text("No media jobs")
                        .font(AVIRADesignSystem.bodyFont)
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                    Text("Proxy generation and exports will appear here.")
                        .font(AVIRADesignSystem.captionFont)
                        .foregroundStyle(AVIRADesignSystem.secondaryText.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AVIRADesignSystem.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(AVIRADesignSystem.border, lineWidth: 1)
                        )
                )
            } else {
                VStack(spacing: 10) {
                    ForEach(activeJobs) { job in
                        MediaJobRow(job: job, onCancel: { jobToCancel = job })
                    }
                    ForEach(recentTerminalJobs) { job in
                        MediaJobRow(job: job, onRetry: job.state == .failed && job.kind == .proxy ? { jobToRetry = job } : nil)
                    }
                }
            }
        }
    }

    private var emptyAssetsView: some View {
        VStack(spacing: 16) {
            AVIRASymbolView(symbol: .assetsEmptyHero, size: 42, weight: .light, tint: AVIRADesignSystem.accent)
            Text("Your media, ready to create.")
                .font(AVIRADesignSystem.sectionFont)
                .foregroundStyle(AVIRADesignSystem.primaryText)
            Text("Import photos, videos, and audio. AVIRA stores a durable app-managed copy.")
                .font(AVIRADesignSystem.captionFont)
                .foregroundStyle(AVIRADesignSystem.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            HStack(spacing: 12) {
                AVIRAPrimaryButton(title: "Import from Files") { showingImporter = true }
                AVIRAPrimaryButton(title: "Import from Photos") { showingPhotoPicker = true }
            }
            .frame(maxWidth: 300)
        }
        .padding(28)
    }

    private var assetsListView: some View {
        List {
            Section {
                ForEach(model.files, id: \.id) { file in
                    HStack(spacing: 12) {
                        AVIRASymbolView(
                            symbol: Self.icon(for: file.kind),
                            size: 17,
                            weight: .regular,
                            tint: AVIRADesignSystem.accent
                        )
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
                        if file.kind == .video {
                            Button("Proxy") {
                                if let store = try? AVIRAMediaFileStore() {
                                    AVIRAMediaJobCenter.shared.enqueueProxy(for: file, store: store)
                                } else {
                                    model.errorMessage = "Failed to access media store."
                                }
                            }
                            .font(AVIRADesignSystem.captionFont.weight(.medium))
                            .foregroundStyle(AVIRADesignSystem.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(AVIRADesignSystem.accent.opacity(0.15))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(AVIRADesignSystem.accent.opacity(0.4), lineWidth: 1)
                                    )
                            )
                            .accessibilityLabel("Generate proxy for \(file.name)")
                        }
                        Button(role: .destructive) { fileToDelete = file } label: {
                            Image(systemName: AVIRASymbol.actionDelete.symbolName)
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
        .frame(minHeight: 300)
    }

    private func importPhotoPickerItems(_ items: [PhotosPickerItem]) async {
        guard let store = try? AVIRAMediaFileStore() else { return }
        var failures: [String] = []
        for item in items {
            do {
                let kind: AVIRAMediaKind
                if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) || $0.conforms(to: .video) }) {
                    kind = .video
                } else if item.supportedContentTypes.contains(where: { $0.conforms(to: .audio) }) {
                    kind = .audio
                } else if item.supportedContentTypes.contains(where: { $0.conforms(to: .image) }) {
                    kind = .photo
                } else {
                    kind = .other
                }
                let data = try await item.loadTransferable(type: Data.self)
                guard let data else { continue }
                let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(kind == .video ? "mov" : kind == .audio ? "m4a" : "jpg")")
                try data.write(to: tempURL)
                defer { try? FileManager.default.removeItem(at: tempURL) }
                _ = try await store.importFile(from: tempURL, kind: kind, preferredName: item.itemIdentifier ?? "Imported")
                AVIRADesignSystem.haptic(.light)
            } catch {
                failures.append("\(item.itemIdentifier ?? "Item"): \(error.localizedDescription)")
            }
        }
        await model.reload()
        if !failures.isEmpty { model.errorMessage = failures.joined(separator: "\n") }
    }

    private static func icon(for kind: AVIRAMediaKind) -> AVIRASymbol {
        switch kind {
        case .photo: return .mediaKindPhoto
        case .video: return .mediaKindVideo
        case .audio: return .mediaKindAudio
        case .other: return .mediaKindDocument
        }
    }
}

private struct AVIRAAssetsDialogsModifier: ViewModifier {
    @ObservedObject var model: AVIRAShellAssetsModel
    @ObservedObject var jobCenter: AVIRAMediaJobCenter
    @Binding var fileToDelete: AVIRAMediaFile?
    @Binding var jobToCancel: AVIRAMediaJobSnapshot?
    @Binding var jobToRetry: AVIRAMediaJobSnapshot?
    @Binding var showingClearCompleted: Bool

    func body(content: Content) -> some View {
        content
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
            .confirmationDialog(
                "Cancel this job?",
                isPresented: Binding(
                    get: { jobToCancel != nil },
                    set: { if !$0 { jobToCancel = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Cancel Job", role: .destructive) {
                    guard let job = jobToCancel else { return }
                    jobCenter.cancel(jobID: job.id)
                    jobToCancel = nil
                }
                Button("Cancel", role: .cancel) { jobToCancel = nil }
            } message: {
                Text("The job will be cancelled and cleaned up.")
            }
            .confirmationDialog(
                "Retry this job?",
                isPresented: Binding(
                    get: { jobToRetry != nil },
                    set: { if !$0 { jobToRetry = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Retry Job") {
                    guard let job = jobToRetry else { return }
                    jobCenter.retry(job: job)
                    jobToRetry = nil
                }
                Button("Cancel", role: .cancel) { jobToRetry = nil }
            } message: {
                Text("The job will be queued again.")
            }
            .confirmationDialog(
                "Clear all completed jobs?",
                isPresented: $showingClearCompleted,
                titleVisibility: .visible
            ) {
                Button("Clear Completed", role: .destructive) {
                    jobCenter.pruneCompleted()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Completed, cancelled, and failed jobs will be removed from the list.")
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
    }
}


private struct MediaJobRow: View {
    let job: AVIRAMediaJobSnapshot
    let onCancel: (() -> Void)?
    let onRetry: (() -> Void)?

    init(job: AVIRAMediaJobSnapshot, onCancel: (() -> Void)? = nil, onRetry: (() -> Void)? = nil) {
        self.job = job
        self.onCancel = onCancel
        self.onRetry = onRetry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                AVIRASymbolView(symbol: kindSymbol, size: 16, weight: .medium, tint: kindColor)
                    .frame(width: 28, height: 28)
                    .background(kindColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.descriptor.name ?? job.kind.rawValue.capitalized)
                        .font(AVIRADesignSystem.bodyFont.weight(.semibold))
                        .foregroundStyle(AVIRADesignSystem.primaryText)
                        .lineLimit(1)
                    Text(job.kind.rawValue.capitalized)
                        .font(AVIRADesignSystem.captionFont)
                        .foregroundStyle(AVIRADesignSystem.secondaryText)
                }
                Spacer()
                statusPill
            }

            if job.state.isActive {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: job.progress)
                        .tint(AVIRADesignSystem.accent)
                    HStack {
                        Text("\(Int(job.progress * 100))%")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(AVIRADesignSystem.secondaryText)
                        Spacer()
                        if let onCancel {
                            Button("Cancel") { onCancel() }
                                .font(AVIRADesignSystem.captionFont.weight(.medium))
                                .foregroundStyle(AVIRADesignSystem.danger)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(AVIRADesignSystem.danger.opacity(0.15))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .strokeBorder(AVIRADesignSystem.danger.opacity(0.4), lineWidth: 1)
                                        )
                                )
                        }
                    }
                }
            } else if let error = job.error {
                HStack(spacing: 8) {
                    AVIRASymbolView(symbol: .jobFailure, size: 14, weight: .regular, tint: AVIRADesignSystem.danger)
                    Text(error)
                        .font(AVIRADesignSystem.captionFont)
                        .foregroundStyle(AVIRADesignSystem.danger)
                        .lineLimit(2)
                    Spacer()
                    if let onRetry {
                        Button("Retry") { onRetry() }
                            .font(AVIRADesignSystem.captionFont.weight(.medium))
                            .foregroundStyle(AVIRADesignSystem.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(AVIRADesignSystem.accent.opacity(0.15))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(AVIRADesignSystem.accent.opacity(0.4), lineWidth: 1)
                                    )
                            )
                    }
                }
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
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(job.kind.rawValue.capitalized) job, \(job.descriptor.name ?? "unnamed"), \(job.state.rawValue.capitalized)")
    }

    private var kindSymbol: AVIRASymbol {
        switch job.kind {
        case .preview: return .jobKindPreview
        case .export: return .jobKindExport
        case .proxy: return .jobKindProxy
        }
    }

    private var kindColor: Color {
        switch job.kind {
        case .preview: return AVIRADesignSystem.accent
        case .export: return AVIRADesignSystem.success
        case .proxy: return AVIRADesignSystem.accent
        }
    }

    private var statusPill: some View {
        Text(job.state.rawValue.capitalized)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(statusColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(statusColor.opacity(0.2))
                    .overlay(Capsule().strokeBorder(statusColor.opacity(0.5), lineWidth: 1))
            )
    }

    private var statusColor: Color {
        switch job.state {
        case .queued: return AVIRADesignSystem.secondaryText
        case .preparing: return AVIRADesignSystem.accent
        case .processing: return AVIRADesignSystem.accent
        case .running: return AVIRADesignSystem.accent
        case .completed: return AVIRADesignSystem.success
        case .cancelled: return AVIRADesignSystem.danger
        case .failed: return AVIRADesignSystem.danger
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
                                            Image(systemName: AVIRASymbol.actionRevealDetail.symbolName)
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
                                            Image(systemName: AVIRASymbol.actionRevealDetail.symbolName)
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
