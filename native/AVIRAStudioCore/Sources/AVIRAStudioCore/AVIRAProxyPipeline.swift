import Foundation
import AVFoundation

/// Proxy quality tiers. Proxies are always H.264 MP4 for maximum decode
/// compatibility on Apple hardware.
public enum AVIRAProxyPreset: String, Codable, CaseIterable, Sendable {
    /// 1280x720-class proxy for smooth editing of 4K sources.
    case half
    /// 960x540-class proxy for most workflows.
    case light
    /// 640x480-class draft proxy.
    case draft

    var exportPreset: String {
        switch self {
        case .half: return AVAssetExportPreset1280x720
        case .light: return AVAssetExportPreset960x540
        case .draft: return AVAssetExportPreset640x480
        }
    }
}

/// Persistent proxy metadata, mirrored next to the proxy file as JSON and
/// written into the project document (asset `proxyUri`/`status`) by the editor.
public struct AVIRAProxyRecord: Codable, Equatable, Sendable {
    public var assetID: String
    public var preset: AVIRAProxyPreset
    public var url: URL
    public var sizeBytes: Int64
    public var generatedAt: Date
    public var sourceDurationUs: Int64

    public init(
        assetID: String,
        preset: AVIRAProxyPreset,
        url: URL,
        sizeBytes: Int64,
        generatedAt: Date,
        sourceDurationUs: Int64
    ) {
        self.assetID = assetID
        self.preset = preset
        self.url = url
        self.sizeBytes = sizeBytes
        self.generatedAt = generatedAt
        self.sourceDurationUs = sourceDurationUs
    }
}

public enum AVIRAProxyError: Error, Equatable, Sendable {
    case sourceMissing
    case sourceNotVideo
    case alreadyGenerating
    case cancelled
    case generationFailed(String)
    case insufficientStorage(neededBytes: Int64, availableBytes: Int64)
}

