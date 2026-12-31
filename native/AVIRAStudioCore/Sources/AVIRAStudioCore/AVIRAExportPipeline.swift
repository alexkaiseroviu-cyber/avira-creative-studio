import Foundation
import AVFoundation

/// Immutable, validated export request derived from the current project.
public struct AVIRAExportRequest: Equatable, Sendable {
    public enum VideoCodec: String, Sendable { case h264, hevc }
    public enum QualityProfile: String, Sendable { case highest, high, medium, compact }

    public var fileName: String
    public var codec: VideoCodec
    public var quality: QualityProfile
    public var destinationDirectory: URL
    /// Optional sub-range of the timeline in microseconds. nil = full timeline.
    public var rangeUs: AVIRATimeRange?

    public init(
        fileName: String,
        codec: VideoCodec = .h264,
        quality: QualityProfile = .highest,
        destinationDirectory: URL,
        rangeUs: AVIRATimeRange? = nil
    ) {
        self.fileName = fileName
        self.codec = codec
        self.quality = quality
        self.destinationDirectory = destinationDirectory
        self.rangeUs = rangeUs
    }
}

public enum AVIRAExportError: Error, Equatable, Sendable {
    case invalidRequest(String)
    case emptyTimeline
    case missingSources([String])
    case insufficientStorage(neededBytes: Int64, availableBytes: Int64)
    case destinationUnwritable(String)
    case exportAlreadyRunning
    case cancelled
    case exportFailed(String)
    case outputValidationFailed(String)
}

/// A fully validated export: composition, output URL, expected duration, and
/// the estimated storage requirement. Building a plan never starts encoding.
public struct AVIRAExportPlan {
    public let request: AVIRAExportRequest
    public let composition: AVMutableComposition
    public let videoComposition: AVMutableVideoComposition?
    public let outputURL: URL
    public let expectedDurationUs: Int64
    public let estimatedBytes: Int64
    public let diagnostics: [AVIRAPipelineDiagnostic]
}

