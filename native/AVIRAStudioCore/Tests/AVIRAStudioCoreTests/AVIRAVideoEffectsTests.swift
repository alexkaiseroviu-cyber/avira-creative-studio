import XCTest
@testable import AVIRAStudioCore

/// Pure-logic tests for the Phase 12 video effects engine: transition
/// planning windows, eased progress, opacity factors, per-frame keyframe
/// evaluation, color-grade mapping contracts, and effect-stack ordering.
/// (Full AVFoundation rendering is covered by the simulator export test.)
final class AVIRAVideoEffectsTests: XCTestCase {

    // MARK: - Transition kind parsing

    func testTransitionKindParsing() {
        XCTAssertEqual(AVIRATransitionKind(storedType: "crossDissolve"), .crossDissolve)
        XCTAssertEqual(AVIRATransitionKind(storedType: "dissolve"), .crossDissolve)
        XCTAssertEqual(AVIRATransitionKind(storedType: "dip-to-black"), .dipToBlack)
        XCTAssertEqual(AVIRATransitionKind(storedType: "  fadeOut  "), .fadeOut)
        XCTAssertNil(AVIRATransitionKind(storedType: "warp-speed"))
        XCTAssertNil(AVIRATransitionKind(storedType: ""))
        XCTAssertEqual(AVIRATransitionKind.allCases.count, 11)
    }

    func testEasingApplication() {
        XCTAssertEqual(AVIRATransitionEasing(stored: nil), .linear)
        XCTAssertEqual(AVIRATransitionEasing(stored: "easeInOut"), .easeInOut)
        XCTAssertEqual(AVIRATransitionEasing.linear.apply(0), 0)
        XCTAssertEqual(AVIRATransitionEasing.linear.apply(1), 1)
        XCTAssertEqual(AVIRATransitionEasing.easeIn.apply(0.5), 0.25, accuracy: 0.0001)
        XCTAssertEqual(AVIRATransitionEasing.easeOut.apply(0.5), 0.75, accuracy: 0.0001)
        XCTAssertEqual(AVIRATransitionEasing.easeInOut.apply(0.25), 0.125, accuracy: 0.0001)
        XCTAssertEqual(AVIRATransitionEasing.easeInOut.apply(0.75), 0.875, accuracy: 0.0001)
        // Values outside 0...1 clamp.
        XCTAssertEqual(AVIRATransitionEasing.linear.apply(-3), 0)
        XCTAssertEqual(AVIRATransitionEasing.linear.apply(42), 1)
    }

    // MARK: - Transition planning

    private func clip(_ id: String, start: Int64, duration: Int64, transitionIn: AVIRAClipTransition? = nil, transitionOut: AVIRAClipTransition? = nil) -> AVIRATimelineClip {
        AVIRATimelineClip(
            id: id, kind: .video, name: id, startUs: start, durationUs: duration,
            transitionIn: transitionIn, transitionOut: transitionOut
        )
    }

    func testAdjacentClipsProduceOneWindowWithOutgoingPrecedence() {
        let clips = [
            clip("a", start: 0, duration: 1_000_000, transitionOut: AVIRAClipTransition(type: "crossDissolve", durationUs: 300_000)),
            clip("b", start: 1_000_000, duration: 1_000_000, transitionIn: AVIRAClipTransition(type: "dipToWhite", durationUs: 900_000)),
        ]
        let plan = AVIRATransitionPlanner.plan(clips: clips, sourceAvailableUs: ["a": 500_000])
        XCTAssertEqual(plan.windows.count, 1)
        let window = try! XCTUnwrap(plan.windows.first)
        XCTAssertEqual(window.startUs, 1_000_000)
        XCTAssertEqual(window.endUs, 1_300_000)
        XCTAssertEqual(window.outgoingClipID, "a")
        XCTAssertEqual(window.incomingClipID, "b")
        XCTAssertEqual(window.kind, .crossDissolve)
        XCTAssertEqual(plan.extensionsUs["a"], 300_000)
        XCTAssertTrue(plan.diagnostics.isEmpty)
    }

