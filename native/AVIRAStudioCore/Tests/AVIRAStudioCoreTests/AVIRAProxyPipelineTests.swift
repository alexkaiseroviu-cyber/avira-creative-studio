import XCTest
import AVFoundation
@testable import AVIRAStudioCore

final class AVIRAProxyPipelineTests: XCTestCase {

    private func cacheDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("avira-proxies-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testGenerateCreatesPlayableProxyWithPersistentMetadata() async throws {
        let sourceURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0, width: 1280, height: 720)
        let cache = cacheDirectory()
        defer {
            try? FileManager.default.removeItem(at: sourceURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: cache)
        }
        let engine = AVIRAProxyEngine(cacheDirectory: cache)

        // The progress callback is @Sendable and runs on the engine's polling
        // task, so the captured values are guarded by a lock.
        let progressValues = AVIRAProgressRecorder()
        let record = try await engine.generate(
            assetID: "asset-v",
            sourceURL: sourceURL,
            preset: .light
        ) { progress in
            progressValues.append(progress)
        }

        XCTAssertEqual(record.assetID, "asset-v")
        XCTAssertEqual(record.preset, .light)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.url.path))
        XCTAssertGreaterThan(record.sizeBytes, 0)
        XCTAssertEqual(progressValues.values.last ?? 0, 1.0, accuracy: 0.001)

        // The proxy is real, playable media with a video track.
        let proxyAsset = AVURLAsset(url: record.url, options: nil)
        let tracks = try await proxyAsset.load(.tracks)
        XCTAssertTrue(tracks.contains { $0.mediaType == .video })

        // Timing preservation: the proxy matches the source duration.
        let duration = try await proxyAsset.load(.duration)
        XCTAssertEqual(duration.seconds, 2.0, accuracy: 0.3)

        // Metadata persists and survives a new engine instance.
        let reopened = AVIRAProxyEngine(cacheDirectory: cache)
        let existing = await reopened.existingProxy(assetID: "asset-v", preset: .light)
        XCTAssertEqual(existing?.assetID, "asset-v")
        XCTAssertEqual(existing?.url, record.url)

        // Playback resolves to the proxy once it exists.
        let playback = await reopened.playbackURL(assetID: "asset-v", sourceURL: sourceURL, preferredPreset: .light)
        XCTAssertEqual(playback, record.url)
    }

    func testFallbackToOriginalWhenProxyIsMissing() async throws {
        let sourceURL = try await AVIRAMediaFixtures.makeVideo(seconds: 1.0)
        let cache = cacheDirectory()
        defer {
            try? FileManager.default.removeItem(at: sourceURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: cache)
        }
        let engine = AVIRAProxyEngine(cacheDirectory: cache)

        // No proxy yet: playback uses the original.
        let before = await engine.playbackURL(assetID: "asset-v", sourceURL: sourceURL, preferredPreset: .light)
        XCTAssertEqual(before, sourceURL)

        _ = try await engine.generate(assetID: "asset-v", sourceURL: sourceURL, preset: .light) { _ in }
        let withProxy = await engine.playbackURL(assetID: "asset-v", sourceURL: sourceURL, preferredPreset: .light)
        XCTAssertNotEqual(withProxy, sourceURL)

        // Deleting all proxies falls back to the original again.
        try await engine.removeAllProxies(assetID: "asset-v")
        let afterDelete = await engine.playbackURL(assetID: "asset-v", sourceURL: sourceURL, preferredPreset: .light)
        XCTAssertEqual(afterDelete, sourceURL)
    }

    func testRegenerationReplacesExistingProxy() async throws {
        let sourceURL = try await AVIRAMediaFixtures.makeVideo(seconds: 1.0)
        let cache = cacheDirectory()
        defer {
            try? FileManager.default.removeItem(at: sourceURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: cache)
        }
        let engine = AVIRAProxyEngine(cacheDirectory: cache)

        let first = try await engine.generate(assetID: "asset-v", sourceURL: sourceURL, preset: .light) { _ in }
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.url.path))
        let second = try await engine.generate(assetID: "asset-v", sourceURL: sourceURL, preset: .light) { _ in }
        XCTAssertEqual(first.url, second.url, "Regeneration keeps a stable proxy URL")
        let entries = try FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)
        let proxies = entries.filter { $0.pathExtension == "mp4" }
        XCTAssertEqual(proxies.count, 1, "Regeneration must not accumulate stale proxies")
    }

    func testCancellationCleansUpTemporaryFiles() async throws {
        let sourceURL = try await AVIRAMediaFixtures.makeVideo(seconds: 4.0, width: 1280, height: 720)
        let cache = cacheDirectory()
        defer {
            try? FileManager.default.removeItem(at: sourceURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: cache)
        }
        let engine = AVIRAProxyEngine(cacheDirectory: cache)

        let generationTask = Task {
            try await engine.generate(assetID: "asset-v", sourceURL: sourceURL, preset: .half) { _ in
                Task { await engine.cancelActiveGeneration() }
            }
        }
        // Cancel as soon as generation enters flight instead of sleeping 400ms,
        // which is longer than Apple Silicon's hardware encoder needs for a 4s clip.
        // Allow up to 2s for a loaded simulator runner to schedule the task.
        for _ in 0..<400 {
            if await engine.isGenerating {
                await engine.cancelActiveGeneration()
                break
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        await engine.cancelActiveGeneration()

        do {
            _ = try await generationTask.value
            XCTFail("Expected cancelled")
        } catch let error as AVIRAProxyError {
            XCTAssertEqual(error, .cancelled)
        }

        let leftovers = try FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)
        XCTAssertTrue(leftovers.isEmpty, "Cancelled generation must leave no partial proxy: \(leftovers)")
    }

    func testAudioOnlySourcesAreRejected() async throws {
        let sourceURL = try await AVIRAMediaFixtures.makeAudio(seconds: 1.0)
        let cache = cacheDirectory()
        defer {
            try? FileManager.default.removeItem(at: sourceURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: cache)
        }
        let engine = AVIRAProxyEngine(cacheDirectory: cache)
        do {
            _ = try await engine.generate(assetID: "asset-a", sourceURL: sourceURL, preset: .light) { _ in }
            XCTFail("Expected sourceNotVideo")
        } catch let error as AVIRAProxyError {
            XCTAssertEqual(error, .sourceNotVideo)
        }
    }

    func testMissingSourceIsRejected() async throws {
        let cache = cacheDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let engine = AVIRAProxyEngine(cacheDirectory: cache)
        do {
            _ = try await engine.generate(
                assetID: "asset-gone",
                sourceURL: URL(fileURLWithPath: "/nonexistent/missing.mov"),
                preset: .light
            ) { _ in }
            XCTFail("Expected sourceMissing")
        } catch let error as AVIRAProxyError {
            XCTAssertEqual(error, .sourceMissing)
        }
    }

    func testCacheBudgetEvictsOldProxies() async throws {
        let sourceURL = try await AVIRAMediaFixtures.makeVideo(seconds: 1.0)
        let cache = cacheDirectory()
        defer {
            try? FileManager.default.removeItem(at: sourceURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: cache)
        }
        // A budget smaller than one proxy forces eviction after generation.
        let engine = AVIRAProxyEngine(cacheDirectory: cache, maximumCacheBytes: 1)
        _ = try await engine.generate(assetID: "asset-v", sourceURL: sourceURL, preset: .light) { _ in }
        let remaining = try FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)
        XCTAssertTrue(remaining.isEmpty, "The cache budget must evict proxies that exceed it: \(remaining)")
    }

    func testExportStartGateCancelsAtMostOnceAndPreventsStartAfterCancel() async throws {
        // Case 1: cancellation before start prevents export from starting.
        let preCancelled = AVIRAProxyExportStart()
        XCTAssertNil(preCancelled.cancelIfStarted())
        var startedCount = 0
        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let box = AVIRAProxySessionContinuation(continuation)
                let decision = preCancelled.beginExport(continuationBox: box) {
                    startedCount += 1
                }
                XCTAssertEqual(decision, .cancelledBeforeStart)
                box.resume(throwing: AVIRAProxyError.cancelled)
            }
            XCTFail("Expected cancelled")
        } catch let error as AVIRAProxyError {
            XCTAssertEqual(error, .cancelled)
        }
        XCTAssertEqual(startedCount, 0)

        // Case 2: once started, repeated cancel requests return a continuation box only once.
        let active = AVIRAProxyExportStart()
        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let box = AVIRAProxySessionContinuation(continuation)
                let decision = active.beginExport(continuationBox: box) {
                    startedCount += 1
                }
                XCTAssertEqual(decision, .start)
                let first = active.cancelIfStarted()
                let second = active.cancelIfStarted()
                XCTAssertNotNil(first)
                XCTAssertNil(second, "Repeated cancellation must be idempotent")
                first?.resume(throwing: AVIRAProxyError.cancelled)
                // Second resume on the one-shot box must be a safe no-op.
                first?.resume()
            }
            XCTFail("Expected cancelled")
        } catch let error as AVIRAProxyError {
            XCTAssertEqual(error, .cancelled)
        }
        XCTAssertEqual(startedCount, 1)
    }
}

/// Lock-protected collector for progress callbacks delivered from concurrently
/// executing tasks.
private final class AVIRAProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Double] = []

    func append(_ value: Double) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }

    var values: [Double] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