/// Native export engine. One engine instance guards against concurrent
/// conflicting exports; progress is the real encoder progress reported by
/// AVFoundation — no synthetic numbers.
///
/// Lifecycle, enforced and tested:
/// 1. `makePlan` validates the project and request (media, storage, destination).
/// 2. `export(plan:)` builds the AVAssetExportSession, encodes to a temporary
///    file, reports real progress, supports cancellation and retry.
/// 3. The output is validated (exists, non-empty, duration matches) before it
///    is atomically moved to the destination.
/// 4. Completion is only reported after the output file is verified.
public actor AVIRAExportEngine {

    private var activeSession: AVAssetExportSession?
    private var cancellationRequested = false
    private let fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    /// True while an export is running on this engine.
    public var isExporting: Bool {
        activeSession != nil
    }

    /// Validates the request and prepares everything needed for encoding.
    /// Media probing and composition building happen off the main actor.
    public func makePlan(
        document: AVIRATimelineDocument,
        resolver: any AVIRAMediaSourceResolving,
        request: AVIRAExportRequest
    ) async throws -> AVIRAExportPlan {
        let sanitizedName = Self.sanitizedFileName(request.fileName)
        guard !sanitizedName.isEmpty else {
            throw AVIRAExportError.invalidRequest("The export file name is not usable.")
        }
        guard !sanitizedName.hasPrefix(".") else {
            throw AVIRAExportError.invalidRequest("The export file name is not usable.")
        }

        let plan: AVIRACompositionPlan
        do {
            plan = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)
        } catch let error as AVIRACompositionError {
            switch error {
            case .noPlayableClips:
                throw AVIRAExportError.emptyTimeline
            case .missingSources(let ids):
                throw AVIRAExportError.missingSources(ids)
            }
        }
        guard plan.isPlayable else {
            if let fatal = plan.fatalDiagnostics.first {
                throw AVIRAExportError.exportFailed(fatal.message)
            }
            throw AVIRAExportError.emptyTimeline
        }

        let totalDuration = AVIRATimelineMath.totalDurationUs(of: document)
        var expectedDuration = totalDuration
        if let range = request.rangeUs {
            guard range.endUs > range.startUs, range.startUs >= 0, range.endUs <= totalDuration else {
                throw AVIRAExportError.invalidRequest("The export range is outside the timeline.")
            }
            expectedDuration = range.endUs - range.startUs
        }
        guard expectedDuration > 0 else {
            throw AVIRAExportError.emptyTimeline
        }

        do {
            try fileManager.createDirectory(at: request.destinationDirectory, withIntermediateDirectories: true)
        } catch {
            throw AVIRAExportError.destinationUnwritable(error.localizedDescription)
        }
        let probe = URL(fileURLWithPath: request.destinationDirectory.path)
        guard fileManager.isWritableFile(atPath: probe.path) else {
            throw AVIRAExportError.destinationUnwritable("The destination folder is not writable.")
        }

        let outputURL = uniqueOutputURL(
            directory: request.destinationDirectory,
            fileName: sanitizedName,
            fileExtension: fileExtension(for: request.codec)
        )

        let estimated = try estimatedBytes(
            for: document,
            resolver: resolver,
            factorPerClipUs: 1.5
        )
        try preflightStorage(at: request.destinationDirectory, estimatedBytes: estimated)

        return AVIRAExportPlan(
            request: request,
            composition: plan.composition,
            videoComposition: plan.videoComposition,
            outputURL: outputURL,
            expectedDurationUs: expectedDuration,
            estimatedBytes: estimated,
            diagnostics: plan.diagnostics
        )
    }

    /// Encodes the plan and returns the verified output URL. Progress is the
    /// genuine `AVAssetExportSession.progress` of the running encode.
    public func export(
        plan: AVIRAExportPlan,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        guard activeSession == nil else {
            throw AVIRAExportError.exportAlreadyRunning
        }

        let preset = try preset(for: plan.request)
        guard let session = AVAssetExportSession(
            asset: plan.composition,
            presetName: preset
        ) else {
            throw AVIRAExportError.exportFailed("The system could not create an encoder for this media.")
        }
        activeSession = session
        cancellationRequested = false

        let temporaryURL = plan.outputURL
            .deletingLastPathComponent()
            .appendingPathComponent(".avira-export-\(UUID().uuidString).tmp")
            .appendingPathExtension(fileExtension(for: plan.request.codec))

        session.outputURL = temporaryURL
        session.outputFileType = plan.request.codec == .hevc ? .mov : .mp4
        session.shouldOptimizeForNetworkUse = true
        if let videoComposition = plan.videoComposition {
            session.videoComposition = videoComposition
        }
        if let range = plan.request.rangeUs {
            session.timeRange = CMTimeRange(
                start: CMTime(value: CMTimeValue(range.startUs), timescale: 1_000_000),
                duration: CMTime(value: CMTimeValue(range.endUs - range.startUs), timescale: 1_000_000)
            )
        }

        defer {
            activeSession = nil
            cancellationRequested = false
        }

        do {
            try await runSession(session, onProgress: onProgress)
        } catch {
            try? fileManager.removeItem(at: temporaryURL)
            if cancellationRequested { throw AVIRAExportError.cancelled }
            throw error
        }

        // Validate the output before reporting success.
        do {
            try await validateOutput(at: temporaryURL, expectedDurationUs: plan.expectedDurationUs)
        } catch {
            try? fileManager.removeItem(at: temporaryURL)
            if cancellationRequested { throw AVIRAExportError.cancelled }
            throw error
        }

        // Cancellation during encoding completion or validation must also
        // discard the temporary output before it becomes a final file.
        if cancellationRequested {
            try? fileManager.removeItem(at: temporaryURL)
            throw AVIRAExportError.cancelled
        }

        // Atomic finalization: move the verified temp file into place.
        do {
            if fileManager.fileExists(atPath: plan.outputURL.path) {
                try fileManager.removeItem(at: plan.outputURL)
            }
            try fileManager.moveItem(at: temporaryURL, to: plan.outputURL)
        } catch {
            try? fileManager.removeItem(at: temporaryURL)
            throw AVIRAExportError.exportFailed("The finished movie could not be saved: \(error.localizedDescription)")
        }

        onProgress(1.0)
        return plan.outputURL
    }

    /// Cancels the running export, if any. The cancelled export cleans up its
    /// temporary file and throws `AVIRAExportError.cancelled`.
    public func cancelActiveExport() {
        guard let session = activeSession else { return }
        cancellationRequested = true
        session.cancelExport()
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
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
        }
        defer { pollTask.cancel() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                session.exportAsynchronously { [weak session] in
                    guard let session else {
                        continuation.resume(throwing: AVIRAExportError.exportFailed("The encoder was released."))
                        return
                    }
                    switch session.status {
                    case .completed:
                        continuation.resume()
                    case .cancelled:
                        continuation.resume(throwing: AVIRAExportError.cancelled)
                    case .failed:
                        let message = session.error?.localizedDescription ?? "Encoding failed."
                        continuation.resume(throwing: AVIRAExportError.exportFailed(message))
                    case .unknown, .waiting:
                        continuation.resume(throwing: AVIRAExportError.exportFailed("Encoding did not finish."))
                    @unknown default:
                        continuation.resume(throwing: AVIRAExportError.exportFailed("Encoding did not finish."))
                    }
                }
            }
        } onCancel: {
            session.cancelExport()
        }
    }

    private func validateOutput(at url: URL, expectedDurationUs: Int64) async throws {
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values?.isRegularFile == true, let size = values?.fileSize, size > 0 else {
            throw AVIRAExportError.outputValidationFailed("The encoder produced no readable file.")
        }
        let asset = AVURLAsset(url: url, options: nil)
        do {
            let duration = try await asset.load(.duration)
            let actualUs = Int64((duration.seconds * 1_000_000).rounded())
            guard abs(actualUs - expectedDurationUs) <= 400_000 || (actualUs == 0 && expectedDurationUs == 0) else {
                throw AVIRAExportError.outputValidationFailed(
                    "The exported file is \(actualUs) µs long but the timeline is \(expectedDurationUs) µs."
                )
            }
        } catch let error as AVIRAExportError {
            throw error
        } catch {
            throw AVIRAExportError.outputValidationFailed("The exported file could not be read back: \(error.localizedDescription)")
        }
    }

    private func preset(for request: AVIRAExportRequest) throws -> String {
        switch (request.codec, request.quality) {
        case (.h264, .compact): return AVAssetExportPreset640x480
        case (.h264, .medium): return AVAssetExportPreset960x540
        case (.h264, .high): return AVAssetExportPreset1280x720
        case (.h264, .highest): return AVAssetExportPreset1920x1080
        case (.hevc, .high): return AVAssetExportPresetHEVC1920x1080
        case (.hevc, .highest): return AVAssetExportPresetHEVC3840x2160
        case (.hevc, .medium), (.hevc, .compact):
            throw AVIRAExportError.invalidRequest("HEVC is only available at High and Highest quality.")
        }
    }

    private func fileExtension(for codec: AVIRAExportRequest.VideoCodec) -> String {
        codec == .hevc ? "mov" : "mp4"
    }

    private func preflightStorage(at directory: URL, estimatedBytes: Int64) throws {
        let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        let available = values?.volumeAvailableCapacityForImportantUsage ?? 0
        guard available > estimatedBytes else {
            throw AVIRAExportError.insufficientStorage(
                neededBytes: estimatedBytes,
                availableBytes: available
            )
        }
    }

    private func estimatedBytes(
        for document: AVIRATimelineDocument,
        resolver: any AVIRAMediaSourceResolving,
        factorPerClipUs: Double
    ) throws -> Int64 {
        var total: Int64 = 0
        for track in document.tracks {
            for clip in AVIRATimelineMath.sortedMediaClips(on: track) {
                guard let url = resolver.resolvePlayableURL(for: clip, in: document) else { continue }
                let values = try? url.resourceValues(forKeys: [.fileSizeKey])
                let size = Int64(values?.fileSize ?? 0)
                total += size
            }
        }
        let estimate = Double(total) * factorPerClipUs
        return Int64(max(estimate, 8_000_000).rounded())
    }

    /// Builds a non-colliding output URL whose extension always matches the
    /// encoded container (mp4 for H.264, mov for HEVC). A media extension the
    /// caller already supplied is replaced rather than doubled
    /// ("Clip.mp4" never becomes "Clip.mp4.mp4").
    private func uniqueOutputURL(directory: URL, fileName: String, fileExtension ext: String) -> URL {
        let mediaExtensions: Set<String> = ["mp4", "mov", "m4v"]
        var name = fileName
        let suppliedExtension = (fileName as NSString).pathExtension.lowercased()
        if mediaExtensions.contains(suppliedExtension) {
            name = (fileName as NSString).deletingPathExtension
        }
        if name.isEmpty { name = "AVIRA Export" }
        let url = directory
            .appendingPathComponent(name, isDirectory: false)
            .appendingPathExtension(ext)
        guard fileManager.fileExists(atPath: url.path) else { return url }
        for index in 1...1000 {
            let candidate = directory.appendingPathComponent("\(name)-\(index).\(ext)")
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return directory.appendingPathComponent("\(name)-\(UUID().uuidString).\(ext)")
    }

    /// Validates the raw requested name before any URL handling.
    ///
    /// `URL(fileURLWithPath:)` resolves relative inputs such as "." or ".."
    /// against the current working directory, so its `lastPathComponent`
    /// would turn an unusable name into the name of some unrelated folder.
    /// Rejection therefore happens on the trimmed raw input: empty names,
    /// "." / "..", hidden (leading-dot) names, and anything containing a path
    /// separator all return "" so `makePlan` reports `invalidRequest`.
    static func sanitizedFileName(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != ".",
              trimmed != "..",
              !trimmed.hasPrefix("."),
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains("\u{0}")
        else { return "" }
        let name = trimmed.replacingOccurrences(of: ":", with: "_")
        return String(name.prefix(200))
    }
}