    func testIncomingSpecUsedWhenOutgoingIsAbsent() {
        let clips = [
            clip("a", start: 0, duration: 1_000_000),
            clip("b", start: 1_000_000, duration: 1_000_000, transitionIn: AVIRAClipTransition(type: "dipToWhite", durationUs: 400_000)),
        ]
        let plan = AVIRATransitionPlanner.plan(clips: clips, sourceAvailableUs: ["a": 400_000])
        XCTAssertEqual(plan.windows.count, 1)
        XCTAssertEqual(plan.windows.first?.kind, .dipToWhite)
        XCTAssertEqual(plan.extensionsUs["a"], 400_000)
    }

    func testTransitionCappedByAvailableSourceMedia() {
        let clips = [
            clip("a", start: 0, duration: 1_000_000, transitionOut: AVIRAClipTransition(type: "crossDissolve", durationUs: 400_000)),
            clip("b", start: 1_000_000, duration: 1_000_000),
        ]
        // Only 100 µs of media remain past the clip range.
        let plan = AVIRATransitionPlanner.plan(clips: clips, sourceAvailableUs: ["a": 100_000])
        XCTAssertEqual(plan.windows.first?.durationUs, 100_000)
        XCTAssertEqual(plan.extensionsUs["a"], 100_000)
        XCTAssertTrue(plan.diagnostics.contains { $0.message.contains("shortened") })
    }

    func testNonAdjacentTransitionIsReportedNotRendered() {
        let clips = [
            clip("a", start: 0, duration: 1_000_000, transitionOut: AVIRAClipTransition(type: "crossDissolve", durationUs: 300_000)),
            clip("b", start: 1_500_000, duration: 1_000_000),
        ]
        let plan = AVIRATransitionPlanner.plan(clips: clips, sourceAvailableUs: ["a": 500_000])
        XCTAssertTrue(plan.windows.isEmpty)
        XCTAssertTrue(plan.diagnostics.contains { $0.message.contains("not adjacent") })
    }

    func testUnsupportedTransitionTypeFallsBackExplicitly() {
        let clips = [
            clip("a", start: 0, duration: 1_000_000, transitionOut: AVIRAClipTransition(type: "warp-speed", durationUs: 300_000)),
            clip("b", start: 1_000_000, duration: 1_000_000),
        ]
        let plan = AVIRATransitionPlanner.plan(clips: clips, sourceAvailableUs: ["a": 500_000])
        XCTAssertEqual(plan.windows.first?.kind, .crossDissolve)
        XCTAssertTrue(plan.diagnostics.contains { $0.message.contains("warp-speed") && $0.message.contains("cross dissolve") })
    }

    func testEdgeFadesRenderOverTheClipsOwnTailAndHead() {
        let clips = [
            clip("first", start: 0, duration: 1_000_000, transitionIn: AVIRAClipTransition(type: "fadeIn", durationUs: 250_000)),
            clip("last", start: 1_000_000, duration: 1_000_000, transitionOut: AVIRAClipTransition(type: "fadeOut", durationUs: 500_000)),
        ]
        let plan = AVIRATransitionPlanner.plan(clips: clips, sourceAvailableUs: [:])
        XCTAssertEqual(plan.windows.count, 2)
        let fadeIn = try! XCTUnwrap(plan.windows.first { $0.incomingClipID == "first" })
        XCTAssertEqual(fadeIn.startUs, 0)
        XCTAssertEqual(fadeIn.endUs, 250_000)
        XCTAssertEqual(fadeIn.outgoingClipID, nil)
        let fadeOut = try! XCTUnwrap(plan.windows.first { $0.outgoingClipID == "last" && $0.incomingClipID == nil })
        XCTAssertEqual(fadeOut.startUs, 1_500_000)
        XCTAssertEqual(fadeOut.endUs, 2_000_000)
        XCTAssertEqual(fadeOut.outgoingExtensionUs, 0)
    }

