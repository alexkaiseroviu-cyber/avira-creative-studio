import XCTest
@testable import AVIRAStudioCore

final class AVIRATimelineComposerTests: XCTestCase {

    func testEmptyTimelineThrowsNoPlayableClips() async throws {
        let document = try AVIRATestDocuments.document()
        let resolver = AVIRAFixtureResolver()
        do {
            _ = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)
            XCTFail("Expected noPlayableClips")
        } catch let error as AVIRACompositionError {
            XCTAssertEqual(error, .noPlayableClips)
        }
    }

    func testSingleVideoClipBuildsPlayablePlan() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }

        var document = try AVIRATestDocuments.document(canvasWidth: 640, canvasHeight: 480)
        let clip = AVIRATestDocuments.clip(kind: .video, assetID: "asset-v", startUs: 0, durationUs: 2_000_000)
        document.tracks[0].clips = [clip]
        document.assets = [
            AVIRATimelineAsset(id: "asset-v", kind: .video, uri: videoURL.path, name: "Fixture", durationUs: 2_000_000)
        ]

        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID["asset-v"] = videoURL
        let plan = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)

        XCTAssertTrue(plan.isPlayable)
        XCTAssertEqual(plan.durationUs, 2_000_000)
        XCTAssertTrue(plan.fatalDiagnostics.isEmpty)
        XCTAssertEqual(plan.clipTrackIDs[clip.id] != nil, true)

        let videoTracks = plan.composition.tracks(withMediaType: .video)
        XCTAssertEqual(videoTracks.count, 1)
        XCTAssertEqual(videoTracks.first?.segments.count, 1)
        XCTAssertEqual(videoCompositionRenderSize(plan), CGSize(width: 640, height: 480))
    }

    func testMultipleClipsMapTimelineAndSourceRanges() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }

        var document = try AVIRATestDocuments.document()
        let first = AVIRATestDocuments.clip(
            id: "clip-1", kind: .video, assetID: "asset-v",
            startUs: 500_000, durationUs: 800_000, sourceStartUs: 100_000
        )
        let second = AVIRATestDocuments.clip(
            id: "clip-2", kind: .video, assetID: "asset-v",
            startUs: 1_400_000, durationUs: 400_000, sourceStartUs: 1_200_000
        )
        document.tracks[0].clips = [second, first]
        document.assets = [
            AVIRATimelineAsset(id: "asset-v", kind: .video, uri: videoURL.path, name: "Fixture", durationUs: 2_000_000)
        ]

        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID["asset-v"] = videoURL
        let plan = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)

        XCTAssertTrue(plan.isPlayable)
        XCTAssertEqual(plan.durationUs, 1_800_000)
        // `segments` also lists the empty gaps before the first clip and
        // between clips; only non-empty segments correspond to clips.
        let segments = (plan.composition.tracks(withMediaType: .video).first?.segments ?? []).filter { !$0.isEmpty }
        XCTAssertEqual(segments.count, 2)
        // Clips are inserted in timeline order regardless of array order.
        XCTAssertEqual(segments[0].timeMapping.target.start.seconds, 0.5, accuracy: 0.002)
        XCTAssertEqual(segments[0].timeMapping.target.duration.seconds, 0.8, accuracy: 0.002)
        XCTAssertEqual(segments[1].timeMapping.target.start.seconds, 1.4, accuracy: 0.002)
        XCTAssertEqual(segments[1].timeMapping.target.duration.seconds, 0.4, accuracy: 0.002)
    }

    func testVideoWithAudioUsesBothCompositionTracks() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 1.5)
        let audioURL = try await AVIRAMediaFixtures.makeAudio(seconds: 1.5)
        defer {
            try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: audioURL.deletingLastPathComponent())
        }

        var document = try AVIRATestDocuments.document()
        let videoClip = AVIRATestDocuments.clip(kind: .video, assetID: "asset-v", startUs: 0, durationUs: 1_500_000)
        let audioClip = AVIRATestDocuments.clip(kind: .audio, assetID: "asset-a", startUs: 0, durationUs: 1_500_000)
        document.tracks[0].clips = [videoClip]
        document.tracks[1].clips = [audioClip]
        document.assets = [
            AVIRATimelineAsset(id: "asset-v", kind: .video, uri: videoURL.path, name: "Video", durationUs: 1_500_000),
            AVIRATimelineAsset(id: "asset-a", kind: .audio, uri: audioURL.path, name: "Audio", durationUs: 1_500_000)
        ]

        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID["asset-v"] = videoURL
        resolver.urlsByAssetID["asset-a"] = audioURL
        let plan = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)

        XCTAssertTrue(plan.isPlayable)
        XCTAssertEqual(plan.composition.tracks(withMediaType: .video).count, 1)
        XCTAssertEqual(plan.composition.tracks(withMediaType: .audio).count, 1)
        // Synchronization: both media types are placed at the same timeline start.
        let videoStart = plan.composition.tracks(withMediaType: .video).first?.segments.first?.timeMapping.target.start
        let audioStart = plan.composition.tracks(withMediaType: .audio).first?.segments.first?.timeMapping.target.start
        XCTAssertEqual(videoStart?.seconds ?? -1, audioStart?.seconds ?? -2, accuracy: 0.002)
    }

    func testParallelAudioTracksKeepSeparateCompositionTracks() async throws {
        let audioURL = try await AVIRAMediaFixtures.makeAudio(seconds: 1.0)
        defer { try? FileManager.default.removeItem(at: audioURL.deletingLastPathComponent()) }

        var document = try AVIRATestDocuments.document()
        let firstAudio = AVIRATestDocuments.clip(kind: .audio, assetID: "asset-a", startUs: 0, durationUs: 1_000_000)
        document.tracks[1].clips = [firstAudio]
        let secondAudioTrack = AVIRATimelineTrack(
            id: UUID().uuidString.lowercased(),
            name: "Audio 2",
            kind: .audio,
            clips: [AVIRATestDocuments.clip(kind: .audio, assetID: "asset-a", startUs: 0, durationUs: 1_000_000)]
        )
        document.tracks.append(secondAudioTrack)
        document.assets = [
            AVIRATimelineAsset(id: "asset-a", kind: .audio, uri: audioURL.path, name: "Audio", durationUs: 1_000_000)
        ]

        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID["asset-a"] = audioURL
        let plan = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)

        XCTAssertTrue(plan.isPlayable)
        XCTAssertEqual(plan.composition.tracks(withMediaType: .audio).count, 2)
    }

    func testMissingSourceIsAnExplicitError() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 1.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }

        var document = try AVIRATestDocuments.document()
        let present = AVIRATestDocuments.clip(id: "clip-present", kind: .video, assetID: "asset-v", startUs: 0, durationUs: 1_000_000)
        // Placed after the present clip so the two do not overlap.
        let missing = AVIRATestDocuments.clip(id: "clip-missing", kind: .video, assetID: "asset-gone", startUs: 1_000_000, durationUs: 1_000_000)
        document.tracks[0].clips = [present, missing]
        document.assets = [
            AVIRATimelineAsset(id: "asset-v", kind: .video, uri: videoURL.path, name: "Video", durationUs: 1_000_000)
        ]

        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID["asset-v"] = videoURL
        let plan = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)

        XCTAssertFalse(plan.isPlayable)
        let missingDiagnostics = plan.diagnostics.filter { $0.code == .missingSource }
        XCTAssertEqual(missingDiagnostics.count, 1)
        XCTAssertEqual(missingDiagnostics.first?.clipID, "clip-missing")
    }

    func testMissingAllSourcesThrows() async throws {
        var document = try AVIRATestDocuments.document()
        document.tracks[0].clips = [
            AVIRATestDocuments.clip(
                id: "clip-missing", kind: .video, assetID: "asset-gone",
                startUs: 0, durationUs: 1_000_000
            )
        ]
        let resolver = AVIRAFixtureResolver()
        do {
            _ = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)
            XCTFail("Expected missingSources")
        } catch let error as AVIRACompositionError {
            XCTAssertEqual(error, .missingSources(["clip-missing"]))
        }
    }

    func testInvalidSourceRangeIsRejectedNotClamped() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 1.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }

        var document = try AVIRATestDocuments.document()
        document.tracks[0].clips = [
            AVIRATestDocuments.clip(
                id: "clip-overlong", kind: .video, assetID: "asset-v",
                startUs: 0, durationUs: 5_000_000, sourceStartUs: 0
            )
        ]
        document.assets = [
            AVIRATimelineAsset(id: "asset-v", kind: .video, uri: videoURL.path, name: "Video", durationUs: 1_000_000)
        ]

        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID["asset-v"] = videoURL
        let plan = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)

        XCTAssertFalse(plan.isPlayable)
        XCTAssertEqual(plan.diagnostics.filter { $0.code == .invalidSourceRange }.count, 1)
        XCTAssertEqual(plan.composition.tracks(withMediaType: .video).first?.segments.count, 0)
    }

    func testOverlappingClipsAreRejected() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }

        var document = try AVIRATestDocuments.document()
        document.tracks[0].clips = [
            AVIRATestDocuments.clip(id: "clip-a", kind: .video, assetID: "asset-v", startUs: 0, durationUs: 1_000_000),
            AVIRATestDocuments.clip(id: "clip-b", kind: .video, assetID: "asset-v", startUs: 500_000, durationUs: 1_000_000)
        ]
        document.assets = [
            AVIRATimelineAsset(id: "asset-v", kind: .video, uri: videoURL.path, name: "Video", durationUs: 2_000_000)
        ]

        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID["asset-v"] = videoURL
        let plan = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)

        XCTAssertFalse(plan.isPlayable)
        XCTAssertEqual(plan.diagnostics.filter { $0.code == .overlappingClips }.count, 1)
    }

    func testSecondaryVideoTrackIsReportedNotSilentlyDropped() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 1.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }

        var document = try AVIRATestDocuments.document()
        document.tracks[0].clips = [
            AVIRATestDocuments.clip(id: "clip-primary", kind: .video, assetID: "asset-v", startUs: 0, durationUs: 1_000_000)
        ]
        let secondVideoTrack = AVIRATimelineTrack(
            id: UUID().uuidString.lowercased(),
            name: "Video 2",
            kind: .video,
            clips: [AVIRATestDocuments.clip(id: "clip-secondary", kind: .video, assetID: "asset-v", startUs: 0, durationUs: 1_000_000)]
        )
        document.tracks.append(secondVideoTrack)
        document.assets = [
            AVIRATimelineAsset(id: "asset-v", kind: .video, uri: videoURL.path, name: "Video", durationUs: 1_000_000)
        ]

        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID["asset-v"] = videoURL
        let plan = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)

        XCTAssertTrue(plan.isPlayable)
        XCTAssertEqual(plan.composition.tracks(withMediaType: .video).count, 1)
        let reported = plan.diagnostics.filter { $0.code == .extraVideoTracksNotRendered }
        XCTAssertEqual(reported.count, 1)
        XCTAssertEqual(reported.first?.clipID, "clip-secondary")
    }

    func testTextClipsAreSkippedWithExplicitDiagnostic() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 1.0)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }

        var document = try AVIRATestDocuments.document()
        let textClip = AVIRATestDocuments.clip(id: "clip-text", kind: .text, startUs: 0, durationUs: 1_000_000)
        let mediaClip = AVIRATestDocuments.clip(id: "clip-media", kind: .video, assetID: "asset-v", startUs: 0, durationUs: 1_000_000)
        document.tracks[0].clips = [textClip, mediaClip]
        document.assets = [
            AVIRATimelineAsset(id: "asset-v", kind: .video, uri: videoURL.path, name: "Video", durationUs: 1_000_000)
        ]

        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID["asset-v"] = videoURL
        let plan = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)

        XCTAssertTrue(plan.isPlayable)
        let skipped = plan.diagnostics.filter { $0.code == .unsupportedClipKind }
        XCTAssertEqual(skipped.count, 1)
        XCTAssertEqual(skipped.first?.clipID, "clip-text")
    }

    // MARK: Timeline math sanity inside composition tests

    func testClipActivationAtBoundaries() throws {
        var document = try AVIRATestDocuments.document()
        document.tracks[0].clips = [
            AVIRATestDocuments.clip(id: "clip-1", kind: .video, startUs: 0, durationUs: 1_000_000),
            AVIRATestDocuments.clip(id: "clip-2", kind: .video, startUs: 1_000_000, durationUs: 1_000_000)
        ]
        XCTAssertEqual(AVIRATimelineMath.activeClipIDs(at: 500_000, in: document), ["clip-1"])
        XCTAssertEqual(AVIRATimelineMath.activeClipIDs(at: 1_000_000, in: document), ["clip-2"])
        XCTAssertEqual(AVIRATimelineMath.activeClipIDs(at: 999_999, in: document), ["clip-1"])
        XCTAssertEqual(AVIRATimelineMath.activeClipIDs(at: 2_000_000, in: document), [])
        XCTAssertEqual(AVIRATimelineMath.totalDurationUs(of: document), 2_000_000)
        XCTAssertEqual(AVIRATimelineMath.nextBoundary(after: 1_200_000, in: document), 2_000_000)
    }

    private func videoCompositionRenderSize(_ plan: AVIRACompositionPlan) -> CGSize? {
        plan.videoComposition?.renderSize
    }
}
