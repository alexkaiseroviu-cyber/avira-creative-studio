import Foundation
#if canImport(CoreImage)
import CoreImage
#endif
#if canImport(ImageIO)
import ImageIO
#endif
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Errors produced by the native photo render pipeline.
public enum AVIRAPhotoRenderError: Error, Equatable, LocalizedError {
    case missingSource
    case unsupportedSource
    case renderFailed(String)
    case saveFailed(String)
    case verificationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingSource:
            return "No source photo is loaded."
        case .unsupportedSource:
            return "The selected photo format is unsupported or corrupted."
        case .renderFailed(let message):
            return message
        case .saveFailed(let message):
            return message
        case .verificationFailed(let message):
            return message
        }
    }
}

/// Supported image export formats.
public enum AVIRAPhotoExportFormat: Equatable, Sendable {
    case jpeg(quality: Double = 0.92)
    case png
    case heic(quality: Double = 0.90)

    public var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        case .heic: return "heic"
        }
    }

    public var label: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .heic: return "HEIC"
        }
    }
}

/// Independent verification summary for an exported image file on disk.
public struct AVIRAPhotoExportVerification: Equatable, Sendable {
    public let fileURL: URL
    public let byteCount: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let formatLabel: String

    public init(fileURL: URL, byteCount: Int, pixelWidth: Int, pixelHeight: Int, formatLabel: String) {
        self.fileURL = fileURL
        self.byteCount = byteCount
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.formatLabel = formatLabel
    }
}

// MARK: - Platform image abstraction

#if canImport(UIKit)
public typealias PhotoImage = UIImage
#elseif canImport(AppKit)
public typealias PhotoImage = NSImage
#endif

#if canImport(CoreImage)

/// Core Image-based photo render engine.
///
/// Applies the document's non-destructive edits (adjustments, crop preset,
/// rotation, zoom) to a source image and produces a rendered output image.
/// Uses a shared thread-safe `CIContext` so interactive preview renders stay fast.
public enum AVIRAPhotoRenderEngine {

    /// Shared thread-safe Core Image context reused across renders.
    private static let sharedContext = CIContext(options: [.cacheIntermediates: false])

    /// Returns the actual upright pixel dimensions of `source`.
    public static func pixelDimensions(of source: PhotoImage) -> (width: Int, height: Int)? {
        guard let ciImage = coreImageFrom(source) else { return nil }
        let width = Int(ciImage.extent.width.rounded())
        let height = Int(ciImage.extent.height.rounded())
        guard width > 0, height > 0 else { return nil }
        return (width, height)
    }

    /// Produces a downscaled preview proxy for responsive interactive editing.
    /// Returns the original image untouched if it already fits within `maxDimension`.
    public static func makePreviewImage(from source: PhotoImage, maxDimension: Int = 1280) -> PhotoImage {
        guard maxDimension > 0, let input = coreImageFrom(source) else { return source }
        let width = input.extent.width
        let height = input.extent.height
        let longest = max(width, height)
        guard longest > CGFloat(maxDimension) else { return source }

        let scale = CGFloat(maxDimension) / longest
        let scaled = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = sharedContext.createCGImage(scaled, from: scaled.extent) else {
            return source
        }
        #if canImport(UIKit)
        return PhotoImage(cgImage: cgImage, scale: 1.0, orientation: .up)
        #elseif canImport(AppKit)
        return PhotoImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        #else
        return source
        #endif
    }

