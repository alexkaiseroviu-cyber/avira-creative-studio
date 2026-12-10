import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers

/// Core Image photo pipeline for A.V.I.R.A.
/// Real pixel processing for global adjustments + crop/transform.
enum AVIRAPhotoPipeline {
  struct RenderOutput {
    let uri: String
    let width: Int
    let height: Int
    let bytes: Int64
    let colorSpace: String
  }

  enum PipelineError: Error {
    case sourceMissing
    case decodeFailed
    case writeFailed
    case invalidDocument
  }

  struct Crop {
    var x: Double = 0
    var y: Double = 0
    var width: Double = 1
    var height: Double = 1
    var rotation: Double = 0
    var straighten: Double = 0
    var flipHorizontal: Bool = false
    var flipVertical: Bool = false
  }

  struct PhotoDoc {
    var sourceUri: String?
    var exposure: Double = 0
    var contrast: Double = 0
    var brightness: Double = 0
    var highlights: Double = 0
    var shadows: Double = 0
    var temperature: Double = 0
    var tint: Double = 0
    var saturation: Double = 0
    var vibrance: Double = 0
    var sharpen: Double = 0
    var vignette: Double = 0
    var blackAndWhite: Bool = false
    var crop: Crop = Crop()
  }

  static func renderPreview(
    documentJson: String,
    maxDimension: Int,
    quality: String,
    outputDirectory: URL
  ) throws -> RenderOutput {
    let doc = try parseDocument(documentJson)
    guard let sourceUri = doc.sourceUri, !sourceUri.isEmpty else { throw PipelineError.sourceMissing }
    let sourceURL = resolveURL(sourceUri)
    let context = CIContext(options: [.useSoftwareRenderer: false])
    guard var image = loadCIImage(from: sourceURL) else { throw PipelineError.decodeFailed }
    image = applyAdjustments(image, document: doc)
    image = applyCropAndTransform(image, crop: doc.crop)
    let scale = scaleFactor(for: image.extent.size, maxDimension: maxDimension)
    if scale < 1 {
      image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    }
    try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
    let q = quality == "draft" ? 0.72 : 0.88
    return try writeJPEG(image: image, context: context, directory: outputDirectory, quality: q)
  }

  static func renderFull(documentJson: String, outputDirectory: URL) throws -> RenderOutput {
    try renderPreview(documentJson: documentJson, maxDimension: 16384, quality: "final", outputDirectory: outputDirectory)
  }

  static func exportPhoto(
    documentJson: String,
    format: String,
    quality: Double,
    colorSpace: String,
    outputURL: URL
  ) throws -> RenderOutput {
    let doc = try parseDocument(documentJson)
    guard let sourceUri = doc.sourceUri, !sourceUri.isEmpty else { throw PipelineError.sourceMissing }
    let sourceURL = resolveURL(sourceUri)
    let context = CIContext(options: [.useSoftwareRenderer: false])
    guard var image = loadCIImage(from: sourceURL) else { throw PipelineError.decodeFailed }
    image = applyAdjustments(image, document: doc)
    image = applyCropAndTransform(image, crop: doc.crop)
    let dir = outputURL.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    switch format.lowercased() {
    case "png":
      return try writePNG(image: image, context: context, url: outputURL)
    default:
      return try writeJPEG(image: image, context: context, url: outputURL, quality: quality)
    }
  }

  // MARK: - Adjustments

  private static func applyAdjustments(_ input: CIImage, document doc: PhotoDoc) -> CIImage {
    var image = input

    if doc.exposure != 0 {
      let f = CIFilter.exposureAdjust()
      f.inputImage = image
      f.ev = Float(doc.exposure / 100.0)
      image = f.outputImage ?? image
    }

    if doc.contrast != 0 || doc.brightness != 0 || doc.saturation != 0 || doc.blackAndWhite {
      let f = CIFilter.colorControls()
      f.inputImage = image
      f.contrast = Float(1.0 + doc.contrast / 200.0)
      f.brightness = Float(doc.brightness / 200.0)
      f.saturation = doc.blackAndWhite ? 0 : Float(1.0 + doc.saturation / 100.0)
      image = f.outputImage ?? image
    }

    if doc.highlights != 0 || doc.shadows != 0 {
      let f = CIFilter.highlightShadowAdjust()
      f.inputImage = image
      f.highlightAmount = Float(1.0 - doc.highlights / 200.0)
      f.shadowAmount = Float(doc.shadows / 100.0)
      image = f.outputImage ?? image
    }

    if doc.temperature != 0 || doc.tint != 0 {
      let f = CIFilter.temperatureAndTint()
      f.inputImage = image
      // Neutral ~6500K; UI ±100 maps to a modest Kelvin shift
      let kelvin = 6500.0 + doc.temperature * 20.0
      f.neutral = CIVector(x: CGFloat(kelvin), y: CGFloat(doc.tint * 2.0))
      f.targetNeutral = CIVector(x: 6500, y: 0)
      image = f.outputImage ?? image
    }

    if doc.vibrance != 0 {
      let f = CIFilter.vibrance()
      f.inputImage = image
      f.amount = Float(doc.vibrance / 100.0)
      image = f.outputImage ?? image
    }

    if doc.sharpen != 0 {
      let f = CIFilter.sharpenLuminance()
      f.inputImage = image
      f.sharpness = Float(doc.sharpen / 50.0)
      image = f.outputImage ?? image
    }

    if doc.vignette != 0 {
      let f = CIFilter.vignette()
      f.inputImage = image
      f.intensity = Float(doc.vignette / 50.0)
      f.radius = 1.5
      image = f.outputImage ?? image
    }

    return image
  }

