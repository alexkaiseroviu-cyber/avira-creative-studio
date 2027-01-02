import XCTest
import AVFoundation
import CoreGraphics
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
@testable import AVIRAStudioCore

/// End-to-end runtime integration tests covering the complete native media
/// workflow: file import -> durable project persistence -> multi-track A/V
/// composition -> playback/seek/interruption/background/teardown -> validated
/// MP4 export -> Core Image photo & wallpaper rendering.
final class AVIRAEndToEndMediaWorkflowTests: XCTestCase {

    private func makeTempDir(_ prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @MainActor
    func testFullMediaImportPersistPlaybackSeekSyncAndExport() async throws {
        let rootDir = try makeTempDir("avira-e2e-workflow")
        let exportDir = try makeTempDir("avira-e2e-export")
        let videoFixture = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0, width: 320, height: 240, fps: 30)
        let audioFixture = try await AVIRAMediaFixtures.makeAudio(seconds: 2.0)
        defer {
            try? FileManager.default.removeItem(at: rootDir)
            try? FileManager.default.removeItem(at: exportDir)
            try? FileManager.default.removeItem(at: videoFixture.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: audioFixture.deletingLastPathComponent())
        }

        // 1. Import into durable media store
        let mediaStore = try AVIRAMediaFileStore(rootURL: rootDir.appendingPathComponent("media", isDirectory: true))
        let importedVideo = try await mediaStore.importFile(from: videoFixture, kind: .video, preferredName: "clip.mov")
        let importedAudio = try await mediaStore.importFile(from: audioFixture, kind: .audio, preferredName: "track.caf")
        XCTAssertTrue(FileManager.default.fileExists(atPath: importedVideo.url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: importedAudio.url.path))

        // 2. Probe imported media
        let videoProbe = try await AVIRAAssetProber.probe(url: importedVideo.url)
        let audioProbe = try await AVIRAAssetProber.probe(url: importedAudio.url)
        XCTAssertTrue(videoProbe.hasVideo)
        XCTAssertEqual(Double(videoProbe.durationUs) / 1_000_000.0, 2.0, accuracy: 0.25)
        XCTAssertTrue(audioProbe.hasAudio)
        XCTAssertEqual(Double(audioProbe.durationUs) / 1_000_000.0, 2.0, accuracy: 0.25)

        // 3. Persist & reload multi-track timeline project
        let projectStore = try AVIRAProjectFileStore(directoryURL: rootDir.appendingPathComponent("projects", isDirectory: true))
        var document = try AVIRATestDocuments.document(canvasWidth: 640, canvasHeight: 480)
        let durationUs: Int64 = 2_000_000
        document.tracks[0].clips = [
            AVIRATestDocuments.clip(kind: .video, assetID: importedVideo.id, startUs: 0, durationUs: durationUs)
        ]
        document.tracks[1].clips = [
            AVIRATestDocuments.clip(kind: .audio, assetID: importedAudio.id, startUs: 0, durationUs: durationUs)
        ]
        document.assets = [
            AVIRATimelineAsset(id: importedVideo.id, kind: .video, uri: importedVideo.url.absoluteString, name: "clip.mov", durationUs: durationUs),
            AVIRATimelineAsset(id: importedAudio.id, kind: .audio, uri: importedAudio.url.absoluteString, name: "track.caf", durationUs: durationUs),
        ]
        try await projectStore.save(document)

        let reloaded = try await projectStore.load(projectID: document.id)
        XCTAssertNotNil(reloaded)
        XCTAssertEqual(reloaded?.stored.document.assets.count, 2)
        let loadedDoc = try XCTUnwrap(reloaded?.stored.document)

        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID[importedVideo.id] = importedVideo.url
        resolver.urlsByAssetID[importedAudio.id] = importedAudio.url

        // 4. Verify composition A/V track synchronization
        let compositionPlan = try await AVIRATimelineComposer.makePlan(document: loadedDoc, resolver: resolver)
        let compVideoTracks = try await compositionPlan.composition.loadTracks(withMediaType: .video)
        let compAudioTracks = try await compositionPlan.composition.loadTracks(withMediaType: .audio)
        XCTAssertFalse(compVideoTracks.isEmpty, "Composition must contain a video track")
        XCTAssertFalse(compAudioTracks.isEmpty, "Composition must contain an audio track")
        let vRange = try await compVideoTracks[0].load(.timeRange)
        let aRange = try await compAudioTracks[0].load(.timeRange)
        XCTAssertEqual(vRange.start.seconds, aRange.start.seconds, accuracy: 0.05)
        XCTAssertEqual(vRange.duration.seconds, aRange.duration.seconds, accuracy: 0.05)

        // 5. Playback, seek, interruption, background pause, and clean teardown
        let playback = AVIRAPlaybackEngine()
        await playback.load(document: loadedDoc, resolver: resolver)
        XCTAssertTrue(playback.state.isPrepared)
        XCTAssertEqual(playback.state.durationUs, durationUs)

        playback.play()
        XCTAssertTrue(playback.state.isPlaying)

        await playback.seek(toUs: 750_000)
        XCTAssertEqual(Double(playback.state.currentTimeUs), 750_000, accuracy: 100_000)

        // Audio interruption must pause playback
        playback.handleInterruptionBegan()
        XCTAssertFalse(playback.state.isPlaying)

        // Resume, then backgrounding must also pause playback
        playback.play()
        XCTAssertTrue(playback.state.isPlaying)
        playback.handleAppWillResignActive()
        XCTAssertFalse(playback.state.isPlaying)

        // Seek to second position and verify teardown
        await playback.seek(toUs: 1_500_000)
        XCTAssertEqual(Double(playback.state.currentTimeUs), 1_500_000, accuracy: 100_000)
        playback.shutdown()
        XCTAssertFalse(playback.state.isPrepared)
        XCTAssertFalse(playback.state.isPlaying)

        // 6. Export to MP4 and verify exported video + audio A/V sync
        let exporter = AVIRAExportEngine()
        let request = AVIRAExportRequest(fileName: "E2E Sync Export.mp4", destinationDirectory: exportDir)
        let exportPlan = try await exporter.makePlan(document: loadedDoc, resolver: resolver, request: request)
        let exportedURL = try await exporter.export(plan: exportPlan) { _ in }

        let exportedAsset = AVURLAsset(url: exportedURL)
        let expVideoTracks = try await exportedAsset.loadTracks(withMediaType: .video)
        let expAudioTracks = try await exportedAsset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(expVideoTracks.isEmpty, "Exported MP4 must contain video")
        XCTAssertFalse(expAudioTracks.isEmpty, "Exported MP4 must contain audio")
        let expVRange = try await expVideoTracks[0].load(.timeRange)
        let expARange = try await expAudioTracks[0].load(.timeRange)
        XCTAssertEqual(expVRange.duration.seconds, 2.0, accuracy: 0.3)
        XCTAssertEqual(expVRange.duration.seconds, expARange.duration.seconds, accuracy: 0.15)
    }

