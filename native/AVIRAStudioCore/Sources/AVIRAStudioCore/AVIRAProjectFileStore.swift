import Foundation

public actor AVIRAProjectFileStore {
    private let directoryURL: URL
    private let fileManager: FileManager

    public init(directoryURL: URL? = nil, fileManager: FileManager = .default) throws {
        self.fileManager = fileManager
        if let directoryURL {
            self.directoryURL = directoryURL
        } else {
            let support = try fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            self.directoryURL = support.appendingPathComponent("AVIRA/Projects", isDirectory: true)
        }
        try fileManager.createDirectory(at: self.directoryURL, withIntermediateDirectories: true)
    }

    public func save(_ document: AVIRATimelineDocument, savedAt: Date = Date()) throws {
        guard Self.isSafeIdentifier(document.id) else { throw AVIRAProjectError.invalidProjectID }
        let data = try AVIRAProjectCodec.encode(document, savedAt: savedAt)
        let destination = fileURL(for: document.id)
        #if os(iOS) || os(tvOS)
        try data.write(to: destination, options: [.atomic, .completeFileProtectionUnlessOpen])
        #else
        try data.write(to: destination, options: [.atomic])
        #endif
    }

    public func load(projectID: String) throws -> AVIRADecodedProject? {
        guard Self.isSafeIdentifier(projectID) else { throw AVIRAProjectError.invalidProjectID }
        let source = fileURL(for: projectID)
        guard fileManager.fileExists(atPath: source.path) else { return nil }
        let data = try Data(contentsOf: source, options: [.mappedIfSafe])
        let decoded = try AVIRAProjectCodec.decode(data)
        guard decoded.stored.document.id == projectID else { throw AVIRAProjectError.invalidDocument }
        return decoded
    }

    public func list() throws -> [AVIRADecodedProject] {
        let urls = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        return try urls
            .filter { $0.pathExtension == "avproject" }
            .compactMap { url in
                let data = try Data(contentsOf: url, options: [.mappedIfSafe])
                let decoded = try AVIRAProjectCodec.decode(data)
                guard decoded.stored.document.id == url.deletingPathExtension().lastPathComponent else {
                    throw AVIRAProjectError.invalidDocument
                }
                return decoded
            }
            .sorted { $0.stored.savedAt > $1.stored.savedAt }
    }

    public func delete(projectID: String) throws {
        guard Self.isSafeIdentifier(projectID) else { throw AVIRAProjectError.invalidProjectID }
        let url = fileURL(for: projectID)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }

    private func fileURL(for identifier: String) -> URL {
        directoryURL.appendingPathComponent(identifier, isDirectory: false).appendingPathExtension("avproject")
    }

    private static func isSafeIdentifier(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 128 else { return false }
        return value.range(of: "^[A-Za-z0-9][A-Za-z0-9_-]*$", options: .regularExpression) != nil
    }
}
