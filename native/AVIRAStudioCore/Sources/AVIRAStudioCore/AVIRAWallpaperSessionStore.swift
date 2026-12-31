import Foundation

// MARK: - Durable Wallpaper Session & Project Persistence

/// Persists the active wallpaper editing session and duplicated wallpaper project copies
/// so save and duplicate operations perform real file storage on disk.
public struct AVIRAWallpaperSessionStore: Sendable {
    public let directoryURL: URL

    private var documentURL: URL { directoryURL.appendingPathComponent("session-document.json") }
    private var sourceImageURL: URL { directoryURL.appendingPathComponent("session-source.img") }
    private var copiesDirectoryURL: URL { directoryURL.appendingPathComponent("projects", isDirectory: true) }

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public static func defaultStore() -> AVIRAWallpaperSessionStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return AVIRAWallpaperSessionStore(
            directoryURL: base
                .appendingPathComponent("AVIRA", isDirectory: true)
                .appendingPathComponent("WallpaperEditorSession", isDirectory: true)
        )
    }

    public func saveDocument(_ document: AVIRAWallpaperDocument) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(document)
        try data.write(to: documentURL, options: .atomic)
    }

    public func saveSourceImageData(_ imageData: Data) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try imageData.write(to: sourceImageURL, options: .atomic)
    }

    public func loadSession() -> (document: AVIRAWallpaperDocument, sourceImageData: Data?)? {
        guard let docData = try? Data(contentsOf: documentURL),
              let document = try? JSONDecoder().decode(AVIRAWallpaperDocument.self, from: docData) else {
            return nil
        }
        let imageData = try? Data(contentsOf: sourceImageURL)
        return (document, imageData)
    }

    @discardableResult
    public func saveProjectCopy(_ document: AVIRAWallpaperDocument, sourceImageData: Data?) throws -> URL {
        let projectDir = copiesDirectoryURL.appendingPathComponent(document.id, isDirectory: true)
        try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)
        let docFile = projectDir.appendingPathComponent("document.json")
        let data = try JSONEncoder().encode(document)
        try data.write(to: docFile, options: .atomic)
        if let sourceImageData, !sourceImageData.isEmpty {
            let imgFile = projectDir.appendingPathComponent("source.img")
            try sourceImageData.write(to: imgFile, options: .atomic)
        }
        return docFile
    }

    public func loadProjectCopy(id: String) -> (document: AVIRAWallpaperDocument, sourceImageData: Data?)? {
        let projectDir = copiesDirectoryURL.appendingPathComponent(id, isDirectory: true)
        let docFile = projectDir.appendingPathComponent("document.json")
        guard let docData = try? Data(contentsOf: docFile),
              let document = try? JSONDecoder().decode(AVIRAWallpaperDocument.self, from: docData) else {
            return nil
        }
        let imgFile = projectDir.appendingPathComponent("source.img")
        let imageData = try? Data(contentsOf: imgFile)
        return (document, imageData)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: documentURL)
        try? FileManager.default.removeItem(at: sourceImageURL)
    }
}