    /// Renders the photo document's edits onto the given source image.
    ///
    /// - Parameters:
    ///   - document: The photo document holding adjustments and crop state.
    ///   - source: The source image to render onto.
    /// - Returns: The rendered image at crop output resolution.
    /// - Throws: `AVIRAPhotoRenderError` on failure.
    public static func render(
        document: AVIRAPhotoDocument,
        source: PhotoImage,
        brushMask: AVIRABrushMaskState? = nil
    ) throws -> PhotoImage {
        guard let input = coreImageFrom(source) else {
            throw AVIRAPhotoRenderError.unsupportedSource
        }
        let sourceWidth = Int(input.extent.width.rounded())
        let sourceHeight = Int(input.extent.height.rounded())
        guard sourceWidth > 0, sourceHeight > 0 else {
            throw AVIRAPhotoRenderError.unsupportedSource
        }

        let params = AVIRAPhotoRenderParams.from(adjustments: document.adjustments)
        let geometry = aviraComputePhotoCrop(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            crop: document.crop
        )

        var output = input

        // 1. Rotation (quarter turns, preserving a zero-based origin)
        let rotation = AVIRAPhotoCrop.normalizeRotation(document.crop.rotation)
        if rotation != 0 {
            output = rotate(output, degrees: rotation)
        }

        // 2. Crop to geometry (in the rotated frame; convert top-left y to CI bottom-left y)
        let extent = output.extent
        let ciY = extent.origin.y + max(0, extent.height - CGFloat(geometry.y + geometry.height))
        let cropRect = CGRect(
            x: extent.origin.x + CGFloat(geometry.x),
            y: ciY,
            width: CGFloat(geometry.width),
            height: CGFloat(geometry.height)
        ).intersection(extent)
        if !cropRect.isEmpty {
            output = output.cropped(to: cropRect)
        }

        // 3. Adjustment filter chain
        if !params.isIdentity {
            output = applyAdjustments(output, params: params)
        }

        guard var cgImage = sharedContext.createCGImage(output, from: output.extent) else {
            throw AVIRAPhotoRenderError.renderFailed("Could not create CGImage from rendered output")
        }
        if let brushMask, !brushMask.isEmpty,
           let composited = compositeBrushStrokes(brushMask, onto: cgImage) {
            cgImage = composited
        }
        #if canImport(UIKit)
        return PhotoImage(cgImage: cgImage, scale: 1.0, orientation: .up)
        #elseif canImport(AppKit)
        return PhotoImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        #else
        throw AVIRAPhotoRenderError.renderFailed("Unsupported platform")
        #endif
    }

    /// Renders and returns JPEG data for save/share.
    public static func renderJPEG(
        document: AVIRAPhotoDocument,
        source: PhotoImage,
        quality: Double = 0.92,
        brushMask: AVIRABrushMaskState? = nil
    ) throws -> Data {
        let image = try render(document: document, source: source, brushMask: brushMask)
        guard let data = aviraJPEGData(from: image, quality: quality) else {
            throw AVIRAPhotoRenderError.renderFailed("Could not encode JPEG data")
        }
        return data
    }

    /// Renders and returns PNG data for lossless export.
    public static func renderPNG(
        document: AVIRAPhotoDocument,
        source: PhotoImage,
        brushMask: AVIRABrushMaskState? = nil
    ) throws -> Data {
        let image = try render(document: document, source: source, brushMask: brushMask)
        guard let data = aviraPNGData(from: image) else {
            throw AVIRAPhotoRenderError.renderFailed("Could not encode PNG data")
        }
        return data
    }

    /// Renders and returns HEIC data when supported by ImageIO, falling back to an error if unsupported.
    public static func renderHEIC(
        document: AVIRAPhotoDocument,
        source: PhotoImage,
        quality: Double = 0.90,
        brushMask: AVIRABrushMaskState? = nil
    ) throws -> Data {
        let image = try render(document: document, source: source, brushMask: brushMask)
        guard let data = aviraHEICData(from: image, quality: quality) else {
            throw AVIRAPhotoRenderError.renderFailed("Could not encode HEIC data")
        }
        return data
    }

