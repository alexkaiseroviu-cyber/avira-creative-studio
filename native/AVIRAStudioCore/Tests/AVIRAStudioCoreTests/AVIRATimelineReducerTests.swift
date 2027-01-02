import Foundation
import XCTest
@testable import AVIRAStudioCore

final class AVIRATimelineReducerTests: XCTestCase {
    private var initial: AVIRATimelineState {
        AVIRATimelineState(document: AVIRASampleProjects.intro)
    }

    private func documentWithTimebase(_ timebase: AVIRATimebase = .fps2997) -> AVIRATimelineDocument {
        var document = AVIRASampleProjects.intro
        document.settings = AVIRAProjectSettings(
            canvas: AVIRACanvas(width: 1920, height: 1080),
            frameRate: 30,
            timebase: timebase
        )
        return document
    }

    func testMovesSnapToProjectTimebaseNotLegacy30fps() {
        var state = AVIRATimelineState(document: documentWithTimebase())
        state = AVIRATimelineReducer.reduce(state, .clipMoved(clipId: "clip-broll", deltaUs: 1))
        let broll = state.document.tracks[1].clips.first { $0.id == "clip-broll" }
        XCTAssertEqual(broll?.startUs, 7_207_200)
    }

    func testSplitPointsSnapToFrameBoundaries() {
        var state = AVIRATimelineState(document: documentWithTimebase())
        state = AVIRATimelineReducer.reduce(state, .clipSplit(clipId: "clip-intro", atUs: 2_000_001))
        let clips = state.document.tracks[1].clips
        XCTAssertEqual(clips[0].durationUs, 2_002_000)
        XCTAssertEqual(clips[1].startUs, 2_002_000)
    }

    func testAddingMediaBeyondDurationExtendsTheProject() {
        let clip = AVIRATimelineClip(
            id: "clip-late",
            kind: .video,
            name: "Late",
            startUs: 20_000_000,
            durationUs: 5_000_000,
            color: "#000"
        )
        let added = AVIRATimelineReducer.reduce(initial, .clipAdded(trackId: "track-video", clip: clip))
        XCTAssertEqual(added.document.durationUs, 25_000_000)
        XCTAssertEqual(added.document.revision, 1)
    }

    func testPlayheadAndSelectionDoNotBumpRevision() {
        var state = initial
        state = AVIRATimelineReducer.reduce(state, .playheadSet(timeUs: 4_000_000))
        state = AVIRATimelineReducer.reduce(state, .clipSelected(clipId: "clip-title"))
        XCTAssertEqual(state.document.revision, 0)
        XCTAssertEqual(state.document.playheadUs, 4_000_000)
        XCTAssertEqual(state.document.selection.clipIds, ["clip-title"])
    }

    func testTrackFlagsAffectPlaybackResolutionAndLockEdits() {
        let state = AVIRATimelineReducer.reduce(initial, .trackFlagsSet(trackId: "track-audio", flags: AVIRATrackFlags(muted: true)))
        let audioTrack = state.document.tracks.first { $0.kind == .audio }
        XCTAssertEqual(audioTrack?.muted, true)
        XCTAssertNotNil(AVIRATimelineMath.activeClip(on: audioTrack, at: 1_000_000))
        XCTAssertNil(AVIRATimelineMath.activeClip(
            on: audioTrack,
            at: 1_000_000,
            allTracks: state.document.tracks,
            respectTrackControls: true
        ))

        let hidden = AVIRATimelineReducer.reduce(initial, .trackFlagsSet(trackId: "track-video", flags: AVIRATrackFlags(hidden: true)))
        let videoTrack = hidden.document.tracks.first { $0.kind == .video }
        XCTAssertNil(AVIRATimelineMath.activeClip(
            on: videoTrack,
            at: 1_000_000,
            allTracks: hidden.document.tracks,
            respectTrackControls: true
        ))

        let locked = AVIRATimelineReducer.reduce(initial, .trackFlagsSet(trackId: "track-video", flags: AVIRATrackFlags(locked: true)))
        let moved = AVIRATimelineReducer.reduce(locked, .clipMoved(clipId: "clip-intro", deltaUs: 1_000_000))
        XCTAssertEqual(moved, locked)
        let removed = AVIRATimelineReducer.reduce(locked, .clipRemoved(clipId: "clip-intro"))
        XCTAssertEqual(removed, locked)
    }

