import XCTest
import AVFoundation
@testable import AVIRAStudioCore

/// Thread-safe record of the highest export progress reported so far.
/// Used to cancel deterministically once encoding has actually started,
/// instead of racing a fixed sleep against however fast the machine is.
private final class ExportProgressProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Double = 0

    var maximum: Double {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func record(_ progress: Double) {
        lock.lock()
        value = max(value, progress)
        lock.unlock()
    }
}

final class AVIRAExportPipelineTests: XCTestCase {

    private func exportDocument(videoURL: URL, seconds: Double) throws -> AVIRATimelineDocument {
        var document = try AVIRATestDocuments.document(canvasWidth: 640, canvasHeight: 480)
        let durationUs = Int64(seconds * 1_000_000)
        document.tracks[0].clips = [
            AVIRATestDocuments.clip(kind: .video, assetID: "asset-v", startUs: 0, durationUs: durationUs)
        ]
        document.assets = [
            AVIRATimelineAsset(id: "asset-v", kind: .video, uri: videoURL.path, name: "Video", durationUs: durationUs)
        ]
        return document
    }

    private func makeResolver(videoURL: URL) -> AVIRAFixtureResolver {
        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID["asset-v"] = videoURL
        return resolver
    }

    private func outputDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("avira-exports-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testValidExportProducesVerifiedOutputFile() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0)
        let directory = outputDirectory()
        defer {
            try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: directory)
        }

        let engine = AVIRAExportEngine()
        let request = AVIRAExportRequest(fileName: "Test Movie.mp4", destinationDirectory: directory)
        let plan = try await engine.makePlan(
            document: try exportDocument(videoURL: videoURL, seconds: 2.0),
            resolver: makeResolver(videoURL: videoURL),
            request: request
        )
        XCTAssertEqual(plan.expectedDurationUs, 2_000_000)

        var observedProgress: [Double] = []
        let output = try await engine.export(plan: plan) { progress in
            observedProgress.append(progress)
        }