    @MainActor
    func testPhase10FullVideoPipelineImportEditPlaybackExportValidateAndReopen() async throws {
        let rootDir = try makeTempDir("avira-phase10-e2e")
        let exportDir = try makeTempDir("avira-phase10-export")
        let videoFixture = try await AVIRAMediaFixtures.makeVideo(seconds: 3.0, width: 640, height: 480, fps: 30)
        let audioFixture = try await AVIRAMediaFixtures.makeAudio(seconds: 3.0)
        defer {
            try? FileManager.default.removeItem(at: rootDir)
            try? FileManager.default.removeItem(at: exportDir)
            try? FileManager.default.removeItem(at: videoFixture.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: audioFixture.deletingLastPathComponent())
        }

        // 1. Import into durable media store
        let mediaStore = try AVIRAMediaFileStore(rootURL: rootDir.appendingPathComponent("media", isDirectory: true))
        let importedVideo = try await mediaStore.importFile(from: videoFixture, kind: .video, preferredName: "clip.mov")
        let importedAudio = try await mediaStore.importFile(from: audioFixture, kind: .audio, preferredName: "track.caf")
        XCTAssertTrue(FileManager.default.fileExists(atPath: importedVideo.url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: importedAudio.url.path))

        // 2. Probe imported media
        let videoProbe = try await AVIRAAssetProber.probe(url: importedVideo.url)
        let audioProbe = try await AVIRAAssetProber.probe(url: importedAudio.url)
        XCTAssertTrue(videoProbe.hasVideo)
        XCTAssertEqual(Double(videoProbe.durationUs) / 1_000_000.0, 3.0, accuracy: 0.5)
        XCTAssertTrue(audioProbe.hasAudio)
        XCTAssertEqual(Double(audioProbe.durationUs) / 1_000_000.0, 3.0, accuracy: 0.5)

        // 3. Create project via AVIRAProjectFactory (tracks: text, video, audio)
        let project = try AVIRAProjectFactory.createVideoProject(
            title: "Phase 10 Test",
            canvas: AVIRACanvas(width: 640, height: 480),
            frameRate: 30,
            durationSeconds: 3
        )
        var document = project
        let durationUs: Int64 = 3_000_000
        let videoTrackIndex = document.tracks.firstIndex { $0.kind == .video }!
        let audioTrackIndex = document.tracks.firstIndex { $0.kind == .audio }!
        let videoTrack = document.tracks[videoTrackIndex]
        document.tracks[videoTrackIndex].clips = [
            AVIRATestDocuments.clip(kind: .video, assetID: importedVideo.id, startUs: 0, durationUs: durationUs)
        ]
        document.tracks[audioTrackIndex].clips = [
            AVIRATestDocuments.clip(kind: .audio, assetID: importedAudio.id, startUs: 0, durationUs: durationUs)
        ]
        document.assets = [
            AVIRATimelineAsset(id: importedVideo.id, kind: .video, uri: importedVideo.url.absoluteString, name: "clip.mov", durationUs: durationUs),
            AVIRATimelineAsset(id: importedAudio.id, kind: .audio, uri: importedAudio.url.absoluteString, name: "track.caf", durationUs: durationUs),
        ]

        // 4. Apply edits via AVIRATimelineReducer: move, reorder, trim, split, undo, redo
        var state = AVIRATimelineState(document: document)
        let originalDuration = state.document.durationUs

        // Move clip
        let videoClipId = document.tracks[videoTrackIndex].clips[0].id
        state = AVIRATimelineReducer.reduce(state, .clipMoved(clipId: videoClipId, deltaUs: 500_000))
        XCTAssertEqual(state.document.tracks.first { $0.kind == .video }!.clips.first { $0.id == videoClipId }!.startUs, 500_000)

        // Add a second video clip for reordering
        let clip2 = AVIRATestDocuments.clip(kind: .video, assetID: importedVideo.id, startUs: 1_500_000, durationUs: 1_000_000)
        state = AVIRATimelineReducer.reduce(state, .clipAdded(trackId: videoTrack.id, clip: clip2))
        let clipsBeforeReorder = state.document.tracks.first { $0.kind == .video }!.clips.map { $0.id }

        // Reorder: move clip2 earlier
        state = AVIRATimelineReducer.reduce(state, .clipReordered(clipId: clip2.id, direction: .earlier))
        let clipsAfterReorder = state.document.tracks.first { $0.kind == .video }!.clips.sorted { $0.startUs < $1.startUs }.map { $0.id }
        XCTAssertEqual(clipsAfterReorder[0], clip2.id)
        XCTAssertEqual(clipsAfterReorder[0], clipsBeforeReorder[1])

        // Trim clip: select the original 3s video clip by id
        state = AVIRATimelineReducer.reduce(state, .clipTrimmed(clipId: videoClipId, edge: .end, deltaUs: -200_000))
        let trimmedClip = state.document.tracks.first { $0.kind == .video }!.clips.first { $0.id == videoClipId }!
        XCTAssertEqual(trimmedClip.durationUs, document.projectTimebase.snapToFrameUs(3_000_000 - 200_000))

        // Split that same clip
        state = AVIRATimelineReducer.reduce(state, .clipSplit(clipId: videoClipId, atUs: trimmedClip.startUs + 500_000))
        let videoTrackAfterSplit = state.document.tracks.first { $0.kind == .video }!
        XCTAssertEqual(videoTrackAfterSplit.clips.filter { $0.id.hasPrefix(videoClipId) }.count, 2)

        // Undo split
        state = AVIRATimelineReducer.reduce(state, .undo)
        XCTAssertEqual(state.document.tracks.first { $0.kind == .video }!.clips.filter { $0.id.hasPrefix(videoClipId) }.count, 1)

        // Redo split
        state = AVIRATimelineReducer.reduce(state, .redo)
        XCTAssertEqual(state.document.tracks.first { $0.kind == .video }!.clips.filter { $0.id.hasPrefix(videoClipId) }.count, 2)

        let editedDoc = state.document

        // 5. Persist & reload project
        let projectStore = try AVIRAProjectFileStore(directoryURL: rootDir.appendingPathComponent("projects", isDirectory: true))
        try await projectStore.save(editedDoc)
        let reloaded = try await projectStore.load(projectID: editedDoc.id)
        XCTAssertNotNil(reloaded)
        let loadedDoc = try XCTUnwrap(reloaded?.stored.document)

        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID[importedVideo.id] = importedVideo.url
        resolver.urlsByAssetID[importedAudio.id] = importedAudio.url

        // 6. Prepare playback engine and verify duration & seek
        let playback = AVIRAPlaybackEngine()
        await playback.load(document: loadedDoc, resolver: resolver)
        XCTAssertTrue(playback.state.isPrepared)
        XCTAssertEqual(playback.state.durationUs, loadedDoc.durationUs)

        playback.play()
        XCTAssertTrue(playback.state.isPlaying)

        await playback.seek(toUs: 1_000_000)
        XCTAssertEqual(Double(playback.state.currentTimeUs), 1_000_000, accuracy: 100_000)

        playback.handleInterruptionBegan()
        XCTAssertFalse(playback.state.isPlaying)

        playback.play()
        XCTAssertTrue(playback.state.isPlaying)

        playback.handleAppWillResignActive()
        XCTAssertFalse(playback.state.isPlaying)

        await playback.seek(toUs: 2_000_000)
        XCTAssertEqual(Double(playback.state.currentTimeUs), 2_000_000, accuracy: 100_000)
        playback.shutdown()
        XCTAssertFalse(playback.state.isPrepared)
        XCTAssertFalse(playback.state.isPlaying)

        // 7. Export via AVIRAExportEngine
        let exporter = AVIRAExportEngine()
        let request = AVIRAExportRequest(fileName: "Phase10 Export.mp4", destinationDirectory: exportDir)
        let exportPlan = try await exporter.makePlan(document: loadedDoc, resolver: resolver, request: request)
        let exportedURL = try await exporter.export(plan: exportPlan) { _ in }

        // 8. Verify output file exists, opens with AVURLAsset, has valid duration, expected dimensions, expected clip count/duration, audio track preserved
        XCTAssertTrue(FileManager.default.fileExists(atPath: exportedURL.path))
        let exportedAsset = AVURLAsset(url: exportedURL)
        let expVideoTracks = try await exportedAsset.loadTracks(withMediaType: .video)
        let expAudioTracks = try await exportedAsset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(expVideoTracks.isEmpty, "Exported MP4 must contain video")
        XCTAssertFalse(expAudioTracks.isEmpty, "Exported MP4 must contain audio")

        let expVRange = try await expVideoTracks[0].load(.timeRange)
        let expARange = try await expAudioTracks[0].load(.timeRange)
        // The edits move the first clip to 0.5 s and append a second clip, so the
        // exported duration must match the edited timeline, not the raw source.
        let expectedExportSeconds = Double(loadedDoc.durationUs) / 1_000_000.0
        XCTAssertGreaterThan(expectedExportSeconds, 3.0)
        XCTAssertEqual(expVRange.duration.seconds, expectedExportSeconds, accuracy: 0.15)
        // Audio comes from the single 3 s audio clip at 0, which is shorter than the
        // edited video track; it must be preserved at its own full length.
        XCTAssertEqual(expARange.duration.seconds, 3.0, accuracy: 0.15)
        XCTAssertLessThanOrEqual(expARange.duration.seconds, expVRange.duration.seconds + 0.15)

        let videoTrackOut = expVideoTracks[0]
        let naturalSize = try await videoTrackOut.load(.naturalSize)
        XCTAssertEqual(Int(naturalSize.width), 640)
        XCTAssertEqual(Int(naturalSize.height), 480)

        // 9. Re-import/reopen the exported file into AVIRAMediaFileStore and probe it with AVIRAMediaProbe
        let reimported = try await mediaStore.importFile(from: exportedURL, kind: .video, preferredName: "reimported.mp4")
        let reimportedProbe = try await AVIRAAssetProber.probe(url: reimported.url)
        XCTAssertTrue(reimportedProbe.hasVideo)
        XCTAssertTrue(reimportedProbe.hasAudio)
        XCTAssertEqual(Double(reimportedProbe.durationUs) / 1_000_000.0, expectedExportSeconds, accuracy: 0.15)
        XCTAssertEqual(reimportedProbe.width, 640)
        XCTAssertEqual(reimportedProbe.height, 480)
    }

