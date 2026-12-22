import Foundation
#if canImport(CoreImage)
import CoreImage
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

        // 1. Rotation (quarter turns)
        let rotation = AVIRAPhotoCrop.normalizeRotation(document.crop.rotation)
        if rotation != 0 {
            output = rotate(output, degrees: rotation)
        }

        // 2. Crop to geometry (in the rotated frame)
        let cropRect = CGRect(x: geometry.x, y: geometry.y, width: geometry.width, height: geometry.height)
        output = output.cropped(to: cropRect)

        // 3. Adjustment filter chain
        if !params.isIdentity {
            output = applyAdjustments(output, params: params)
        }

        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(output, from: output.extent) else {
            throw AVIRAPhotoRenderError.renderFailed("Could not create CGImage from rendered output")
        }
        #if canImport(UIKit)
        return PhotoImage(cgImage: cgImage, scale: source.scale, orientation: source.imageOrientation)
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

        // Exposure + brightness + contrast + saturation via CIColorControls
        if params.exposureEv != 0 || params.brightness != 0 || params.contrast != 1 || params.saturation != 1 {
            #if canImport(UIKit)
            let filter = CIFilter.colorControls()
            filter.inputImage = output
            filter.ev = params.exposureEv
            filter.brightness = params.brightness
            filter.contrast = params.contrast
            filter.saturation = params.saturation
            output = filter.outputImage ?? output
            #else
            // The typed CIFilter factories are iOS-only in the macOS SDK;
            // name-based filters compile everywhere and fall back to the
            // unadjusted image when a filter is unavailable at runtime.
            if let filter = CIFilter(name: "CIColorControls") {
                filter.setValue(output, forKey: kCIInputImageKey)
                filter.setValue(params.exposureEv, forKey: "inputEV")
                filter.setValue(params.brightness, forKey: "inputBrightness")
                filter.setValue(params.contrast, forKey: "inputContrast")
                filter.setValue(params.saturation, forKey: "inputSaturation")
                output = filter.outputImage ?? output
            }
            #endif
        }

        // Warmth via CITemperatureAndTint (white balance shift)
        if params.temperatureDelta != 0 {
            // Neutral is 6500K; positive delta = warmer (lower Kelvin toward target)
            let clamped = max(-3000, min(3000, params.temperatureDelta))
            #if canImport(UIKit)
            let filter = CIFilter.temperatureAndTint()
            filter.inputImage = output
            filter.neutral = 6500
            filter.targetNeutral = 6500 - clamped
            output = filter.outputImage ?? output
            #else
            if let filter = CIFilter(name: "CITemperatureAndTint") {
                filter.setValue(output, forKey: kCIInputImageKey)
                filter.setValue(6500.0, forKey: "inputNeutral")
                filter.setValue(6500.0 - clamped, forKey: "inputTargetNeutral")
                output = filter.outputImage ?? output
            }
            #endif
        }

        return output
    }

    private static func rotate(_ input: CIImage, degrees: Int) -> CIImage {
        let normalized = AVIRAPhotoCrop.normalizeRotation(degrees)
        guard normalized != 0 else { return input }
        let angle = Double(normalized) * .pi / 180.0
        #if canImport(UIKit)
        let filter = CIFilter.rotate()
        filter.inputImage = input
        filter.angle = angle
        return filter.outputImage ?? input
        #else
        guard let filter = CIFilter(name: "CIRotate") else { return input }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(angle, forKey: "inputAngle")
        return filter.outputImage ?? input
        #endif
    }

    // MARK: - Platform bridge

    private static func coreImageFrom(_ image: PhotoImage) -> CIImage? {
        #if canImport(UIKit)
        guard let cgImage = image.cgImage else { return nil }
        return CIImage(cgImage: cgImage)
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