        // Completion is only reported after the output is verified.
        let values = try output.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        XCTAssertTrue(values.isRegularFile == true)
        XCTAssertGreaterThan(values.fileSize ?? 0, 0)
        let exported = AVURLAsset(url: output, options: nil)
        let duration = try await exported.load(.duration)
        XCTAssertEqual(duration.seconds, 2.0, accuracy: 0.5)
        XCTAssertFalse(observedProgress.isEmpty)
        XCTAssertEqual(observedProgress.last ?? 0, 1.0, accuracy: 0.001)
    }

    func testExportWithVideoAndAudioIsSynchronized() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 1.5)
        let audioURL = try await AVIRAMediaFixtures.makeAudio(seconds: 1.5)
        let directory = outputDirectory()
        defer {
            try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: audioURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: directory)
        }

        var document = try AVIRATestDocuments.document(canvasWidth: 640, canvasHeight: 480)
        document.tracks[0].clips = [
            AVIRATestDocuments.clip(kind: .video, assetID: "asset-v", startUs: 0, durationUs: 1_500_000)
        ]
        document.tracks[1].clips = [
            AVIRATestDocuments.clip(kind: .audio, assetID: "asset-a", startUs: 0, durationUs: 1_500_000)
        ]
        document.assets = [
            AVIRATimelineAsset(id: "asset-v", kind: .video, uri: videoURL.path, name: "Video", durationUs: 1_500_000),
            AVIRATimelineAsset(id: "asset-a", kind: .audio, uri: audioURL.path, name: "Audio", durationUs: 1_500_000)
        ]
        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID["asset-v"] = videoURL
        resolver.urlsByAssetID["asset-a"] = audioURL

        let engine = AVIRAExportEngine()
        let request = AVIRAExportRequest(fileName: "Sync Movie.mp4", destinationDirectory: directory)
        let plan = try await engine.makePlan(document: document, resolver: resolver, request: request)
        let output = try await engine.export(plan: plan) { _ in }

        let exported = AVURLAsset(url: output, options: nil)
        let hasVideo = try await exported.loadTracks(mediaType: .video)
        let hasAudio = try await exported.loadTracks(mediaType: .audio)
        XCTAssertFalse(hasVideo.isEmpty, "Exported file keeps its video track")
        XCTAssertFalse(hasAudio.isEmpty, "Exported file keeps its audio track")
        let duration = try await exported.load(.duration)
        XCTAssertEqual(duration.seconds, 1.5, accuracy: 0.5)
    }

    func testCancellationLeavesNoDestinationFile() async throws {
        // A longer clip than the cancel point so encoding is still running
        // when cancellation lands, even on a fast CI runner.
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 10.0, width: 640, height: 360)
        let directory = outputDirectory()
        defer {
            try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: directory)
        }

        let engine = AVIRAExportEngine()
        let request = AVIRAExportRequest(fileName: "Cancelled Movie.mp4", destinationDirectory: directory)
        let plan = try await engine.makePlan(
            document: try exportDocument(videoURL: videoURL, seconds: 10.0),
            resolver: makeResolver(videoURL: videoURL),
            request: request
        )

        let probe = ExportProgressProbe()
        let exportTask = Task {
            try await engine.export(plan: plan) { progress in
                probe.record(progress)
            }
        }
        // Wait until the encoder has genuinely started (first positive
        // progress), then cancel. A fixed sleep races the encode: on fast
        // hardware a short clip finishes first and the "cancelled" export
        // legitimately completes, leaving the destination file behind.
        var spins = 0
        while probe.maximum == 0, spins < 1_000 {
            spins += 1
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertGreaterThan(probe.maximum, 0, "Export should report progress before cancellation")
        await engine.cancelActiveExport()

        do {
            _ = try await exportTask.value
            XCTFail("Expected cancelled")
        } catch let error as AVIRAExportError {
            XCTAssertEqual(error, .cancelled)
        }

        // No partial files remain: neither the destination nor a temp file.
        let leftovers = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        XCTAssertTrue(leftovers.isEmpty, "Cancellation must not leave partial output: \(leftovers)")
    }

    func testConcurrentExportIsRejected() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 3.0)
        let directory = outputDirectory()
        defer {
            try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: directory)
        }

        let engine = AVIRAExportEngine()
        let resolver = makeResolver(videoURL: videoURL)
        let document = try exportDocument(videoURL: videoURL, seconds: 3.0)
        let request = AVIRAExportRequest(fileName: "First.mp4", destinationDirectory: directory)
        let plan = try await engine.makePlan(document: document, resolver: resolver, request: request)

        let firstExport = Task {
            try await engine.export(plan: plan) { _ in }
        }
        try await Task.sleep(nanoseconds: 100_000_000)

        do {
            _ = try await engine.export(plan: plan) { _ in }
            XCTFail("Expected exportAlreadyRunning")
        } catch let error as AVIRAExportError {
            XCTAssertEqual(error, .exportAlreadyRunning)
        }
        _ = try? await firstExport.value
    }

    func testEmptyTimelineIsRejected() async throws {
        let engine = AVIRAExportEngine()
        let document = try AVIRATestDocuments.document()
        let request = AVIRAExportRequest(
            fileName: "Empty.mp4",
            destinationDirectory: outputDirectory()
        )
        do {
            _ = try await engine.makePlan(
                document: document,
                resolver: AVIRAFixtureResolver(),
                request: request
            )
            XCTFail("Expected emptyTimeline")
        } catch let error as AVIRAExportError {
            XCTAssertEqual(error, .emptyTimeline)
        }
    }

    func testInvalidRequestIsRejected() async throws {
        let engine = AVIRAExportEngine()
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 1.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }
        let resolver = makeResolver(videoURL: videoURL)
        let document = try exportDocument(videoURL: videoURL, seconds: 1.0)

        // Unusable file name.
        do {
            _ = try await engine.makePlan(
                document: document,
                resolver: resolver,
                request: AVIRAExportRequest(fileName: ".", destinationDirectory: outputDirectory())
            )
            XCTFail("Expected invalidRequest but makePlan succeeded")
        } catch let error as AVIRAExportError {
            XCTAssertEqual(error, .invalidRequest("The export file name is not usable."))
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }

        // Range beyond the timeline.
        do {
            _ = try await engine.makePlan(
                document: document,
                resolver: resolver,
                request: AVIRAExportRequest(
                    fileName: "Range.mp4",
                    destinationDirectory: outputDirectory(),
                    rangeUs: AVIRATimeRange(startUs: 0, endUs: 5_000_000)
                )
            )
            XCTFail("Expected invalidRequest")
        } catch let error as AVIRAExportError {
            XCTAssertEqual(error, .invalidRequest("The export range is outside the timeline."))
        }
    }

    func testMissingSourcesAreRejected() async throws {
        var document = try AVIRATestDocuments.document()
        document.tracks[0].clips = [
            AVIRATestDocuments.clip(id: "clip-gone", kind: .video, assetID: "asset-gone", startUs: 0, durationUs: 1_000_000)
        ]
        let engine = AVIRAExportEngine()
        let request = AVIRAExportRequest(fileName: "Missing.mp4", destinationDirectory: outputDirectory())
        do {
            _ = try await engine.makePlan(document: document, resolver: AVIRAFixtureResolver(), request: request)
            XCTFail("Expected missingSources")
        } catch let error as AVIRAExportError {
            XCTAssertEqual(error, .missingSources(["clip-gone"]))
        }
    }

    func testRetryAfterCancellationSucceeds() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 3.0)
        let directory = outputDirectory()
        defer {
            try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: directory)
        }

        let engine = AVIRAExportEngine()
        let resolver = makeResolver(videoURL: videoURL)
        let document = try exportDocument(videoURL: videoURL, seconds: 3.0)
        let request = AVIRAExportRequest(fileName: "Retry Movie.mp4", destinationDirectory: directory)

        // First attempt: cancelled by the user.
        let cancelledPlan = try await engine.makePlan(document: document, resolver: resolver, request: request)
        let cancelledTask = Task {
            try await engine.export(plan: cancelledPlan) { _ in }
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        await engine.cancelActiveExport()
        do {
            _ = try await cancelledTask.value
            // The encode may have finished before cancellation; either way the
            // retry below must succeed on the same engine.
        } catch let error as AVIRAExportError {
            XCTAssertEqual(error, .cancelled)
        }

        // Retry: a fresh plan and export complete normally.
        let retryPlan = try await engine.makePlan(document: document, resolver: resolver, request: request)
        let output = try await engine.export(plan: retryPlan) { _ in }
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
    }
}

private extension AVURLAsset {
    func loadTracks(mediaType: AVMediaType) async throws -> [AVAssetTrack] {
        try await load(.tracks).filter { $0.mediaType == mediaType }
    }
}