    #if canImport(CoreImage)
    private func makeTestPhotoImage(width: Int, height: Int) throws -> PhotoImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw XCTSkip("Could not create CGContext")
        }
        ctx.setFillColor(CGColor(red: 0.25, green: 0.55, blue: 0.85, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cgImage = ctx.makeImage() else {
            throw XCTSkip("Could not create CGImage")
        }
        #if canImport(UIKit)
        return UIImage(cgImage: cgImage)
        #else
        return NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
        #endif
    }

    func testCoreImagePhotoRenderEngineAllFiltersCropAndRotation() throws {
        let source = try makeTestPhotoImage(width: 400, height: 300)

        var doc = AVIRAPhotoDocument()
        doc.adjustments.exposure = 30
        doc.adjustments.brightness = 15
        doc.adjustments.contrast = 20
        doc.adjustments.saturation = 25
        doc.adjustments.warmth = 40
        doc.crop.preset = .square

        for degrees in [0, 90, 180, 270] {
            doc.crop.rotation = degrees
            let rendered = try AVIRAPhotoRenderEngine.render(document: doc, source: source)
            #if canImport(UIKit)
            let w = rendered.cgImage?.width ?? 0
            let h = rendered.cgImage?.height ?? 0
            #else
            let w = Int(rendered.size.width)
            let h = Int(rendered.size.height)
            #endif
            XCTAssertEqual(w, 300, "Square crop at rotation \(degrees) should be 300px wide")
            XCTAssertEqual(h, 300, "Square crop at rotation \(degrees) should be 300px tall")

            let jpeg = try AVIRAPhotoRenderEngine.renderJPEG(document: doc, source: source)
            XCTAssertGreaterThan(jpeg.count, 512, "Rendered JPEG must be non-empty")
            XCTAssertEqual(jpeg.prefix(2), Data([0xFF, 0xD8]), "Output must be valid JPEG")
        }
    }
    #endif
}
