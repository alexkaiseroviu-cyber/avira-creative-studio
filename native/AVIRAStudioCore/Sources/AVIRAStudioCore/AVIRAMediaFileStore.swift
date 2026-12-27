import Foundation

public enum AVIRAMediaKind: String, Codable, Sendable {
    case photo
    case video
    case audio
    case other

    public var directoryName: String {
        switch self {
        case .photo: return "photos"
        case .video: return "imports"
        case .audio: return "imports"
        case .other: return "imports"
        }
    }
}

public struct AVIRAMediaFile: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let kind: AVIRAMediaKind
    public let fileExtension: String
    public let sizeBytes: Int64
    public let modifiedAt: Date
    public let url: URL

    public init(
        id: String,
        name: String,
        kind: AVIRAMediaKind,
        fileExtension: String,
        sizeBytes: Int64,
        modifiedAt: Date,
        url: URL
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.fileExtension = fileExtension
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
        self.url = url
    }
}

public enum AVIRAMediaFileStoreError: Error, Equatable {
    case invalidIdentifier
    case sourceMissing
    case emptyFile
    case fileNotFound
    case unsupportedDestination
    case mediaTypeMismatch
}

public protocol AVIRASecurityScopeAccessing: Sendable {
    func startAccessing(_ url: URL) -> Bool
    func stopAccessing(_ url: URL)
}

public struct AVIRASystemSecurityScopeAccess: AVIRASecurityScopeAccessing {
    public init() {}

    public func startAccessing(_ url: URL) -> Bool {
        url.startAccessingSecurityScopedResource()
    }

    public func stopAccessing(_ url: URL) {
        url.stopAccessingSecurityScopedResource()
    }
}

