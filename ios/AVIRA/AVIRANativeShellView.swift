import AVIRAStudioCore
import SwiftUI

// MARK: - Shell root

/// The native SwiftUI shell's root.
///
/// Owns the coordinator and restoration store, and presents the compact tab
/// layout or the regular sidebar layout. State lives in this one view model so
/// the dashboard, projects and library read the same project set.
@MainActor
final class AVIRAShellViewModel: ObservableObject {
    @Published private(set) var navigation = AVIRAShellState()
    @Published private(set) var projects: [AVIRAProjectSummary] = []
    @Published private(set) var mediaFiles: [AVIRAMediaFile] = []
    @Published private(set) var isLoading = true
    @Published private(set) var error: AVIRAAppError?

    private let coordinator: AVIRAAppCoordinator
    private let restoration: AVIRARestorationStore

    init(coordinator: AVIRAAppCoordinator, restoration: AVIRARestorationStore) {
        self.coordinator = coordinator
        self.restoration = restoration
    }

    /// Builds the view model over live dependencies rooted in Application Support.
    static func live() -> AVIRAShellViewModel? {
        do {
            let dependencies = try AVIRAAppCoordinator.Dependencies.live()
            let coordinator = AVIRAAppCoordinator(dependencies: dependencies)
            let restoration = try AVIRARestorationStore()
            return AVIRAShellViewModel(coordinator: coordinator, restoration: restoration)
        } catch {
            return nil
        }
    }

    func start() async {
        if let restored = await restoration.load() {
            navigation = await coordinator.navigate(
                to: AVIRANavigationRequest(
                    destination: restored.selection,
                    projectID: restored.activeProjectID,
                    origin: .restoration
                )
            )
        } else {
            navigation = await coordinator.navigationState()
        }
        await reload()
    }

    func reload() async {
        isLoading = true
        await coordinator.reloadLibrary()
        projects = await coordinator.projectSummaries()
        mediaFiles = await coordinator.mediaLibrary()
        error = await coordinator.currentError()
        isLoading = false
    }

    func select(_ destination: AVIRADestination) {
        Task {
            navigation = await coordinator.setSelection(destination)
            await restoration.save(navigation)
        }
    }

    func open(_ destination: AVIRADestination, projectID: String? = nil) {
        Task {
            navigation = await coordinator.navigate(to: destination, projectID: projectID)
            await restoration.save(navigation)
        }
    }

    /// Routes an inbound deep link through the shell's own resolver.
    func openDeepLink(_ url: URL) {
        Task {
            guard let state = await coordinator.handleDeepLink(path: url.absoluteString) else { return }
            navigation = state
            await restoration.save(navigation)
        }
    }

    func createProject(title: String, canvas: AVIRACanvas, frameRate: Int) async {
        do {
            let summary = try await coordinator.createProject(
                title: title,
                canvas: canvas,
                frameRate: frameRate
            )
            projects = await coordinator.projectSummaries()
            error = nil
            open(.photoStudio, projectID: summary.id)
        } catch let appError as AVIRAAppError {
            error = appError
        } catch {
            self.error = AVIRAAppError.map(error)
        }
    }

    func delete(_ summary: AVIRAProjectSummary) async {
        do {
            try await coordinator.deleteProject(projectID: summary.id)
            projects = await coordinator.projectSummaries()
            error = nil
        } catch let appError as AVIRAAppError {
            error = appError
        } catch {
            self.error = AVIRAAppError.map(error)
        }
    }

    var recentProjects: [AVIRAProjectSummary] { Array(projects.prefix(6)) }
    var continueEditing: AVIRAProjectSummary? { projects.first }
    var isEmptyLibrary: Bool { !isLoading && projects.isEmpty }
}

/// Root view. Chooses the compact or regular layout for the current size class.
struct AVIRANativeShellView: View {
    @ObservedObject var model: AVIRAShellViewModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                AVIRAAdaptiveLayout(model: model)
            } else {
                AVIRACompactLayout(model: model)
            }
        }
        .background(AVIRATheme.canvasSurface.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task { await model.start() }
    }
}

