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
        let markerURL = directoryURL.appendingPathComponent(".legacy-project-import-v1", isDirectory: false)
        let alreadyCompleted = fileManager.fileExists(atPath: markerURL.path)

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
                candidates[projectID, default: []].append(AVIRALegacyProjectCandidate(decoded: decoded, priority: priority))
            } catch {
                skippedRecords += 1
            }
        }

        var importedProjects = 0
        var preservedFutureProjects = 0
        var preservedExistingProjects = 0

        for (projectID, projectCandidates) in candidates {
            guard let selected = projectCandidates.max(by: { lhs, rhs in
                if lhs.decoded.stored.schemaVersion != rhs.decoded.stored.schemaVersion {
                    return lhs.decoded.stored.schemaVersion < rhs.decoded.stored.schemaVersion
                }
                if lhs.decoded.stored.document.revision != rhs.decoded.stored.document.revision {
                    return lhs.decoded.stored.document.revision < rhs.decoded.stored.document.revision
                }
                if lhs.decoded.stored.savedAt != rhs.decoded.stored.savedAt {
                    return lhs.decoded.stored.savedAt < rhs.decoded.stored.savedAt
                }
                return lhs.priority < rhs.priority
            }) else { continue }

            let destination = fileURL(for: projectID)
            if fileManager.fileExists(atPath: destination.path),
               let existingData = try? Data(contentsOf: destination, options: [.mappedIfSafe]),
               let existing = try? AVIRAProjectCodec.decode(existingData) {
                let existingVersion = existing.stored.schemaVersion
                let incomingVersion = selected.decoded.stored.schemaVersion
                let existingRevision = existing.stored.document.revision
                let incomingRevision = selected.decoded.stored.document.revision
                let shouldKeepExisting = existingVersion > incomingVersion
                    || (existingVersion == incomingVersion && existingRevision > incomingRevision)
                    || (existingVersion == incomingVersion
                        && existingRevision == incomingRevision
                        && existing.stored.savedAt >= selected.decoded.stored.savedAt)
                if shouldKeepExisting {
                    preservedExistingProjects += 1
                    continue
                }
            }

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
        if let rawOutbox = records[outboxKey], let legacyData = rawOutbox.data(using: .utf8) {
            do {
                let legacyEntries = try JSONDecoder().decode([AVIRASyncOutboxEntry].self, from: legacyData)
                // During the migration period AsyncStorage remains the source
                // of truth. Its complete outbox snapshot must replace the
                // native mirror so drained/deleted entries do not resurrect.
                let entries = legacyEntries.sorted { lhs, rhs in
                    lhs.queuedAt == rhs.queuedAt ? lhs.id < rhs.id : lhs.queuedAt < rhs.queuedAt
                }
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                let destination = directoryURL.appendingPathComponent("sync-outbox.json", isDirectory: false)
                try writeAtomically(encoder.encode(entries), to: destination)
                importedOutboxEntries = legacyEntries.count
                preservedOutbox = true
            } catch {
                // Keep malformed legacy data intact for a later recovery tool.
                try writeAtomically(legacyData, to: directoryURL.appendingPathComponent("sync-outbox-legacy.json"))
                preservedOutbox = true
                skippedRecords += 1
            }
        }

        // The marker is written last. If an earlier operation fails, the next
        // launch safely retries; already-imported projects are revision-checked.
        try writeAtomically(Data("1".utf8), to: markerURL)
        return AVIRALegacyImportReport(
            importedProjects: importedProjects,
            preservedFutureProjects: preservedFutureProjects,
            preservedExistingProjects: preservedExistingProjects,
            importedOutboxEntries: importedOutboxEntries,
            preservedOutbox: preservedOutbox,
            skippedRecords: skippedRecords,
            alreadyCompleted: alreadyCompleted
        )
    }

    public func delete(projectID: String) throws {
        guard Self.isSafeIdentifier(projectID) else { throw AVIRAProjectError.invalidProjectID }
        let url = fileURL(for: projectID)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }

        let outboxURL = directoryURL.appendingPathComponent("sync-outbox.json", isDirectory: false)
        guard fileManager.fileExists(atPath: outboxURL.path) else { return }
        let data = try Data(contentsOf: outboxURL, options: [.mappedIfSafe])
        let entries = try JSONDecoder().decode([AVIRASyncOutboxEntry].self, from: data)
        let remaining = entries.filter { $0.projectId != projectID }
        guard remaining.count != entries.count else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try writeAtomically(encoder.encode(remaining), to: outboxURL)
    }

    private func writeAtomically(_ data: Data, to destination: URL) throws {
        #if os(iOS) || os(tvOS)
        try data.write(to: destination, options: [.atomic, .completeFileProtectionUnlessOpen])
        #else
        try data.write(to: destination, options: [.atomic])
        #endif
    }

    private func fileURL(for identifier: String) -> URL {
        directoryURL.appendingPathComponent(identifier, isDirectory: false).appendingPathExtension("avproject")
    }

    private static func isSafeIdentifier(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 128 else { return false }
        return value.range(of: "^[A-Za-z0-9][A-Za-z0-9_-]*$", options: .regularExpression) != nil
    }
}
