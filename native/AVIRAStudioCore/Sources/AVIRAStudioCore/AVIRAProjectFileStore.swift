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
        guard !document.readOnly else { throw AVIRAProjectError.futureSchemaIsReadOnly(AVIRAProjectSchema.currentVersion + 1) }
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


    public func loadSyncOutbox() throws -> [AVIRASyncOutboxEntry] {
        let url = directoryURL.appendingPathComponent("sync-outbox.json", isDirectory: false)
        guard fileManager.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        return try JSONDecoder().decode([AVIRASyncOutboxEntry].self, from: data)
    }

    public func importLegacyRecords(_ records: [String: String]) throws -> AVIRALegacyImportReport {
        let prefix = "avira.project."
        let outboxKey = prefix + "sync-outbox"
        var candidates: [String: [AVIRALegacyProjectCandidate]] = [:]
        var skippedRecords = 0

        for (key, value) in records where key.hasPrefix(prefix) && key != outboxKey {
            let suffix = String(key.dropFirst(prefix.count))
            let projectID: String
            let priority: Int
            if suffix.hasSuffix(".recovery") {
                projectID = String(suffix.dropLast(".recovery".count))
                priority = 1
            } else if suffix.hasSuffix(".pending") {
                projectID = String(suffix.dropLast(".pending".count))
                priority = 2
            } else {
                projectID = suffix
                priority = 0
            }

            guard Self.isSafeIdentifier(projectID), let data = value.data(using: .utf8) else {
                skippedRecords += 1
                continue
            }

            do {
                let decoded = try AVIRAProjectCodec.decode(data)
                guard decoded.stored.document.id == projectID else {
                    skippedRecords += 1
                    continue
                }
                let candidate = AVIRALegacyProjectCandidate(decoded: decoded, priority: priority)
                candidates[projectID, default: []].append(candidate)
            } catch {
                skippedRecords += 1
            }
        }

        var importedProjects = 0
        var preservedFutureProjects = 0
        for (projectID, projectCandidates) in candidates {
            guard let selected = projectCandidates.max(by: { lhs, rhs in
                if lhs.decoded.stored.document.revision != rhs.decoded.stored.document.revision {
                    return lhs.decoded.stored.document.revision < rhs.decoded.stored.document.revision
                }
                if lhs.decoded.stored.savedAt != rhs.decoded.stored.savedAt {
                    return lhs.decoded.stored.savedAt < rhs.decoded.stored.savedAt
                }
                return lhs.priority < rhs.priority
            }) else { continue }

            let destination = fileURL(for: projectID)
            let data: Data
            if selected.decoded.isReadOnly {
                data = selected.decoded.originalData
                preservedFutureProjects += 1
            } else {
                let savedDate = ISO8601DateFormatter().date(from: selected.decoded.stored.savedAt) ?? Date()
                data = try AVIRAProjectCodec.encode(selected.decoded.stored.document, savedAt: savedDate)
            }
            try writeAtomically(data, to: destination)
            importedProjects += 1
        }

        var importedOutboxEntries = 0
        var preservedOutbox = false
        if let rawOutbox = records[outboxKey], let data = rawOutbox.data(using: .utf8) {
            do {
                let entries = try JSONDecoder().decode([AVIRASyncOutboxEntry].self, from: data)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                try writeAtomically(encoder.encode(entries), to: directoryURL.appendingPathComponent("sync-outbox.json"))
                importedOutboxEntries = entries.count
                preservedOutbox = true
            } catch {
                // Keep malformed legacy data intact for a later recovery tool.
                try writeAtomically(data, to: directoryURL.appendingPathComponent("sync-outbox-legacy.json"))
                preservedOutbox = true
                skippedRecords += 1
            }
        }

        return AVIRALegacyImportReport(
            importedProjects: importedProjects,
            preservedFutureProjects: preservedFutureProjects,
            importedOutboxEntries: importedOutboxEntries,
            preservedOutbox: preservedOutbox,
            skippedRecords: skippedRecords
        )
    }

    private func writeAtomically(_ data: Data, to destination: URL) throws {
        #if os(iOS) || os(tvOS)
        try data.write(to: destination, options: [.atomic, .completeFileProtectionUnlessOpen])
        #else
        try data.write(to: destination, options: [.atomic])
        #endif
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