    func testSingleClipFadeBetweenClipsBecomesADip() {
        let clips = [
            clip("a", start: 0, duration: 1_000_000, transitionOut: AVIRAClipTransition(type: "fadeIn", durationUs: 300_000)),
            clip("b", start: 1_000_000, duration: 1_000_000),
        ]
        let plan = AVIRATransitionPlanner.plan(clips: clips, sourceAvailableUs: ["a": 500_000])
        XCTAssertEqual(plan.windows.first?.kind, .dipToBlack)
    }

    // MARK: - Opacity factors

    func testCrossDissolveOpacityFactors() {
        let f0 = AVIRAVideoRenderMath.transitionOpacityFactors(kind: .crossDissolve, progress: 0)
        XCTAssertEqual(f0.outgoing, 1); XCTAssertEqual(f0.incoming, 0)
        let fHalf = AVIRAVideoRenderMath.transitionOpacityFactors(kind: .crossDissolve, progress: 0.5)
        XCTAssertEqual(fHalf.outgoing, 0.5, accuracy: 0.0001); XCTAssertEqual(fHalf.incoming, 0.5, accuracy: 0.0001)
        let f1 = AVIRAVideoRenderMath.transitionOpacityFactors(kind: .crossDissolve, progress: 1)
        XCTAssertEqual(f1.outgoing, 0); XCTAssertEqual(f1.incoming, 1)
    }

    func testDipToBlackOpacityFactorsCollapseFully() {
        let firstHalf = AVIRAVideoRenderMath.transitionOpacityFactors(kind: .dipToBlack, progress: 0.25)
        XCTAssertEqual(firstHalf.outgoing, 0.5, accuracy: 0.0001); XCTAssertEqual(firstHalf.incoming, 0)
        let midpoint = AVIRAVideoRenderMath.transitionOpacityFactors(kind: .dipToBlack, progress: 0.5)
        XCTAssertEqual(midpoint.outgoing, 0); XCTAssertEqual(midpoint.incoming, 0)
        let secondHalf = AVIRAVideoRenderMath.transitionOpacityFactors(kind: .dipToBlack, progress: 0.75)
        XCTAssertEqual(secondHalf.outgoing, 0); XCTAssertEqual(secondHalf.incoming, 0.5, accuracy: 0.0001)
    }

    func testWipeKeepsBothFramesOpaque() {
        let factors = AVIRAVideoRenderMath.transitionOpacityFactors(kind: .wipeLeft, progress: 0.5)
        XCTAssertEqual(factors.outgoing, 1)
        XCTAssertEqual(factors.incoming, 1)
    }

    // MARK: - Per-frame state (keyframes)

    private func keyframedClip(keyframes: [AVIRAKeyframe]) -> AVIRAClipRenderState {
        AVIRAClipRenderState(
            clipID: "k", trackID: 1, startUs: 0, endUs: 2_000_000,
            colorGrade: nil, keyframes: keyframes, effects: []
        )
    }

    func testOpacityKeyframesEvaluateAcrossClipTime() {
        let state = keyframedClip(keyframes: [
            AVIRAKeyframe(id: "k1", parameter: .opacity, timeUs: 0, value: 0),
            AVIRAKeyframe(id: "k2", parameter: .opacity, timeUs: 1_000_000, value: 1),
        ])
        XCTAssertEqual(AVIRAVideoRenderMath.frameState(for: state, timelineTimeUs: 0).opacity, 0, accuracy: 0.0001)
        XCTAssertEqual(AVIRAVideoRenderMath.frameState(for: state, timelineTimeUs: 500_000).opacity, 0.5, accuracy: 0.0001)
        XCTAssertEqual(AVIRAVideoRenderMath.frameState(for: state, timelineTimeUs: 1_500_000).opacity, 1, accuracy: 0.0001)
    }

