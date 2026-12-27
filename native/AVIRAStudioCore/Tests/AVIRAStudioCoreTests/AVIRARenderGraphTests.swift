import Foundation
import XCTest
@testable import AVIRAStudioCore

final class AVIRARenderGraphTests: XCTestCase {
    func testCompilesSampleProjectDeterministically() {
        let first = AVIRARenderGraphCompiler.compile(AVIRASampleProjects.intro)
        let second = AVIRARenderGraphCompiler.compile(AVIRASampleProjects.intro)
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.timebase, .fps30)
        for feature in ["multipleClips", "text", "audio", "keyframes"] {
            XCTAssertTrue(first.requiredFeatures.contains(feature), "missing \(feature)")
        }
        let videoTrack = first.tracks.first { $0.kind == .video }
        XCTAssertEqual(videoTrack?.clips[0].clipId, "clip-intro")
        XCTAssertEqual(videoTrack?.clips[0].sourceInUs, 0)
        XCTAssertEqual(videoTrack?.clips[0].sourceOutUs, 7_200_000)
        XCTAssertEqual(videoTrack?.clips[0].gain, 1)
    }

    func testResolvesActiveStackAndKeyframedValues() {
        let graph = AVIRARenderGraphCompiler.compile(AVIRASampleProjects.intro)
        let at1s = AVIRARenderGraphCompiler.resolve(graph, at: 1_000_000)
        XCTAssertEqual(at1s.videoStack.map(\.clip.clipId), ["clip-intro"])
        XCTAssertEqual(at1s.audio.map(\.clip.clipId), ["clip-audio"])

        let at450ms = AVIRARenderGraphCompiler.resolve(graph, at: 450_000)
        XCTAssertEqual(at450ms.textStack.first?.clip.clipId, "clip-title")
        XCTAssertEqual(at450ms.textStack.first?.opacity ?? -1, 0.5, accuracy: 1e-9)

        let at8s = AVIRARenderGraphCompiler.resolve(graph, at: 8_000_000)
        XCTAssertEqual(at8s.videoStack.map(\.clip.clipId), ["clip-broll"])
        XCTAssertTrue(at8s.textStack.isEmpty)

        let position = AVIRARenderGraphCompiler.resolve(graph, at: 3_600_000)
        XCTAssertEqual(position.videoStack.first?.positionX ?? -1, 0.5, accuracy: 1e-9)
    }

    func testPreviewUsesProxyAndExportUsesOriginal() {
        var document = AVIRASampleProjects.intro
        document.assets = [
            AVIRATimelineAsset(
                id: "asset-intro",
                kind: .video,
                uri: "file:///originals/intro.mp4",
                name: "Intro",
                proxyUri: "file:///proxies/intro.mp4",
                status: .ready
            ),
        ]
        document.tracks = document.tracks.map { track in
            guard track.id == "track-video" else { return track }
            var updated = track
            updated.clips = track.clips.enumerated().map { index, clip in
                guard index == 0 else { return clip }
                var intro = clip
                intro.assetId = "asset-intro"
                intro.sourceUri = "file:///originals/intro.mp4"
                return intro
            }
            return updated
        }
        let graph = AVIRARenderGraphCompiler.compile(document)
        let preview = AVIRARenderGraphCompiler.buildCompositionSpec(graph, document: document, mode: .preview)
        let introPreview = preview.videoClips.first { $0.clipId == "clip-intro" }
        XCTAssertEqual(introPreview?.uri, "file:///proxies/intro.mp4")
        XCTAssertEqual(introPreview?.usingProxy, true)

        let exported = AVIRARenderGraphCompiler.buildCompositionSpec(graph, document: document, mode: .export)
        let introExport = exported.videoClips.first { $0.clipId == "clip-intro" }
        XCTAssertEqual(introExport?.uri, "file:///originals/intro.mp4")
        XCTAssertEqual(introExport?.usingProxy, false)
    }

    func testPreservesMultiTrackClipIdsAndSourceOffsets() {
        let video = AVIRASampleProjects.intro.tracks.first { $0.id == "track-video" }!.clips[0]
        let audio = AVIRASampleProjects.intro.tracks.first { $0.id == "track-audio" }!.clips[0]
        var videoA = video
        videoA.id = "video-a"
        videoA.sourceUri = "file:///video-a.mov"
        videoA.sourceStartUs = 125_000
        videoA.startUs = 0
        videoA.durationUs = 4_000_000
        var videoB = video
        videoB.id = "video-b"
        videoB.sourceUri = "file:///video-b.mov"
        videoB.sourceStartUs = 50_000
        videoB.startUs = 4_000_000
        videoB.durationUs = 2_000_000
        var videoC = video
        videoC.id = "video-c"
        videoC.sourceUri = "file:///video-c.mov"
        videoC.startUs = 1_000_000
        videoC.durationUs = 3_000_000
        var audioA = audio
        audioA.id = "audio-a"
        audioA.sourceUri = "file:///audio-a.m4a"
        audioA.startUs = 0
        audioA.durationUs = 6_000_000
        var audioB = audio
        audioB.id = "audio-b"
        audioB.sourceUri = "file:///audio-b.m4a"
        audioB.startUs = 250_000
        audioB.durationUs = 3_000_000

        var document = AVIRASampleProjects.intro
        document.durationUs = 6_000_000
        document.tracks = [
            AVIRATimelineTrack(id: "track-video", name: "Video 1", kind: .video, clips: [videoA, videoB]),
            AVIRATimelineTrack(id: "video-overlay", name: "Overlay", kind: .video, clips: [videoC]),
            AVIRATimelineTrack(id: "audio-one", name: "Audio 1", kind: .audio, clips: [audioA]),
            AVIRATimelineTrack(id: "audio-two", name: "Audio 2", kind: .audio, clips: [audioB]),
        ]
        let compiled = AVIRARenderGraphCompiler.buildCompositionSpec(
            AVIRARenderGraphCompiler.compile(document),
            document: document,
            mode: .preview
        )
        XCTAssertEqual(compiled.durationUs, 6_000_000)
        XCTAssertEqual(compiled.videoClips.map(\.clipId), ["video-a", "video-b", "video-c"])
        XCTAssertEqual(compiled.videoClips.map(\.sourceInUs), [125_000, 50_000, 0])
        XCTAssertEqual(compiled.audioClips.map(\.clipId), ["audio-a", "audio-b"])
        let features = AVIRARenderGraphCompiler.compile(document).requiredFeatures
        XCTAssertTrue(features.contains("layers"))
        XCTAssertTrue(features.contains("compositing"))
    }

    func testCrossDissolveRampsOpacityAndHoldKeyframeRampHasStepPoint() {
        let dissolved = AVIRATimelineClip(
            id: "a",
            kind: .video,
            name: "A",
            startUs: 1_000_000,
            durationUs: 4_000_000,
            transitionIn: AVIRAClipTransition(durationUs: 1_000_000)
        )
        var document = AVIRASampleProjects.intro
        document.tracks = [AVIRATimelineTrack(id: "track-video", name: "Video 1", kind: .video, clips: [dissolved])]
        let mid = AVIRARenderGraphCompiler.resolve(AVIRARenderGraphCompiler.compile(document), at: 1_500_000)
        XCTAssertEqual(mid.videoStack.first?.opacity ?? -1, 0.5, accuracy: 1e-9)
        let after = AVIRARenderGraphCompiler.resolve(AVIRARenderGraphCompiler.compile(document), at: 2_500_000)
        XCTAssertEqual(after.videoStack.first?.opacity, 1)

        let held = AVIRATimelineClip(
            id: "a",
            kind: .video,
            name: "A",
            startUs: 2_000_000,
            durationUs: 4_000_000,
            keyframes: [
                AVIRAKeyframe(id: "a", parameter: .opacity, timeUs: 0, value: 0, interpolation: .hold),
                AVIRAKeyframe(id: "b", parameter: .opacity, timeUs: 2_000_000, value: 1),
            ]
        )
        document.tracks = [AVIRATimelineTrack(id: "track-video", name: "Video 1", kind: .video, clips: [held])]
        let ramp = AVIRARenderGraphCompiler.buildKeyframeRamp(
            AVIRARenderGraphCompiler.compile(document).tracks[0].clips[0],
            parameter: .opacity
        )
        XCTAssertEqual(ramp.first, AVIRAKeyframeRampPoint(timeUs: 2_000_000, value: 0))
        XCTAssertTrue(ramp.contains { $0.timeUs == 3_999_999 && $0.value == 0 })
        XCTAssertEqual(ramp.last, AVIRAKeyframeRampPoint(timeUs: 6_000_000, value: 1))
    }

    func testRequiredFeaturesIncludeTransitionsGradeAndAutomation() {
        let video = AVIRATimelineClip(
            id: "a",
            kind: .video,
            name: "A",
            startUs: 0,
            durationUs: 4_000_000,
            colorGrade: AVIRAClipColorGrade(exposure: 10),
            transitionIn: AVIRAClipTransition(durationUs: 500_000)
        )
        let audio = AVIRATimelineClip(
            id: "b",
            kind: .audio,
            name: "B",
            startUs: 0,
            durationUs: 4_000_000,
            keyframes: [AVIRAKeyframe(id: "v", parameter: .volume, timeUs: 0, value: 0.5)]
        )
        var document = AVIRASampleProjects.intro
        document.tracks = [
            AVIRATimelineTrack(id: "track-video", name: "Video 1", kind: .video, clips: [video]),
            AVIRATimelineTrack(id: "track-audio", name: "Audio", kind: .audio, clips: [audio]),
        ]
        let features = AVIRARenderGraphCompiler.compile(document).requiredFeatures
        XCTAssertTrue(features.contains("transitions"))
        XCTAssertTrue(features.contains("colorGrade"))
        XCTAssertTrue(features.contains("audioAutomation"))
    }
}

