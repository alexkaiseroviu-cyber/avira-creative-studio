import Foundation

/// Non-destructive photo editing model for the native SwiftUI photo editor.
/// Mirrors the React Native `features/photo/model.ts` contract so project
/// data compatibility is preserved across the migration (issue #64 rule 4).
public enum AVIRAPhotoAdjustmentKey: String, Codable, CaseIterable, Sendable {
    case exposure
    case brightness
    case contrast
    case saturation
    case warmth
}

public enum AVIRAPhotoPreset: String, Codable, CaseIterable, Sendable {
    case original
    case cinema
    case mono
    case warm

    public var label: String {
        switch self {
        case .original: return "Original"
        case .cinema: return "Cinema"
        case .mono: return "Mono"
        case .warm: return "Warm"
        }
    }

    public var description: String {
        switch self {
        case .original: return "As captured"
        case .cinema: return "Deep contrast"
        case .mono: return "Silver tone"
        case .warm: return "Golden hour"
        }
    }

    /// Adjustment values applied when this preset is selected.
    /// Matches the RN PRESETS map in features/photo/model.ts.
    public var adjustments: AVIRAPhotoAdjustments {
        switch self {
        case .original:
            return AVIRAPhotoAdjustments()
        case .cinema:
            return AVIRAPhotoAdjustments(exposure: -4, brightness: 2, contrast: 18, saturation: -4, warmth: -3)
        case .mono:
            return AVIRAPhotoAdjustments(exposure: 0, brightness: 4, contrast: 22, saturation: -100, warmth: 0)
        case .warm:
            return AVIRAPhotoAdjustments(exposure: 3, brightness: 5, contrast: 6, saturation: 12, warmth: 28)
        }
    }
}

public enum AVIRAPhotoCropPreset: String, Codable, CaseIterable, Sendable {
    case free
    case original
    case square
    case portrait
    case landscape

    public var label: String {
        switch self {
        case .free: return "Free"
        case .original: return "Original"
        case .square: return "Square"
        case .portrait: return "Portrait"
        case .landscape: return "Landscape"
        }
    }

    public var ratioLabel: String {
        switch self {
        case .free: return "—"
        case .original: return "3:2"
        case .square: return "1:1"
        case .portrait: return "4:5"
        case .landscape: return "16:9"
        }
    }

    /// Target aspect ratio (width / height). `nil` means no forced aspect.
    public var aspectRatio: Double? {
        switch self {
        case .free, .original: return nil
        case .square: return 1.0
        case .portrait: return 4.0 / 5.0
        case .landscape: return 16.0 / 9.0
        }
    }
}

public struct AVIRAPhotoAdjustments: Codable, Equatable, Sendable {
    public var exposure: Int
    public var brightness: Int
    public var contrast: Int
    public var saturation: Int
    public var warmth: Int

    public init(exposure: Int = 0, brightness: Int = 0, contrast: Int = 0, saturation: Int = 0, warmth: Int = 0) {
        self.exposure = exposure
        self.brightness = brightness
        self.contrast = contrast
        self.saturation = saturation
        self.warmth = warmth
    }

    public static let `default` = AVIRAPhotoAdjustments()

    /// Clamps a raw value to the -100...100 range used by the RN model.
    public static func clamped(_ value: Int) -> Int {
        max(-100, min(100, value))
    }

    public mutating func set(_ key: AVIRAPhotoAdjustmentKey, to value: Int) {
        let clamped = Self.clamped(value)
        switch key {
        case .exposure: exposure = clamped
        case .brightness: brightness = clamped
        case .contrast: contrast = clamped
        case .saturation: saturation = clamped
        case .warmth: warmth = clamped
        }
    }

    public subscript(key: AVIRAPhotoAdjustmentKey) -> Int {
        get {
            switch key {
            case .exposure: return exposure
            case .brightness: return brightness
            case .contrast: return contrast
            case .saturation: return saturation
            case .warmth: return warmth
            }
        }
        set { set(key, to: newValue) }
    }

    public var isIdentity: Bool {
        self == Self.default
    }
}