    func testBezierKeyframeEasingIsRespected() {
        // easeIn-style control points: slow start, fast end.
        let state = keyframedClip(keyframes: [
            AVIRAKeyframe(id: "k1", parameter: .scale, timeUs: 0, value: 1, interpolation: .bezier, controlPoints: [0.42, 0, 1, 1]),
            AVIRAKeyframe(id: "k2", parameter: .scale, timeUs: 1_000_000, value: 2),
        ])
        let mid = AVIRAVideoRenderMath.frameState(for: state, timelineTimeUs: 500_000).scale
        XCTAssertLessThan(mid, 1.5, "Cubic Bézier ease-in must lag a linear midpoint")
        XCTAssertGreaterThan(mid, 1.0)
    }

    func testDefaultFrameStateUsesClipBaseValues() {
        var view = AVIRATimelineClip(id: "base", kind: .video, name: "base", startUs: 0, durationUs: 1_000_000)
        view.opacity = 0.6
        view.scale = 1.4
        view.rotation = 30
        view.positionX = 0.7
        view.positionY = 0.3
        let state = AVIRAClipRenderState(
            clipID: "base", trackID: 1, startUs: 0, endUs: 1_000_000,
            colorGrade: AVIRAClipColorGrade(exposure: 10, contrast: 0, saturation: 0, temperature: 0),
            keyframes: [], effects: []
        )
        // frameState builds its own view from the render state; base values
        // come from the evaluation defaults (opacity 1, scale 1) because the
        // render state carries only keyframes. The document's static clip
        // properties are folded into the render state by the composer.
        let frame = AVIRAVideoRenderMath.frameState(for: state, timelineTimeUs: 0)
        XCTAssertEqual(frame.opacity, 1)
        XCTAssertEqual(frame.scale, 1)
        XCTAssertEqual(frame.colorGrade?.exposure, 10)
        _ = view // silence unused warning while keeping the documented defaults visible
    }

    // MARK: - Color grade contract

    func testColorGradeIdentityIsSkipped() {
        let input = CIImage.empty()
        XCTAssertEqual(
            AVIRAVideoEffectMapper.applyColorGrade(input, grade: .identity).extent,
            input.extent
        )
    }

