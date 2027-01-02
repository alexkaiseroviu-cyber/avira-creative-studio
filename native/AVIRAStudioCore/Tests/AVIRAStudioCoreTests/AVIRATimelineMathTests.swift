import Foundation
import XCTest
@testable import AVIRAStudioCore

final class AVIRATimelineMathTests: XCTestCase {
    private var tb2997: AVIRATimebase { .fps2997 }
    private var tb23976: AVIRATimebase { .fps23976 }

    func testFrameIndexToUsMatchesTypeScriptAndCppConformanceVectors() {
        let vectors: [(Int64, AVIRATimebase, Int64)] = [
            (0, tb2997, 0), (1, tb2997, 33367), (2, tb2997, 66734), (3, tb2997, 100100),
            (10, tb2997, 333667), (100, tb2997, 3336667), (1000, tb2997, 33366667),
            (30000, tb2997, 1_001_000_000), (107892, tb2997, 3_599_996_400), (1_000_000, tb2997, 33_366_666_667),
            (0, tb23976, 0), (1, tb23976, 41709), (24, tb23976, 1_001_000),
            (1000, tb23976, 41_708_334), (86386, tb23976, 3_603_016_084),
            (1, AVIRATimebase.fps5994, 16684), (60, AVIRATimebase.fps5994, 1_001_000),
            (1, AVIRATimebase.fps30, 33334), (90000, AVIRATimebase.fps30, 3_000_000_000),
            (1, AVIRATimebase.fps24, 41667), (86400, AVIRATimebase.fps24, 3_600_000_000),
        ]
        for (index, timebase, expected) in vectors {
            XCTAssertEqual(timebase.frameStartMicroseconds(index), expected, "frame \(index) at \(timebase.num)/\(timebase.den)")
        }
    }

    func testUsToFrameIndexRoundTripHasNoFloatDrift() {
        XCTAssertEqual(tb2997.frameIndex(containing: 3_599_996_400), 107892)
        XCTAssertEqual(tb2997.frameDurationUs, 33366.6667, accuracy: 0.001)
        var index: Int64 = 0
        while index <= 200_000 {
            let us = tb2997.frameStartMicroseconds(index)
            XCTAssertEqual(tb2997.frameIndex(containing: us), index)
            XCTAssertEqual(tb2997.snapToFrameUs(us), us)
            index += 9973
        }
    }

    func testSnapToNearestProjectFrameBoundary() {
        XCTAssertEqual(tb2997.snapToFrameUs(51_000), 66734)
        XCTAssertEqual(tb2997.snapToFrameUs(49_000), 33367)
        XCTAssertEqual(AVIRASampleProjects.intro.projectTimebase, .fps30)
    }

    func testRecomputeDurationUsesClipExtentsWithOneSecondFloor() {
        let document = AVIRATimelineDocument(
            id: "test",
            title: "Test",
            durationUs: 10_000_000,
            playheadUs: 0,
            tracks: [
                AVIRATimelineTrack(id: "track-video", name: "V1", kind: .video, clips: [
                    AVIRATimelineClip(id: "a", kind: .video, name: "A", startUs: 0, durationUs: 4_000_000, color: "#000"),
                    AVIRATimelineClip(id: "b", kind: .video, name: "B", startUs: 4_000_000, durationUs: 6_000_000, color: "#000"),
                ]),
            ],
            assets: [],
            markers: [],
            selection: AVIRATimelineSelection(),
            revision: 0,
            settings: AVIRAProjectSettings(canvas: AVIRACanvas(width: 1920, height: 1080), frameRate: 30, timebase: .fps30)
        )
        XCTAssertEqual(AVIRATimelineMath.recomputeDurationUs(of: document), 10_000_000)
        var state = AVIRATimelineState(document: document)
        state = AVIRATimelineReducer.reduce(state, .clipRemoved(clipId: "b"))
        XCTAssertEqual(state.document.durationUs, 4_000_000)
        state = AVIRATimelineReducer.reduce(state, .clipRemoved(clipId: "a"))
        XCTAssertEqual(state.document.durationUs, 1_000_000)
    }