    /// Encodes a CGImage into the requested export format.
    public static func encodeCGImage(_ cgImage: CGImage, format: AVIRAPhotoExportFormat) throws -> Data {
        #if canImport(UIKit)
        let image = PhotoImage(cgImage: cgImage, scale: 1.0, orientation: .up)
        #elseif canImport(AppKit)
        let image = PhotoImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        #else
        throw AVIRAPhotoRenderError.renderFailed("Unsupported platform")
        #endif
        switch format {
        case .jpeg(let quality):
            guard let data = aviraJPEGData(from: image, quality: quality) else {
                throw AVIRAPhotoRenderError.renderFailed("Could not encode JPEG data")
            }
            return data
        case .png:
            guard let data = aviraPNGData(from: image) else {
                throw AVIRAPhotoRenderError.renderFailed("Could not encode PNG data")
            }
            return data
        case .heic(let quality):
            guard let data = aviraHEICData(from: image, quality: quality) else {
                throw AVIRAPhotoRenderError.renderFailed("Could not encode HEIC data")
            }
            return data
        }
    }

    /// Renders at full resolution, writes atomically to `destinationURL`, and independently
    /// verifies that the written file decodes with the expected crop dimensions.
    @discardableResult
    public static func exportImage(
        document: AVIRAPhotoDocument,
        source: PhotoImage,
        format: AVIRAPhotoExportFormat = .jpeg(quality: 0.92),
        brushMask: AVIRABrushMaskState? = nil,
        to destinationURL: URL
    ) throws -> AVIRAPhotoExportVerification {
        guard let dims = pixelDimensions(of: source) else {
            throw AVIRAPhotoRenderError.unsupportedSource
        }
        let expected = aviraComputePhotoCrop(
            sourceWidth: dims.width,
            sourceHeight: dims.height,
            crop: document.crop
        )

        let data: Data
        switch format {
        case .jpeg(let quality):
            data = try renderJPEG(document: document, source: source, quality: quality, brushMask: brushMask)
        case .png:
            data = try renderPNG(document: document, source: source, brushMask: brushMask)
        case .heic(let quality):
            data = try renderHEIC(document: document, source: source, quality: quality, brushMask: brushMask)
        }

        let parent = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        do {
            try data.write(to: destinationURL, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: destinationURL)
            throw AVIRAPhotoRenderError.saveFailed("Could not write export file: \(error.localizedDescription)")
        }

        do {
            return try verifyExportedImage(
                at: destinationURL,
                expectedWidth: expected.outputWidth,
                expectedHeight: expected.outputHeight,
                formatLabel: format.label
            )
        } catch {
            try? FileManager.default.removeItem(at: destinationURL)
            throw error
        }
    }

    /// Independently reads and decodes an exported image file from disk to verify
    /// integrity and pixel dimensions without relying on in-memory state.
    public static func verifyExportedImage(
        at url: URL,
        expectedWidth: Int? = nil,
        expectedHeight: Int? = nil,
        formatLabel: String = "Image"
    ) throws -> AVIRAPhotoExportVerification {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw AVIRAPhotoRenderError.verificationFailed("Exported file does not exist at \(url.lastPathComponent).")
        }
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let byteCount = (attrs[.size] as? NSNumber)?.intValue ?? 0
        guard byteCount > 0 else {
            throw AVIRAPhotoRenderError.verificationFailed("Exported file is empty.")
        }