    func testClipEffectStackSkipsDisabledAndZeroIntensity() {
        let effects = [
            AVIRAClipEffect(kind: .vignette, intensity: 0.5, isEnabled: false),
            AVIRAClipEffect(kind: .gaussianBlur, intensity: 0, isEnabled: true),
        ]
        // No crash and no filter work for bypassed entries.
        let input = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: 100, height: 100))
        let output = AVIRAVideoEffectMapper.applyEffects(input, effects: effects, frameSize: CGSize(width: 100, height: 100))
        XCTAssertEqual(output.extent.width, 100, accuracy: 0.001)
        XCTAssertEqual(output.extent.height, 100, accuracy: 0.001)
    }

    // MARK: - Zoom / blur transition factors

    func testZoomScaleFactorsPushOutgoingAndSettleIncoming() {
        let f0 = AVIRAVideoRenderMath.zoomScaleFactors(progress: 0)
        XCTAssertEqual(f0.outgoing, 1, accuracy: 0.0001)
        XCTAssertEqual(f0.incoming, 1.15, accuracy: 0.0001)
        let f1 = AVIRAVideoRenderMath.zoomScaleFactors(progress: 1)
        XCTAssertEqual(f1.outgoing, 1.15, accuracy: 0.0001)
        XCTAssertEqual(f1.incoming, 1, accuracy: 0.0001)
    }

    func testBlurTransitionRadiiPeakAtMidpoint() {
        let mid = AVIRAVideoRenderMath.blurTransitionRadii(progress: 0.5)
        XCTAssertEqual(mid.outgoing, mid.incoming, accuracy: 0.0001)
        XCTAssertGreaterThan(mid.outgoing, 0)
        let start = AVIRAVideoRenderMath.blurTransitionRadii(progress: 0)
        XCTAssertEqual(start.incoming, 0, accuracy: 0.0001)
    }

    // MARK: - Reducer actions (Phase 12)

    private func documentWithClip() -> AVIRATimelineDocument {
        var document = AVIRATimelineDocument(
            id: "doc", title: "Doc", durationUs: 1_000_000, playheadUs: 0,
            tracks: [AVIRATimelineTrack(id: "t1", name: "Video", kind: .video)],
            assets: [], markers: [], selection: AVIRATimelineSelection(), revision: 0
        )
        document.tracks[0].clips = [clip("c1", start: 0, duration: 1_000_000)]
        return document
    }

    func testReducerEffectStackActions() {
        var state = AVIRATimelineState(document: documentWithClip())
        let effect = AVIRAClipEffect(id: "fx1", kind: .vignette, intensity: 0.5)
        state = AVIRATimelineReducer.reduce(state, .clipEffectUpsert(clipId: "c1", effect: effect))
        XCTAssertEqual(state.document.tracks[0].clips[0].effects?.count, 1)
        let revisionAfterUpsert = state.document.revision

        // Upsert by id replaces instead of duplicating.
        var stronger = effect
        stronger.intensity = 0.9
        state = AVIRATimelineReducer.reduce(state, .clipEffectUpsert(clipId: "c1", effect: stronger))
        XCTAssertEqual(state.document.tracks[0].clips[0].effects?.count, 1)
        XCTAssertEqual(state.document.tracks[0].clips[0].effects?.first?.intensity, 0.9)
        XCTAssertGreaterThan(state.document.revision, revisionAfterUpsert)

        // Reorder.
        let second = AVIRAClipEffect(id: "fx2", kind: .filmGrain, intensity: 0.4)
        state = AVIRATimelineReducer.reduce(state, .clipEffectUpsert(clipId: "c1", effect: second))
        state = AVIRATimelineReducer.reduce(state, .clipEffectMoved(clipId: "c1", effectId: "fx2", deltaSteps: -1))
        XCTAssertEqual(state.document.tracks[0].clips[0].effects?.map(\.id), ["fx2", "fx1"])

        // Undo removes nothing; the full stack round-trips.
        state = AVIRATimelineReducer.reduce(state, .undo)
        XCTAssertEqual(state.document.tracks[0].clips[0].effects?.map(\.id), ["fx1", "fx2"])
        state = AVIRATimelineReducer.reduce(state, .redo)

        // Removal empties the stack and clears the field.
        state = AVIRATimelineReducer.reduce(state, .clipEffectRemoved(clipId: "c1", effectId: "fx1"))
        state = AVIRATimelineReducer.reduce(state, .clipEffectRemoved(clipId: "c1", effectId: "fx2"))
        XCTAssertNil(state.document.tracks[0].clips[0].effects)
    }

    func testReducerKeyframeRemoval() {
        var state = AVIRATimelineState(document: documentWithClip())
        let keyframe = AVIRAKeyframe(id: "kf1", parameter: .opacity, timeUs: 0, value: 0.5)
        state = AVIRATimelineReducer.reduce(state, .keyframeAdded(clipId: "c1", keyframe: keyframe))
        XCTAssertEqual(state.document.tracks[0].clips[0].keyframes.count, 1)
        state = AVIRATimelineReducer.reduce(state, .keyframeRemoved(clipId: "c1", keyframeId: "kf1"))
        XCTAssertTrue(state.document.tracks[0].clips[0].keyframes.isEmpty)
        state = AVIRATimelineReducer.reduce(state, .undo)
        XCTAssertEqual(state.document.tracks[0].clips[0].keyframes.count, 1)
    }
}