    func testSnapPositionUsSnapsToZero() {
        let document = AVIRASampleProjects.intro
        let playheadUs: Int64 = 5_000_000
        let candidate = AVIRATimelineMath.snapPositionUs(10_000, excludingClipId: nil, in: document, playheadUs: playheadUs, thresholdUs: 150_000)
        XCTAssertEqual(candidate, 0)
    }

    func testSnapPositionUsSnapsToPlayhead() {
        let document = AVIRASampleProjects.intro
        let playheadUs: Int64 = 5_000_000
        let candidate = AVIRATimelineMath.snapPositionUs(5_050_000, excludingClipId: nil, in: document, playheadUs: playheadUs, thresholdUs: 150_000)
        XCTAssertEqual(candidate, document.projectTimebase.snapToFrameUs(playheadUs))
    }

    func testSnapPositionUsSnapsToClipStart() {
        let document = AVIRASampleProjects.intro
        let clip = document.tracks[1].clips[0] // clip-intro at 0
        let playheadUs: Int64 = 5_000_000
        let candidate = AVIRATimelineMath.snapPositionUs(clip.startUs + 50_000, excludingClipId: clip.id, in: document, playheadUs: playheadUs, thresholdUs: 150_000)
        XCTAssertEqual(candidate, document.projectTimebase.snapToFrameUs(clip.startUs))
    }

    func testSnapPositionUsSnapsToClipEnd() {
        let document = AVIRASampleProjects.intro
        let clip = document.tracks[1].clips[0] // clip-intro at 0, duration 7_200_000
        let playheadUs: Int64 = 5_000_000
        let clipEnd = clip.startUs + clip.durationUs
        let candidate = AVIRATimelineMath.snapPositionUs(clipEnd - 50_000, excludingClipId: clip.id, in: document, playheadUs: playheadUs, thresholdUs: 150_000)
        XCTAssertEqual(candidate, document.projectTimebase.snapToFrameUs(clipEnd))
    }

    func testSnapPositionUsDoesNotSnapOutsideThreshold() {
        let document = AVIRASampleProjects.intro
        let playheadUs: Int64 = 5_000_000
        let candidate = AVIRATimelineMath.snapPositionUs(1_000_000, excludingClipId: nil, in: document, playheadUs: playheadUs, thresholdUs: 150_000)
        // 1_000_000 is far from 0, playhead, and clip boundaries (7_200_000), so it should stay as is (frame-snapped)
        let expected = document.projectTimebase.snapToFrameUs(1_000_000)
        XCTAssertEqual(candidate, expected)
    }

    func testSnapPositionUsExcludesSpecifiedClip() {
        let timebase = AVIRATimebase.fps30
        let isolatedClip = AVIRATimelineClip(
            id: "isolated-clip",
            kind: .video,
            name: "Isolated",
            startUs: 2_000_000,
            durationUs: 1_000_000,
            color: "#000"
        )
        let track = AVIRATimelineTrack(id: "track-1", name: "Video 1", kind: .video, clips: [isolatedClip])
        let document = AVIRATimelineDocument(
            id: "test-doc",
            title: "Test",
            durationUs: 5_000_000,
            playheadUs: 1_000_000,
            tracks: [track],
            assets: [],
            markers: [],
            selection: AVIRATimelineSelection(),
            revision: 0,
            settings: AVIRAProjectSettings(canvas: AVIRACanvas(width: 1920, height: 1080), frameRate: 30, timebase: timebase)
        )
        let playheadUs: Int64 = 1_000_000
        let clipEnd = isolatedClip.startUs + isolatedClip.durationUs // 3_000_000
        // Without exclusion, candidate near clip end snaps to clip end
        let candidateNoExclusion = AVIRATimelineMath.snapPositionUs(clipEnd - 50_000, excludingClipId: nil, in: document, playheadUs: playheadUs, thresholdUs: 150_000)
        XCTAssertEqual(candidateNoExclusion, timebase.snapToFrameUs(clipEnd))
        // With exclusion, should NOT snap to the excluded clip's end
        let candidateWithExclusion = AVIRATimelineMath.snapPositionUs(clipEnd - 50_000, excludingClipId: isolatedClip.id, in: document, playheadUs: playheadUs, thresholdUs: 150_000)
        XCTAssertNotEqual(candidateWithExclusion, timebase.snapToFrameUs(clipEnd))
        // Should fall back to frame-snapped candidate (since playhead and 0 are far)
        let expected = timebase.snapToFrameUs(clipEnd - 50_000)
        XCTAssertEqual(candidateWithExclusion, expected)
    }