        #if canImport(ImageIO)
        guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
            throw AVIRAPhotoRenderError.verificationFailed("Exported file could not be decoded as a valid image.")
        }
        let width = cgImage.width
        let height = cgImage.height
        #else
        throw AVIRAPhotoRenderError.verificationFailed("ImageIO is unavailable on this platform.")
        #endif

        guard width > 0, height > 0 else {
            throw AVIRAPhotoRenderError.verificationFailed("Exported image has invalid dimensions (\(width)x\(height)).")
        }
        if let expectedWidth, abs(width - expectedWidth) > 1 {
            throw AVIRAPhotoRenderError.verificationFailed(
                "Exported width \(width) does not match expected \(expectedWidth)."
            )
        }
        if let expectedHeight, abs(height - expectedHeight) > 1 {
            throw AVIRAPhotoRenderError.verificationFailed(
                "Exported height \(height) does not match expected \(expectedHeight)."
            )
        }

        return AVIRAPhotoExportVerification(
            fileURL: url,
            byteCount: byteCount,
            pixelWidth: width,
            pixelHeight: height,
            formatLabel: formatLabel
        )
    }

    // MARK: - Filter chain

    private static func applyAdjustments(_ input: CIImage, params: AVIRAPhotoRenderParams) -> CIImage {
        var output = input

        // Exposure (EV stops)
        if abs(params.exposureEv) > 0.001 {
            if let filter = CIFilter(name: "CIExposureAdjust") {
                filter.setValue(output, forKey: kCIInputImageKey)
                filter.setValue(params.exposureEv, forKey: kCIInputEVKey)
                output = filter.outputImage ?? output
            }
        }

        // Brightness, contrast, and saturation via CIColorControls
        if abs(params.brightness) > 0.001 || abs(params.contrast - 1.0) > 0.001 || abs(params.saturation - 1.0) > 0.001 {
            if let filter = CIFilter(name: "CIColorControls") {
                filter.setValue(output, forKey: kCIInputImageKey)
                filter.setValue(params.brightness, forKey: kCIInputBrightnessKey)
                filter.setValue(params.contrast, forKey: kCIInputContrastKey)
                filter.setValue(params.saturation, forKey: kCIInputSaturationKey)
                output = filter.outputImage ?? output
            }
        }

        // Warmth (temperature shift around 6500K neutral)
        if abs(params.temperatureDelta) > 1.0 {
            let clamped = max(-3000.0, min(3000.0, params.temperatureDelta))
            if let filter = CIFilter(name: "CITemperatureAndTint") {
                filter.setValue(output, forKey: kCIInputImageKey)
                filter.setValue(CIVector(x: 6500.0, y: 0.0), forKey: "inputNeutral")
                filter.setValue(CIVector(x: 6500.0 - clamped, y: 0.0), forKey: "inputTargetNeutral")
                output = filter.outputImage ?? output
            }
        }

        return output
    }

    private static func rotate(_ input: CIImage, degrees: Int) -> CIImage {
        let normalized = AVIRAPhotoCrop.normalizeRotation(degrees)
        switch normalized {
        case 90:
            return input.oriented(.right)
        case 180:
            return input.oriented(.down)
        case 270:
            return input.oriented(.left)
        default:
            return input
        }
    }

    // MARK: - Platform bridge

    private static func coreImageFrom(_ image: PhotoImage) -> CIImage? {
        #if canImport(UIKit)
        let base: CIImage?
        if let cgImage = image.cgImage {
            base = CIImage(cgImage: cgImage)
        } else {
            base = image.ciImage
        }
        guard let ci = base else { return nil }
        let exif = exifOrientation(for: image.imageOrientation)
        return exif == 1 ? ci : ci.oriented(forExifOrientation: exif)
        #elseif canImport(AppKit)
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let cgImage = bitmap.cgImage else { return nil }
        return CIImage(cgImage: cgImage)
        #else
        return nil
        #endif
    }

    #if canImport(UIKit)
    private static func exifOrientation(for orientation: UIImage.Orientation) -> Int32 {
        switch orientation {
        case .up: return 1
        case .upMirrored: return 2
        case .down: return 3
        case .downMirrored: return 4
        case .leftMirrored: return 5
        case .right: return 6
        case .rightMirrored: return 7
        case .left: return 8
        @unknown default: return 1
        }
    }
    #endif

    private static func aviraJPEGData(from image: PhotoImage, quality: Double) -> Data? {
        #if canImport(UIKit)
        return image.jpegData(compressionQuality: CGFloat(quality))
        #elseif canImport(AppKit)
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality])
        #else
        return nil
        #endif
    }

    private static func aviraPNGData(from image: PhotoImage) -> Data? {
        #if canImport(UIKit)
        return image.pngData()
        #elseif canImport(AppKit)
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .png, properties: [:])
        #else
        return nil
        #endif
    }

    private static func aviraHEICData(from image: PhotoImage, quality: Double) -> Data? {
        #if canImport(ImageIO) && canImport(UniformTypeIdentifiers)
        guard AVIRAExportFormatPreference.isHEICSupported else { return nil }
        let cgImage: CGImage?
        #if canImport(UIKit)
        cgImage = image.cgImage
        #elseif canImport(AppKit)
        cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        cgImage = nil
        #endif
        guard let cgImage else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.heic.identifier as CFString,
            1,
            nil
        ) else { return nil }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: max(0.1, min(1.0, quality))
        ]
        CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
        #else
        return nil
        #endif
    }

    // MARK: - Brush Stroke Compositing

    /// Composites normalized [0, 1] brush strokes onto the rendered CGImage so retouching
    /// strokes are genuinely baked into exported image pixels.
    public static func compositeBrushStrokes(_ mask: AVIRABrushMaskState, onto baseImage: CGImage) -> CGImage? {
        guard !mask.isEmpty else { return baseImage }
        let width = baseImage.width
        let height = baseImage.height
        guard width > 0, height > 0 else { return baseImage }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        // 1. Render strokes on an isolated transparent layer so eraser strokes clear strokes
        //    without erasing pixels from the underlying photo.
        guard let strokeCtx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        let scaleFactor = CGFloat(max(width, height)) / 400.0
        for stroke in mask.strokes {
            guard !stroke.points.isEmpty else { continue }
            strokeCtx.saveGState()
            let lineWidth = max(2.0, CGFloat(stroke.settings.size) * scaleFactor)
            strokeCtx.setLineWidth(lineWidth)
            strokeCtx.setLineCap(.round)
            strokeCtx.setLineJoin(.round)

            let effectiveAlpha = CGFloat(max(0.05, min(1.0, stroke.settings.opacity * stroke.settings.flow)))
            if stroke.settings.isEraser {
                strokeCtx.setBlendMode(.clear)
                strokeCtx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            } else {
                let (r, g, b) = parseHexRGB(stroke.settings.colorHex)
                let cgColor = CGColor(red: r, green: g, blue: b, alpha: effectiveAlpha)
                strokeCtx.setBlendMode(.normal)
                strokeCtx.setStrokeColor(cgColor)
                if stroke.settings.feathering > 0.05 {
                    let blurRadius = CGFloat(stroke.settings.feathering * 6.0) * scaleFactor
                    strokeCtx.setShadow(offset: .zero, blur: blurRadius, color: cgColor)
                }
            }

            let cgPoints = stroke.points.map { pt in
                CGPoint(
                    x: CGFloat(pt.x) * CGFloat(width),
                    y: (1.0 - CGFloat(pt.y)) * CGFloat(height)
                )
            }
            if cgPoints.count == 1, let only = cgPoints.first {
                strokeCtx.move(to: only)
                strokeCtx.addLine(to: CGPoint(x: only.x + 0.5, y: only.y + 0.5))
            } else if let first = cgPoints.first {
                strokeCtx.move(to: first)
                for pt in cgPoints.dropFirst() {
                    strokeCtx.addLine(to: pt)
                }
            }
            strokeCtx.strokePath()
            strokeCtx.restoreGState()
        }

        guard let strokeLayer = strokeCtx.makeImage() else { return nil }

        // 2. Composite the stroke layer onto the rendered photo.
        guard let finalCtx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        let fullRect = CGRect(x: 0, y: 0, width: width, height: height)
        finalCtx.draw(baseImage, in: fullRect)
        finalCtx.draw(strokeLayer, in: fullRect)
        return finalCtx.makeImage()
    }

    private static func parseHexRGB(_ hex: String) -> (CGFloat, CGFloat, CGFloat) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        return (r, g, b)
    }
}

#endif // canImport(CoreImage)
