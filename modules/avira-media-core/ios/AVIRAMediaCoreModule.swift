import Foundation
import React
import AVIRAStudioCore
import UIKit
import Security

#if canImport(AVFoundation)
import AVFoundation
#endif
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(ImageIO)
import ImageIO
#endif
#if canImport(CoreImage)
import CoreImage
#endif
#if canImport(Photos)
import Photos
#endif
#if canImport(CoreAudio)
import CoreAudio
#endif

/// Native iOS media adapter. The TypeScript fallback remains active until this
/// module is compiled into the native React Native application.
@objc(AVIRAMediaCore)
public final class AVIRAMediaCoreModule: RCTEventEmitter {
  // Phase 0: proxy and production-export sessions live in separate
  // registries so cancelling one domain can never cancel the other.
  private var activeProxyExporters: [String: AVAssetExportSession] = [:]
  private var activeExportExporters: [String: AVAssetExportSession] = [:]
  private let exporterLock = NSLock()

  public override func supportedEvents() -> [String]! { ["onProxyProgress", "onExportProgress"] }
  @objc public override static func requiresMainQueueSetup() -> Bool { false }

  @objc(importLegacyProjects:resolver:rejecter:)
  public func rnImportLegacyProjects(
    _ records: [String: String],
    resolver resolve: @escaping RCTPromiseResolveBlock,
    rejecter reject: @escaping RCTPromiseRejectBlock
  ) {
    Task { @MainActor in
      do {
        let store = try AVIRAProjectFileStore()
        let report = try await store.importLegacyRecords(records)
        resolve([
          "importedProjects": report.importedProjects,
          "preservedFutureProjects": report.preservedFutureProjects,
          "preservedExistingProjects": report.preservedExistingProjects,
          "importedOutboxEntries": report.importedOutboxEntries,
          "preservedOutbox": report.preservedOutbox,
          "skippedRecords": report.skippedRecords,
          "alreadyCompleted": report.alreadyCompleted
        ])
      } catch {
        reject("legacy_project_import", error.localizedDescription, error as NSError)
      }
    }
  }


  #if canImport(AVFoundation)
  private var feedbackAudioEngine: AVAudioEngine?
  #endif


  // Credentials are stored in the iOS Keychain and never in app preferences.
  private let secureStorageService = "space.manus.avira.t109812631863021.secure-storage"