    func testSnapPositionUsClampsNegativeToZero() {
        var document = AVIRASampleProjects.intro
        let playheadUs: Int64 = 5_000_000
        let candidate = AVIRATimelineMath.snapPositionUs(-1_000_000, excludingClipId: nil, in: document, playheadUs: playheadUs, thresholdUs: 150_000)
        XCTAssertEqual(candidate, 0)
    }

    func testSnapPositionUsFrameSnapsResult() {
        let document = AVIRASampleProjects.intro
        // fps30 timebase: frame duration = 33333.33... us
        // Candidate 1_010_000 is outside every snap threshold (0, playhead, clip boundaries)
        // and is not on a frame boundary, so it should frame-snap
        let playheadUs: Int64 = 5_000_000
        let candidate = AVIRATimelineMath.snapPositionUs(1_010_000, excludingClipId: nil, in: document, playheadUs: playheadUs, thresholdUs: 150_000)
        let expected = document.projectTimebase.snapToFrameUs(1_010_000)
        XCTAssertEqual(candidate, expected)
        XCTAssertNotEqual(candidate, 1_010_000)
    }
}

final class AVIRAKeyframeEvaluationTests: XCTestCase {
    func testCubicBezierMatchesCppConformanceVectors() {
        let vectors: [(Double, [Double], Double)] = [
            (0.1, [0.25, 0.1, 0.25, 1], 0.094795),
            (0.25, [0.25, 0.1, 0.25, 1], 0.408511),
            (0.5, [0.25, 0.1, 0.25, 1], 0.802403),
            (0.75, [0.25, 0.1, 0.25, 1], 0.960459),
            (0.9, [0.25, 0.1, 0.25, 1], 0.994316),
            (0.1, [0.42, 0, 0.58, 1], 0.019722),
            (0.25, [0.42, 0, 0.58, 1], 0.129162),
            (0.5, [0.42, 0, 0.58, 1], 0.500000),
            (0.75, [0.42, 0, 0.58, 1], 0.870838),
            (0.9, [0.42, 0, 0.58, 1], 0.980278),
            (0.1, [0, 0, 1, 1], 0.100000),
            (0.25, [0, 0, 1, 1], 0.250000),
            (0.5, [0, 0, 1, 1], 0.500000),
            (0.75, [0, 0, 1, 1], 0.750000),
            (0.9, [0, 0, 1, 1], 0.900000),
            (0.1, [0.7, 0, 0.3, 1], 0.007733),
            (0.25, [0.7, 0, 0.3, 1], 0.061867),
            (0.5, [0.7, 0, 0.3, 1], 0.500000),
            (0.75, [0.7, 0, 0.3, 1], 0.938133),
            (0.9, [0.7, 0, 0.3, 1], 0.992267),
        ]
        for (x, controlPoints, expected) in vectors {
            let actual = AVIRAKeyframeEvaluation.cubicBezierEasing(x: x, controlPoints: controlPoints)
            XCTAssertEqual(actual, expected, accuracy: 1e-4, "x=\(x) cp=\(controlPoints)")
        }
    }

    func testLinearOpacityEvaluationOnSampleTitle() {
        let title = AVIRASampleProjects.intro.tracks[0].clips[0]
        XCTAssertEqual(AVIRAKeyframeEvaluation.evaluate(title, parameter: .opacity, localTimeUs: 0), 0)
        XCTAssertEqual(AVIRAKeyframeEvaluation.evaluate(title, parameter: .opacity, localTimeUs: 450_000), 0.5, accuracy: 1e-9)
        XCTAssertEqual(AVIRAKeyframeEvaluation.evaluate(title, parameter: .opacity, localTimeUs: 900_000), 1)
        XCTAssertEqual(AVIRAKeyframeEvaluation.evaluate(title, parameter: .opacity, localTimeUs: 2_000_000), 1)
    }
}