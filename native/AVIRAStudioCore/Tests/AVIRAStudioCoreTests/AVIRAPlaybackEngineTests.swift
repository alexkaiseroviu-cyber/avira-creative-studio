import XCTest
import AVFoundation
@testable import AVIRAStudioCore

@MainActor
final class AVIRAPlaybackEngineTests: XCTestCase {

    private func playableDocument(videoURL: URL) throws -> AVIRATimelineDocument {
        var document = try AVIRATestDocuments.document(canvasWidth: 640, canvasHeight: 480)
        document.tracks[0].clips = [
            AVIRATestDocuments.clip(kind: .video, assetID: "asset-v", startUs: 0, durationUs: 2_000_000)
        ]
        document.assets = [
            AVIRATimelineAsset(id: "asset-v", kind: .video, uri: videoURL.path, name: "Video", durationUs: 2_000_000)
        ]
        return document
    }

    private func resolver(videoURL: URL) -> AVIRAFixtureResolver {
        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID["asset-v"] = videoURL
        return resolver
    }

    func testLoadPreparesPlaybackState() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }
        let engine = AVIRAPlaybackEngine()

        var lastState: AVIRAPlaybackState?
        let expectation = expectation(description: "prepared")
        engine.onStateChange = { state in
            lastState = state
            if state.isPrepared {
                expectation.fulfill()
            }
        }
        await engine.load(document: try playableDocument(videoURL: videoURL), resolver: resolver(videoURL: videoURL))
        await fulfillment(of: [expectation], timeout: 10)

        XCTAssertTrue(engine.state.isPrepared)
        XCTAssertFalse(engine.state.isPlaying)
        XCTAssertEqual(engine.state.durationUs, 2_000_000)
        XCTAssertTrue(lastState?.isPrepared ?? false)
    }

    func testPlayAndPauseToggleTransportState() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }
        let engine = AVIRAPlaybackEngine()
        await engine.load(document: try playableDocument(videoURL: videoURL), resolver: resolver(videoURL: videoURL))
        guard engine.state.isPrepared else {
            XCTFail("Engine failed to prepare")
            return
        }

        engine.play()
        XCTAssertTrue(engine.state.isPlaying)

        engine.pause()
        XCTAssertFalse(engine.state.isPlaying)

        engine.togglePlayPause()
        XCTAssertTrue(engine.state.isPlaying)
        engine.togglePlayPause()
        XCTAssertFalse(engine.state.isPlaying)
    }

    func testSeekUpdatesPlayheadPrecisely() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }
        let engine = AVIRAPlaybackEngine()
        await engine.load(document: try playableDocument(videoURL: videoURL), resolver: resolver(videoURL: videoURL))

        await engine.seek(toUs: 1_000_000)
        XCTAssertEqual(engine.state.currentTimeUs, 1_000_000)

        await engine.seek(toUs: 0)
        XCTAssertEqual(engine.state.currentTimeUs, 0)

        let seekError = expectation(description: "seek outside timeline")
        engine.onError = { error in
            if error == .seekOutsideTimeline {
                seekError.fulfill()
            }
        }
        await engine.seek(toUs: 5_000_000)
        await fulfillment(of: [seekError], timeout: 5)
        XCTAssertEqual(engine.state.currentTimeUs, 0, "A rejected seek never moves the playhead")
    }

    func testScrubLifecyclePausesAndResumes() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }
        let engine = AVIRAPlaybackEngine()
        await engine.load(document: try playableDocument(videoURL: videoURL), resolver: resolver(videoURL: videoURL))
        engine.play()
        XCTAssertTrue(engine.state.isPlaying)

        engine.beginScrub()
        XCTAssertTrue(engine.state.isScrubbing)
        XCTAssertFalse(engine.state.isPlaying)

        engine.scrub(toUs: 1_200_000)
        XCTAssertEqual(engine.state.currentTimeUs, 1_200_000)

        await engine.endScrub()
        XCTAssertFalse(engine.state.isScrubbing)
        XCTAssertTrue(engine.state.isPlaying, "Playback resumes after a scrub that started playing")
    }

    func testEndOfTimelineStopsPlaybackAndRestartWorks() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 1.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }
        let engine = AVIRAPlaybackEngine()
        await engine.load(document: try playableDocument(videoURL: videoURL), resolver: resolver(videoURL: videoURL))
        guard engine.state.isPrepared else {
            XCTFail("Engine failed to prepare")
            return
        }

        await engine.seek(toUs: engine.state.durationUs - 200_000)
        engine.play()

        let ended = expectation(description: "reached end")
        engine.onStateChange = { state in
            if state.reachedEnd {
                ended.fulfill()
            }
        }
        await fulfillment(of: [ended], timeout: 15)

        XCTAssertTrue(engine.state.reachedEnd)
        XCTAssertFalse(engine.state.isPlaying)

        // Playing after the end restarts from the beginning.
        engine.play()
        XCTAssertTrue(engine.state.isPlaying)
        XCTAssertFalse(engine.state.reachedEnd)
    }

    func testReloadPreservesPlayheadPosition() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }
        let engine = AVIRAPlaybackEngine()
        let resolver = resolver(videoURL: videoURL)
        let document = try playableDocument(videoURL: videoURL)
        await engine.load(document: document, resolver: resolver)
        await engine.seek(toUs: 800_000)

        // Simulate a project save + reload with the same playhead.
        await engine.load(document: document, resolver: resolver, preservePlayheadUs: 800_000)

        let restored = expectation(description: "playhead restored")
        engine.onStateChange = { state in
            if state.isPrepared, state.currentTimeUs == 800_000 {
                restored.fulfill()
            }
        }
        await fulfillment(of: [restored], timeout: 10)
        XCTAssertEqual(engine.state.currentTimeUs, 800_000)
        XCTAssertFalse(engine.state.isPlaying)
    }

    func testMissingSourceFailsPreparationWithoutCrash() async throws {
        var document = try AVIRATestDocuments.document()
        document.tracks[0].clips = [
            AVIRATestDocuments.clip(kind: .video, assetID: "asset-gone", startUs: 0, durationUs: 1_000_000)
        ]
        let engine = AVIRAPlaybackEngine()

        let failed = expectation(description: "composition error")
        engine.onError = { error in
            if case .compositionFailed = error {
                failed.fulfill()
            }
        }
        await engine.load(document: document, resolver: AVIRAFixtureResolver())
        await fulfillment(of: [failed], timeout: 10)

        XCTAssertFalse(engine.state.isPrepared)
        // Commands after a failed load must not crash.
        engine.play()
        engine.pause()
    }

    func testRapidPlayPauseSeekSequenceIsSafe() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }
        let engine = AVIRAPlaybackEngine()
        await engine.load(document: try playableDocument(videoURL: videoURL), resolver: resolver(videoURL: videoURL))
        guard engine.state.isPrepared else {
            XCTFail("Engine failed to prepare")
            return
        }

        var targets: [Int64] = []
        for index in 0..<25 {
            engine.togglePlayPause()
            let target = Int64((Double(index) / 25.0) * 1_900_000)
            targets.append(target)
            await engine.seek(toUs: target)
            engine.scrub(toUs: target + 50_000)
        }
        engine.pause()

        XCTAssertLessThanOrEqual(abs(engine.state.currentTimeUs - (targets.last! + 50_000)), 150_000)
        XCTAssertFalse(engine.state.isPlaying)
        XCTAssertTrue(engine.state.isPrepared, "Rapid commands never corrupt preparation state")
    }

    func testEmptyTimelineReportsCompositionError() async throws {
        let engine = AVIRAPlaybackEngine()
        let document = try AVIRATestDocuments.document()

        let failed = expectation(description: "composition error")
        engine.onError = { error in
            if case .compositionFailed = error {
                failed.fulfill()
            }
        }
        await engine.load(document: document, resolver: AVIRAFixtureResolver())
        await fulfillment(of: [failed], timeout: 10)
        XCTAssertFalse(engine.state.isPrepared)
    }

    func testShutdownClearsState() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }
        let engine = AVIRAPlaybackEngine()
        await engine.load(document: try playableDocument(videoURL: videoURL), resolver: resolver(videoURL: videoURL))
        engine.play()
        XCTAssertTrue(engine.state.isPlaying)

        engine.shutdown()
        XCTAssertFalse(engine.state.isPrepared)
        XCTAssertFalse(engine.state.isPlaying)
        XCTAssertEqual(engine.state.currentTimeUs, 0)
    }
}