  @objc(getSecureValue:resolver:rejecter:)
  public func rnGetSecureValue(_ key: String, resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: secureStorageService,
      kSecAttrAccount as String: key,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne
    ]
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { resolve(NSNull()); return }
    guard status == errSecSuccess, let data = result as? Data,
          let value = String(data: data, encoding: .utf8) else {
      reject("secure_storage_read", "iOS could not read the Keychain value (status \(status)).", nil)
      return
    }
    resolve(value)
  }

  @objc(setSecureValue:value:resolver:rejecter:)
  public func rnSetSecureValue(_ key: String, value: String, resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    guard !key.isEmpty else { reject("secure_storage_write", "Secure storage key cannot be empty.", nil); return }
    let base: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: secureStorageService,
      kSecAttrAccount as String: key
    ]
    let data = Data(value.utf8)
    let updateStatus = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    if updateStatus == errSecSuccess { resolve(true); return }
    guard updateStatus == errSecItemNotFound else {
      reject("secure_storage_write", "iOS could not update the Keychain value (status \(updateStatus)).", nil)
      return
    }
    var add = base
    add[kSecValueData as String] = data
    add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    let addStatus = SecItemAdd(add as CFDictionary, nil)
    if addStatus == errSecSuccess { resolve(true) }
    else { reject("secure_storage_write", "iOS could not add the Keychain value (status \(addStatus)).", nil) }
  }

  @objc(deleteSecureValue:resolver:rejecter:)
  public func rnDeleteSecureValue(_ key: String, resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: secureStorageService,
      kSecAttrAccount as String: key
    ]
    let status = SecItemDelete(query as CFDictionary)
    if status == errSecSuccess || status == errSecItemNotFound { resolve(true) }
    else { reject("secure_storage_delete", "iOS could not delete the Keychain value (status \(status)).", nil) }
  }

  @objc(pickMedia:multiple:resolver:rejecter:)
  public func rnPickMedia(_ kind: String, multiple: Bool, resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    AVIRAMediaPicker.present(kind: kind, multiple: multiple, resolver: resolve, rejecter: reject)
  }

  @objc(captureMedia:rejecter:)
  public func rnCaptureMedia(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    AVIRAMediaPicker.capture(resolver: resolve, rejecter: reject)
  }

  @objc(ensureMediaDirectories:rejecter:)
  public func rnEnsureMediaDirectories(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    do {
      let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("avira-media", isDirectory: true)
      for name in ["imports", "waveforms", "exports", "batch", "proxies", "photos", "wallpapers"] {
        try FileManager.default.createDirectory(at: root.appendingPathComponent(name, isDirectory: true), withIntermediateDirectories: true)
      }
      resolve(true)
    } catch {
      reject("storage", error.localizedDescription, error as NSError)
    }
  }

  @objc(inspectMediaFile:resolver:rejecter:)
  public func rnInspectMediaFile(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    guard let uri = request["uri"] as? String else {
      reject("storage", "Media inspection request is missing uri.", nil)
      return
    }
    let file = mediaURL(uri)
    let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
    let size = (attributes?[.size] as? NSNumber)?.doubleValue ?? 0
    resolve(["exists": size > 0, "sizeBytes": size])
  }

  @objc(deleteMediaFile:resolver:rejecter:)
  public func rnDeleteMediaFile(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    guard let uri = request["uri"] as? String else {
      reject("storage", "Media delete request is missing uri.", nil)
      return
    }
    let file = mediaURL(uri)
    do {
      if FileManager.default.fileExists(atPath: file.path) {
        try FileManager.default.removeItem(at: file)
      }
      resolve(["deleted": !FileManager.default.fileExists(atPath: file.path)])
    } catch {
      reject("storage", error.localizedDescription, error as NSError)
    }
  }

  @objc(copyMediaFile:resolver:rejecter:)
  public func rnCopyMediaFile(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    guard let sourceUri = request["sourceUri"] as? String else {
      reject("storage", "Media copy request is missing sourceUri.", nil)
      return
    }
    let kind = request["kind"] as? String ?? "video"
    let assetId = (request["assetId"] as? String ?? UUID().uuidString).replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
    let source = mediaURL(sourceUri)
    let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("avira-media/imports", isDirectory: true)
    let ext = source.pathExtension.isEmpty ? (kind == "photo" ? "jpg" : kind == "audio" ? "m4a" : "mp4") : source.pathExtension
    let destination = root.appendingPathComponent("\(assetId).\(ext)")
    do {
      guard FileManager.default.fileExists(atPath: source.path) else {
        reject("storage", "The selected source media file does not exist.", nil)
        return
      }
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
      try FileManager.default.copyItem(at: source, to: destination)
      let size = (try FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.doubleValue ?? 0
      guard size > 0 else {
        try? FileManager.default.removeItem(at: destination)
        reject("storage", "The copied media file is empty.", nil)
        return
      }
      resolve(["uri": destination.absoluteString, "sizeBytes": size, "durable": true])
    } catch {
      reject("storage", error.localizedDescription, error as NSError)
    }
  }

  @objc(writeTextFile:resolver:rejecter:)
  public func rnWriteTextFile(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    guard let uri = request["uri"] as? String else {
      reject("storage", "Text file request is missing uri.", nil)
      return
    }
    let contents = request["contents"] as? String ?? ""
    let file = exportURL(uri)
    do {
      try Data(contents.utf8).write(to: file, options: .atomic)
      let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.doubleValue ?? 0
      resolve(["uri": file.absoluteString, "sizeBytes": size])
    } catch {
      reject("storage", error.localizedDescription, error as NSError)
    }
  }

  @objc(playFeedbackSound:volume:)
  public func rnPlayFeedbackSound(_ kind: String, volume: NSNumber) {
    #if canImport(AVFoundation)
    DispatchQueue.main.async {
      self.feedbackAudioEngine?.stop()
      let cues: [(Double, Double)] = {
        switch kind {
        case "select": return [(2200, 0.024)]
        case "commit": return [(880, 0.038), (1320, 0.052)]
        case "success": return [(880, 0.038), (1175, 0.048), (1568, 0.066)]
        case "warning": return [(740, 0.075), (587, 0.085)]
        case "error": return [(440, 0.085), (330, 0.105)]
        default: return [(1760, 0.028)]
        }
      }()
      let sampleRate = 48_000.0
      let frameCount = AVAudioFrameCount(cues.reduce(0.0) { $0 + $1.1 } * sampleRate)
      guard frameCount > 0,
            let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
            let samples = buffer.floatChannelData?[0] else { return }
      buffer.frameLength = frameCount
      let gain = max(0, min(1, volume.floatValue)) * 0.16
      var cursor = 0
      for (frequency, duration) in cues {
        let count = Int(duration * sampleRate)
        for index in 0..<count where cursor < Int(frameCount) {
          let attack = min(1.0, Double(index) / (sampleRate * 0.004))
          let release = min(1.0, Double(count - index) / (sampleRate * 0.012))
          let envelope = min(attack, release)
          samples[cursor] = frequency == 0 ? 0 : Float(sin(2.0 * Double.pi * frequency * Double(index) / sampleRate) * gain * envelope)
          cursor += 1
        }
      }
      let engine = AVAudioEngine()
      let player = AVAudioPlayerNode()
      engine.attach(player)
      engine.connect(player, to: engine.mainMixerNode, format: format)
      do {
        try engine.start()
        player.scheduleBuffer(buffer, completionHandler: nil)
        player.play()
        self.feedbackAudioEngine = engine
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(frameCount) / sampleRate + 0.1) {
          if self.feedbackAudioEngine === engine {
            engine.stop()
            self.feedbackAudioEngine = nil
          }
        }
      } catch {
        engine.stop()
        self.feedbackAudioEngine = nil
      }
    }
    #endif
  }

  @objc(playFeedbackHaptic:)
  public func rnPlayFeedbackHaptic(_ kind: String) {
    DispatchQueue.main.async {
      switch kind {
      case "select":
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
      case "commit":
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
        generator.impactOccurred()
      case "success":
        UINotificationFeedbackGenerator().notificationOccurred(.success)
      case "warning":
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
      case "error":
        UINotificationFeedbackGenerator().notificationOccurred(.error)
      default:
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
      }
    }
  }

  @objc(getCapabilities)
  public func getCapabilitiesForBridge() -> [String: Bool] { getCapabilitiesInternal() }

  @objc(renderPreview:resolver:rejecter:)
  public func rnRenderPreview(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    renderPreview(request) { self.resolve($0, resolve: resolve, reject: reject) }
  }
  @objc(prepareProxy:resolver:rejecter:)
  public func rnPrepareProxy(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    prepareProxy(request) { self.resolve($0, resolve: resolve, reject: reject) }
  }
  @objc(cancelProxy:)
  public func rnCancelProxy(_ operationId: String) { cancelProxy(operationId) }
  @objc(exportProject:resolver:rejecter:)
  public func rnExportProject(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    exportProject(request) { self.resolve($0, resolve: resolve, reject: reject) }
  }
  @objc(cancelExport:)
  public func rnCancelExport(_ operationId: String) { cancelExport(operationId) }
  @objc(exportComposition:resolver:rejecter:)
  public func rnExportComposition(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    exportComposition(request) { self.resolve($0, resolve: resolve, reject: reject) }
  }
  @objc(compositionPlayerLoad:spec:resolver:rejecter:)
  public func rnCompositionPlayerLoad(_ playerId: String, spec: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    let once = NSLock()
    var completed = false
    func finish(_ value: Bool) {
      once.lock(); defer { once.unlock() }
      guard !completed else { return }
      completed = true
      resolve(value)
    }
    AVIRACompositionPlayerRegistry.shared.load(playerId: playerId, spec: spec, module: self, completion: finish)
  }
  @objc(compositionPlayerSetPlaying:playing:)
  public func rnCompositionPlayerSetPlaying(_ playerId: String, playing: Bool) {
    AVIRACompositionPlayerRegistry.shared.setPlaying(playerId: playerId, playing: playing)
  }
  @objc(compositionPlayerSeek:timeUs:)
  public func rnCompositionPlayerSeek(_ playerId: String, timeUs: Double) {
    AVIRACompositionPlayerRegistry.shared.seek(playerId: playerId, timeUs: timeUs)
  }
  @objc(compositionPlayerSetMuted:muted:)
  public func rnCompositionPlayerSetMuted(_ playerId: String, muted: Bool) {
    AVIRACompositionPlayerRegistry.shared.setMuted(playerId: playerId, muted: muted)
  }
  @objc(compositionPlayerSetRate:rate:)
  public func rnCompositionPlayerSetRate(_ playerId: String, rate: Double) {
    AVIRACompositionPlayerRegistry.shared.setRate(playerId: playerId, rate: rate)
  }
  @objc(renderPhoto:resolver:rejecter:)
  public func rnRenderPhoto(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    renderPhoto(request) { self.resolve($0, resolve: resolve, reject: reject) }
  }
  @objc(saveToPhotoLibrary:resolver:rejecter:)
  public func rnSaveToPhotoLibrary(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    saveToPhotoLibrary(request) { self.resolve($0, resolve: resolve, reject: reject) }
  }
  @objc(probeMedia:resolver:rejecter:)
  public func rnProbeMedia(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    probeMedia(request) { self.resolve($0, resolve: resolve, reject: reject) }
  }
  @objc(extractWaveformPeaks:resolver:rejecter:)
  public func rnExtractWaveformPeaks(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    extractWaveformPeaks(request) { self.resolve($0, resolve: resolve, reject: reject) }
  }
  @objc(buildComposition:resolver:rejecter:)
  public func rnBuildComposition(_ request: [String: Any], resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
    buildComposition(request) { self.resolve($0, resolve: resolve, reject: reject) }
  }

  private func resolve(_ result: Result<[String: Any], Error>, resolve: RCTPromiseResolveBlock, reject: RCTPromiseRejectBlock) {
    switch result {
    case .success(let value): resolve(value)
    case .failure(let error):
      let nativeError = error as NSError
      reject(nativeError.domain, nativeError.localizedDescription, nativeError)
    }
  }
  private func sendEvent(_ eventName: String, _ body: [String: Any]) {
    sendEvent(withName: eventName, body: body)
  }

  private func getCapabilitiesInternal() -> [String: Bool] {
    #if canImport(AVFoundation) && canImport(ImageIO) && canImport(CoreGraphics)
    let proxyGeneration = true
    #else
    let proxyGeneration = false
    #endif
    return [
      "decoding": proxyGeneration,
      "proxyGeneration": proxyGeneration,
      // Composition playback (AVIRACompositionPlayerView) and
      // composition export both build AVMutableComposition + audio mix
      // from the compiled spec, so these are implemented. They are
      // compile-verified by CI only — no device test has run yet.
      "compositing": proxyGeneration,
      "audioMixing": proxyGeneration,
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
  /// (+ audio mix) from the compiled spec and report its shape.
  /// Composition playback and export now share makeCompositionParts
  /// below; this entry point remains the buildability probe.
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

  // MARK: - Composition export + playback support

  /// Shared composition construction for composition export and the
  /// composition player. Inserts every spec clip into per-source-track
  /// composition tracks and builds the audio mix (static gains as steps,
  /// volume keyframe ramps as volume ramps, in timeline time).
  /// Returns per-clip composition tracks for layer instructions.
  func makeCompositionParts(spec: [String: Any], includeAudio: Bool) -> (composition: AVMutableComposition, audioMix: AVMutableAudioMix, videoTrackByClipId: [String: AVMutableCompositionTrack], audioTrackByClipId: [String: AVMutableCompositionTrack])? {
    #if canImport(AVFoundation)
    let composition = AVMutableComposition()
    var tracksByKey: [String: AVMutableCompositionTrack] = [:]
    var videoTrackByClipId: [String: AVMutableCompositionTrack] = [:]
    var audioTrackByClipId: [String: AVMutableCompositionTrack] = [:]
    var audioParamsByTrack: [ObjectIdentifier: AVMutableAudioMixInputParameters] = [:]
    var audioParams: [AVMutableAudioMixInputParameters] = []

    func compositionTrack(for key: String, mediaType: AVMediaType) -> AVMutableCompositionTrack? {
      if let existing = tracksByKey[key] { return existing }
      guard let track = composition.addMutableTrack(withMediaType: mediaType, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
      tracksByKey[key] = track
      return track
    }
    func cmTime(_ us: Double) -> CMTime { CMTime(value: Int64(us), timescale: 1_000_000) }

    let videoClips = spec["videoClips"] as? [[String: Any]] ?? []
    for clip in videoClips {
      guard let clipId = clip["clipId"] as? String,
            let trackId = clip["trackId"] as? String,
            let uri = clip["uri"] as? String,
            let startUs = (clip["startUs"] as? NSNumber)?.doubleValue,
            let durationUs = (clip["durationUs"] as? NSNumber)?.doubleValue, durationUs > 0,
            let sourceInUs = (clip["sourceInUs"] as? NSNumber)?.doubleValue else { continue }
      let asset = AVURLAsset(url: mediaURL(uri))
      guard let sourceTrack = asset.tracks(withMediaType: .video).first,
            let target = compositionTrack(for: "video-\(trackId)", mediaType: .video) else { continue }
      do {
        try target.insertTimeRange(CMTimeRange(start: cmTime(sourceInUs), duration: cmTime(durationUs)), of: sourceTrack, at: cmTime(startUs))
        videoTrackByClipId[clipId] = target
      } catch { continue }
    }

    if includeAudio {
      let audioClips = spec["audioClips"] as? [[String: Any]] ?? []
      for clip in audioClips {
        guard let clipId = clip["clipId"] as? String,
              let trackId = clip["trackId"] as? String,
              let uri = clip["uri"] as? String,
              let startUs = (clip["startUs"] as? NSNumber)?.doubleValue,
              let durationUs = (clip["durationUs"] as? NSNumber)?.doubleValue, durationUs > 0,
              let sourceInUs = (clip["sourceInUs"] as? NSNumber)?.doubleValue else { continue }
        let asset = AVURLAsset(url: mediaURL(uri))
        guard let sourceTrack = asset.tracks(withMediaType: .audio).first,
              let target = compositionTrack(for: "audio-\(trackId)", mediaType: .audio) else { continue }
        do {
          try target.insertTimeRange(CMTimeRange(start: cmTime(sourceInUs), duration: cmTime(durationUs)), of: sourceTrack, at: cmTime(startUs))
          audioTrackByClipId[clipId] = target
          let key = ObjectIdentifier(target)
          let parameters: AVMutableAudioMixInputParameters
          if let existing = audioParamsByTrack[key] {
            parameters = existing
          } else {
            parameters = AVMutableAudioMixInputParameters(track: target)
            audioParamsByTrack[key] = parameters
            audioParams.append(parameters)
          }
          let gain = Float((clip["gain"] as? NSNumber)?.doubleValue ?? 1)
          let ramp = clip["volumeRamp"] as? [[String: Any]] ?? []
          if ramp.count >= 2 {
            for index in 0..<(ramp.count - 1) {
              let from = ramp[index]
              let to = ramp[index + 1]
              guard let fromTime = (from["timeUs"] as? NSNumber)?.doubleValue,
                    let toTime = (to["timeUs"] as? NSNumber)?.doubleValue, toTime > fromTime else { continue }
              parameters.setVolumeRamp(
                fromStartVolume: Float((from["value"] as? NSNumber)?.doubleValue ?? Double(gain)),
                toEndVolume: Float((to["value"] as? NSNumber)?.doubleValue ?? Double(gain)),
                timeRange: CMTimeRange(start: cmTime(fromTime), duration: cmTime(toTime - fromTime))
              )
            }
          } else {
            parameters.setVolume(gain, at: cmTime(startUs))
          }
        } catch { continue }
      }
    }
    let audioMix = AVMutableAudioMix()
    audioMix.inputParameters = audioParams
    return (composition, audioMix, videoTrackByClipId, audioTrackByClipId)
    #else
    return nil
    #endif
  }

  private func specRampValue(_ ramp: [[String: Any]], at timeUs: Double) -> Double {
    guard let first = ramp.first else { return 1 }
    if ramp.count == 1 { return (first["value"] as? NSNumber)?.doubleValue ?? 1 }
    let points = ramp.compactMap { point -> (Double, Double)? in
      guard let time = (point["timeUs"] as? NSNumber)?.doubleValue, let value = (point["value"] as? NSNumber)?.doubleValue else { return nil }
      return (time, value)
    }.sorted { $0.0 < $1.0 }
    guard let head = points.first, let tail = points.last else { return 1 }
    if timeUs <= head.0 { return head.1 }
    if timeUs >= tail.0 { return tail.1 }
    for index in 0..<(points.count - 1) {
      let (t0, v0) = points[index]
      let (t1, v1) = points[index + 1]
      if timeUs >= t0 && timeUs <= t1 {
        if t1 <= t0 { return v1 }
        return v0 + (v1 - v0) * (timeUs - t0) / (t1 - t0)
      }
    }
    return tail.1
  }

  /// Opacity of a spec clip at a timeline time: keyframe ramp (sampled
  /// by the TS compiler) with the cross-dissolve-in factor applied,
  /// matching resolveGraphAt in features/timeline/compiler.ts.
  private func specOpacity(of clip: [String: Any], at timeUs: Double) -> Double {
    var value = (clip["opacity"] as? NSNumber)?.doubleValue ?? 1
    if let ramp = clip["opacityRamp"] as? [[String: Any]], !ramp.isEmpty {
      value = specRampValue(ramp, at: timeUs)
    }
    if let transition = clip["transitionIn"] as? [String: Any],
       (transition["type"] as? String) == "crossDissolve",
       let dissolveUs = (transition["durationUs"] as? NSNumber)?.doubleValue, dissolveUs > 0,
       let startUs = (clip["startUs"] as? NSNumber)?.doubleValue {
      let local = timeUs - startUs
      if local < dissolveUs { value *= max(0, local / dissolveUs) }
    }
    return max(0, min(1, value))
  }

  private func specHasOpacityAnimation(_ clip: [String: Any]) -> Bool {
    if let ramp = clip["opacityRamp"] as? [[String: Any]], !ramp.isEmpty { return true }
    if let transition = clip["transitionIn"] as? [String: Any], (transition["type"] as? String) == "crossDissolve" { return true }
    return false
  }

  /// Fit the clip's source into the canvas (preferred transform aware),
  /// then apply the clip's static position offset, scale, and rotation
  /// about the canvas centre. Position/rotation sign conventions follow
  /// the TS model (positionY grows downward on screen; rotation is
  /// clockwise on screen) translated into the video composition's y-up
  /// space. Device verification of the geometry is still outstanding.
  private func specTransform(for clip: [String: Any], asset: AVURLAsset, canvas: CGSize) -> CGAffineTransform {
    guard let track = asset.tracks(withMediaType: .video).first else { return .identity }
    let preferred = track.preferredTransform
    let orientedBounds = CGRect(origin: .zero, size: track.naturalSize).applying(preferred)
    let sourceWidth = abs(orientedBounds.width)
    let sourceHeight = abs(orientedBounds.height)
    guard sourceWidth > 0, sourceHeight > 0 else { return .identity }
    let scale = min(canvas.width / sourceWidth, canvas.height / sourceHeight)
    let offsetX = (canvas.width - sourceWidth * scale) / 2
    let offsetY = (canvas.height - sourceHeight * scale) / 2
    var fit = CGAffineTransform(
      a: preferred.a * scale, b: preferred.b * scale,
      c: preferred.c * scale, d: preferred.d * scale,
      tx: (preferred.tx - orientedBounds.minX) * scale + offsetX,
      ty: (preferred.ty - orientedBounds.minY) * scale + offsetY
    )
    let positionX = (clip["positionX"] as? NSNumber)?.doubleValue ?? 0.5
    let positionY = (clip["positionY"] as? NSNumber)?.doubleValue ?? 0.5
    let clipScale = (clip["scale"] as? NSNumber)?.doubleValue ?? 1
    let rotation = (clip["rotation"] as? NSNumber)?.doubleValue ?? 0
    if positionX == 0.5 && positionY == 0.5 && clipScale == 1 && rotation == 0 { return fit }
    let cx = canvas.width / 2
    let cy = canvas.height / 2
    var extra = CGAffineTransform(translationX: cx + CGFloat(positionX - 0.5) * canvas.width, y: cy - CGFloat(positionY - 0.5) * canvas.height)
    extra = extra.concatenating(CGAffineTransform(rotationAngle: CGFloat(-rotation * Double.pi / 180)))
    extra = extra.concatenating(CGAffineTransform(scaleX: CGFloat(clipScale), y: CGFloat(clipScale)))
    extra = extra.concatenating(CGAffineTransform(translationX: -cx, y: -cy))
    fit = fit.concatenating(extra)
    return fit
  }

  private func makeCompositionVideoComposition(spec: [String: Any], videoTrackByClipId: [String: AVMutableCompositionTrack], canvas: CGSize, frameRate: Int, durationUs: Double) -> AVMutableVideoComposition {
    let videoClips = spec["videoClips"] as? [[String: Any]] ?? []
    var boundarySet = Set<Double>([0, durationUs])
    for clip in videoClips {
      guard let startUs = (clip["startUs"] as? NSNumber)?.doubleValue,
            let clipDuration = (clip["durationUs"] as? NSNumber)?.doubleValue else { continue }
      boundarySet.insert(startUs)
      boundarySet.insert(startUs + clipDuration)
      if let ramp = clip["opacityRamp"] as? [[String: Any]] {
        for point in ramp {
          if let time = (point["timeUs"] as? NSNumber)?.doubleValue { boundarySet.insert(time) }
        }
      }
      if let transition = clip["transitionIn"] as? [String: Any],
         let dissolveUs = (transition["durationUs"] as? NSNumber)?.doubleValue {
        boundarySet.insert(startUs + dissolveUs)
      }
    }
    let boundaries = boundarySet.filter { $0 >= 0 && $0 <= durationUs }.sorted()
    var instructions: [AVMutableVideoCompositionInstruction] = []
    func cmTime(_ us: Double) -> CMTime { CMTime(value: Int64(us), timescale: 1_000_000) }
    for index in 0..<(boundaries.count - 1) {
      let t0 = boundaries[index]
      let t1 = boundaries[index + 1]
      if t1 <= t0 { continue }
      let instruction = AVMutableVideoCompositionInstruction()
      instruction.timeRange = CMTimeRange(start: cmTime(t0), duration: cmTime(t1 - t0))
      var layers: [AVMutableVideoCompositionLayerInstruction] = []
      for clip in videoClips {
        guard let clipId = clip["clipId"] as? String,
              let startUs = (clip["startUs"] as? NSNumber)?.doubleValue,
              let clipDuration = (clip["durationUs"] as? NSNumber)?.doubleValue,
              t0 >= startUs && t0 < startUs + clipDuration,
              let track = videoTrackByClipId[clipId],
              let uri = clip["uri"] as? String else { continue }
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(specTransform(for: clip, asset: AVURLAsset(url: mediaURL(uri)), canvas: canvas), at: cmTime(t0))
        if specHasOpacityAnimation(clip) {
          layer.setOpacityRamp(fromStartOpacity: Float(specOpacity(of: clip, at: t0)), toEndOpacity: Float(specOpacity(of: clip, at: t1)), timeRange: instruction.timeRange)
        } else {
          layer.setOpacity(Float((clip["opacity"] as? NSNumber)?.doubleValue ?? 1), at: cmTime(t0))
        }
        layers.append(layer)
      }
      if layers.isEmpty, let anyTrack = videoTrackByClipId.values.first {
        // A gap with no active video must still carry an instruction:
        // render it black via a fully transparent layer.
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: anyTrack)
        layer.setOpacity(0, at: cmTime(t0))
        layers.append(layer)
      }
      instruction.layerInstructions = layers
      instructions.append(instruction)
    }
    let videoComposition = AVMutableVideoComposition()
    videoComposition.renderSize = canvas
    videoComposition.frameDuration = CMTime(value: 1, timescale: Int32(max(1, frameRate)))
    videoComposition.instructions = instructions
    return videoComposition
  }

  /// Composition export: render the compiled spec (originals, mode
  /// "export") with AVAssetExportSession. The TS support matrix
  /// (features/media/export-support.ts) decides which timelines may use
  /// this path; unsupported features never reach here.
  func exportComposition(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    #if canImport(AVFoundation)
    guard let spec = request["spec"] as? [String: Any],
          let outputUri = request["outputUri"] as? String,
          let operationId = request["operationId"] as? String else {
      completion(.failure(structuredError(code: "export_failed", nativeCode: 150, message: "Composition export request is missing spec, outputUri, or operationId.")))
      return
    }
    let width = (request["width"] as? NSNumber)?.intValue ?? 0
    let height = (request["height"] as? NSNumber)?.intValue ?? 0
    let frameRate = (request["frameRate"] as? NSNumber)?.intValue ?? 0
    guard width > 0, height > 0, frameRate > 0 else {
      completion(.failure(structuredError(code: "export_failed", nativeCode: 151, message: "Composition export width, height, and frameRate must be positive.")))
      return
    }
    let includeAudio = (request["includeAudio"] as? Bool) ?? true
    guard let parts = makeCompositionParts(spec: spec, includeAudio: includeAudio) else {
      completion(.failure(structuredError(code: "unavailable", nativeCode: 152, message: "iOS could not build the composition.")))
      return
    }
    let composition = parts.composition
    let durationUs = CMTimeGetSeconds(composition.duration) * 1_000_000
    guard durationUs > 0 else {
      completion(.failure(structuredError(code: "export_failed", nativeCode: 153, message: "The composition is empty — no clips could be inserted.")))
      return
    }
    let finalOutputURL = exportURL(outputUri)
    let outputURL = temporarySibling(of: finalOutputURL)
    try? FileManager.default.removeItem(at: outputURL)
    let format = request["format"] as? String ?? "mp4"
    let quality = request["quality"] as? String ?? "high"
    let requestedPreset: String
    switch quality {
    case "balanced": requestedPreset = AVAssetExportPresetMediumQuality
    case "maximum" where format == "mov": requestedPreset = AVAssetExportPresetHEVCHighestQuality
    default: requestedPreset = AVAssetExportPresetHighestQuality
    }
    let outputFileType: AVFileType = format == "mov" ? .mov : .mp4
    let compatiblePresets = AVAssetExportSession.exportPresets(compatibleWith: composition)
    var exporter: AVAssetExportSession?
    for preset in [requestedPreset, AVAssetExportPresetHighestQuality] where compatiblePresets.contains(preset) {
      if let candidate = AVAssetExportSession(asset: composition, presetName: preset), candidate.supportedFileTypes.contains(outputFileType) {
        exporter = candidate
        break
      }
    }
    guard let exporter else {
      completion(.failure(structuredError(code: "unavailable", nativeCode: 154, message: "iOS could not create a composition exporter compatible with the requested quality and format.")))
      return
    }
    exporter.outputURL = outputURL
    exporter.outputFileType = outputFileType
    exporter.shouldOptimizeForNetworkUse = false
    exporter.audioMix = parts.audioMix
    let hasVideo = !(spec["videoClips"] as? [[String: Any]] ?? []).isEmpty
    if hasVideo && parts.videoTrackByClipId.isEmpty {
      completion(.failure(structuredError(code: "export_failed", nativeCode: 160, message: "No video clips could be inserted into the composition.")))
      return
    }
    if hasVideo {
      exporter.videoComposition = makeCompositionVideoComposition(
        spec: spec,
        videoTrackByClipId: parts.videoTrackByClipId,
        canvas: CGSize(width: width, height: height),
        frameRate: frameRate,
        durationUs: durationUs
      )
    }
    exporterLock.lock()
    activeExportExporters[operationId] = exporter
    exporterLock.unlock()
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
        let size = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else {
          try? FileManager.default.removeItem(at: outputURL)
          completion(.failure(self.structuredError(code: "export_failed", nativeCode: 155, message: "iOS composition export produced an empty output file.")))
          return
        }
        do {
          try? FileManager.default.removeItem(at: finalOutputURL)
          try FileManager.default.moveItem(at: outputURL, to: finalOutputURL)
        } catch {
          try? FileManager.default.removeItem(at: outputURL)
          completion(.failure(self.structuredError(code: "storage", nativeCode: 156, message: "iOS could not publish the validated composition export.")))
          return
        }
        self.sendEvent("onExportProgress", ["operationId": operationId, "progress": 1.0])
        completion(.success(["outputUri": finalOutputURL.absoluteString, "durationUs": Int64(durationUs)]))
      case .cancelled:
        try? FileManager.default.removeItem(at: outputURL)
        completion(.failure(self.structuredError(code: "cancelled", nativeCode: 157, message: "Native composition export was cancelled.")))
      default:
        try? FileManager.default.removeItem(at: outputURL)
        completion(.failure(self.structuredError(code: "export_failed", nativeCode: 158, message: exporter.error?.localizedDescription ?? "iOS composition export failed.")))
      }
    }
    #else
    completion(.failure(structuredError(code: "unavailable", nativeCode: 159, message: "AVFoundation composition export is unavailable in this build.")))
    #endif
  }

  /// Player-only construction uses AVAsset's asynchronous track-loading API;
  /// it deliberately does not route playback through the legacy export helper.
  func loadCompositionPlayerItem(spec: [String: Any], completion: @escaping (Result<AVPlayerItem, Error>) -> Void) {
    Task {
      do { completion(.success(try await makeAsyncCompositionPlayerItem(spec: spec))) }
      catch { completion(.failure(error)) }
    }
  }

  private func makeAsyncCompositionPlayerItem(spec: [String: Any]) async throws -> AVPlayerItem {
    guard (spec["version"] as? NSNumber)?.intValue == 1,
          let declaredDuration = (spec["durationUs"] as? NSNumber)?.doubleValue,
          declaredDuration.isFinite, declaredDuration > 0,
          declaredDuration.rounded(.towardZero) == declaredDuration,
          declaredDuration < Double(Int64.max) else {
      throw structuredError(code: "composition_player", nativeCode: 179, message: "The composition must use version 1 and a positive integer-microsecond duration.")
    }
    let videoClips = spec["videoClips"] as? [[String: Any]] ?? []
    let audioClips = spec["audioClips"] as? [[String: Any]] ?? []
    guard !videoClips.isEmpty || !audioClips.isEmpty else {
      throw structuredError(code: "composition_player", nativeCode: 170, message: "The composition has no video or audio clips.")
    }
    let composition = AVMutableComposition()
    let audioMix = AVMutableAudioMix()
    var targets: [String: AVMutableCompositionTrack] = [:]
    var videoTrackByClipId: [String: AVMutableCompositionTrack] = [:]
    var audioParametersByTrack: [ObjectIdentifier: AVMutableAudioMixInputParameters] = [:]
    var maxEndUs: Int64 = 0
    func time(_ us: Int64) -> CMTime { CMTime(value: us, timescale: 1_000_000) }

    for (clips, mediaType) in [(videoClips, AVMediaType.video), (audioClips, AVMediaType.audio)] {
      for clip in clips {
        guard let clipId = clip["clipId"] as? String, !clipId.isEmpty,
              let trackId = clip["trackId"] as? String, !trackId.isEmpty,
              let uri = clip["uri"] as? String, !uri.isEmpty,
              let startNum = clip["startUs"] as? NSNumber,
              let durationNum = clip["durationUs"] as? NSNumber,
              let sourceNum = clip["sourceInUs"] as? NSNumber else {
          throw structuredError(code: "composition_player", nativeCode: 171, message: "A composition clip is missing its id, track, URI, or timing fields.")
        }
        let startValue = startNum.doubleValue, durationValue = durationNum.doubleValue, sourceValue = sourceNum.doubleValue
        guard startValue.isFinite, durationValue.isFinite, sourceValue.isFinite,
              startValue >= 0, sourceValue >= 0, durationValue > 0,
              startValue.rounded(.towardZero) == startValue,
              durationValue.rounded(.towardZero) == durationValue,
              sourceValue.rounded(.towardZero) == sourceValue,
              startValue < Double(Int64.max), durationValue < Double(Int64.max),
              sourceValue < Double(Int64.max), startValue <= Double(Int64.max) - durationValue else {
          throw structuredError(code: "composition_player", nativeCode: 172, message: "A composition clip has invalid microsecond timing.")
        }
        let startUs = Int64(startValue), durationUs = Int64(durationValue), sourceUs = Int64(sourceValue)
        let url = mediaURL(uri)
        guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else {
          throw structuredError(code: "composition_player", nativeCode: 173, message: "A composition clip source file is missing or is not a local file.")
        }
        let asset = AVURLAsset(url: url)
        let sourceTracks = try await asset.loadTracks(withMediaType: mediaType)
        guard let sourceTrack = sourceTracks.first else {
          throw structuredError(code: "composition_player", nativeCode: 174, message: "A composition clip has no matching \(mediaType.rawValue) track.")
        }
        let key = "\(mediaType.rawValue)-\(trackId)"
        let target: AVMutableCompositionTrack
        if let existing = targets[key] { target = existing }
        else {
          guard let created = composition.addMutableTrack(withMediaType: mediaType, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw structuredError(code: "composition_player", nativeCode: 175, message: "Could not allocate a composition track.")
          }
          targets[key] = created; target = created
        }
        let range = CMTimeRange(start: time(sourceUs), duration: time(durationUs))
        guard range.isValid, range.duration.value > 0 else {
          throw structuredError(code: "composition_player", nativeCode: 176, message: "A composition clip has an invalid source range.")
        }
        do { try target.insertTimeRange(range, of: sourceTrack, at: time(startUs)) }
        catch { throw structuredError(code: "composition_player", nativeCode: 177, message: "Could not insert clip \(clipId): \(error.localizedDescription)") }
        maxEndUs = max(maxEndUs, startUs + durationUs)
        if mediaType == .video { videoTrackByClipId[clipId] = target }
        else {
          let parameterKey = ObjectIdentifier(target)
          let parameters: AVMutableAudioMixInputParameters
          if let existing = audioParametersByTrack[parameterKey] { parameters = existing }
          else {
            parameters = AVMutableAudioMixInputParameters(track: target)
            audioParametersByTrack[parameterKey] = parameters
          }
          let gain = Float((clip["gain"] as? NSNumber)?.doubleValue ?? 1)
          if let ramp = clip["volumeRamp"] as? [[String: Any]], ramp.count >= 2 {
            for index in 0..<(ramp.count - 1) {
              let from = ramp[index], to = ramp[index + 1]
              guard let fromUs = (from["timeUs"] as? NSNumber)?.doubleValue,
                    let toUs = (to["timeUs"] as? NSNumber)?.doubleValue,
                    fromUs.isFinite, toUs.isFinite, toUs > fromUs,
                    fromUs >= 0, fromUs < Double(Int64.max), toUs - fromUs < Double(Int64.max) else { continue }
              parameters.setVolumeRamp(fromStartVolume: Float((from["value"] as? NSNumber)?.doubleValue ?? Double(gain)),
                                       toEndVolume: Float((to["value"] as? NSNumber)?.doubleValue ?? Double(gain)),
                                       timeRange: CMTimeRange(start: time(Int64(fromUs)), duration: time(Int64(toUs - fromUs))))
            }
          } else { parameters.setVolume(gain, at: time(startUs)) }
        }
      }
    }
    guard maxEndUs > 0 else {
      throw structuredError(code: "composition_player", nativeCode: 178, message: "The composition is empty.")
    }
    let declaredDurationUs = Int64(declaredDuration)
    if declaredDurationUs > maxEndUs {
      composition.insertEmptyTimeRange(CMTimeRange(start: time(maxEndUs), duration: time(declaredDurationUs - maxEndUs)))
      maxEndUs = declaredDurationUs
    }
    audioMix.inputParameters = Array(audioParametersByTrack.values)
    let item = AVPlayerItem(asset: composition)
    item.audioMix = audioMix
    if !videoTrackByClipId.isEmpty {
      let canvas: CGSize
      let canvasSpec = spec["canvas"] as? [String: Any]
      if let width = canvasSpec?["width"] as? NSNumber, let height = canvasSpec?["height"] as? NSNumber,
         width.doubleValue.isFinite, height.doubleValue.isFinite, width.doubleValue > 0, height.doubleValue > 0 {
        canvas = CGSize(width: CGFloat(width.doubleValue), height: CGFloat(height.doubleValue))
      } else { canvas = CGSize(width: 1920, height: 1080) }
      let timebase = spec["timebase"] as? [String: Any]
      let fpsNumerator = (timebase?["num"] as? NSNumber)?.int64Value ?? 30
      let fpsDenominator = (timebase?["den"] as? NSNumber)?.int64Value ?? 1
      let frameDuration: CMTime
      if fpsNumerator > 0, fpsNumerator <= Int64(Int32.max), fpsDenominator > 0 {
        frameDuration = CMTime(value: fpsDenominator, timescale: Int32(fpsNumerator))
      } else { frameDuration = CMTime(value: 1, timescale: 30) }
      let videoComposition = AVMutableVideoComposition()
      videoComposition.renderSize = canvas
      videoComposition.frameDuration = frameDuration
      let boundaries = Set([Int64(0), maxEndUs] + videoClips.flatMap { clip -> [Int64] in
        guard let s = (clip["startUs"] as? NSNumber)?.int64Value,
              let d = (clip["durationUs"] as? NSNumber)?.int64Value else { return [] }
        return [s, s + d]
      }).filter { $0 >= 0 && $0 <= maxEndUs }.sorted()
      var instructions: [AVMutableVideoCompositionInstruction] = []
      for pair in zip(boundaries, boundaries.dropFirst()) where pair.1 > pair.0 {
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: time(pair.0), duration: time(pair.1 - pair.0))
        var layers: [AVMutableVideoCompositionLayerInstruction] = []
        for clip in videoClips {
          guard let id = clip["clipId"] as? String,
                let s = (clip["startUs"] as? NSNumber)?.int64Value,
                let d = (clip["durationUs"] as? NSNumber)?.int64Value,
                pair.0 >= s, pair.0 < s + d, let track = videoTrackByClipId[id] else { continue }
          let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
          layer.setOpacity(Float((clip["opacity"] as? NSNumber)?.doubleValue ?? 1), at: time(pair.0))
          layers.append(layer)
        }
        instruction.layerInstructions = layers
        instructions.append(instruction)
      }
      videoComposition.instructions = instructions
      item.videoComposition = videoComposition
    }
    return item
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

  /// Photo-editor render: bake the document's non-destructive edits
  /// (rotation, center crop, exposure/brightness/contrast/saturation/
  /// temperature) into a full-resolution JPEG in durable storage.
  /// Geometry runs through CIImage transforms; colour runs through the
  /// matching Core Image filters, in the same units the TS pipeline
  /// computes (features/photo/render.ts). Output is written to a temp
  /// sibling and renamed only after a validated encode, like exports.
  func renderPhoto(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    #if canImport(ImageIO) && canImport(CoreGraphics) && canImport(CoreImage)
    guard let sourceUri = request["sourceUri"] as? String,
          let outputUri = request["outputUri"] as? String else {
      completion(.failure(structuredError(code: "export_failed", nativeCode: 130, message: "Photo render request is missing sourceUri or outputUri.")))
      return
    }
    let inputURL = mediaURL(sourceUri)
    let outputURL = exportURL(outputUri)
    let rotation = Int(request["rotationDeg"] as? Double ?? 0)
    let cropX = CGFloat(request["cropX"] as? Double ?? 0)
    let cropY = CGFloat(request["cropY"] as? Double ?? 0)
    let cropWidth = CGFloat(request["cropWidth"] as? Double ?? 0)
    let cropHeight = CGFloat(request["cropHeight"] as? Double ?? 0)
    let outputWidth = CGFloat(request["outputWidth"] as? Double ?? 0)
    let outputHeight = CGFloat(request["outputHeight"] as? Double ?? 0)
    let params = request["params"] as? [String: Any] ?? [:]
    guard cropWidth >= 1, cropHeight >= 1, outputWidth >= 1, outputHeight >= 1 else {
      completion(.failure(structuredError(code: "export_failed", nativeCode: 131, message: "Photo render request has invalid crop or output dimensions.")))
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        guard let source = CGImageSourceCreateWithURL(inputURL as CFURL, nil),
              CGImageSourceGetCount(source) > 0,
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary) else {
          throw self.structuredError(code: "export_failed", nativeCode: 132, message: "iOS could not decode the source photo.")
        }
        var image = CIImage(cgImage: cgImage)
        if rotation != 0 {
          // TS preview rotation is clockwise on screen; CIImage space is
          // y-up, so the same rotation is a negative angle there.
          let radians = -Double(rotation) * Double.pi / 180
          image = image.transformed(by: CGAffineTransform(rotationAngle: CGFloat(radians)))
          image = image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
        }
        // TS crop rects are top-left origin; CIImage is bottom-left origin.
        let ciCrop = CGRect(x: cropX, y: image.extent.height - cropY - cropHeight, width: cropWidth, height: cropHeight).intersection(image.extent)
        guard !ciCrop.isNull, ciCrop.width >= 1, ciCrop.height >= 1 else {
          throw self.structuredError(code: "export_failed", nativeCode: 133, message: "The requested crop lies outside the photo.")
        }
        image = image.cropped(to: ciCrop)
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
        if abs(image.extent.width - outputWidth) > 0.5 || abs(image.extent.height - outputHeight) > 0.5 {
          image = image.transformed(by: CGAffineTransform(scaleX: outputWidth / image.extent.width, y: outputHeight / image.extent.height))
          image = image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
        }
        func filtered(_ input: CIImage, _ name: String, _ settings: [String: Any]) -> CIImage {
          guard let filter = CIFilter(name: name) else { return input }
          filter.setValue(input, forKey: kCIInputImageKey)
          for (key, value) in settings { filter.setValue(value, forKey: key) }
          return filter.outputImage ?? input
        }
        let exposureEv = params["exposureEv"] as? Double ?? 0
        if exposureEv != 0 { image = filtered(image, "CIExposureAdjust", ["inputEV": exposureEv]) }
        let brightness = params["brightness"] as? Double ?? 0
        let contrast = params["contrast"] as? Double ?? 1
        let saturation = params["saturation"] as? Double ?? 1
        if brightness != 0 || contrast != 1 || saturation != 1 {
          image = filtered(image, "CIColorControls", ["inputBrightness": brightness, "inputContrast": contrast, "inputSaturation": saturation])
        }
        let temperatureDelta = params["temperatureDeltaK"] as? Double ?? 0
        if temperatureDelta != 0 {
          image = filtered(image, "CITemperatureAndTint", [
            "inputNeutral": CIVector(x: 6500, y: 0),
            "inputTargetNeutral": CIVector(x: 6500 + temperatureDelta, y: 0),
          ])
        }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let rendered = context.createCGImage(image, from: image.extent) else {
          throw self.structuredError(code: "export_failed", nativeCode: 134, message: "iOS could not render the edited photo.")
        }
        let tempURL = self.temporarySibling(of: outputURL)
        guard let destination = CGImageDestinationCreateWithURL(tempURL as CFURL, "public.jpeg" as CFString, 1, nil) else {
          throw self.structuredError(code: "export_failed", nativeCode: 135, message: "iOS could not encode the edited photo.")
        }
        CGImageDestinationAddImage(destination, rendered, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
          try? FileManager.default.removeItem(at: tempURL)
          throw self.structuredError(code: "export_failed", nativeCode: 136, message: "iOS could not finalize the edited photo.")
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: tempURL.path)
        let byteCount = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        guard byteCount > 0 else {
          try? FileManager.default.removeItem(at: tempURL)
          throw self.structuredError(code: "export_failed", nativeCode: 137, message: "The edited photo is empty.")
        }
        try? FileManager.default.removeItem(at: outputURL)
        try FileManager.default.moveItem(at: tempURL, to: outputURL)
        completion(.success(["outputUri": outputURL.absoluteString, "width": rendered.width, "height": rendered.height]))
      } catch {
        completion(.failure(self.structuredError(code: "export_failed", nativeCode: 138, message: error.localizedDescription)))
      }
    }
    #else
    completion(.failure(structuredError(code: "unavailable", nativeCode: 139, message: "iOS photo rendering is unavailable in this build.")))
    #endif
  }

  /// Save a rendered image file into the system photo library. This is
  /// the only "apply" iOS offers third-party apps for wallpaper: there
  /// is no public set-wallpaper API, so AVIRA saves the correctly-sized
  /// image and tells the user to pick it in Photos.
  func saveToPhotoLibrary(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    #if canImport(Photos)
    guard let uri = request["uri"] as? String else {
      completion(.failure(structuredError(code: "storage", nativeCode: 140, message: "Photo library save request is missing uri.")))
      return
    }
    let url = mediaURL(uri)
    guard FileManager.default.fileExists(atPath: url.path) else {
      completion(.failure(structuredError(code: "storage", nativeCode: 141, message: "The rendered file does not exist.")))
      return
    }
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        completion(.failure(self.structuredError(code: "storage", nativeCode: 142, message: "Photo library permission was denied.")))
        return
      }
      PHPhotoLibrary.shared().performChanges({
        PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
      }) { success, error in
        if success {
          completion(.success(["saved": true]))
        } else {
          completion(.failure(self.structuredError(code: "storage", nativeCode: 143, message: error?.localizedDescription ?? "The system could not save the image to the photo library.")))
        }
      }
    }
    #else
    completion(.failure(structuredError(code: "unavailable", nativeCode: 144, message: "Photo library saving is unavailable in this build.")))
    #endif
  }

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