/// Fallback shown when the dependency graph cannot be constructed.
struct AVIRANativeShellUnavailableView: View {
    let message: String

    var body: some View {
        ZStack {
            AVIRATheme.canvasSurface.ignoresSafeArea()
            AVIRAEmptyState(
                systemImage: "exclamationmark.triangle",
                title: "Native shell unavailable",
                message: message,
                actionTitle: nil,
                action: nil
            )
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Layouts

/// Compact layout: bottom tab bar plus a navigation stack per destination.
private struct AVIRACompactLayout: View {
    @ObservedObject var model: AVIRAShellViewModel

    var body: some View {
        TabView(selection: Binding(
            get: { model.navigation.selection },
            set: { model.select($0) }
        )) {
            ForEach(AVIRADestination.primaryTabs, id: \.self) { destination in
                NavigationStack {
                    AVIRADestinationView(model: model, destination: destination)
                }
                .tabItem {
                    Label(AVIRADestinationLabels.title(for: destination), systemImage: AVIRADestinationLabels.symbol(for: destination))
                }
                .tag(destination)
            }
        }
        .tint(AVIRATheme.accent)
    }
}

/// Regular layout: sidebar plus detail, the platform-idiomatic iPad behaviour.
private struct AVIRAAdaptiveLayout: View {
    @ObservedObject var model: AVIRAShellViewModel

    var body: some View {
        NavigationSplitView {
            List(AVIRADestination.primaryTabs, id: \.self) { destination in
                Button {
                    model.select(destination)
                } label: {
                    Label(AVIRADestinationLabels.title(for: destination), systemImage: AVIRADestinationLabels.symbol(for: destination))
                        .font(AVIRAFont.callout)
                }
                .accessibilityLabel(AVIRADestinationLabels.title(for: destination))
            }
            .scrollContentBackground(.hidden)
            .background(AVIRATheme.interfaceSurface)
            .navigationTitle("AVIRA")
        } detail: {
            NavigationStack {
                AVIRADestinationView(model: model, destination: model.navigation.selection)
            }
        }
    }
}

/// Shared title and symbol mapping for navigation chrome.
enum AVIRADestinationLabels {
    static func title(for destination: AVIRADestination) -> String {
        switch destination {
        case .home: return "Home"
        case .projects: return "Projects"
        case .wallpaperStudio: return "Wallpaper"
        case .photoStudio: return "Photo"
        case .videoStudio: return "Video"
        case .mediaLibrary: return "Library"
        case .settings: return "Settings"
        }
    }

    static func symbol(for destination: AVIRADestination) -> String {
        switch destination {
        case .home: return "house"
        case .projects: return "square.stack"
        case .wallpaperStudio: return "rectangle.on.rectangle"
        case .photoStudio: return "photo"
        case .videoStudio: return "film"
        case .mediaLibrary: return "square.grid.2x2"
        case .settings: return "gearshape"
        }
    }
}

// MARK: - Destination routing

struct AVIRADestinationView: View {
    @ObservedObject var model: AVIRAShellViewModel
    let destination: AVIRADestination

    var body: some View {
        switch destination {
        case .home:
            AVIRANativeDashboardView(model: model)
        case .projects:
            AVIRANativeProjectListView(model: model)
        case .mediaLibrary:
            AVIRANativeMediaLibraryView(model: model)
        case .settings:
            AVIRANativeSettingsView(model: model)
        case .photoStudio, .videoStudio, .wallpaperStudio:
            AVIRANativeStudioPlaceholderView(destination: destination)
        }
    }
}

// MARK: - Dashboard

struct AVIRANativeDashboardView: View {
    @ObservedObject var model: AVIRAShellViewModel
    @State private var isPresentingCreate = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AVIRATheme.Spacing.xl) {
                header

                if let error = model.error {
                    AVIRAErrorState(error: error) {
                        Task { await model.reload() }
                    }
                    .frame(height: 220)
                }

                if model.isLoading {
                    AVIRALoadingState(message: "Loading your studio\u{2026}", progress: nil)
                        .frame(height: 200)
                } else {
                    if let continuation = model.continueEditing {
                        continueEditingSection(continuation)
                    }
                    createSection
                    recentSection
                    importSection
                }
            }
            .padding(AVIRATheme.Spacing.lg)
        }
        .background(AVIRATheme.canvasSurface)
        .navigationTitle("Home")
        .sheet(isPresented: $isPresentingCreate) {
            AVIRACreateProjectSheet { title, canvas, frameRate in
                await model.createProject(title: title, canvas: canvas, frameRate: frameRate)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: AVIRATheme.Spacing.xs) {
            Text("A.V.I.R.A.")
                .font(AVIRAFont.displayLarge)
                .foregroundStyle(AVIRATheme.primaryText)
            Text("Adaptive Visual Intelligence for Refined Artistry")
                .font(AVIRAFont.caption)
                .foregroundStyle(AVIRATheme.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    private func continueEditingSection(_ summary: AVIRAProjectSummary) -> some View {
        VStack(alignment: .leading, spacing: AVIRATheme.Spacing.sm) {
            Text("Continue editing")
                .font(AVIRAFont.title)
                .foregroundStyle(AVIRATheme.primaryText)
            AVIRACard {
                VStack(alignment: .leading, spacing: AVIRATheme.Spacing.sm) {
                    Text(summary.title)
                        .font(AVIRAFont.callout)
                        .foregroundStyle(AVIRATheme.primaryText)
                    Text("\(summary.canvasDescription) · revision \(summary.revision)")
                        .font(AVIRAFont.caption)
                        .foregroundStyle(AVIRATheme.secondaryText)
                    AVIRAPrimaryButton("Open in Photo Studio", systemImage: "photo") {
                        model.open(.photoStudio, projectID: summary.id)
                    }
                }
            }
        }
    }

    private var createSection: some View {
        VStack(alignment: .leading, spacing: AVIRATheme.Spacing.sm) {
            Text("Create")
                .font(AVIRAFont.title)
                .foregroundStyle(AVIRATheme.primaryText)

            AVIRACard {
                VStack(alignment: .leading, spacing: AVIRATheme.Spacing.md) {
                    AVIRAPrimaryButton("New project", systemImage: "plus") {
                        isPresentingCreate = true
                    }
                    Divider().overlay(AVIRATheme.separator)
                    AVIRAStudioShortcut(
                        destination: .photoStudio,
                        subtitle: "Adjust, crop and grade photographs",
                        systemImage: "photo"
                    ) { model.open(.photoStudio) }
                    AVIRAStudioShortcut(
                        destination: .videoStudio,
                        subtitle: "Multitrack timeline and composition",
                        systemImage: "film"
                    ) { model.open(.videoStudio) }
                    AVIRAStudioShortcut(
                        destination: .wallpaperStudio,
                        subtitle: "Compose device-ready wallpapers",
                        systemImage: "rectangle.on.rectangle"
                    ) { model.open(.wallpaperStudio) }
                }
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: AVIRATheme.Spacing.sm) {
            HStack {
                Text("Recent projects")
                    .font(AVIRAFont.title)
                    .foregroundStyle(AVIRATheme.primaryText)
                Spacer()
                if !model.projects.isEmpty {
                    Button("See all") { model.select(.projects) }
                        .font(AVIRAFont.caption)
                        .foregroundStyle(AVIRATheme.accent)
                }
            }

            if model.recentProjects.isEmpty {
                AVIRACard {
                    VStack(alignment: .leading, spacing: AVIRATheme.Spacing.xs) {
                        Text("No projects yet")
                            .font(AVIRAFont.callout)
                            .foregroundStyle(AVIRATheme.primaryText)
                        Text("Create a project to start editing. Everything is stored on this device.")
                            .font(AVIRAFont.caption)
                            .foregroundStyle(AVIRATheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 150), spacing: AVIRATheme.Spacing.md)],
                    spacing: AVIRATheme.Spacing.md
                ) {
                    ForEach(model.recentProjects) { summary in
                        AVIRAProjectTile(summary: summary) {
                            model.open(.photoStudio, projectID: summary.id)
                        }
                    }
                }
            }
        }
    }

    private var importSection: some View {
        VStack(alignment: .leading, spacing: AVIRATheme.Spacing.sm) {
            Text("Media")
                .font(AVIRAFont.title)
                .foregroundStyle(AVIRATheme.primaryText)
            AVIRACard {
                VStack(alignment: .leading, spacing: AVIRATheme.Spacing.sm) {
                    Text("\(model.mediaFiles.count) file(s) in your library")
                        .font(AVIRAFont.callout)
                        .foregroundStyle(AVIRATheme.primaryText)
                    Text("Imported media is copied into AVIRA's own storage so edits keep working offline.")
                        .font(AVIRAFont.caption)
                        .foregroundStyle(AVIRATheme.secondaryText)
                    AVIRASecondaryButton("Open Media Library", systemImage: "square.grid.2x2") {
                        model.select(.mediaLibrary)
                    }
                }
            }
        }
    }
}

// MARK: - Projects

struct AVIRANativeProjectListView: View {
    @ObservedObject var model: AVIRAShellViewModel
    @State private var isPresentingCreate = false

    var body: some View {
        Group {
            if model.isLoading {
                AVIRALoadingState(message: "Loading projects\u{2026}", progress: nil)
            } else if model.projects.isEmpty {
                AVIRAEmptyState(
                    systemImage: "square.stack",
                    title: "No projects yet",
                    message: "Projects you create are saved on this device and stay available offline.",
                    actionTitle: "Create a project",
                    action: { isPresentingCreate = true }
                )
            } else {
                List {
                    ForEach(model.projects) { summary in
                        Button {
                            model.open(.photoStudio, projectID: summary.id)
                        } label: {
                            VStack(alignment: .leading, spacing: AVIRATheme.Spacing.xs) {
                                Text(summary.title)
                                    .font(AVIRAFont.callout)
                                    .foregroundStyle(AVIRATheme.primaryText)
                                Text("\(summary.canvasDescription) · \(summary.trackCount) tracks · \(summary.durationDescription)")
                                    .font(AVIRAFont.caption)
                                    .foregroundStyle(AVIRATheme.secondaryText)
                            }
                            .frame(minHeight: AVIRATheme.minimumTouchTarget, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button(role: .destructive) {
                                Task { await model.delete(summary) }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .disabled(summary.isReadOnly)
                        }
                        .accessibilityLabel(summary.title)
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(AVIRATheme.canvasSurface)
        .navigationTitle("Projects")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isPresentingCreate = true
                } label: {
                    Label("New project", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $isPresentingCreate) {
            AVIRACreateProjectSheet { title, canvas, frameRate in
                await model.createProject(title: title, canvas: canvas, frameRate: frameRate)
            }
        }
    }
}

// MARK: - Media library

struct AVIRANativeMediaLibraryView: View {
    @ObservedObject var model: AVIRAShellViewModel

    var body: some View {
        Group {
            if model.isLoading {
                AVIRALoadingState(message: "Loading media\u{2026}", progress: nil)
            } else if model.mediaFiles.isEmpty {
                AVIRAEmptyState(
                    systemImage: "photo.on.rectangle",
                    title: "No media imported",
                    message: "Import photos, video or audio to edit them in AVIRA. Source files are copied into the app's own storage.",
                    actionTitle: nil,
                    action: nil
                )
            } else {
                List(model.mediaFiles, id: \.id) { file in
                    VStack(alignment: .leading, spacing: AVIRATheme.Spacing.xs) {
                        Text(file.name)
                            .font(AVIRAFont.callout)
                            .foregroundStyle(AVIRATheme.primaryText)
                        Text("\(file.kind.rawValue) · \(file.fileExtension.uppercased())")
                            .font(AVIRAFont.caption)
                            .foregroundStyle(AVIRATheme.secondaryText)
                    }
                    .frame(minHeight: AVIRATheme.minimumTouchTarget, alignment: .leading)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(AVIRATheme.canvasSurface)
        .navigationTitle("Library")
    }
}

// MARK: - Settings

struct AVIRANativeSettingsView: View {
    @ObservedObject var model: AVIRAShellViewModel

    var body: some View {
        List {
            Section("Studio") {
                LabeledContent("Projects", value: "\(model.projects.count)")
                LabeledContent("Media files", value: "\(model.mediaFiles.count)")
            }
            Section("Storage") {
                Text("Projects and media are stored in the app's Application Support directory and remain available offline.")
                    .font(AVIRAFont.caption)
                    .foregroundStyle(AVIRATheme.secondaryText)
            }
            Section("Native shell") {
                Text("This screen is part of the native SwiftUI shell introduced for the Apple migration tracked in issue #64. The legacy shell remains available until every native replacement is verified.")
                    .font(AVIRAFont.caption)
                    .foregroundStyle(AVIRATheme.secondaryText)
            }
        }
        .scrollContentBackground(.hidden)
        .background(AVIRATheme.canvasSurface)
        .navigationTitle("Settings")
    }
}

// MARK: - Studio placeholder

/// Studios whose editing surfaces are not yet ported.
///
/// Presenting an honest "not yet migrated" state is deliberate: the milestone
/// forbids dead buttons and fake destinations, so these routes exist, navigate
/// correctly, and say plainly what is not built.
struct AVIRANativeStudioPlaceholderView: View {
    let destination: AVIRADestination

    var body: some View {
        AVIRAEmptyState(
            systemImage: "hammer",
            title: "\(title) is not migrated yet",
            message: "AVIRA's native shell routes here, but this studio's editing surface still runs in the legacy shell. It is scheduled in the issue #64 migration order.",
            actionTitle: nil,
            action: nil
        )
        .background(AVIRATheme.canvasSurface)
        .navigationTitle(title)
    }

    private var title: String {
        switch destination {
        case .wallpaperStudio: return "Wallpaper Studio"
        case .photoStudio: return "Photo Studio"
        case .videoStudio: return "Video Studio"
        default: return destination.rawValue
        }
    }
}

// MARK: - Create project sheet

struct AVIRACreateProjectSheet: View {
    let create: (String, AVIRACanvas, Int) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var preset: CanvasPreset = .portrait
    @State private var frameRate = 30
    @State private var isWorking = false

    enum CanvasPreset: String, CaseIterable, Identifiable {
        case portrait, landscape, square
        var id: String { rawValue }
        var label: String {
            switch self {
            case .portrait: return "Portrait"
            case .landscape: return "Landscape"
            case .square: return "Square"
            }
        }
        var canvas: AVIRACanvas {
            switch self {
            case .portrait: return AVIRACanvas(width: 1080, height: 1920)
            case .landscape: return AVIRACanvas(width: 1920, height: 1080)
            case .square: return AVIRACanvas(width: 1080, height: 1080)
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Project") {
                    TextField("Title", text: $title)
                }
                Section("Canvas") {
                    Picker("Preset", selection: $preset) {
                        ForEach(CanvasPreset.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Frame rate") {
                    Picker("Frame rate", selection: $frameRate) {
                        Text("24 fps").tag(24)
                        Text("30 fps").tag(30)
                        Text("60 fps").tag(60)
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("New project")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        isWorking = true
                        Task {
                            await create(title, preset.canvas, frameRate)
                            isWorking = false
                            dismiss()
                        }
                    }
                    .disabled(isWorking)
                }
            }
        }
    }
}
