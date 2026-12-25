import Foundation

/// Shared project metadata and lifecycle state for all AVIRA creative projects.
/// Photo, Wallpaper, and Video projects share this envelope while keeping domain-specific documents.
public enum AVIRAProjectCategory: String, Codable, Sendable, CaseIterable {
    case photo
    case wallpaper
    case video
}

public enum AVIRAProjectSaveState: String, Codable, Sendable {
    case clean
    case dirty
    case saving
    case saved
    case saveFailed
    case recoveryRequired
}

public struct AVIRAProjectMetadata: Codable, Equatable, Sendable {
    public let id: String
    public var schemaVersion: Int
    public var category: AVIRAProjectCategory
    public var title: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var saveState: AVIRAProjectSaveState

    public init(
        id: String = UUID().uuidString,
        schemaVersion: Int = AVIRAProjectSchema.currentVersion,
        category: AVIRAProjectCategory,
        title: String,
        createdAt: Date = Date(),
        modifiedAt: Date = Date(),
        saveState: AVIRAProjectSaveState = .clean
    ) {
        self.id = id
        self.schemaVersion = schemaVersion
        self.category = category
        self.title = title
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.saveState = saveState
    }

    public mutating func markDirty() {
        saveState = .dirty
        modifiedAt = Date()
    }

    public mutating func markSaved() {
        saveState = .saved
        modifiedAt = Date()
    }
}

/// Simple document-level undo/redo stack. New commits after undo discard the redo branch.
public struct AVIRAUndoRedoStack<State: Equatable & Sendable>: Sendable {
    private var history: [State] = []
    private var index: Int = -1

    public init() {}

    public var canUndo: Bool { index > 0 }
    public var canRedo: Bool { index < history.count - 1 }

    public mutating func commit(_ state: State) {
        if index < history.count - 1 {
            history = Array(history.prefix(index + 1))
        }
        // Avoid no-op entries
        if history.last == state { return }
        history.append(state)
        index = history.count - 1
    }

    public mutating func undo() -> State? {
        guard canUndo else { return nil }
        index -= 1
        return history[index]
    }

    public mutating func redo() -> State? {
        guard canRedo else { return nil }
        index += 1
        return history[index]
    }

    public var current: State? {
        guard index >= 0, index < history.count else { return nil }
        return history[index]
    }
}