public struct AVIRAPhotoCrop: Codable, Equatable, Sendable {
    public var preset: AVIRAPhotoCropPreset
    /// Accumulated rotation in degrees, normalized to 0/90/180/270.
    public var rotation: Int
    /// Zoom factor clamped to 1...2.5 (2 = crop to half size).
    public var zoom: Double

    public init(preset: AVIRAPhotoCropPreset = .original, rotation: Int = 0, zoom: Double = 1.0) {
        self.preset = preset
        self.rotation = Self.normalizeRotation(rotation)
        self.zoom = max(1.0, min(2.5, zoom))
    }

    public static let `default` = AVIRAPhotoCrop()

    /// Normalizes any rotation to one of 0/90/180/270 (matches RN normalizeRotationDeg).
    public static func normalizeRotation(_ rotation: Int) -> Int {
        let normalized = ((rotation % 360) + 360) % 360
        return (normalized / 90) * 90 % 360
    }

    public mutating func rotateClockwise() {
        rotation = Self.normalizeRotation(rotation + 90)
    }

    public mutating func rotateCounterClockwise() {
        rotation = Self.normalizeRotation(rotation - 90)
    }

    public mutating func setZoom(_ value: Double) {
        zoom = max(1.0, min(2.5, value))
    }
}

public struct AVIRAPhotoDocument: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var sourceUri: String?
    public var adjustments: AVIRAPhotoAdjustments
    public var crop: AVIRAPhotoCrop
    public var activePreset: AVIRAPhotoPreset
    public var revision: Int

    public init(
        id: String = "photo-\(UUID().uuidString)",
        title: String = "Untitled photo",
        sourceUri: String? = nil,
        adjustments: AVIRAPhotoAdjustments = .default,
        crop: AVIRAPhotoCrop = .default,
        activePreset: AVIRAPhotoPreset = .original,
        revision: Int = 0
    ) {
        self.id = id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled photo" : title
        self.sourceUri = sourceUri
        self.adjustments = adjustments
        self.crop = crop
        self.activePreset = activePreset
        self.revision = revision
    }

    public mutating func selectSource(_ uri: String) {
        sourceUri = uri
        bumpRevision()
    }

    public mutating func setAdjustment(_ key: AVIRAPhotoAdjustmentKey, to value: Int) {
        adjustments.set(key, to: value)
        activePreset = .original
        bumpRevision()
    }

    public mutating func applyPreset(_ preset: AVIRAPhotoPreset) {
        adjustments = preset.adjustments
        activePreset = preset
        bumpRevision()
    }

    public mutating func setCropPreset(_ preset: AVIRAPhotoCropPreset) {
        crop.preset = preset
        bumpRevision()
    }

    public mutating func rotateCrop(direction: RotationDirection) {
        switch direction {
        case .clockwise: crop.rotateClockwise()
        case .counterClockwise: crop.rotateCounterClockwise()
        }
        bumpRevision()
    }

    public mutating func setCropZoom(_ value: Double) {
        crop.setZoom(value)
        bumpRevision()
    }

    public mutating func reset() {
        adjustments = .default
        crop = .default
        activePreset = .original
        bumpRevision()
    }

    public enum RotationDirection {
        case clockwise
        case counterClockwise
    }

    private mutating func bumpRevision() {
        revision += 1
    }
}

// MARK: - Render parameter mapping

/// Maps the document's adjustment model to Core Image filter parameters.
/// Mirrors `mapPhotoAdjustments` in features/photo/render.ts.
public struct AVIRAPhotoRenderParams: Equatable, Sendable {
    /// Exposure in EV stops, -1.5...1.5.
    public var exposureEv: Double
    /// Additive brightness, -0.4...0.4 (0 = unchanged).
    public var brightness: Double
    /// Contrast multiplier, 0.5...1.5 (1 = unchanged).
    public var contrast: Double
    /// Saturation multiplier, 0...2 (1 = unchanged, 0 = monochrome).
    public var saturation: Double
    /// White-balance shift relative to neutral, in arbitrary units.
    public var temperatureDelta: Double

    public init(exposureEv: Double, brightness: Double, contrast: Double, saturation: Double, temperatureDelta: Double) {
        self.exposureEv = exposureEv
        self.brightness = brightness
        self.contrast = contrast
        self.saturation = saturation
        self.temperatureDelta = temperatureDelta
    }

