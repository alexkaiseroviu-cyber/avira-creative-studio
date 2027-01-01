import Foundation

// MARK: - Brush & Retouching State

public struct AVIRABrushSettings: Codable, Equatable, Sendable {
    public var colorHex: String
    public var size: Double
    public var hardness: Double
    public var opacity: Double
    public var flow: Double
    public var feathering: Double
    public var isEraser: Bool

    public init(
        colorHex: String = "#F2F4F7",
        size: Double = 24,
        hardness: Double = 0.75,
        opacity: Double = 0.85,
        flow: Double = 0.9,
        feathering: Double = 0.25,
        isEraser: Bool = false
    ) {
        self.colorHex = colorHex
        self.size = max(1, min(120, size))
        self.hardness = max(0, min(1, hardness))
        self.opacity = max(0.05, min(1, opacity))
        self.flow = max(0.05, min(1, flow))
        self.feathering = max(0, min(1, feathering))
        self.isEraser = isEraser
    }

    public static let `default` = AVIRABrushSettings()
}

/// Normalized image-space coordinate in [0, 1] x [0, 1].
/// Storing strokes in normalized image space guarantees alignment across zoom and pan.
public struct AVIRABrushPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = max(0, min(1, x))
        self.y = max(0, min(1, y))
    }
}

public struct AVIRABrushStroke: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var points: [AVIRABrushPoint]
    public var settings: AVIRABrushSettings

    public init(id: UUID = UUID(), points: [AVIRABrushPoint], settings: AVIRABrushSettings) {
        self.id = id
        self.points = points
        self.settings = settings
    }
}

public struct AVIRABrushMaskState: Codable, Equatable, Sendable {
    public private(set) var strokes: [AVIRABrushStroke]
    public private(set) var undoneStrokes: [AVIRABrushStroke]

    public init(strokes: [AVIRABrushStroke] = [], undoneStrokes: [AVIRABrushStroke] = []) {
        self.strokes = strokes
        self.undoneStrokes = undoneStrokes
    }

    public var canUndo: Bool { !strokes.isEmpty }
    public var canRedo: Bool { !undoneStrokes.isEmpty }
    public var isEmpty: Bool { strokes.isEmpty }

    public mutating func addStroke(_ stroke: AVIRABrushStroke) {
        guard !stroke.points.isEmpty else { return }
        strokes.append(stroke)
        undoneStrokes.removeAll()
    }

    @discardableResult
    public mutating func undoStroke() -> Bool {
        guard let last = strokes.popLast() else { return false }
        undoneStrokes.append(last)
        return true
    }

    @discardableResult
    public mutating func redoStroke() -> Bool {
        guard let last = undoneStrokes.popLast() else { return false }
        strokes.append(last)
        return true
    }

    public mutating func clearMask() {
        strokes.removeAll()
        undoneStrokes.removeAll()
    }
}

// MARK: - Zoom & Pan Coordinate Mapping

/// Pure coordinate math mapping between screen/view coordinates and normalized image-space [0, 1].
public enum AVIRABrushCoordinateMapper {

    /// Maps a point in the viewport to normalized image-space [0, 1] accounting for
    /// zoom scale and pan offset around the image rect center.
    public static func viewToNormalizedImage(
        viewX: Double,
        viewY: Double,
        imageOriginX: Double,
        imageOriginY: Double,
        imageWidth: Double,
        imageHeight: Double,
        zoomScale: Double,
        panOffsetX: Double,
        panOffsetY: Double
    ) -> AVIRABrushPoint? {
        guard imageWidth > 0, imageHeight > 0, zoomScale > 0 else { return nil }
        let centerX = imageOriginX + imageWidth / 2.0
        let centerY = imageOriginY + imageHeight / 2.0
        let unpannedX = viewX - panOffsetX
        let unpannedY = viewY - panOffsetY
        let unzoomedX = centerX + (unpannedX - centerX) / zoomScale
        let unzoomedY = centerY + (unpannedY - centerY) / zoomScale
        let normX = (unzoomedX - imageOriginX) / imageWidth
        let normY = (unzoomedY - imageOriginY) / imageHeight
        guard normX >= 0, normX <= 1, normY >= 0, normY <= 1 else { return nil }
        return AVIRABrushPoint(x: normX, y: normY)
    }

    /// Maps a normalized image-space [0, 1] point back to viewport coordinates for rendering.
    public static func normalizedImageToView(
        point: AVIRABrushPoint,
        imageOriginX: Double,
        imageOriginY: Double,
        imageWidth: Double,
        imageHeight: Double,
        zoomScale: Double,
        panOffsetX: Double,
        panOffsetY: Double
    ) -> (x: Double, y: Double) {
        let centerX = imageOriginX + imageWidth / 2.0
        let centerY = imageOriginY + imageHeight / 2.0
        let baseX = imageOriginX + point.x * imageWidth
        let baseY = imageOriginY + point.y * imageHeight
        let zoomedX = centerX + (baseX - centerX) * zoomScale + panOffsetX
        let zoomedY = centerY + (baseY - centerY) * zoomScale + panOffsetY
        return (zoomedX, zoomedY)
    }
}
