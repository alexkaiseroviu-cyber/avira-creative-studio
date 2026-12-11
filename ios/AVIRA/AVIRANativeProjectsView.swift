import SwiftUI
import AVIRAStudioCore

private enum AVIRANativePalette {
    static let background = Color(red: 9.0 / 255.0, green: 9.0 / 255.0, blue: 11.0 / 255.0)
    static let surface = Color(red: 18.0 / 255.0, green: 18.0 / 255.0, blue: 21.0 / 255.0)
    static let raised = Color(red: 26.0 / 255.0, green: 26.0 / 255.0, blue: 31.0 / 255.0)
    static let border = Color(red: 42.0 / 255.0, green: 42.0 / 255.0, blue: 50.0 / 255.0)
    static let primary = Color(red: 242.0 / 255.0, green: 244.0 / 255.0, blue: 247.0 / 255.0)
    static let secondary = Color(red: 156.0 / 255.0, green: 163.0 / 255.0, blue: 175.0 / 255.0)
    static let accent = Color(red: 56.0 / 255.0, green: 189.0 / 255.0, blue: 248.0 / 255.0)
}

@MainActor
private final class AVIRANativeProjectsViewModel: ObservableObject {
    @Published private(set) var projects: [AVIRADecodedProject] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    private let store: AVIRAProjectFileStore?

    init() {
        do {
            store = try AVIRAProjectFileStore()
        } catch {
            store = nil
            errorMessage = error.localizedDescription
        }
    }