final class AVIRADataLayerIntegrityTests: XCTestCase {
    func testAuditReportsMissingSourcesAndDanglingAssetsThenReconcilesStatus() {
        let clip = AVIRATimelineClip(
            id: "clip-intro",
            kind: .video,
            name: "Intro footage",
            assetId: "missing-asset",
            startUs: 0,
            durationUs: 1_000_000
        )
        let present = AVIRATimelineClip(
            id: "clip-present",
            kind: .video,
            name: "Present",
            assetId: "asset-present",
            startUs: 1_000_000,
            durationUs: 1_000_000
        )
        var document = AVIRASampleProjects.intro
        document.assets = [
            AVIRATimelineAsset(id: "asset-present", kind: .video, uri: "file:///present.mp4", name: "Present", status: .ready),
        ]
        document.tracks = [
            AVIRATimelineTrack(id: "track-video", name: "Video 1", kind: .video, clips: [clip, present]),
        ]
        let resolver = AVIRAStaticMediaResolver(urlsByClipID: [
            "clip-present": URL(fileURLWithPath: "/tmp/present.mp4"),
        ])
        let report = AVIRAProjectIntegrity.audit(document: document, resolver: resolver)
        XCTAssertEqual(report.missingClipIDs, ["clip-intro"])
        XCTAssertTrue(report.issues.contains { $0.code == .danglingAssetReference && $0.clipID == "clip-intro" })
        XCTAssertEqual(report.availableAssetIDs, ["asset-present"])

        document.assets.append(
            AVIRATimelineAsset(id: "missing-asset", kind: .video, uri: "file:///missing.mp4", name: "Missing", status: .ready)
        )
        let reconciled = AVIRAProjectIntegrity.reconcile(document: document, resolver: resolver)
        XCTAssertEqual(reconciled.document.assets.first { $0.id == "missing-asset" }?.status, .missing)
        XCTAssertEqual(reconciled.document.assets.first { $0.id == "asset-present" }?.status, .ready)
        XCTAssertTrue(reconciled.documentChanged)
    }

    func testFileExistenceResolverAcceptsFileURLsOnDisk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("clip.mov")
        try Data("media".utf8).write(to: file)
        let clip = AVIRATimelineClip(
            id: "on-disk",
            kind: .video,
            name: "On disk",
            sourceUri: file.absoluteString,
            startUs: 0,
            durationUs: 1_000_000
        )
        let document = AVIRATimelineDocument(
            id: "p1",
            title: "Disk",
            durationUs: 1_000_000,
            playheadUs: 0,
            tracks: [AVIRATimelineTrack(id: "v", name: "V", kind: .video, clips: [clip])],
            assets: [],
            markers: [],
            selection: AVIRATimelineSelection(),
            revision: 0
        )
        let resolved = AVIRAFileExistenceResolver().resolvePlayableURL(for: clip, in: document)
        XCTAssertEqual(resolved?.path, file.path)
        XCTAssertTrue(AVIRAProjectIntegrity.audit(document: document, resolver: AVIRAFileExistenceResolver()).isHealthy)
    }
}