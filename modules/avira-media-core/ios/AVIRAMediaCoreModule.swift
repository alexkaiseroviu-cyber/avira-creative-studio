import Foundation
import ExpoModulesCore

#if canImport(AVFoundation)
import AVFoundation
#endif
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(ImageIO)
import ImageIO
#endif

/// Native iOS media adapter. The TypeScript fallback remains active until this
/// module is compiled into an Expo/RN development build.
public final class AVIRAMediaCoreModule: Module {
  private var activeExporters: [String: AVAssetExportSession] = [:]
  private let exporterLock = NSLock()

  public func definition() -> ModuleDefinition {
    Name("AVIRAMediaCore")
    Events("onProxyProgress", "onExportProgress")
    Function("getCapabilities") { self.getCapabilities() }
    AsyncFunction("renderPreview") { (request: [String: Any], promise: Promise) in
      self.renderPreview(request) { result in
        switch result {
        case .success(let value): promise.resolve(value)
        case .failure(let error): promise.reject(error)
        }
      }
    }
    AsyncFunction("prepareProxy") { (request: [String: Any], promise: Promise) in
      self.prepareProxy(request) { result in
        switch result {
        case .success(let value): promise.resolve(value)
        case .failure(let error): promise.reject(error)
        }
      }
    }
    AsyncFunction("cancelProxy") { (operationId: String) in
      self.cancelProxy(operationId)
    }
    AsyncFunction("exportProject") { (request: [String: Any], promise: Promise) in
      self.exportProject(request) { result in
        switch result {
        case .success(let value): promise.resolve(value)
        case .failure(let error): promise.reject(error)
        }
      }
    }
    AsyncFunction("cancelExport") { (operationId: String) in self.cancelExport(operationId) }
  }

  func getCapabilities() -> [String: Bool] {
    #if canImport(AVFoundation) && canImport(ImageIO) && canImport(CoreGraphics)
    let proxyGeneration = true
    #else
    let proxyGeneration = false
    #endif
    return [
      "decoding": proxyGeneration,
      "proxyGeneration": proxyGeneration,
      "compositing": false,
      "audioMixing": false,
      "productionExport": proxyGeneration,
    ]
  }