  private static func applyCropAndTransform(_ input: CIImage, crop: Crop) -> CIImage {
    var image = input
    let extent = image.extent
    var transform = CGAffineTransform.identity

    if crop.flipHorizontal {
      transform = transform.scaledBy(x: -1, y: 1).translatedBy(x: -extent.width, y: 0)
    }
    if crop.flipVertical {
      transform = transform.scaledBy(x: 1, y: -1).translatedBy(x: 0, y: -extent.height)
    }
    let degrees = crop.rotation + crop.straighten
    if degrees != 0 {
      let radians = degrees * .pi / 180
      transform = transform.translatedBy(x: extent.midX, y: extent.midY)
        .rotated(by: CGFloat(radians))
        .translatedBy(x: -extent.midX, y: -extent.midY)
    }
    if transform != .identity {
      image = image.transformed(by: transform)
    }

    let bounds = image.extent
    let cw = max(0.01, min(1.0, crop.width))
    let ch = max(0.01, min(1.0, crop.height))
    if crop.x != 0 || crop.y != 0 || cw != 1 || ch != 1 {
      let rect = CGRect(
        x: bounds.minX + bounds.width * crop.x,
        y: bounds.minY + bounds.height * (1.0 - crop.y - ch),
        width: bounds.width * cw,
        height: bounds.height * ch
      )
      image = image.cropped(to: rect)
      image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
    }
    return image
  }

  // MARK: - IO

  private static func loadCIImage(from url: URL) -> CIImage? {
    CIImage(contentsOf: url, options: [.applyOrientationProperty: true])
  }

  private static func scaleFactor(for size: CGSize, maxDimension: Int) -> CGFloat {
    let maxSide = max(size.width, size.height)
    guard maxSide > CGFloat(maxDimension) else { return 1 }
    return CGFloat(maxDimension) / maxSide
  }

  private static func writeJPEG(image: CIImage, context: CIContext, directory: URL, quality: Double) throws -> RenderOutput {
    let url = directory.appendingPathComponent("avira-photo-\(UUID().uuidString).jpg")
    return try writeJPEG(image: image, context: context, url: url, quality: quality)
  }

  private static func writeJPEG(image: CIImage, context: CIContext, url: URL, quality: Double) throws -> RenderOutput {
    let extent = image.extent.integral
    guard let cg = context.createCGImage(image, from: extent) else { throw PipelineError.writeFailed }
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
      throw PipelineError.writeFailed
    }
    CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { throw PipelineError.writeFailed }
    let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
    return RenderOutput(uri: url.absoluteString, width: Int(extent.width), height: Int(extent.height), bytes: bytes, colorSpace: "srgb")
  }

  private static func writePNG(image: CIImage, context: CIContext, url: URL) throws -> RenderOutput {
    let extent = image.extent.integral
    guard let cg = context.createCGImage(image, from: extent) else { throw PipelineError.writeFailed }
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
      throw PipelineError.writeFailed
    }
    CGImageDestinationAddImage(dest, cg, nil)
    guard CGImageDestinationFinalize(dest) else { throw PipelineError.writeFailed }
    let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
    return RenderOutput(uri: url.absoluteString, width: Int(extent.width), height: Int(extent.height), bytes: bytes, colorSpace: "srgb")
  }

  private static func resolveURL(_ uri: String) -> URL {
    if let url = URL(string: uri), url.isFileURL { return url }
    if let url = URL(string: uri), url.scheme == "local" {
      return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(url.host ?? "avira", isDirectory: true)
        .appendingPathComponent(url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
    }
    return URL(fileURLWithPath: uri)
  }

  private static func parseDocument(_ json: String) throws -> PhotoDoc {
    guard let data = json.data(using: .utf8),
          let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw PipelineError.invalidDocument
    }
    var doc = PhotoDoc()
    doc.sourceUri = obj["sourceUri"] as? String
    doc.blackAndWhite = obj["blackAndWhite"] as? Bool ?? false
    if let adj = obj["adjustments"] as? [String: Any] {
      func d(_ k: String) -> Double { (adj[k] as? NSNumber)?.doubleValue ?? 0 }
      doc.exposure = d("exposure")
      doc.contrast = d("contrast")
      doc.brightness = d("brightness")
      doc.highlights = d("highlights")
      doc.shadows = d("shadows")
      doc.temperature = d("temperature")
      doc.tint = d("tint")
      doc.saturation = d("saturation")
      doc.vibrance = d("vibrance")
      doc.sharpen = d("sharpen")
      doc.vignette = d("vignette")
    }
    if let c = obj["crop"] as? [String: Any] {
      doc.crop.x = (c["x"] as? NSNumber)?.doubleValue ?? 0
      doc.crop.y = (c["y"] as? NSNumber)?.doubleValue ?? 0
      doc.crop.width = (c["width"] as? NSNumber)?.doubleValue ?? 1
      doc.crop.height = (c["height"] as? NSNumber)?.doubleValue ?? 1
      doc.crop.rotation = (c["rotation"] as? NSNumber)?.doubleValue ?? 0
      doc.crop.straighten = (c["straighten"] as? NSNumber)?.doubleValue ?? 0
      doc.crop.flipHorizontal = c["flipHorizontal"] as? Bool ?? false
      doc.crop.flipVertical = c["flipVertical"] as? Bool ?? false
    }
    return doc
  }
}