    func testAudioSoloIsolatesOtherAudioTracks() {
        let first = AVIRATimelineTrack(
            id: "a1",
            name: "A1",
            kind: .audio,
            clips: [AVIRATimelineClip(id: "ac1", kind: .audio, name: "One", startUs: 0, durationUs: 5_000_000, color: "#000")]
        )
        let second = AVIRATimelineTrack(
            id: "a2",
            name: "A2",
            kind: .audio,
            clips: [AVIRATimelineClip(id: "ac2", kind: .audio, name: "Two", startUs: 0, durationUs: 5_000_000, color: "#000")],
            solo: true
        )
        var document = AVIRASampleProjects.intro
        document.tracks = [first, second]
        XCTAssertNil(AVIRATimelineMath.activeClip(on: first, at: 100, allTracks: document.tracks, respectTrackControls: true))
        XCTAssertEqual(
            AVIRATimelineMath.activeClip(on: second, at: 100, allTracks: document.tracks, respectTrackControls: true)?.id,
            "ac2"
        )
    }

    func testConsecutiveTextEditsCoalesceIntoOneUndoEntry() {
        var state = initial
        state = AVIRATimelineReducer.reduce(state, .textUpdated(clipId: "clip-title", text: "C"))
        state = AVIRATimelineReducer.reduce(state, .textUpdated(clipId: "clip-title", text: "CR"))
        state = AVIRATimelineReducer.reduce(state, .textUpdated(clipId: "clip-title", text: "CREATE"))
        XCTAssertEqual(state.undo.count, 1)
        XCTAssertEqual(state.document.tracks[0].clips[0].text, "CREATE")
        let undone = AVIRATimelineReducer.reduce(state, .undo)
        XCTAssertEqual(undone.document.tracks[0].clips[0].text, "CREATE BEYOND THE FRAME")
    }

    func testTextEditsDoNotCoalesceAcrossADifferentEdit() {
        var state = initial
        state = AVIRATimelineReducer.reduce(state, .textUpdated(clipId: "clip-title", text: "A"))
        state = AVIRATimelineReducer.reduce(state, .clipMoved(clipId: "clip-intro", deltaUs: 1_000_000))
        state = AVIRATimelineReducer.reduce(state, .textUpdated(clipId: "clip-title", text: "AB"))
        XCTAssertEqual(state.undo.count, 3)
    }

    func testGradeAndTransitionClampToLegalRanges() {
        var document = AVIRASampleProjects.intro
        document.tracks = [
            AVIRATimelineTrack(
                id: "track-video",
                name: "Video 1",
                kind: .video,
                clips: [AVIRATimelineClip(id: "c1", kind: .video, name: "Clip", startUs: 0, durationUs: 4_000_000)]
            ),
        ]
        var state = AVIRATimelineState(document: document)
        state = AVIRATimelineReducer.reduce(state, .clipPropertiesSet(clipId: "c1", scale: 99, rotation: -10, volume: -1))
        XCTAssertEqual(state.document.tracks[0].clips[0].scale, 8)
        XCTAssertEqual(state.document.tracks[0].clips[0].rotation, 350)
        XCTAssertEqual(state.document.tracks[0].clips[0].volume, 0)
        state = AVIRATimelineReducer.reduce(state, .clipGradeSet(clipId: "c1", grade: AVIRAClipColorGradePatch(saturation: -140)))
        XCTAssertEqual(state.document.tracks[0].clips[0].colorGrade?.saturation, -100)
        state = AVIRATimelineReducer.reduce(
            state,
            .clipTransitionSet(clipId: "c1", edge: .incoming, transition: AVIRAClipTransition(durationUs: 99_000_000))
        )
        XCTAssertEqual(state.document.tracks[0].clips[0].transitionIn?.durationUs, 4_000_000)
        state = AVIRATimelineReducer.reduce(state, .clipTransitionSet(clipId: "c1", edge: .incoming, transition: nil))
        XCTAssertNil(state.document.tracks[0].clips[0].transitionIn)
    }

    func testFactoryClampsDurationAndSeedsThreeTracks() throws {
        let project = try AVIRAProjectFactory.createVideoProject(
            title: "  Night shoot  ",
            canvas: AVIRACanvas(width: 1080, height: 1920),
            frameRate: 24,
            durationSeconds: 900,
            id: "project-factory-1"
        )
        XCTAssertEqual(project.title, "Night shoot")
        XCTAssertEqual(project.durationUs, 600_000_000)
        XCTAssertEqual(project.tracks.map(\.kind), [.text, .video, .audio])
        XCTAssertEqual(project.settings?.timebase, .fps24)
        XCTAssertEqual(project.sequences.first?.id, "seq-main")
    }
}