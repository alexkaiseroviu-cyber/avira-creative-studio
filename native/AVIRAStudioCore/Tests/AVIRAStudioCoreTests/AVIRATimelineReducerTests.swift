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

    func testClipReorderedEarlierSwapsWithPreviousClip() {
        var document = documentWithTimebase()
        let track = document.tracks[1] // video track with clip-intro (0) and clip-broll (7_200_000)
        let clipA = track.clips[0] // clip-intro at 0
        let clipB = track.clips[1] // clip-broll at 7_200_000

        var state = AVIRATimelineState(document: document)
        state = AVIRATimelineReducer.reduce(state, .clipReordered(clipId: clipB.id, direction: .earlier))

        let updatedTrack = state.document.tracks[1]
        let updatedClips = updatedTrack.clips.sorted { $0.startUs < $1.startUs }
        XCTAssertEqual(updatedClips.count, 2)
        // clipB should now be first at 0
        XCTAssertEqual(updatedClips[0].id, clipB.id)
        XCTAssertEqual(updatedClips[0].startUs, 0)
        // clipA should now be second at clipB's duration
        XCTAssertEqual(updatedClips[1].id, clipA.id)
        XCTAssertEqual(updatedClips[1].startUs, document.projectTimebase.snapToFrameUs(clipB.durationUs))
        XCTAssertEqual(state.document.revision, 1)
    }

    func testClipReorderedLaterSwapsWithNextClip() {
        var document = documentWithTimebase()
        let track = document.tracks[1] // video track with clip-intro (0) and clip-broll (7_200_000)
        let clipA = track.clips[0] // clip-intro at 0
        let clipB = track.clips[1] // clip-broll at 7_200_000

        var state = AVIRATimelineState(document: document)
        state = AVIRATimelineReducer.reduce(state, .clipReordered(clipId: clipA.id, direction: .later))

        let updatedTrack = state.document.tracks[1]
        let updatedClips = updatedTrack.clips.sorted { $0.startUs < $1.startUs }
        XCTAssertEqual(updatedClips.count, 2)
        // clipB should now be first at 0
        XCTAssertEqual(updatedClips[0].id, clipB.id)
        XCTAssertEqual(updatedClips[0].startUs, 0)
        // clipA should now be second at clipB's duration
        XCTAssertEqual(updatedClips[1].id, clipA.id)
        XCTAssertEqual(updatedClips[1].startUs, document.projectTimebase.snapToFrameUs(clipB.durationUs))
        XCTAssertEqual(state.document.revision, 1)
    }

    func testClipReorderedEarlierAtBoundaryIsNoOp() {
        var document = documentWithTimebase()
        let clipA = document.tracks[1].clips[0] // clip-intro at 0 (first)

        var state = AVIRATimelineState(document: document)
        let before = state
        state = AVIRATimelineReducer.reduce(state, .clipReordered(clipId: clipA.id, direction: .earlier))

        // No change, still at boundary
        XCTAssertEqual(state, before)
    }

    func testClipReorderedLaterAtBoundaryIsNoOp() {
        var document = documentWithTimebase()
        let clipB = document.tracks[1].clips[1] // clip-broll at 7_200_000 (last)

        var state = AVIRATimelineState(document: document)
        let before = state
        state = AVIRATimelineReducer.reduce(state, .clipReordered(clipId: clipB.id, direction: .later))

        // No change, still at boundary
        XCTAssertEqual(state, before)
    }

    func testClipReorderedOnLockedTrackIsNoOp() {
        var document = documentWithTimebase()
        let locked = AVIRATimelineReducer.reduce(initial, .trackFlagsSet(trackId: "track-video", flags: AVIRATrackFlags(locked: true)))
        let clipB = locked.document.tracks[1].clips[1]

        var state = locked
        state = AVIRATimelineReducer.reduce(state, .clipReordered(clipId: clipB.id, direction: .earlier))

        XCTAssertEqual(state, locked)
    }

    func testClipReorderedPreservesClipProperties() {
        var document = documentWithTimebase()
        // Add some properties to clip-broll
        var clipB = document.tracks[1].clips[1]
        clipB.scale = 1.5
        clipB.rotation = 45
        clipB.volume = 0.8
        clipB.colorGrade = AVIRAClipColorGrade(exposure: 10, contrast: 5, saturation: -5, temperature: 20)
        clipB.keyframes = [
            AVIRAKeyframe(id: "kf1", parameter: .opacity, timeUs: 0, value: 0.5),
            AVIRAKeyframe(id: "kf2", parameter: .opacity, timeUs: 2_000_000, value: 1)
        ]
        var updatedTracks = document.tracks
        if let idx = updatedTracks.firstIndex(where: { $0.id == "track-video" }) {
            updatedTracks[idx].clips[1] = clipB
        }
        document.tracks = updatedTracks

        var state = AVIRATimelineState(document: document)
        state = AVIRATimelineReducer.reduce(state, .clipReordered(clipId: clipB.id, direction: .earlier))

        let updatedTrack = state.document.tracks[1]
        let movedClip = updatedTrack.clips.first { $0.id == clipB.id }!
        XCTAssertEqual(movedClip.scale, 1.5)
        XCTAssertEqual(movedClip.rotation, 45)
        XCTAssertEqual(movedClip.volume, 0.8)
        XCTAssertEqual(movedClip.colorGrade?.exposure, 10)
        XCTAssertEqual(movedClip.keyframes.count, 2)
    }

    func testUndoRedoAcrossMoveReorderTrimSplitDelete() {
        var state = AVIRATimelineState(document: documentWithTimebase())
        let originalDuration = state.document.durationUs
        let originalRevision = state.document.revision

        // Move clip
        state = AVIRATimelineReducer.reduce(state, .clipMoved(clipId: "clip-broll", deltaUs: 1_000_000))
        XCTAssertEqual(state.document.revision, originalRevision + 1)
        let afterMove = state.document.tracks[1].clips.first { $0.id == "clip-broll" }!.startUs

        // Reorder clip
        state = AVIRATimelineReducer.reduce(state, .clipReordered(clipId: "clip-broll", direction: .earlier))
        XCTAssertEqual(state.document.revision, originalRevision + 2)
        let afterReorder = state.document.tracks[1].clips.first { $0.id == "clip-broll" }!.startUs
        XCTAssertEqual(afterReorder, 0)

        // Trim clip
        state = AVIRATimelineReducer.reduce(state, .clipTrimmed(clipId: "clip-intro", edge: .end, deltaUs: -1_000_000))
        XCTAssertEqual(state.document.revision, originalRevision + 3)

        // Split clip 2 s after its current start (reorder moved it later on the track)
        let introStart = state.document.tracks[1].clips.first { $0.id == "clip-intro" }!.startUs
        state = AVIRATimelineReducer.reduce(state, .clipSplit(clipId: "clip-intro", atUs: introStart + 2_000_000))
        XCTAssertEqual(state.document.tracks[1].clips.filter { $0.id.hasPrefix("clip-intro") }.count, 2)
        XCTAssertEqual(state.document.revision, originalRevision + 4)

        // Delete clip
        state = AVIRATimelineReducer.reduce(state, .clipRemoved(clipId: "clip-broll"))
        XCTAssertEqual(state.document.revision, originalRevision + 5)

        // Undo all the way back
        for i in (0..<5).reversed() {
            state = AVIRATimelineReducer.reduce(state, .undo)
            XCTAssertEqual(state.document.revision, originalRevision + i)
        }
        XCTAssertEqual(state.document.revision, originalRevision)
        XCTAssertEqual(state.document.durationUs, originalDuration)

        // Redo all the way forward
        for i in 1...5 {
            state = AVIRATimelineReducer.reduce(state, .redo)
            XCTAssertEqual(state.document.revision, originalRevision + i)
        }
    }

    func testDurationRecomputationAfterReorder() {
        var document = documentWithTimebase()
        // Add a third clip at the end
        let clipC = AVIRATimelineClip(
            id: "clip-c",
            kind: .video,
            name: "Clip C",
            startUs: 12_000_000,
            durationUs: 3_000_000,
            color: "#FF0000"
        )
        var updatedTracks = document.tracks
        if let idx = updatedTracks.firstIndex(where: { $0.id == "track-video" }) {
            updatedTracks[idx].clips.append(clipC)
        }
        document.tracks = updatedTracks
        document.durationUs = AVIRATimelineMath.recomputeDurationUs(of: document)

        var state = AVIRATimelineState(document: document)
        let originalDuration = state.document.durationUs

        // Reorder clipC earlier
        state = AVIRATimelineReducer.reduce(state, .clipReordered(clipId: "clip-c", direction: .earlier))
        state = AVIRATimelineReducer.reduce(state, .clipReordered(clipId: "clip-c", direction: .earlier))

        // Duration is derived from the laid-out clips and stays within one frame
        // of the original (reorder frame-snaps the new boundary on the 29.97 timebase).
        XCTAssertEqual(state.document.durationUs, AVIRATimelineMath.recomputeDurationUs(of: state.document))
        let frameUs = Int64(state.document.projectTimebase.frameDurationUs.rounded(.up))
        XCTAssertLessThanOrEqual(abs(state.document.durationUs - originalDuration), frameUs)
        let ordered = state.document.tracks[1].clips.sorted { $0.startUs < $1.startUs }
        XCTAssertEqual(ordered.first?.id, "clip-c")
        for (a, b) in zip(ordered, ordered.dropFirst()) {
            XCTAssertLessThanOrEqual(a.startUs + a.durationUs, b.startUs, "reordered clips must not overlap")
        }
    }
}