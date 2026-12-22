import Foundation
#if canImport(CoreImage)
import CoreImage
#endif
#if canImport(ImageIO)
import ImageIO
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Errors produced by the native photo render pipeline.
public enum AVIRAPhotoRenderError: Error, Equatable {
    case missingSource
    case unsupportedSource
    case renderFailed(String)
    case saveFailed(String)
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
/// This is the native replacement for the RN `renderPhoto` bridge call
/// (issue #64 rule 6: direct Swift APIs, no JS runtime).
public enum AVIRAPhotoRenderEngine {

    /// Renders the photo document's edits onto the given source image.
    ///
    /// - Parameters:
    ///   - document: The photo document holding adjustments and crop state.
    ///   - source: The source image to render onto.
    /// - Returns: The rendered image at crop output resolution.
    /// - Throws: `AVIRAPhotoRenderError` on failure.
    public static func render(document: AVIRAPhotoDocument, source: PhotoImage) throws -> PhotoImage {
        guard let input = coreImageFrom(source) else {
            throw AVIRAPhotoRenderError.unsupportedSource
        }

        let params = AVIRAPhotoRenderParams.from(adjustments: document.adjustments)
        let geometry = aviraComputePhotoCrop(
            sourceWidth: Int(input.extent.width),
            sourceHeight: Int(input.extent.height),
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

        let context = CIContext(options: nil)
        guard let cgImage = context.createCGImage(output, from: output.extent) else {
            throw AVIRAPhotoRenderError.renderFailed("Could not create CGImage from rendered output")
        }
        #if canImport(UIKit)
        return PhotoImage(cgImage: cgImage, scale: source.scale, orientation: .up)
        #elseif canImport(AppKit)
        return PhotoImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        #else
        throw AVIRAPhotoRenderError.renderFailed("Unsupported platform")
        #endif
    }

    /// Renders and returns JPEG data for save/share.
    public static func renderJPEG(document: AVIRAPhotoDocument, source: PhotoImage, quality: Double = 0.92) throws -> Data {
        let image = try render(document: document, source: source)
        guard let data = aviraJPEGData(from: image, quality: quality) else {
            throw AVIRAPhotoRenderError.renderFailed("Could not encode JPEG data")
        }
        return data
    }

    // MARK: - Filter chain

    private static func applyAdjustments(_ input: CIImage, params: AVIRAPhotoRenderParams) -> CIImage {
        var output = input

        // Exposure via CIExposureAdjust (inputEV is not valid on CIColorControls)
        if params.exposureEv != 0 {
            if let filter = CIFilter(name: "CIExposureAdjust") {
                filter.setValue(output, forKey: kCIInputImageKey)
                filter.setValue(params.exposureEv, forKey: kCIInputEVKey)
                output = filter.outputImage ?? output
            }
        }

        // Brightness + contrast + saturation via CIColorControls
        if params.brightness != 0 || params.contrast != 1 || params.saturation != 1 {
            if let filter = CIFilter(name: "CIColorControls") {
                filter.setValue(output, forKey: kCIInputImageKey)
                filter.setValue(params.brightness, forKey: kCIInputBrightnessKey)
                filter.setValue(params.contrast, forKey: kCIInputContrastKey)
                filter.setValue(params.saturation, forKey: kCIInputSaturationKey)
                output = filter.outputImage ?? output
            }
        }

        // Warmth via CITemperatureAndTint (requires CIVector, not Double)
        if params.temperatureDelta != 0 {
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
        if let cgImage = image.cgImage {
            return CIImage(cgImage: cgImage)
        }
        return image.ciImage
        #elseif canImport(AppKit)
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let cgImage = bitmap.cgImage else { return nil }
        return CIImage(cgImage: cgImage)
        #else
        return nil
        #endif
    }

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
}

#endif // canImport(CoreImage)
