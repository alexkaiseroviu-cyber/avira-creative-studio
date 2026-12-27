import Foundation

/// Non-destructive wallpaper editing model for the native SwiftUI wallpaper
/// studio. Mirrors the React Native `features/wallpaper/model.ts` contract so
/// previously saved documents remain restorable (issue #64 rule 4).
public enum AVIRAWallpaperDevice: String, Codable, CaseIterable, Sendable {
    case iphone
    case tablet

    public var label: String {
        switch self {
        case .iphone: return "iPhone"
        case .tablet: return "Tablet"
        }
    }

    public var ratioLabel: String {
        switch self {
        case .iphone: return "9:19.5"
        case .tablet: return "3:4"
        }
    }

    /// Preview size in points.
    public var previewSize: (width: Int, height: Int) {
        switch self {
        case .iphone: return (390, 844)
        case .tablet: return (768, 1024)
        }
    }

    /// Reference full-resolution panel size in pixels (flagship-class panels).
    public var pixelSize: (width: Int, height: Int) {
        switch self {
        case .iphone: return (1320, 2868)
        case .tablet: return (2048, 2732)
        }
    }
}

/// Extra width rendered when parallax is on, so home-screen scrolling has
/// image to reveal. Matches `WALLPAPER_PARALLAX_OVERSCAN` in the RN model.
public let AVIRAWallpaperParallaxOverscan: Double = 1.1

public struct AVIRAWallpaperDocument: Codable, Equatable, Sendable {
    public var id: String
    public var device: AVIRAWallpaperDevice
    public var showSafeZones: Bool
    public var parallaxEnabled: Bool
    /// Legacy field retained so previously saved documents still restore.
    /// iOS has no public live-wallpaper API, so this is never presented as a
    /// control in the native editor.
    public var liveWallpaperEnabled: Bool
    /// Legacy layer count retained for restore compatibility only.
    public var layers: Int
    /// Imported source image URI, if any. Wallpaper export renders from this.
    public var sourceUri: String?
    public var revision: Int

    public init(
        id: String = "wallpaper-\(UUID().uuidString)",
        device: AVIRAWallpaperDevice = .iphone,
        showSafeZones: Bool = true,
        parallaxEnabled: Bool = false,
        liveWallpaperEnabled: Bool = false,
        layers: Int = 1,
        sourceUri: String? = nil,
        revision: Int = 0
    ) {
        self.id = id
        self.device = device
        self.showSafeZones = showSafeZones
        self.parallaxEnabled = parallaxEnabled
        self.liveWallpaperEnabled = liveWallpaperEnabled
        self.layers = layers
        self.sourceUri = sourceUri
        self.revision = revision
    }

    public static let `default` = AVIRAWallpaperDocument()

    // MARK: - Mutations

    public mutating func setDevice(_ device: AVIRAWallpaperDevice) {
        guard self.device != device else { return }
        self.device = device
        bumpRevision()
    }

    public mutating func toggleSafeZones() {
        showSafeZones.toggle()
        bumpRevision()
    }

    public mutating func toggleParallax() {
        parallaxEnabled.toggle()
        bumpRevision()
    }

    public mutating func selectSource(_ uri: String) {
        sourceUri = uri
        bumpRevision()
    }

    private mutating func bumpRevision() {
        revision += 1
    }
}

// MARK: - Export size

public struct AVIRAWallpaperExportSize: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var overscanned: Bool
}

/// The exact pixel size a wallpaper export will render for this document.
/// Mirrors `getWallpaperExportSize` in features/wallpaper/model.ts.
public func aviraWallpaperExportSize(for document: AVIRAWallpaperDocument) -> AVIRAWallpaperExportSize {
    let device = document.device.pixelSize
    let width = document.parallaxEnabled
        ? Int(round(Double(device.width) * AVIRAWallpaperParallaxOverscan))
        : device.width
    return AVIRAWallpaperExportSize(width: width, height: device.height, overscanned: document.parallaxEnabled)
}

// MARK: - Render plan

/// Result of planning a wallpaper render: the crop geometry and output size.
public struct AVIRAWallpaperRenderPlan: Equatable, Sendable {
    /// Crop rectangle in source pixel coordinates.
    public var cropX: Int
    public var cropY: Int
    public var cropWidth: Int
    public var cropHeight: Int
    /// Final output pixel size (never upscaled beyond source resolution).
    public var outputWidth: Int
    public var outputHeight: Int
    /// Panel pixel size the export targets.
    public var targetWidth: Int
    public var targetHeight: Int
    /// True when the source cannot fill the panel and output stays below it.
    public var belowPanelResolution: Bool
}

/// Plans a wallpaper render: center-crop the source to the device panel's
/// aspect (with parallax overscan width when enabled), then scale down to
/// the exact panel pixels. Never upscaled.
/// Mirrors `buildWallpaperRenderRequest` in features/wallpaper/render.ts.
public func aviraPlanWallpaperRender(
    document: AVIRAWallpaperDocument,
    sourceWidth: Int,
    sourceHeight: Int
) -> AVIRAWallpaperRenderPlan? {
    guard document.sourceUri != nil else { return nil }
    precondition(sourceWidth > 0 && sourceHeight > 0, "Wallpaper render requires a positive source size.")

    let target = aviraWallpaperExportSize(for: document)
    let aspect = Double(target.width) / Double(target.height)

    // Center-crop to the device aspect using the existing crop geometry math.
    let geometry = aviraComputeCropForAspect(
        sourceWidth: sourceWidth,
        sourceHeight: sourceHeight,
        rotationDeg: 0,
        aspect: aspect,
        zoom: 1.0
    )

    // Scale down to target pixels if the crop is larger; never upscale.
    let scale = min(
        1.0,
        Double(target.width) / Double(geometry.outputWidth),
        Double(target.height) / Double(geometry.outputHeight)
    )
    let outputWidth = max(1, Int(round(Double(geometry.outputWidth) * scale)))
    let outputHeight = max(1, Int(round(Double(geometry.outputHeight) * scale)))

    return AVIRAWallpaperRenderPlan(
        cropX: geometry.x,
        cropY: geometry.y,
        cropWidth: geometry.width,
        cropHeight: geometry.height,
        outputWidth: outputWidth,
        outputHeight: outputHeight,
        targetWidth: target.width,
        targetHeight: target.height,
        belowPanelResolution: outputWidth < target.width || outputHeight < target.height
    )
}
