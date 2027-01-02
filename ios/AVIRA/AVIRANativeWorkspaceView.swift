import SwiftUI
import UniformTypeIdentifiers
import AVIRAStudioCore

private enum AVIRANativeWorkspaceStyle {
    static let background = Color(red: 9/255, green: 9/255, blue: 11/255)
    static let surface = Color(red: 18/255, green: 18/255, blue: 21/255)
    static let primary = Color(red: 242/255, green: 244/255, blue: 247/255)
    static let secondary = Color(red: 156/255, green: 163/255, blue: 175/255)
    static let accent = Color(red: 56/255, green: 189/255, blue: 248/255)
}

@MainActor
private final class AVIRANativeAssetsModel: ObservableObject {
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
    }

    func delete(_ file: AVIRAMediaFile) async {
        guard let store else { return }
        do {
            try await store.delete(identifier: file.id, kind: file.kind, fileExtension: file.fileExtension)
            await reload()
        } catch { errorMessage = error.localizedDescription }
    }
}

public struct AVIRANativeWorkspaceView: View {
    @StateObject private var assets = AVIRANativeAssetsModel()
    @State private var showingImporter = false
    @State private var selectedProjectID: String?
    @State private var fileToDelete: AVIRAMediaFile?

    public init() {}

    public var body: some View {
        TabView {
            AVIRANativeProjectsView(onOpenProject: { selectedProjectID = $0 })
                .tabItem { Label("Projects", systemImage: AVIRASymbol.navigationProjects.symbolName) }

            assetsView
                .tabItem { Label("Assets", systemImage: AVIRASymbol.navigationAssets.symbolName) }
        }
        .tint(AVIRANativeWorkspaceStyle.accent)
        .sheet(item: projectRoute) { route in
            AVIRANativeProjectOverview(projectID: route.id)
        }
        .preferredColorScheme(.dark)
    }