/// Native proxy generation engine.
///
/// - Proxies are transcoded from the durable source copy with
///   `AVAssetExportSession`; source timing is preserved (no trimming).
/// - Generation reports real encoder progress, supports cancellation and
///   retry, and cleans up its temporary file on every failure path.
/// - Proxy metadata persists as a sidecar JSON next to the file so proxies
///   survive relaunches; the editor also mirrors it into the project.
/// - Cache management evicts the oldest proxies when the cache exceeds its
///   byte budget. Originals are never touched.
/// - When a proxy is missing or deleted, playback falls back to the original
///   media automatically.
public actor AVIRAProxyEngine {

    private let cacheDirectory: URL
    private let fileManager: FileManager
    private let maximumCacheBytes: Int64
    private var activeSession: AVAssetExportSession?
    private var activeAssetID: String?
    /// True from the moment a generation starts (including probing and
    /// preflight) until it finishes, so cancellation also covers the window
    /// before the export session exists.
    private var generationInFlight = false
    private var cancellationRequested = false

    public init(
        cacheDirectory: URL,
        fileManager: FileManager = .default,
        maximumCacheBytes: Int64 = 512 * 1024 * 1024
    ) {
        self.cacheDirectory = cacheDirectory
        self.fileManager = fileManager
        self.maximumCacheBytes = maximumCacheBytes
    }

    /// True while a proxy generation is running on this engine.
    public var isGenerating: Bool {
        generationInFlight
    }

    /// Generates (or regenerates) the proxy for one asset. Always rebuilds
    /// from the durable source; the original is never modified.
    public func generate(
        assetID: String,
        sourceURL: URL,
        preset: AVIRAProxyPreset,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> AVIRAProxyRecord {
        guard !generationInFlight else {
            throw AVIRAProxyError.alreadyGenerating
        }
        generationInFlight = true
        cancellationRequested = false
        defer {
            generationInFlight = false
            cancellationRequested = false
            activeSession = nil
            activeAssetID = nil
        }
        guard fileManager.fileExists(atPath: sourceURL.path) else {
            throw AVIRAProxyError.sourceMissing
        }
        let sourceAsset = AVURLAsset(url: sourceURL, options: nil)
        let sourceTracks = try await sourceAsset.load(.tracks)
        let hasVideo = sourceTracks.contains { $0.mediaType == .video }
        guard hasVideo else {
            throw AVIRAProxyError.sourceNotVideo
        }
        let sourceDuration = try await sourceAsset.load(.duration)
        let sourceDurationUs = Int64((sourceDuration.seconds * 1_000_000).rounded())

        try fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try preflightStorage(estimatedBytes: try sourceSizeBytes(at: sourceURL))

        guard let session = AVAssetExportSession(asset: sourceAsset, presetName: preset.exportPreset) else {
            throw AVIRAProxyError.generationFailed("The system could not create a proxy encoder for this media.")
        }
        activeSession = session
        activeAssetID = assetID
        if cancellationRequested {
            throw AVIRAProxyError.cancelled
        }

        let temporaryURL = cacheDirectory
            .appendingPathComponent(".avira-proxy-\(UUID().uuidString).tmp")
            .appendingPathExtension("mp4")
        session.outputURL = temporaryURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true

        do {
            try await runSession(session, onProgress: onProgress)
        } catch {
            try? fileManager.removeItem(at: temporaryURL)
            if cancellationRequested { throw AVIRAProxyError.cancelled }
            throw error
        }

        // A cancellation that raced the encoder finishing must still leave no
        // proxy behind.
        if cancellationRequested {
            try? fileManager.removeItem(at: temporaryURL)
            throw AVIRAProxyError.cancelled
        }

        let values = try? temporaryURL.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values?.fileSize, size > 0 else {
            try? fileManager.removeItem(at: temporaryURL)
            throw AVIRAProxyError.generationFailed("The proxy encoder produced an empty file.")
        }

        let finalURL = cacheDirectory
            .appendingPathComponent("\(assetID)-\(preset.rawValue)", isDirectory: false)
            .appendingPathExtension("mp4")
        do {
            if fileManager.fileExists(atPath: finalURL.path) {
                try fileManager.removeItem(at: finalURL)
            }
            try fileManager.moveItem(at: temporaryURL, to: finalURL)
        } catch {
            try? fileManager.removeItem(at: temporaryURL)
            throw AVIRAProxyError.generationFailed("The finished proxy could not be saved: \(error.localizedDescription)")
        }

        let record = AVIRAProxyRecord(
            assetID: assetID,
            preset: preset,
            url: finalURL,
            sizeBytes: Int64(size),
            generatedAt: Date(),
            sourceDurationUs: sourceDurationUs
        )
        persistSidecar(record)
        await enforceCacheLimit()
        onProgress(1.0)
        return record
    }

    /// Cancels the running generation. The temporary file is cleaned up and
    /// `AVIRAProxyError.cancelled` is thrown to the waiting caller.
    /// Cancellation also covers a generation that is still probing or
    /// preparing its encoder, before the export session exists.
    public func cancelActiveGeneration() {
        guard generationInFlight else { return }
        cancellationRequested = true
        activeSession?.cancelExport()
    }

    /// Returns the persisted proxy record when the proxy file still exists.
    public func existingProxy(assetID: String, preset: AVIRAProxyPreset) -> AVIRAProxyRecord? {
        let proxyURL = cacheDirectory
            .appendingPathComponent("\(assetID)-\(preset.rawValue)", isDirectory: false)
            .appendingPathExtension("mp4")
        guard let values = try? proxyURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize, size > 0 else {
            return nil
        }
        let sidecarURL = proxyURL.deletingPathExtension().appendingPathExtension("json")
        if let data = try? Data(contentsOf: sidecarURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let record = try? decoder.decode(AVIRAProxyRecord.self, from: data),
               record.assetID == assetID, record.preset == preset {
                return record
            }
        }
        return AVIRAProxyRecord(
            assetID: assetID,
            preset: preset,
            url: proxyURL,
            sizeBytes: Int64(size),
            generatedAt: (try? sidecarURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast,
            sourceDurationUs: 0
        )
    }

    /// The URL playback should use for an asset: the proxy when it exists and
    /// is readable, otherwise the original media. Proxies are always optional.
    public func playbackURL(assetID: String, sourceURL: URL, preferredPreset: AVIRAProxyPreset) -> URL {
        if let proxy = existingProxy(assetID: assetID, preset: preferredPreset) {
            return proxy.url
        }
        return sourceURL
    }

    /// Removes every proxy (and sidecar) belonging to an asset.
    public func removeAllProxies(assetID: String) throws {
        let entries = proxyEntries()
        for entry in entries where entry.assetID == assetID {
            try? fileManager.removeItem(at: entry.url)
            let sidecar = entry.url.deletingPathExtension().appendingPathExtension("json")
            try? fileManager.removeItem(at: sidecar)
        }
    }

    /// Evicts the oldest proxies until the cache fits its byte budget.
    public func enforceCacheLimit() async {
        var entries = proxyEntries().sorted { lhs, rhs in
            lhs.generatedAt == rhs.generatedAt ? lhs.url.path < rhs.url.path : lhs.generatedAt < rhs.generatedAt
        }
        var totalBytes = entries.reduce(Int64(0)) { $0 + $1.sizeBytes }
        while totalBytes > maximumCacheBytes, let oldest = entries.first {
            try? fileManager.removeItem(at: oldest.url)
            let sidecar = oldest.url.deletingPathExtension().appendingPathExtension("json")
            try? fileManager.removeItem(at: sidecar)
            totalBytes -= oldest.sizeBytes
            entries.removeFirst()
        }
    }

    // MARK: Internals

    private func runSession(
        _ session: AVAssetExportSession,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let pollTask = Task {
            while !Task.isCancelled {
                let progress = session.progress
                onProgress(min(max(0, Double(progress)), 1))
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
        }
        defer { pollTask.cancel() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                session.exportAsynchronously { [weak session] in
                    guard let session else {
                        continuation.resume(throwing: AVIRAProxyError.generationFailed("The proxy encoder was released."))
                        return
                    }
                    switch session.status {
                    case .completed:
                        continuation.resume()
                    case .cancelled:
                        continuation.resume(throwing: AVIRAProxyError.cancelled)
                    case .failed:
                        let message = session.error?.localizedDescription ?? "Proxy generation failed."
                        continuation.resume(throwing: AVIRAProxyError.generationFailed(message))
                    case .unknown, .waiting:
                        continuation.resume(throwing: AVIRAProxyError.generationFailed("Proxy generation did not finish."))
                    @unknown default:
                        continuation.resume(throwing: AVIRAProxyError.generationFailed("Proxy generation did not finish."))
                    }
                }
            }
        } onCancel: {
            session.cancelExport()
        }
    }

    private func preflightStorage(estimatedBytes: Int64) throws {
        let values = try? cacheDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        let available = values?.volumeAvailableCapacityForImportantUsage ?? 0
        guard available > estimatedBytes else {
            throw AVIRAProxyError.insufficientStorage(
                neededBytes: estimatedBytes,
                availableBytes: available
            )
        }
    }

    private func sourceSizeBytes(at url: URL) throws -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    private func persistSidecar(_ record: AVIRAProxyRecord) {
        let sidecarURL = record.url.deletingPathExtension().appendingPathExtension("json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(record) {
            try? data.write(to: sidecarURL, options: [.atomic])
        }
    }

    private func proxyEntries() -> [AVIRAProxyRecord] {
        let urls = (try? fileManager.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls.compactMap { url in
            guard url.pathExtension.lowercased() == "mp4" else { return nil }
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey])
            guard values?.isRegularFile == true, let size = values?.fileSize, size > 0 else { return nil }
            let baseName = url.deletingPathExtension().lastPathComponent
            guard let separator = baseName.range(of: "-", options: .backwards) else { return nil }
            let assetID = String(baseName[baseName.startIndex..<separator.lowerBound])
            let presetRaw = String(baseName[separator.upperBound...])
            guard let preset = AVIRAProxyPreset(rawValue: presetRaw), !assetID.isEmpty else { return nil }
            return AVIRAProxyRecord(
                assetID: assetID,
                preset: preset,
                url: url,
                sizeBytes: Int64(size),
                generatedAt: values?.contentModificationDate ?? .distantPast,
                sourceDurationUs: 0
            )
        }
    }
}