    public static func from(adjustments: AVIRAPhotoAdjustments) -> AVIRAPhotoRenderParams {
        AVIRAPhotoRenderParams(
            exposureEv: (Double(adjustments.exposure) / 100.0) * 1.5,
            brightness: (Double(adjustments.brightness) / 100.0) * 0.4,
            contrast: 1.0 + (Double(adjustments.contrast) / 100.0) * 0.5,
            saturation: max(0.0, min(2.0, 1.0 + Double(adjustments.saturation) / 100.0)),
            temperatureDelta: Double(adjustments.warmth) * 20.0
        )
    }

    public var isIdentity: Bool {
        exposureEv == 0 && brightness == 0 && contrast == 1 && saturation == 1 && temperatureDelta == 0
    }
}

// MARK: - Crop geometry

/// Frame dimensions after applying a quarter-turn rotation.
public func aviraRotatedDimensions(width: Int, height: Int, rotationDeg: Int) -> (width: Int, height: Int) {
    let quarter = AVIRAPhotoCrop.normalizeRotation(rotationDeg)
    return quarter == 90 || quarter == 270 ? (height, width) : (width, height)
}

public struct AVIRAPhotoCropGeometry: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    public var outputWidth: Int
    public var outputHeight: Int
}

/// Center-crop geometry: fit the preset aspect inside the rotated frame,
/// then shrink by the zoom factor. Output is the crop size — never upscaled.
/// Mirrors `computePhotoCrop` in features/photo/render.ts.
public func aviraComputePhotoCrop(sourceWidth: Int, sourceHeight: Int, crop: AVIRAPhotoCrop) -> AVIRAPhotoCropGeometry {
    let aspect = crop.preset.aspectRatio
    return aviraComputeCropForAspect(
        sourceWidth: sourceWidth,
        sourceHeight: sourceHeight,
        rotationDeg: crop.rotation,
        aspect: aspect,
        zoom: crop.zoom
    )
}

/// Center-crop geometry for an explicit target aspect.
public func aviraComputeCropForAspect(
    sourceWidth: Int,
    sourceHeight: Int,
    rotationDeg: Int,
    aspect: Double?,
    zoom: Double
) -> AVIRAPhotoCropGeometry {
    precondition(sourceWidth > 0 && sourceHeight > 0, "Photo render requires a positive source size.")
    let frame = aviraRotatedDimensions(width: sourceWidth, height: sourceHeight, rotationDeg: rotationDeg)
    let targetAspect = aspect ?? (Double(frame.width) / Double(frame.height))
    precondition(targetAspect > 0, "Crop requires a positive aspect ratio.")

    var width = frame.width
    var height = Int(round(Double(width) / targetAspect))
    if height > frame.height {
        height = frame.height
        width = Int(round(Double(height) * targetAspect))
    }
    let boundedZoom = max(1.0, min(2.5, zoom))
    width = max(1, Int(round(Double(width) / boundedZoom)))
    height = max(1, Int(round(Double(height) / boundedZoom)))
    let x = (frame.width - width) / 2
    let y = (frame.height - height) / 2
    return AVIRAPhotoCropGeometry(x: x, y: y, width: width, height: height, outputWidth: width, outputHeight: height)
}


// MARK: - Undo / Redo edit history

/// Captures the editable state of an `AVIRAPhotoDocument` for undo/redo.
public struct AVIRAPhotoEditSnapshot: Codable, Equatable, Sendable {
    public var adjustments: AVIRAPhotoAdjustments
    public var crop: AVIRAPhotoCrop
    public var activePreset: AVIRAPhotoPreset

    public init(
        adjustments: AVIRAPhotoAdjustments,
        crop: AVIRAPhotoCrop,
        activePreset: AVIRAPhotoPreset
    ) {
        self.adjustments = adjustments
        self.crop = crop
        self.activePreset = activePreset
    }

    public init(document: AVIRAPhotoDocument) {
        self.adjustments = document.adjustments
        self.crop = document.crop
        self.activePreset = document.activePreset
    }
}