    private var assetsView: some View {
        NavigationStack {
            ZStack {
                AVIRANativeWorkspaceStyle.background.ignoresSafeArea()
                if assets.files.isEmpty {
                    VStack(spacing: 16) {
                        AVIRASymbolView(symbol: .assetsEmptyHero, size: 42, weight: .light, tint: AVIRANativeWorkspaceStyle.accent)
                        Text("Your media, ready to create.")
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .foregroundStyle(AVIRANativeWorkspaceStyle.primary)
                        Text("Import photos, videos, and audio. AVIRA stores a durable app-managed copy.")
                            .font(.system(size: 14))
                            .foregroundStyle(AVIRANativeWorkspaceStyle.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 300)
                        Button { showingImporter = true } label: {
                            Label("Import media", systemImage: AVIRASymbol.actionCreate.symbolName)
                                .font(.system(size: 15, weight: .semibold))
                                .padding(.horizontal, 22).padding(.vertical, 13)
                                .background(AVIRANativeWorkspaceStyle.accent, in: Capsule())
                                .foregroundStyle(AVIRANativeWorkspaceStyle.background)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(28)
                } else {
                    List {
                        Section {
                            ForEach(assets.files, id: \.id) { file in
                                HStack(spacing: 12) {
                                    AVIRASymbolView(
                                        symbol: icon(for: file.kind),
                                        size: 17,
                                        weight: .regular,
                                        tint: AVIRANativeWorkspaceStyle.accent
                                    )
                                    .frame(width: 36, height: 36)
                                        .background(AVIRANativeWorkspaceStyle.background, in: RoundedRectangle(cornerRadius: 9))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(file.name).font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(AVIRANativeWorkspaceStyle.primary).lineLimit(1)
                                        Text("\(file.kind.rawValue.uppercased()) · \(ByteCountFormatter.string(fromByteCount: file.sizeBytes, countStyle: .file))")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(AVIRANativeWorkspaceStyle.secondary)
                                    }
                                    Spacer()
                                    Button(role: .destructive) { fileToDelete = file } label: {
                                        Image(systemName: AVIRASymbol.actionDelete.symbolName)
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Delete \(file.name)")
                                }
                                .padding(.vertical, 4)
                                .listRowBackground(AVIRANativeWorkspaceStyle.surface)
                            }
                        } header: {
                            Text("APP-MANAGED MEDIA · \(assets.files.count)")
                                .font(.system(size: 10, weight: .bold))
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
                        Image(systemName: AVIRASymbol.actionCreate.symbolName).foregroundStyle(AVIRANativeWorkspaceStyle.accent)
                    }
                    .accessibilityLabel("Import media")
                }
            }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): Task { await assets.importFiles(urls) }
                case .failure(let error): assets.errorMessage = error.localizedDescription
                }
            }
            .confirmationDialog("Delete this media file?", isPresented: Binding(
                get: { fileToDelete != nil },
                set: { if !$0 { fileToDelete = nil } }
            ), titleVisibility: .visible) {
                Button("Delete Media", role: .destructive) {
                    guard let file = fileToDelete else { return }
                    Task { await assets.delete(file) }
                    fileToDelete = nil
                }
                Button("Cancel", role: .cancel) { fileToDelete = nil }
            } message: {
                Text("Only AVIRA’s app-managed copy is deleted. The original remains unchanged.")
            }
            .alert("Assets", isPresented: Binding(
                get: { assets.errorMessage != nil },
                set: { if !$0 { assets.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { assets.errorMessage = nil }
            } message: {
                Text(assets.errorMessage ?? "")
            }
            .task { await assets.reload() }
            .refreshable { await assets.reload() }
        }
    }

    private func icon(for kind: AVIRAMediaKind) -> AVIRASymbol {
        switch kind {
        case .photo: return .mediaKindPhoto
        case .video: return .mediaKindVideo
        case .audio: return .mediaKindAudio
        case .other: return .mediaKindDocument
        }
    }

    private var projectRoute: Binding<AVIRANativeProjectRoute?> {
        Binding(
            get: { selectedProjectID.map { AVIRANativeProjectRoute(id: $0) } },
            set: { selectedProjectID = $0?.id }
        )
    }
}

private struct AVIRANativeProjectRoute: Identifiable { let id: String }

private struct AVIRANativeProjectOverview: View {
    let projectID: String
    @Environment(\.dismiss) private var dismiss
    @State private var project: AVIRADecodedProject?
    @State private var errorMessage: String?
    @State private var showingEditor = false

    var body: some View {
        NavigationStack {
            ZStack {
                AVIRANativeWorkspaceStyle.background.ignoresSafeArea()
                if let project {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(project.stored.document.title)
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .foregroundStyle(AVIRANativeWorkspaceStyle.primary)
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
                            .font(.system(size: 13))
                            .foregroundStyle(AVIRANativeWorkspaceStyle.secondary)
                        if !project.isReadOnly {
                            Button {
                                showingEditor = true
                            } label: {
                                Label("Open in editor", systemImage: AVIRASymbol.actionEditControls.symbolName)
                                    .font(.system(size: 15, weight: .semibold))
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 12)
                                    .background(AVIRANativeWorkspaceStyle.accent, in: Capsule())
                                    .foregroundStyle(AVIRANativeWorkspaceStyle.background)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens the native timeline editor with playback, import, proxies, and export.")
                        }
                        Spacer()
                    }
                    .padding(22)
                } else if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red).padding()
                } else {
                    ProgressView().tint(AVIRANativeWorkspaceStyle.accent)
                }
            }
            .navigationTitle("Project Overview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("Done") { dismiss() } }
            }
            .task {
                do {
                    let store = try AVIRAProjectFileStore()
                    project = try await store.load(projectID: projectID)
                    if project == nil { errorMessage = "This project is no longer available." }
                } catch { errorMessage = error.localizedDescription }
            }
            .fullScreenCover(isPresented: $showingEditor) {
                NavigationStack {
                    AVIRANativeTimelineEditorView(projectID: projectID)
                }
            }
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 10, weight: .bold)).tracking(1.4)
                .foregroundStyle(AVIRANativeWorkspaceStyle.secondary)
            Text(value).font(.system(size: 16, weight: .semibold, design: .monospaced))
                .foregroundStyle(AVIRANativeWorkspaceStyle.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .background(AVIRANativeWorkspaceStyle.surface, in: RoundedRectangle(cornerRadius: 12))
    }
}

#Preview { AVIRANativeWorkspaceView() }
