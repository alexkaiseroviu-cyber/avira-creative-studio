import Foundation

public struct AVIRASyncOutboxEntry: Codable, Equatable, Sendable {
    public var id: String
    public var projectId: String
    public var revision: Int
    public var queuedAt: String
}

public struct AVIRALegacyImportReport: Equatable, Sendable {
    public let importedProjects: Int
    public let preservedFutureProjects: Int
    public let preservedExistingProjects: Int
    public let importedOutboxEntries: Int
    public let preservedOutbox: Bool
    public let skippedRecords: Int
    public let alreadyCompleted: Bool
}

struct AVIRALegacyProjectCandidate {
    let decoded: AVIRADecodedProject
    let priority: Int
}
