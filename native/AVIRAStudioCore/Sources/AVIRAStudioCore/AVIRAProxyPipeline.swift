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
    /// Coordinates starting the export with cancellation. `cancelExport()` on a
    /// session whose export has not started yet is not a defined operation, and
    /// cancellation can arrive from the progress callback on another thread, so
    /// a cancel that lands before the export starts is recorded here and the
    /// export is never started (see `AVIRAProxyExportStart`).
    private var exportStart: AVIRAProxyExportStart?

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
            exportStart = nil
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
        let start = AVIRAProxyExportStart()
        activeSession = session
        activeAssetID = assetID
        exportStart = start
        if cancellationRequested {
            throw AVIRAProxyError.cancelled
        }

        // Encode outside the cache. AVFoundation can write its temporary file
        // after a cancelled generation has already returned; that late write
        // must not leave a partial proxy in the cache.
        let stagingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("avira-proxy-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        defer { start.releaseStagingDirectory(stagingDirectory) }
        let temporaryURL = stagingDirectory
            .appendingPathComponent(".avira-proxy-\(UUID().uuidString).tmp")
            .appendingPathExtension("mp4")
        session.outputURL = temporaryURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true

        do {
            try await runSession(session, start: start, onProgress: onProgress)
        } catch {
            let cancelled = cancellationRequested || (error as? AVIRAProxyError) == .cancelled
            if cancelled {
                // The cancellation fallback can resume the caller while
                // AVAssetExportSession is still tearing down. Wait until the
                // session reaches a terminal state so its writer cannot
                // recreate the temporary file after cleanup.
                await waitForSessionTeardown(session)
            }
            await removeTemporaryFile(temporaryURL)
            if cancelled { throw AVIRAProxyError.cancelled }
            throw error
        }

        // A cancellation that raced the encoder finishing must still leave no
        // proxy behind.
        if cancellationRequested {
            await removeTemporaryFile(temporaryURL)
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
        // Only cancel an export that has actually started. If it has not, the
        // start gate records the cancellation and runSession reports it
        // without ever calling exportAsynchronously.
        if let session = activeSession, let start = exportStart {
            if let continuationBox = start.cancelIfStarted() {
                session.cancelExport()
                Self.scheduleCancellationFallback(for: continuationBox)
            }
        }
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

    /// Grace period after `cancelExport()` for AVFoundation to invoke its
    /// completion handler. On iOS Simulator, cancelling an export right as it
    /// starts can occasionally drop the completion callback; resuming after
    /// this bound prevents indefinite hangs while still allowing normal
    /// teardown to finish first.
    private static let cancellationCompletionGraceNanoseconds: UInt64 = 5_000_000_000

    private static func scheduleCancellationFallback(for continuationBox: AVIRAProxySessionContinuation) {
        Task {
            try? await Task.sleep(nanoseconds: cancellationCompletionGraceNanoseconds)
            continuationBox.resume(throwing: AVIRAProxyError.cancelled)
        }
    }

    private func runSession(
        _ session: AVAssetExportSession,
        start: AVIRAProxyExportStart,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let pollTask = Task {
            while !Task.isCancelled {
                if start.hasStarted {
                    let progress = session.progress
                    onProgress(min(max(0, Double(progress)), 1))
                }
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
        }
        defer {
            pollTask.cancel()
            start.clearContinuation()
        }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let continuationBox = AVIRAProxySessionContinuation(continuation)
                // Atomically claim the start and invoke exportAsynchronously
                // under the gate lock so cancelExport() can never race ahead
                // of exportAsynchronously returning.
                let decision = start.beginExport(continuationBox: continuationBox) {
                    session.exportAsynchronously { [weak session] in
                        defer { start.encoderFinished() }
                        guard let session else {
                            continuationBox.resume(throwing: AVIRAProxyError.generationFailed("The proxy encoder was released."))
                            return
                        }
                        switch session.status {
                        case .completed:
                            continuationBox.resume()
                        case .cancelled:
                            continuationBox.resume(throwing: AVIRAProxyError.cancelled)
                        case .failed:
                            let message = session.error?.localizedDescription ?? "Proxy generation failed."
                            continuationBox.resume(throwing: AVIRAProxyError.generationFailed(message))
                        case .unknown, .waiting:
                            continuationBox.resume(throwing: AVIRAProxyError.generationFailed("Proxy generation did not finish."))
                        @unknown default:
                            continuationBox.resume(throwing: AVIRAProxyError.generationFailed("Proxy generation did not finish."))
                        }
                    }
                }
                switch decision {
                case .start:
                    break
                case .cancelledBeforeStart:
                    continuationBox.resume(throwing: AVIRAProxyError.cancelled)
                case .alreadyStarted:
                    // Never start the same export session twice; the first start's
                    // completion handler resumes this continuation.
                    break
                }
            }
        } onCancel: {
            // Task cancellation follows the same start gate, so an unstarted
            // session is never sent cancelExport() and a started session is
            // cancelled at most once.
            if let continuationBox = start.cancelIfStarted() {
                session.cancelExport()
                Self.scheduleCancellationFallback(for: continuationBox)
            }
        }
    }

    /// Waits (bounded) for a cancelled export session to leave its active
    /// states before the temporary output is removed.
    private func waitForSessionTeardown(_ session: AVAssetExportSession) async {
        for _ in 0..<150 {
            switch session.status {
            case .exporting, .waiting:
                try? await Task.sleep(nanoseconds: 100_000_000)
            default:
                return
            }
        }
    }

    /// Removes a temporary proxy output file, retrying briefly in case
    /// AVAssetExportSession's writer queue finishes closing the file handle
    /// slightly after `exportAsynchronously` invokes its completion handler.
    private func removeTemporaryFile(_ url: URL) async {
        for _ in 0..<12 {
            if !fileManager.fileExists(atPath: url.path) { return }
            try? fileManager.removeItem(at: url)
            if !fileManager.fileExists(atPath: url.path) { return }
            try? await Task.sleep(nanoseconds: 50_000_000)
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

/// Thread-safe gate deciding whether a proxy export starts or is cancelled
/// before it starts.
///
/// The progress callback runs on the polling task and may request cancellation
/// from outside the engine actor, so the decision "has the export started?"
/// must be atomic with respect to cancellation. Exactly one of the two wins:
/// either the export begins, and a later cancellation calls `cancelExport()`
/// on the running session, or the cancellation is recorded first, and the
/// export is never started and reports `cancelled`.
/// Thread-safe one-shot wrapper around a CheckedContinuation so both the
/// AVAssetExportSession completion handler and the cancellation watchdog can
/// race safely without double-resuming.
final class AVIRAProxySessionContinuation: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?

    init(_ continuation: CheckedContinuation<Void, Error>) {
        self.continuation = continuation
    }

    func resume() {
        let taken: CheckedContinuation<Void, Error>?
        lock.lock()
        taken = continuation
        continuation = nil
        lock.unlock()
        taken?.resume()
    }

    func resume(throwing error: Error) {
        let taken: CheckedContinuation<Void, Error>?
        lock.lock()
        taken = continuation
        continuation = nil
        lock.unlock()
        taken?.resume(throwing: error)
    }
}

final class AVIRAProxyExportStart: @unchecked Sendable {
    enum Decision {
        case start
        case cancelledBeforeStart
        case alreadyStarted
    }

    private let lock = NSLock()
    private var started = false
    private var cancelledBeforeStart = false
    private var cancellationIssued = false
    private var continuationBox: AVIRAProxySessionContinuation?
    private var encoderRunning = false
    private var releasedDirectory: URL?

    /// Removes staging data now, and again if the encoder finishes later.
    func releaseStagingDirectory(_ directory: URL) {
        lock.lock()
        if encoderRunning {
            releasedDirectory = directory
        }
        lock.unlock()
        try? FileManager.default.removeItem(at: directory)
    }

    func encoderFinished() {
        lock.lock()
        encoderRunning = false
        continuationBox = nil
        let directory = releasedDirectory
        releasedDirectory = nil
        lock.unlock()
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    var hasStarted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return started
    }

    /// Claims the right to start the export exactly once and runs
    /// `startExport` while holding the gate lock so `cancelExport()` cannot
    /// be invoked before `exportAsynchronously` returns.
    func beginExport(
        continuationBox: AVIRAProxySessionContinuation,
        startExport: () -> Void
    ) -> Decision {
        lock.lock()
        defer { lock.unlock() }
        if started { return .alreadyStarted }
        if cancelledBeforeStart { return .cancelledBeforeStart }
        started = true
        self.continuationBox = continuationBox
        encoderRunning = true
        startExport()
        return .start
    }

    /// Records a cancellation. Returns the active continuation box on the
    /// first cancellation after the export has started so the caller cancels
    /// the running session at most once.
    func cancelIfStarted() -> AVIRAProxySessionContinuation? {
        lock.lock()
        defer { lock.unlock() }
        if started {
            guard !cancellationIssued else { return nil }
            cancellationIssued = true
            return continuationBox
        }
        cancelledBeforeStart = true
        return nil
    }

    func clearContinuation() {
        lock.lock()
        continuationBox = nil
        lock.unlock()
    }
}