/// Durable, app-owned media storage shared by native import, editing, and export.
///
/// Imports are copied into Application Documents so source security-scoped URLs
/// can be released immediately. Files are first copied to a unique temporary
/// sibling and then atomically moved into place; incomplete copies are removed.
public actor AVIRAMediaFileStore {
    private let rootURL: URL
    private let fileManager: FileManager
    private let securityScope: any AVIRASecurityScopeAccessing

    public init(
        rootURL: URL? = nil,
        fileManager: FileManager = .default,
        securityScope: any AVIRASecurityScopeAccessing = AVIRASystemSecurityScopeAccess()
    ) throws {
        self.fileManager = fileManager
        self.securityScope = securityScope
        if let rootURL {
            self.rootURL = rootURL
        } else {
            let documents = try fileManager.url(
                for: .documentDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            self.rootURL = documents.appendingPathComponent("avira-media", isDirectory: true)
        }
        try Self.createDirectories(at: self.rootURL, fileManager: fileManager)
    }

    /// The durable storage root (app-managed media, proxies, exports).
    /// Readable synchronously: it is backed by an immutable Sendable value.
    nonisolated public var storageRootURL: URL {
        rootURL
    }

    public func importFile(
        from sourceURL: URL,
        kind: AVIRAMediaKind,
        preferredName: String? = nil,
        identifier: String = UUID().uuidString.lowercased()
    ) throws -> AVIRAMediaFile {
        guard Self.isSafeIdentifier(identifier) else {
            throw AVIRAMediaFileStoreError.invalidIdentifier
        }

        let hasSecurityScope = securityScope.startAccessing(sourceURL)
        defer {
            if hasSecurityScope {
                securityScope.stopAccessing(sourceURL)
            }
        }
        guard fileManager.fileExists(atPath: sourceURL.path) else {
            throw AVIRAMediaFileStoreError.sourceMissing
        }

        let directory = rootURL.appendingPathComponent(kind.directoryName, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let fileExtension = sourceURL.pathExtension.isEmpty
            ? Self.defaultExtension(for: kind)
            : sourceURL.pathExtension.lowercased()
        let inferredKind = Self.inferredKind(for: fileExtension, fallback: .other)
        guard inferredKind == .other || kind == .other || inferredKind == kind else {
            throw AVIRAMediaFileStoreError.mediaTypeMismatch
        }
        let destination = directory
            .appendingPathComponent(identifier, isDirectory: false)
            .appendingPathExtension(fileExtension)
        let temporary = directory.appendingPathComponent(".avira-import-\(UUID().uuidString).tmp")

        defer { try? fileManager.removeItem(at: temporary) }

        try fileManager.copyItem(at: sourceURL, to: temporary)
        let attributes = try fileManager.attributesOfItem(atPath: temporary.path)
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else { throw AVIRAMediaFileStoreError.emptyFile }
        guard !fileManager.fileExists(atPath: destination.path) else {
            throw CocoaError(.fileWriteFileExists)
        }
        try fileManager.moveItem(at: temporary, to: destination)

        let finalAttributes = try fileManager.attributesOfItem(atPath: destination.path)
        let displayName = Self.sanitizedDisplayName(preferredName ?? sourceURL.lastPathComponent)
        persistDisplayName(displayName, for: identifier)
        return AVIRAMediaFile(
            id: identifier,
            name: displayName,
            kind: kind,
            fileExtension: fileExtension,
            sizeBytes: (finalAttributes[.size] as? NSNumber)?.int64Value ?? size,
            modifiedAt: (finalAttributes[.modificationDate] as? Date) ?? Date(),
            url: destination
        )
    }

    public func writeExport(
        data: Data,
        fileName: String,
        kind: AVIRAMediaKind = .other
    ) throws -> AVIRAMediaFile {
        guard !data.isEmpty else { throw AVIRAMediaFileStoreError.emptyFile }
        let safeName = Self.sanitizedFileName(fileName)
        guard !safeName.isEmpty else { throw AVIRAMediaFileStoreError.unsupportedDestination }
        let directory = rootURL.appendingPathComponent("exports", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(safeName, isDirectory: false)
        let temporary = directory.appendingPathComponent(".avira-export-\(UUID().uuidString).tmp")
        defer { try? fileManager.removeItem(at: temporary) }

        #if os(iOS) || os(tvOS)
        try data.write(to: temporary, options: [.atomic, .completeFileProtectionUnlessOpen])
        #else
        try data.write(to: temporary, options: [.atomic])
        #endif
        try fileManager.moveItem(at: temporary, to: destination)

        let attributes = try fileManager.attributesOfItem(atPath: destination.path)
        let id = destination.deletingPathExtension().lastPathComponent
        return AVIRAMediaFile(
            id: id,
            name: destination.lastPathComponent,
            kind: kind,
            fileExtension: destination.pathExtension,
            sizeBytes: (attributes[.size] as? NSNumber)?.int64Value ?? Int64(data.count),
            modifiedAt: (attributes[.modificationDate] as? Date) ?? Date(),
            url: destination
        )
    }


    public func list() throws -> [AVIRAMediaFile] {
        let folders: [(String, AVIRAMediaKind)] = [("photos", .photo), ("imports", .other)]
        var files: [AVIRAMediaFile] = []
        for (folder, fallback) in folders {
            let directory = rootURL.appendingPathComponent(folder, isDirectory: true)
            let urls = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
            for url in urls {
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey])
                guard values.isRegularFile == true, let size = values.fileSize, size > 0 else { continue }
                let ext = url.pathExtension.lowercased()
                let kind = fallback == .photo ? .photo : Self.inferredKind(for: ext, fallback: fallback)
                let identifier = url.deletingPathExtension().lastPathComponent
                files.append(AVIRAMediaFile(
                    id: identifier,
                    name: readDisplayName(for: identifier) ?? url.lastPathComponent,
                    kind: kind,
                    fileExtension: ext,
                    sizeBytes: Int64(size),
                    modifiedAt: values.contentModificationDate ?? .distantPast,
                    url: url
                ))
            }
        }
        return files.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    private static func inferredKind(for ext: String, fallback: AVIRAMediaKind) -> AVIRAMediaKind {
        if ["jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "webp"].contains(ext) { return .photo }
        if ["mov", "mp4", "m4v", "avi", "mkv", "webm"].contains(ext) { return .video }
        if ["m4a", "mp3", "wav", "aiff", "aif", "caf", "aac", "flac", "ogg"].contains(ext) { return .audio }
        return fallback
    }

    public func inspect(identifier: String, kind: AVIRAMediaKind, fileExtension: String) throws -> AVIRAMediaFile {
        guard Self.isSafeIdentifier(identifier) else {
            throw AVIRAMediaFileStoreError.invalidIdentifier
        }
        let ext = Self.sanitizedExtension(fileExtension)
        guard !ext.isEmpty else { throw AVIRAMediaFileStoreError.unsupportedDestination }
        let url = rootURL
            .appendingPathComponent(kind.directoryName, isDirectory: true)
            .appendingPathComponent(identifier, isDirectory: false)
            .appendingPathExtension(ext)
        guard fileManager.fileExists(atPath: url.path) else {
            throw AVIRAMediaFileStoreError.fileNotFound
        }
        let attributes = try fileManager.attributesOfItem(atPath: url.path)
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else { throw AVIRAMediaFileStoreError.emptyFile }
        return AVIRAMediaFile(
            id: identifier,
            name: readDisplayName(for: identifier) ?? url.lastPathComponent,
            kind: kind,
            fileExtension: ext,
            sizeBytes: size,
            modifiedAt: (attributes[.modificationDate] as? Date) ?? .distantPast,
            url: url
        )
    }

    public func delete(identifier: String, kind: AVIRAMediaKind, fileExtension: String) throws {
        guard Self.isSafeIdentifier(identifier) else {
            throw AVIRAMediaFileStoreError.invalidIdentifier
        }
        let ext = Self.sanitizedExtension(fileExtension)
        guard !ext.isEmpty else { throw AVIRAMediaFileStoreError.unsupportedDestination }
        let url = rootURL
            .appendingPathComponent(kind.directoryName, isDirectory: true)
            .appendingPathComponent(identifier, isDirectory: false)
            .appendingPathExtension(ext)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
        removeDisplayName(for: identifier)
    }

    private func persistDisplayName(_ name: String, for identifier: String) {
        let url = metadataURL(for: identifier)
        try? fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(name.utf8).write(to: url, options: [.atomic])
    }

    private func readDisplayName(for identifier: String) -> String? {
        let url = metadataURL(for: identifier)
        guard let data = try? Data(contentsOf: url),
              let name = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }
        return name
    }

    private func removeDisplayName(for identifier: String) {
        try? fileManager.removeItem(at: metadataURL(for: identifier))
    }

    private func metadataURL(for identifier: String) -> URL {
        rootURL
            .appendingPathComponent("metadata", isDirectory: true)
            .appendingPathComponent(identifier, isDirectory: false)
            .appendingPathExtension("name")
    }

    private static func createDirectories(at root: URL, fileManager: FileManager) throws {
        for directory in ["imports", "waveforms", "exports", "batch", "proxies", "photos", "wallpapers", "metadata"] {
            try fileManager.createDirectory(
                at: root.appendingPathComponent(directory, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
    }

    private static func isSafeIdentifier(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 128 else { return false }
        return value.range(of: "^[A-Za-z0-9][A-Za-z0-9_-]*$", options: .regularExpression) != nil
    }

    private static func defaultExtension(for kind: AVIRAMediaKind) -> String {
        switch kind {
        case .photo: return "jpg"
        case .video: return "mov"
        case .audio: return "m4a"
        case .other: return "bin"
        }
    }

    private static func sanitizedDisplayName(_ value: String) -> String {
        let name = URL(fileURLWithPath: value).lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Untitled media" : String(name.prefix(255))
    }

    private static func sanitizedFileName(_ value: String) -> String {
        let name = URL(fileURLWithPath: value).lastPathComponent
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != ".", name != ".." else { return "" }
        return String(name.prefix(240))
    }

    private static func sanitizedExtension(_ value: String) -> String {
        let ext = value.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard ext.range(of: "^[a-z0-9]{1,12}$", options: .regularExpression) != nil else { return "" }
        return ext
    }
}