  func renderPreview(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    #if canImport(AVFoundation) && canImport(ImageIO) && canImport(CoreGraphics)
    guard let sourceUri = request["sourceUri"] as? String,
          let timeUs = request["timeUs"] as? Double else {
      completion(.failure(structuredError(code: "preview_failed", nativeCode: 100, message: "Preview request is missing sourceUri or timeUs.")))
      return
    }
    let sourceURL = mediaURL(sourceUri)
    // Identify still images from their ImageIO container without decoding the
    // full-resolution bitmap just to decide which preview path to use.
    if let imageSource = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
       CGImageSourceGetCount(imageSource) > 0 {
      completion(.success(["frameUri": sourceURL.absoluteString, "timeUs": timeUs]))
      return
    }
    let width = CGFloat(request["width"] as? Double ?? 720)
    let height = CGFloat(request["height"] as? Double ?? 1280)
    DispatchQueue.global(qos: .userInitiated).async {
      let asset = AVURLAsset(url: sourceURL)
      let generator = AVAssetImageGenerator(asset: asset)
      generator.appliesPreferredTrackTransform = true
      generator.maximumSize = CGSize(width: max(1, width), height: max(1, height))
      do {
        let requestedTime = CMTime(value: Int64(max(0, timeUs)), timescale: 1_000_000)
        var actualTime = CMTime.zero
        let image = try generator.copyCGImage(at: requestedTime, actualTime: &actualTime)
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("avira-preview-\(UUID().uuidString).jpg")
        guard let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, "public.jpeg" as CFString, 1, nil) else {
          throw self.structuredError(code: "preview_failed", nativeCode: 113, message: "iOS could not encode the preview frame.")
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
          throw self.structuredError(code: "preview_failed", nativeCode: 114, message: "iOS could not finalize the preview frame.")
        }
        completion(.success(["frameUri": outputURL.absoluteString, "timeUs": CMTimeGetSeconds(actualTime) * 1_000_000]))
      } catch {
        completion(.failure(self.structuredError(code: "preview_failed", nativeCode: 115, message: error.localizedDescription)))
      }
    }
    #else
    completion(.failure(structuredError(code: "unavailable", nativeCode: 116, message: "iOS preview support is unavailable in this build.")))
    #endif
  }

  func prepareProxy(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    #if canImport(AVFoundation) && canImport(ImageIO) && canImport(CoreGraphics)
    guard let inputUri = request["inputUri"] as? String,
          let outputUri = request["outputUri"] as? String,
          let kind = request["kind"] as? String,
          let operationId = request["operationId"] as? String else {
      completion(.failure(structuredError(code: "proxy_failed", nativeCode: 102, message: "Proxy request is missing inputUri, outputUri, kind, or operationId.")))
      return
    }

    let inputURL = mediaURL(inputUri)
    let outputURL = exportURL(outputUri)
    try? FileManager.default.removeItem(at: outputURL)

    if kind == "photo" {
      preparePhotoProxy(request: request, inputURL: inputURL, outputURL: outputURL) { result in
        switch result {
        case .success:
          self.sendEvent("onProxyProgress", ["operationId": operationId, "progress": 1.0])
          completion(result)
        case .failure:
          try? FileManager.default.removeItem(at: outputURL)
          completion(result)
        }
      }
      return
    }

    guard kind == "video" || kind == "audio" else {
      completion(.failure(structuredError(code: "proxy_failed", nativeCode: 103, message: "Unsupported proxy media kind: \(kind).")))
      return
    }

    let asset = AVURLAsset(url: inputURL)
    let preset = kind == "audio" ? AVAssetExportPresetAppleM4A : AVAssetExportPresetMediumQuality
    guard let exporter = AVAssetExportSession(asset: asset, presetName: preset) else {
      completion(.failure(structuredError(code: "unavailable", nativeCode: 104, message: "iOS could not create a proxy exporter.")))
      return
    }

    exporter.outputURL = outputURL
    exporter.outputFileType = kind == "audio" ? .m4a : (outputURL.pathExtension.lowercased() == "mov" ? .mov : .mp4)
    exporter.shouldOptimizeForNetworkUse = false
    exporterLock.lock()
    activeExporters[operationId] = exporter
    exporterLock.unlock()

    let progressTimer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
    progressTimer.schedule(deadline: .now(), repeating: .milliseconds(250))
    progressTimer.setEventHandler { [weak self, weak exporter] in
      guard let self, let exporter else { return }
      self.sendEvent("onProxyProgress", ["operationId": operationId, "progress": Double(exporter.progress)])
    }
    progressTimer.resume()

    exporter.exportAsynchronously {
      progressTimer.cancel()
      self.exporterLock.lock()
      self.activeExporters.removeValue(forKey: operationId)
      self.exporterLock.unlock()
      switch exporter.status {
      case .completed:
        self.sendEvent("onProxyProgress", ["operationId": operationId, "progress": 1.0])
        completion(.success(["proxyUri": outputURL.absoluteString]))
      case .cancelled:
        try? FileManager.default.removeItem(at: outputURL)
        completion(.failure(self.structuredError(code: "cancelled", nativeCode: 105, message: "Native proxy preparation was cancelled.")))
      default:
        try? FileManager.default.removeItem(at: outputURL)
        let detail = exporter.error?.localizedDescription ?? "iOS proxy export failed."
        completion(.failure(self.structuredError(code: "proxy_failed", nativeCode: 106, message: detail)))
      }
    }
    #else
    completion(.failure(structuredError(code: "unavailable", nativeCode: 107, message: "AVFoundation/ImageIO proxy support is unavailable in this build.")))
    #endif
  }

  private func cancelProxy(_ operationId: String) {
    exporterLock.lock()
    let exporter = activeExporters[operationId]
    exporterLock.unlock()
    exporter?.cancelExport()
  }

  private func exportProject(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    #if canImport(AVFoundation)
    guard let sourceUri = request["sourceUri"] as? String,
          let outputUri = request["outputUri"] as? String,
          let operationId = request["operationId"] as? String else {
      completion(.failure(structuredError(code: "export_failed", nativeCode: 117, message: "Export request is missing sourceUri, outputUri, or operationId.")))
      return
    }
    let width = (request["width"] as? NSNumber)?.intValue ?? 0
    let height = (request["height"] as? NSNumber)?.intValue ?? 0
    let frameRate = (request["frameRate"] as? NSNumber)?.intValue ?? 0
    guard width > 0, height > 0, frameRate > 0 else {
      completion(.failure(structuredError(code: "export_failed", nativeCode: 123, message: "Export width, height, and frameRate must be positive.")))
      return
    }

    let inputURL = mediaURL(sourceUri)
    let outputURL = exportURL(outputUri)
    guard inputURL.isFileURL, outputURL.isFileURL else {
      completion(.failure(structuredError(code: "export_failed", nativeCode: 118, message: "iOS export requires local file URLs.")))
      return
    }
    try? FileManager.default.removeItem(at: outputURL)
    let asset = AVURLAsset(url: inputURL)
    let format = request["format"] as? String ?? "mp4"
    let quality = request["quality"] as? String ?? "high"
    let requestedPreset: String
    switch quality {
    case "balanced":
      requestedPreset = AVAssetExportPresetMediumQuality
    case "maximum" where format == "mov":
      requestedPreset = AVAssetExportPresetHEVCHighestQuality
    default:
      requestedPreset = AVAssetExportPresetHighestQuality
    }
    let compatiblePresets = AVAssetExportSession.exportPresets(compatibleWith: asset)
    let selectedPreset = compatiblePresets.contains(requestedPreset)
      ? requestedPreset
      : AVAssetExportPresetHighestQuality
    guard compatiblePresets.contains(selectedPreset),
          let exporter = AVAssetExportSession(asset: asset, presetName: selectedPreset) else {
      completion(.failure(structuredError(code: "unavailable", nativeCode: 119, message: "iOS could not create an exporter for the requested quality profile.")))
      return
    }
    exporter.outputURL = outputURL
    let outputFileType: AVFileType = format == "mov" ? .mov : .mp4
    guard exporter.supportedFileTypes.contains(outputFileType) else {
      completion(.failure(structuredError(code: "export_failed", nativeCode: 126, message: "The selected iOS export preset does not support the requested output format.")))
      return
    }
    exporter.outputFileType = outputFileType
    exporter.shouldOptimizeForNetworkUse = false
    if (request["includeAudio"] as? Bool) == false {
      let audioMix = AVMutableAudioMix()
      audioMix.inputParameters = asset.tracks(withMediaType: .audio).map { track in
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.setVolume(0.0, at: .zero)
        return parameters
      }
      exporter.audioMix = audioMix
    }
    if let startUs = request["sourceStartUs"] as? Double,
       let endUs = request["sourceEndUs"] as? Double,
       endUs > startUs {
      exporter.timeRange = CMTimeRange(
        start: CMTime(value: Int64(startUs), timescale: 1_000_000),
        duration: CMTime(value: Int64(endUs - startUs), timescale: 1_000_000)
      )
    }

    exporterLock.lock()
    activeExporters[operationId] = exporter
    exporterLock.unlock()

    do {
      exporter.videoComposition = try makeExportVideoComposition(asset: asset, width: width, height: height, frameRate: frameRate)
    } catch {
      exporterLock.lock()
      activeExporters.removeValue(forKey: operationId)
      exporterLock.unlock()
      try? FileManager.default.removeItem(at: outputURL)
      completion(.failure(error))
      return
    }

    let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
    timer.schedule(deadline: .now(), repeating: .milliseconds(250))
    timer.setEventHandler { [weak self, weak exporter] in
      guard let self, let exporter else { return }
      self.sendEvent("onExportProgress", ["operationId": operationId, "progress": Double(exporter.progress)])
    }
    timer.resume()
    exporter.exportAsynchronously {
      timer.cancel()
      self.exporterLock.lock()
      self.activeExporters.removeValue(forKey: operationId)
      self.exporterLock.unlock()
      switch exporter.status {
      case .completed:
        self.sendEvent("onExportProgress", ["operationId": operationId, "progress": 1.0])
        completion(.success([
          "outputUri": outputURL.absoluteString,
          "durationUs": Int64(CMTimeGetSeconds(exporter.timeRange.duration) * 1_000_000),
          "width": width,
          "height": height,
          "frameRateCeiling": frameRate
        ]))
      case .cancelled:
        try? FileManager.default.removeItem(at: outputURL)
        completion(.failure(self.structuredError(code: "cancelled", nativeCode: 120, message: "Native production export was cancelled.")))
      default:
        try? FileManager.default.removeItem(at: outputURL)
        completion(.failure(self.structuredError(code: "export_failed", nativeCode: 121, message: exporter.error?.localizedDescription ?? "iOS production export failed.")))
      }
    }
    #else
    completion(.failure(structuredError(code: "unavailable", nativeCode: 122, message: "AVFoundation export support is unavailable in this build.")))
    #endif
  }


  private func makeExportVideoComposition(asset: AVAsset, width: Int, height: Int, frameRate: Int) throws -> AVMutableVideoComposition {
    guard let track = asset.tracks(withMediaType: .video).first else {
      throw structuredError(code: "export_failed", nativeCode: 124, message: "The source asset has no video track.")
    }

    // Normalize the track's preferred orientation, then scale it uniformly
    // into the requested canvas. This preserves the complete source frame.
    let preferred = track.preferredTransform
    let orientedBounds = CGRect(origin: .zero, size: track.naturalSize).applying(preferred)
    let sourceWidth = abs(orientedBounds.width)
    let sourceHeight = abs(orientedBounds.height)
    guard sourceWidth > 0, sourceHeight > 0 else {
      throw structuredError(code: "export_failed", nativeCode: 125, message: "The source video track has invalid dimensions.")
    }

    let canvasWidth = CGFloat(width)
    let canvasHeight = CGFloat(height)
    let scale = min(canvasWidth / sourceWidth, canvasHeight / sourceHeight)
    let offsetX = (canvasWidth - sourceWidth * scale) / 2
    let offsetY = (canvasHeight - sourceHeight * scale) / 2
    let fitTransform = CGAffineTransform(
      a: preferred.a * scale,
      b: preferred.b * scale,
      c: preferred.c * scale,
      d: preferred.d * scale,
      tx: (preferred.tx - orientedBounds.minX) * scale + offsetX,
      ty: (preferred.ty - orientedBounds.minY) * scale + offsetY
    )

    let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
    layerInstruction.setTransform(fitTransform, at: .zero)

    let instruction = AVMutableVideoCompositionInstruction()
    instruction.timeRange = CMTimeRange(start: .zero, duration: asset.duration)
    instruction.layerInstructions = [layerInstruction]

    let composition = AVMutableVideoComposition()
    composition.renderSize = CGSize(width: width, height: height)
    composition.frameDuration = CMTime(value: 1, timescale: Int32(frameRate))
    composition.instructions = [instruction]
    return composition
  }

  private func cancelExport(_ operationId: String) {
    exporterLock.lock(); let exporter = activeExporters[operationId]; exporterLock.unlock(); exporter?.cancelExport()
  }

  #if canImport(ImageIO) && canImport(CoreGraphics)
  private func preparePhotoProxy(request: [String: Any], inputURL: URL, outputURL: URL, completion: @escaping (Result<[String: Any], Error>) -> Void) {
    guard let source = CGImageSourceCreateWithURL(inputURL as CFURL, nil),
          CGImageSourceGetCount(source) > 0 else {
      completion(.failure(structuredError(code: "proxy_failed", nativeCode: 108, message: "iOS could not decode the source photo.")))
      return
    }

    let maxWidth = max(1, Int(request["maxWidth"] as? Double ?? 2048))
    let maxHeight = max(1, Int(request["maxHeight"] as? Double ?? 2048))
    // ImageIO downsamples during decode and applies EXIF orientation, avoiding
    // a full-resolution bitmap allocation for large camera originals.
    let thumbnailOptions: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceThumbnailMaxPixelSize: max(maxWidth, maxHeight),
      kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
      completion(.failure(structuredError(code: "proxy_failed", nativeCode: 108, message: "iOS could not decode the source photo.")))
      return
    }

    let sourceWidth = CGFloat(image.width)
    let sourceHeight = CGFloat(image.height)
    let scale = min(1.0, min(CGFloat(maxWidth) / sourceWidth, CGFloat(maxHeight) / sourceHeight))
    let width = max(1, Int((sourceWidth * scale).rounded()))
    let height = max(1, Int((sourceHeight * scale).rounded()))
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
      completion(.failure(structuredError(code: "proxy_failed", nativeCode: 109, message: "iOS could not allocate the photo proxy surface.")))
      return
    }

    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let resized = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, "public.jpeg" as CFString, 1, nil) else {
      completion(.failure(structuredError(code: "proxy_failed", nativeCode: 110, message: "iOS could not create the photo proxy output.")))
      return
    }

    CGImageDestinationAddImage(destination, resized, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
      completion(.failure(structuredError(code: "proxy_failed", nativeCode: 111, message: "iOS could not finalize the photo proxy output.")))
      return
    }
    completion(.success(["proxyUri": outputURL.absoluteString]))
  }
  #endif

  private func mediaURL(_ value: String) -> URL {
    if let url = URL(string: value), url.isFileURL { return url }
    if let url = URL(string: value), url.scheme == "local" {
      return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(url.host ?? "avira", isDirectory: true)
        .appendingPathComponent(url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
    }
    return URL(fileURLWithPath: value)
  }

  private func exportURL(_ value: String) -> URL {
    let url = mediaURL(value)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    return url
  }

  private func structuredError(code: String, nativeCode: Int, message: String, recoverable: Bool = true) -> NSError {
    NSError(domain: "AVIRAMediaCore", code: nativeCode, userInfo: [
      NSLocalizedDescriptionKey: message,
      "aviraCode": code,
      "recoverable": recoverable,
      "message": message,
    ])
  }
}