public extension AVIRAPhotoDocument {
    var editSnapshot: AVIRAPhotoEditSnapshot {
        AVIRAPhotoEditSnapshot(document: self)
    }

    mutating func applySnapshot(_ snapshot: AVIRAPhotoEditSnapshot) {
        adjustments = snapshot.adjustments
        crop = snapshot.crop
        activePreset = snapshot.activePreset
    }
}

/// Bounded undo/redo stack for non-destructive photo edits.
public struct AVIRAPhotoEditHistory: Sendable, Equatable {
    public let maxDepth: Int
    private var undoStack: [AVIRAPhotoEditSnapshot] = []
    private var redoStack: [AVIRAPhotoEditSnapshot] = []

    public init(maxDepth: Int = 50) {
        self.maxDepth = max(1, maxDepth)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var undoCount: Int { undoStack.count }
    public var redoCount: Int { redoStack.count }

    /// Records a prior snapshot before a new edit is applied.
    /// No-op if the snapshot is identical to the most recent undo entry.
    public mutating func record(_ priorSnapshot: AVIRAPhotoEditSnapshot) {
        if undoStack.last == priorSnapshot {
            return
        }
        undoStack.append(priorSnapshot)
        if undoStack.count > maxDepth {
            undoStack.removeFirst(undoStack.count - maxDepth)
        }
        redoStack.removeAll()
    }

    /// Pops the previous snapshot and pushes `current` onto the redo stack.
    public mutating func undo(current: AVIRAPhotoEditSnapshot) -> AVIRAPhotoEditSnapshot? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        if redoStack.count > maxDepth {
            redoStack.removeFirst(redoStack.count - maxDepth)
        }
        return previous
    }

    /// Pops the next redo snapshot and pushes `current` onto the undo stack.
    public mutating func redo(current: AVIRAPhotoEditSnapshot) -> AVIRAPhotoEditSnapshot? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        if undoStack.count > maxDepth {
            undoStack.removeFirst(undoStack.count - maxDepth)
        }
        return next
    }

    public mutating func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}

// MARK: - Durable photo editor session persistence

/// Persists the active photo editing session (document metadata + source image bytes)
/// so editing state survives editor dismissal and app backgrounding.
public struct AVIRAPhotoSessionStore: Sendable {
    public let directoryURL: URL

    private var documentURL: URL { directoryURL.appendingPathComponent("session-document.json") }
    private var sourceImageURL: URL { directoryURL.appendingPathComponent("session-source.img") }

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public static func defaultStore() -> AVIRAPhotoSessionStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return AVIRAPhotoSessionStore(
            directoryURL: base
                .appendingPathComponent("AVIRA", isDirectory: true)
                .appendingPathComponent("PhotoEditorSession", isDirectory: true)
        )
    }

    public func saveDocument(_ document: AVIRAPhotoDocument) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(document)
        try data.write(to: documentURL, options: .atomic)
    }

    public func saveSourceImageData(_ imageData: Data) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try imageData.write(to: sourceImageURL, options: .atomic)
    }

    public func loadSession() -> (document: AVIRAPhotoDocument, sourceImageData: Data)? {
        guard let docData = try? Data(contentsOf: documentURL),
              let document = try? JSONDecoder().decode(AVIRAPhotoDocument.self, from: docData),
              let imageData = try? Data(contentsOf: sourceImageURL),
              !imageData.isEmpty else {
            return nil
        }
        return (document, imageData)
    }

    private var copiesDirectoryURL: URL { directoryURL.appendingPathComponent("projects", isDirectory: true) }

    @discardableResult
    public func saveProjectCopy(_ document: AVIRAPhotoDocument, sourceImageData: Data?) throws -> URL {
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

    public func loadProjectCopy(id: String) -> (document: AVIRAPhotoDocument, sourceImageData: Data?)? {
        let projectDir = copiesDirectoryURL.appendingPathComponent(id, isDirectory: true)
        let docFile = projectDir.appendingPathComponent("document.json")
        guard let docData = try? Data(contentsOf: docFile),
              let document = try? JSONDecoder().decode(AVIRAPhotoDocument.self, from: docData) else {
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
