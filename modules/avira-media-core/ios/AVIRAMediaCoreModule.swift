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
#if canImport(CoreAudio)
import CoreAudio
#endif

/// Native iOS media adapter. The TypeScript fallback remains active until this
/// module is compiled into an Expo/RN development build.
public final class AVIRAMediaCoreModule: Module {
  // Phase 0: proxy and production-export sessions live in separate
  // registries so cancelling one domain can never cancel the other.
  private var activeProxyExporters: [String: AVAssetExportSession] = [:]
  private var activeExportExporters: [String: AVAssetExportSession] = [:]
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
    AsyncFunction("probeMedia") { (request: [String: Any], promise: Promise) in
      self.probeMedia(request) { result in
        switch result {
        case .success(let value): promise.resolve(value)
        case .failure(let error): promise.reject(error)
        }
      }
    }
    AsyncFunction("extractWaveformPeaks") { (request: [String: Any], promise: Promise) in
      self.extractWaveformPeaks(request) { result in
        switch result {
        case .success(let value): promise.resolve(value)
        case .failure(let error): promise.reject(error)
        }
      }
    }
    AsyncFunction("buildComposition") { (request: [String: Any], promise: Promise) in
      self.buildComposition(request) { result in
        switch result {
        case .success(let value): promise.resolve(value)
        case .failure(let error): promise.reject(error)
        }
      }
    }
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
        let outputURL = self.previewCacheDirectory().appendingPathComponent("avira-preview-\(UUID().uuidString).jpg")
        guard let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, "public.jpeg" as CFString, 1, nil) else {
          throw self.structuredError(code: "preview_failed", nativeCode: 113, message: "iOS could not encode the preview frame.")
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
          throw self.structuredError(code: "preview_failed", nativeCode: 114, message: "iOS could not finalize the preview frame.")
        }
        self.prunePreviewCache()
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
    let finalOutputURL = exportURL(outputUri)
    // Photo proxies are written synchronously by ImageIO; AVAssetExportSession
    // proxies render into a temp sibling and are renamed on completion below.
    let outputURL = kind == "photo" ? finalOutputURL : temporarySibling(of: finalOutputURL)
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
    exporter.outputFileType = kind == "audio" ? .m4a : (finalOutputURL.pathExtension.lowercased() == "mov" ? .mov : .mp4)
    exporter.shouldOptimizeForNetworkUse = false
    if kind == "video",
       let maxWidth = request["maxWidth"] as? Double, maxWidth > 0,
       let maxHeight = request["maxHeight"] as? Double, maxHeight > 0,
       let videoTrack = asset.tracks(withMediaType: .video).first {
      // Honour the requested proxy bounds as closely as AVAssetExportSession
      // allows: fit-scale the source into the max box via a video composition.
      let natural = videoTrack.naturalSize.applying(videoTrack.preferredTransform)
      let sourceWidth = max(1, abs(natural.width))
      let sourceHeight = max(1, abs(natural.height))
      let scale = min(1.0, min(maxWidth / sourceWidth, maxHeight / sourceHeight))
      let targetWidth = max(2, Int((sourceWidth * scale) / 2) * 2)
      let targetHeight = max(2, Int((sourceHeight * scale) / 2) * 2)
      if let composition = try? makeExportVideoComposition(asset: asset, width: targetWidth, height: targetHeight, frameRate: 30) {
        exporter.videoComposition = composition
      }
    }
    exporterLock.lock()
    activeProxyExporters[operationId] = exporter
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
      self.activeProxyExporters.removeValue(forKey: operationId)
      self.exporterLock.unlock()
      switch exporter.status {
      case .completed:
        let size = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else {
          try? FileManager.default.removeItem(at: outputURL)
          completion(.failure(self.structuredError(code: "proxy_failed", nativeCode: 128, message: "iOS proxy export produced an empty output file.")))
          return
        }
        do {
          try? FileManager.default.removeItem(at: finalOutputURL)
          try FileManager.default.moveItem(at: outputURL, to: finalOutputURL)
        } catch {
          try? FileManager.default.removeItem(at: outputURL)
          completion(.failure(self.structuredError(code: "storage", nativeCode: 129, message: "iOS could not publish the validated proxy output.")))
          return
        }
        self.sendEvent("onProxyProgress", ["operationId": operationId, "progress": 1.0])
        completion(.success(["proxyUri": finalOutputURL.absoluteString]))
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
    let exporter = activeProxyExporters[operationId]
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
    let finalOutputURL = exportURL(outputUri)
    let outputURL = temporarySibling(of: finalOutputURL)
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
    let outputFileType: AVFileType = format == "mov" ? .mov : .mp4
    let presetCandidates = requestedPreset == AVAssetExportPresetHighestQuality
      ? [requestedPreset]
      : [requestedPreset, AVAssetExportPresetHighestQuality]
    var exporter: AVAssetExportSession?
    for preset in presetCandidates where compatiblePresets.contains(preset) {
      if let candidate = AVAssetExportSession(asset: asset, presetName: preset),
         candidate.supportedFileTypes.contains(outputFileType) {
        exporter = candidate
        break
      }
    }
    guard let exporter else {
      completion(.failure(structuredError(code: "unavailable", nativeCode: 119, message: "iOS could not create an exporter compatible with the requested quality and output format.")))
      return
    }
    exporter.outputURL = outputURL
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
    activeExportExporters[operationId] = exporter
    exporterLock.unlock()

    do {
      exporter.videoComposition = try makeExportVideoComposition(asset: asset, width: width, height: height, frameRate: frameRate)
    } catch {
      exporterLock.lock()
      activeExportExporters.removeValue(forKey: operationId)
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
      self.activeExportExporters.removeValue(forKey: operationId)
      self.exporterLock.unlock()
      switch exporter.status {
      case .completed:
        // Validate before publishing: the temp output must exist, be
        // non-empty, and carry a positive duration.
        let size = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        // timeRange is infinite when no explicit source range was requested;
        // fall back to the asset duration in that case.
        let rangedDuration = CMTimeGetSeconds(exporter.timeRange.duration)
        let durationSeconds = rangedDuration.isFinite ? rangedDuration : CMTimeGetSeconds(asset.duration)
        guard size > 0, durationSeconds.isFinite, durationSeconds > 0 else {
          try? FileManager.default.removeItem(at: outputURL)
          completion(.failure(self.structuredError(code: "export_failed", nativeCode: 126, message: "iOS export produced an empty or invalid output file.")))
          return
        }
        do {
          try? FileManager.default.removeItem(at: finalOutputURL)
          try FileManager.default.moveItem(at: outputURL, to: finalOutputURL)
        } catch {
          try? FileManager.default.removeItem(at: outputURL)
          completion(.failure(self.structuredError(code: "storage", nativeCode: 127, message: "iOS could not publish the validated export output.")))
          return
        }
        self.sendEvent("onExportProgress", ["operationId": operationId, "progress": 1.0])
        completion(.success([
          "outputUri": finalOutputURL.absoluteString,
          "durationUs": Int64(durationSeconds * 1_000_000),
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



  // MARK: - Phase 1 probe, waveform peaks, composition building

  private func gcdInt(_ a: Int, _ b: Int) -> Int {
    var x = abs(a)
    var y = abs(b)
    while y != 0 { let t = x % y; x = y; y = t }
    return max(1, x)
  }

  private func fourCharCodeString(_ code: UInt32) -> String {
    var result = ""
    for shift in [24, 16, 8, 0] {
      let byte = UInt8((code >> UInt32(shift)) & 0xff)
      if byte >= 32 && byte < 127, let scalar = UnicodeScalar(UInt32(byte)) {
        result.append(Character(scalar))
      }
    }
    return result
  }

  /// Phase 1 media probe. Reports only what AVFoundation actually exposes;
  /// undeterminable fields are omitted (the TS normaliser maps them to null).
  func probeMedia(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    #if canImport(AVFoundation)
    guard let uri = request["uri"] as? String else {
      completion(.failure(structuredError(code: "unavailable", nativeCode: 130, message: "Probe request is missing uri.")))
      return
    }
    let asset = AVURLAsset(url: mediaURL(uri))
    var result: [String: Any] = [:]
    let durationSeconds = CMTimeGetSeconds(asset.duration)
    if durationSeconds.isFinite && durationSeconds > 0 {
      result["durationUs"] = Int64(durationSeconds * 1_000_000)
    }
    if let videoTrack = asset.tracks(withMediaType: .video).first {
      let oriented = videoTrack.naturalSize.applying(videoTrack.preferredTransform)
      if oriented.width != 0 && oriented.height != 0 {
        result["width"] = Int(abs(oriented.width))
        result["height"] = Int(abs(oriented.height))
      }
      let transform = videoTrack.preferredTransform
      let degrees = Int((atan2(transform.b, transform.a) * 180 / Double.pi).rounded())
      result["rotation"] = ((degrees % 360) + 360) % 360
      let fps = videoTrack.nominalFrameRate
      if fps > 0 {
        let num = Int((Double(fps) * 1000).rounded())
        let divisor = gcdInt(num, 1000)
        result["frameRate"] = ["num": num / divisor, "den": 1000 / divisor]
      }
      if let format = videoTrack.formatDescriptions.first {
        let description = format as! CMFormatDescription
        let codec = fourCharCodeString(CMFormatDescriptionGetMediaSubType(description))
        if !codec.isEmpty { result["codec"] = codec }
        if codec.hasPrefix("dvh") || codec.hasPrefix("dvhe") { result["hdrFormat"] = "dolby-vision" }
        if let extensions = CMFormatDescriptionGetExtensions(description) as? [String: Any] {
          if let primaries = extensions["ColorPrimaries"] as? String { result["colorPrimaries"] = primaries }
          if let matrix = extensions["YCbCrMatrix"] as? String { result["colorMatrix"] = matrix }
          if let transfer = extensions["TransferFunction"] as? String {
            result["colorTransfer"] = transfer
            if transfer.contains("ST_2084") || transfer.contains("PQ") { result["hdrFormat"] = "pq" }
            if transfer.contains("HLG") { result["hdrFormat"] = "hlg" }
          }
        }
      }
    }
    if let audioTrack = asset.tracks(withMediaType: .audio).first,
       let format = audioTrack.formatDescriptions.first {
      let description = format as! CMFormatDescription
      if let basic = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee {
        if basic.mChannelsPerFrame > 0 { result["audioChannels"] = Int(basic.mChannelsPerFrame) }
        if basic.mSampleRate > 0 { result["audioSampleRate"] = Int(basic.mSampleRate) }
      }
    }
    completion(.success(result))
    #else
    completion(.failure(structuredError(code: "unavailable", nativeCode: 131, message: "AVFoundation probe support is unavailable in this build.")))
    #endif
  }

  /// Phase 1 waveform peaks (iOS): decode PCM via AVAssetReader and reduce
  /// to min/max buckets. Android returns a typed unsupported result instead
  /// of fabricated peaks.
  func extractWaveformPeaks(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    #if canImport(AVFoundation) && canImport(CoreAudio)
    guard let uri = request["uri"] as? String else {
      completion(.failure(structuredError(code: "unavailable", nativeCode: 132, message: "Waveform request is missing uri.")))
      return
    }
    let bucketCount = min(4096, max(16, (request["bucketCount"] as? NSNumber)?.intValue ?? 512))
    DispatchQueue.global(qos: .utility).async {
      let asset = AVURLAsset(url: self.mediaURL(uri))
      guard let track = asset.tracks(withMediaType: .audio).first else {
        completion(.success(["supported": false, "reason": "The source has no audio track."]))
        return
      }
      do {
        let reader = try AVAssetReader(asset: asset)
        let settings: [String: Any] = [
          AVFormatIDKey: kAudioFormatLinearPCM,
          AVLinearPCMBitDepthKey: 16,
          AVLinearPCMIsBigEndianKey: false,
          AVLinearPCMIsFloatKey: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
          completion(.success(["supported": false, "reason": "iOS could not attach an audio reader output."]))
          return
        }
        reader.add(output)
        var sampleRate = 0
        if let format = track.formatDescriptions.first {
          let description = format as! CMFormatDescription
          if let basic = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee {
            sampleRate = Int(basic.mSampleRate)
          }
        }
        let durationSeconds = CMTimeGetSeconds(asset.duration)
        let estimatedSamples = sampleRate > 0 && durationSeconds.isFinite ? max(1, Int(durationSeconds * Double(sampleRate))) : 0
        let samplesPerBucket = max(1, estimatedSamples / bucketCount)
        guard reader.startReading() else {
          completion(.failure(self.structuredError(code: "unknown", nativeCode: 133, message: "iOS could not start reading audio samples.")))
          return
        }
        var buckets: [[String: Double]] = []
        var currentMin: Float = 1
        var currentMax: Float = -1
        var currentCount = 0
        while reader.status == .reading, let buffer = output.copyNextSampleBuffer() {
          guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
          let length = CMBlockBufferGetDataLength(block)
          if length < 2 { continue }
          var data = Data(count: length)
          data.withUnsafeMutableBytes { pointer in
            _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: pointer.baseAddress!)
          }
          data.withUnsafeBytes { (pointer: UnsafeRawBufferPointer) in
            let samples = pointer.bindMemory(to: Int16.self)
            for sample in samples {
              let value = Float(sample) / 32768
              if value < currentMin { currentMin = value }
              if value > currentMax { currentMax = value }
              currentCount += 1
              if currentCount >= samplesPerBucket {
                buckets.append(["min": Double(currentMin), "max": Double(currentMax)])
                currentMin = 1
                currentMax = -1
                currentCount = 0
              }
            }
          }
        }
        if currentCount > 0 { buckets.append(["min": Double(currentMin), "max": Double(currentMax)]) }
        if reader.status == .failed {
          completion(.failure(self.structuredError(code: "unknown", nativeCode: 134, message: reader.error?.localizedDescription ?? "iOS audio reading failed.")))
          return
        }
        completion(.success(["supported": true, "sampleRate": sampleRate, "buckets": buckets]))
      } catch {
        completion(.failure(self.structuredError(code: "unknown", nativeCode: 135, message: error.localizedDescription)))
      }
    }
    #else
    completion(.success(["supported": false, "reason": "Waveform extraction requires AVFoundation/CoreAudio in this build."]))
    #endif
  }

  /// Phase 1 composition building (iOS): construct an AVMutableComposition
  /// (+ audio mix) from the compiled spec and report its shape. This
  /// validates that the graph is buildable by AVFoundation; it does NOT
  /// drive a player, so the compositing capability flag remains false.
  func buildComposition(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    #if canImport(AVFoundation)
    let composition = AVMutableComposition()
    let audioMix = AVMutableAudioMix()
    var audioParameters: [AVMutableAudioMixInputParameters] = []
    var compositionTracks: [String: AVMutableCompositionTrack] = [:]
    var videoTrackIds = Set<String>()
    var audioTrackIds = Set<String>()

    func compositionTrack(for key: String, mediaType: AVMediaType) -> AVMutableCompositionTrack? {
      if let existing = compositionTracks[key] { return existing }
      guard let track = composition.addMutableTrack(withMediaType: mediaType, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
      compositionTracks[key] = track
      return track
    }

    func insertClips(_ clips: [[String: Any]], mediaType: AVMediaType, trackIds: inout Set<String>) {
      for clip in clips {
        guard let uri = clip["uri"] as? String,
              let trackId = clip["trackId"] as? String,
              let startUs = (clip["startUs"] as? NSNumber)?.doubleValue,
              let durationUs = (clip["durationUs"] as? NSNumber)?.doubleValue, durationUs > 0,
              let sourceInUs = (clip["sourceInUs"] as? NSNumber)?.doubleValue else { continue }
        let asset = AVURLAsset(url: self.mediaURL(uri))
        guard let sourceTrack = asset.tracks(withMediaType: mediaType).first,
              let target = compositionTrack(for: "\(mediaType.rawValue)-\(trackId)", mediaType: mediaType) else { continue }
        let range = CMTimeRange(start: CMTime(value: Int64(sourceInUs), timescale: 1_000_000), duration: CMTime(value: Int64(durationUs), timescale: 1_000_000))
        do {
          try target.insertTimeRange(range, of: sourceTrack, at: CMTime(value: Int64(startUs), timescale: 1_000_000))
          trackIds.insert(trackId)
          if mediaType == .audio {
            let parameters = AVMutableAudioMixInputParameters(track: target)
            parameters.setVolume(Float((clip["gain"] as? NSNumber)?.doubleValue ?? 1), at: .zero)
            audioParameters.append(parameters)
          }
        } catch {
          continue
        }
      }
    }

    insertClips(request["videoClips"] as? [[String: Any]] ?? [], mediaType: .video, trackIds: &videoTrackIds)
    insertClips(request["audioClips"] as? [[String: Any]] ?? [], mediaType: .audio, trackIds: &audioTrackIds)
    if !audioParameters.isEmpty { audioMix.inputParameters = audioParameters }
    let durationSeconds = CMTimeGetSeconds(composition.duration)
    completion(.success([
      "supported": true,
      "durationUs": durationSeconds.isFinite ? Int64(durationSeconds * 1_000_000) : 0,
      "videoTrackCount": videoTrackIds.count,
      "audioTrackCount": audioTrackIds.count,
    ]))
    #else
    completion(.success(["supported": false, "durationUs": 0, "videoTrackCount": 0, "audioTrackCount": 0, "reason": "AVFoundation is unavailable in this build."]))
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
    exporterLock.lock(); let exporter = activeExportExporters[operationId]; exporterLock.unlock(); exporter?.cancelExport()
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

  /// Bounded preview-frame cache. Scrubbing previously wrote one JPEG per
  /// frame into the shared temporary directory and never deleted any of
  /// them. Preview frames now live in a dedicated subdirectory capped at
  /// `previewCacheLimit` files; the oldest frames are deleted beyond the cap.
  private static let previewCacheLimit = 24

  private func previewCacheDirectory() -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("avira-previews", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  private func prunePreviewCache() {
    let directory = previewCacheDirectory()
    guard let entries = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
    let sorted = entries.sorted { lhs, rhs in
      let lhsDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? nil ?? .distantPast
      let rhsDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? nil ?? .distantPast
      return lhsDate < rhsDate
    }
    for url in sorted.dropLast(Self.previewCacheLimit) {
      try? FileManager.default.removeItem(at: url)
    }
  }

  /// Render into a sibling temporary file, then rename into the final
  /// destination only after the exporter reports completion. A failed or
  /// cancelled export deletes the temp file and never leaves a partial file
  /// at the validated destination.
  private func temporarySibling(of url: URL) -> URL {
    url.deletingLastPathComponent().appendingPathComponent(".avira-tmp-\(UUID().uuidString)-\(url.lastPathComponent)")
  }

  private func mediaURL(_ value: String) -> URL {
    if let url = URL(string: value), url.isFileURL { return url }
    if let url = URL(string: value), url.scheme == "local" {
      // Phase 0: local:// media resolves to the durable documents directory,
      // never the purgeable caches directory.
      return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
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