    func reload() async {
        guard let store else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            projects = try await store.list()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createProject(title: String, canvas: AVIRACanvas, frameRate: Int) async throws {
        guard let store else { throw AVIRAProjectError.invalidDocument }
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTitle.isEmpty else { throw AVIRAProjectError.invalidDocument }

        let videoTrack = AVIRATimelineTrack(
            id: UUID().uuidString.lowercased(),
            name: "Video 1",
            kind: .video
        )
        let audioTrack = AVIRATimelineTrack(
            id: UUID().uuidString.lowercased(),
            name: "Audio 1",
            kind: .audio
        )
        let settings = AVIRAProjectSettings(
            canvas: canvas,
            frameRate: frameRate,
            timebase: try AVIRATimebase(num: frameRate, den: 1),
            workingColorSpace: "rec709",
            audioSampleRate: 48_000,
            audioChannels: 2
        )
        let document = AVIRATimelineDocument(
            id: UUID().uuidString.lowercased(),
            title: normalizedTitle,
            durationUs: 1_000_000,
            playheadUs: 0,
            tracks: [videoTrack, audioTrack],
            assets: [],
            markers: [],
            selection: AVIRATimelineSelection(),
            revision: 0,
            settings: settings
        )
        try await store.save(document)
        await reload()
    }

    func deleteProject(_ projectID: String) async {
        guard let store else { return }
        do {
            try await store.delete(projectID: projectID)
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private enum AVIRACanvasPreset: String, CaseIterable, Identifiable {
    case portrait
    case landscape
    case square

    var id: String { rawValue }

    var title: String {
        switch self {
        case .portrait: return "Portrait · 9:16"
        case .landscape: return "Landscape · 16:9"
        case .square: return "Square · 1:1"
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

public struct AVIRANativeProjectsView: View {
    private let onOpenProject: (String) -> Void
    @StateObject private var model = AVIRANativeProjectsViewModel()
    @State private var showingCreateProject = false
    @State private var projectToDelete: AVIRADecodedProject?

    public init(onOpenProject: @escaping (String) -> Void) {
        self.onOpenProject = onOpenProject
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                AVIRANativePalette.background.ignoresSafeArea()
                content
            }
            .navigationTitle("Projects")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 9) {
                        AVIRANativePrismMark()
                            .frame(width: 22, height: 22)
                        Text("AVIRA")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .tracking(2.2)
                            .foregroundStyle(AVIRANativePalette.primary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("A.V.I.R.A. Creative Studio")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingCreateProject = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AVIRANativePalette.accent)
                    }
                    .accessibilityLabel("Create project")
                }
            }
            .sheet(isPresented: $showingCreateProject) {
                AVIRANativeCreateProjectSheet { title, canvas, frameRate in
                    try await model.createProject(title: title, canvas: canvas, frameRate: frameRate)
                }
            }
            .confirmationDialog(
                "Delete this project?",
                isPresented: Binding(
                    get: { projectToDelete != nil },
                    set: { if !$0 { projectToDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete Project", role: .destructive) {
                    guard let project = projectToDelete else { return }
                    Task { await model.deleteProject(project.stored.document.id) }
                    projectToDelete = nil
                }
                Button("Cancel", role: .cancel) { projectToDelete = nil }
            } message: {
                Text("This removes the native project file from this device.")
            }
            .task { await model.reload() }
            .refreshable { await model.reload() }
            .alert("Projects", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { model.errorMessage = nil }
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.projects.isEmpty {
            ProgressView()
                .tint(AVIRANativePalette.accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.projects.isEmpty {
            emptyState
        } else {
            projectList
        }
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            AVIRANativePrismMark()
                .frame(width: 64, height: 64)
                .padding(.bottom, 4)
            Text("Your next idea starts here.")
                .font(.system(size: 23, weight: .semibold, design: .rounded))
                .foregroundStyle(AVIRANativePalette.primary)
                .multilineTextAlignment(.center)
            Text("Create a project to begin working with your media, timeline, and creative tools.")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(AVIRANativePalette.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 300)
            Button {
                showingCreateProject = true
            } label: {
                Label("Create project", systemImage: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
                    .background(AVIRANativePalette.accent, in: Capsule())
                    .foregroundStyle(AVIRANativePalette.background)
            }
            .buttonStyle(.plain)
            .padding(.top, 5)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var projectList: some View {
        List {
            Section {
                ForEach(model.projects, id: \.stored.document.id) { project in
                    projectRow(project)
                        .listRowBackground(AVIRANativePalette.surface)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                projectToDelete = project
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .disabled(project.isReadOnly)
                        }
                }
            } header: {
                HStack {
                    Text("YOUR WORK")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.8)
                        .foregroundStyle(AVIRANativePalette.secondary)
                    Spacer()
                    Text("\(model.projects.count) PROJECTS")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .tracking(0.7)
                        .foregroundStyle(AVIRANativePalette.secondary)
                }
                .textCase(nil)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AVIRANativePalette.background)
    }

    private func savedDateLabel(_ value: String) -> String {
        guard let date = ISO8601DateFormatter().date(from: value) else { return value }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private func projectRow(_ project: AVIRADecodedProject) -> some View {
        let document = project.stored.document
        return Button {
            onOpenProject(document.id)
        } label: {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(AVIRANativePalette.raised)
                    .frame(width: 52, height: 52)
                    .overlay {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(AVIRANativePalette.accent)
                    }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(document.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AVIRANativePalette.primary)
                            .lineLimit(1)
                        if project.isReadOnly {
                            Text("READ ONLY")
                                .font(.system(size: 8, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(AVIRANativePalette.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(AVIRANativePalette.raised, in: Capsule())
                        }
                    }
                    Text("\(document.tracks.count) tracks  ·  \(document.settings?.canvas.width ?? 0) × \(document.settings?.canvas.height ?? 0)")
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundStyle(AVIRANativePalette.secondary)
                    Text(savedDateLabel(project.stored.savedAt))
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(AVIRANativePalette.secondary.opacity(0.8))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AVIRANativePalette.secondary)
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(project.isReadOnly ? "This project was created by a newer version and is read-only." : "Open project")
    }
}

private struct AVIRANativeCreateProjectSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var canvasPreset: AVIRACanvasPreset = .portrait
    @State private var frameRate = 30
    @State private var isSaving = false
    @State private var errorMessage: String?

    let onCreate: (String, AVIRACanvas, Int) async throws -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("PROJECT") {
                    TextField("Project name", text: $title)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                    Picker("Canvas", selection: $canvasPreset) {
                        ForEach(AVIRACanvasPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                    Picker("Frame rate", selection: $frameRate) {
                        Text("24 fps").tag(24)
                        Text("30 fps").tag(30)
                        Text("60 fps").tag(60)
                    }
                }
                Section {
                    HStack {
                        Text("Resolution")
                        Spacer()
                        Text("\(canvasPreset.canvas.width) × \(canvasPreset.canvas.height)")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Audio")
                        Spacer()
                        Text("48 kHz · Stereo")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("FORMAT")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AVIRANativePalette.background)
            .navigationTitle("New Project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await create() }
                    } label: {
                        if isSaving {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("Create").fontWeight(.semibold)
                        }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                }
            }
            .alert("Could not create project", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .preferredColorScheme(.dark)
    }

    @MainActor
    private func create() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await onCreate(title, canvasPreset.canvas, frameRate)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct AVIRANativePrismMark: View {
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: width * 0.5, y: height * 0.07))
                    path.addLine(to: CGPoint(x: width * 0.88, y: height * 0.28))
                    path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.5))
                    path.addLine(to: CGPoint(x: width * 0.12, y: height * 0.28))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [AVIRANativePalette.primary, AVIRANativePalette.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                Path { path in
                    path.move(to: CGPoint(x: width * 0.12, y: height * 0.28))
                    path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.5))
                    path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.93))
                    path.closeSubpath()
                }
                .fill(AVIRANativePalette.raised)
                Path { path in
                    path.move(to: CGPoint(x: width * 0.88, y: height * 0.28))
                    path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.5))
                    path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.93))
                    path.closeSubpath()
                }
                .fill(AVIRANativePalette.surface)
                Path { path in
                    path.move(to: CGPoint(x: width * 0.5, y: height * 0.07))
                    path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.5))
                    path.move(to: CGPoint(x: width * 0.12, y: height * 0.28))
                    path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.5))
                    path.addLine(to: CGPoint(x: width * 0.88, y: height * 0.28))
                    path.move(to: CGPoint(x: width * 0.5, y: height * 0.5))
                    path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.93))
                }
                .stroke(AVIRANativePalette.primary.opacity(0.8), lineWidth: max(1, width * 0.025))
            }
        }
        .accessibilityLabel("A.V.I.R.A. kinetic prism")
    }
}

#Preview {
    AVIRANativeProjectsView(onOpenProject: { _ in })
}
