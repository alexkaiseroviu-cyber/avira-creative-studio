import Foundation

public struct AVIRATrackFlags: Equatable, Sendable {
    public var muted: Bool?
    public var solo: Bool?
    public var locked: Bool?
    public var hidden: Bool?

    public init(muted: Bool? = nil, solo: Bool? = nil, locked: Bool? = nil, hidden: Bool? = nil) {
        self.muted = muted
        self.solo = solo
        self.locked = locked
        self.hidden = hidden
    }
}

public enum AVIRATimelineAction: Equatable, Sendable {
    case documentRestored(AVIRATimelineDocument)
    case playheadSet(timeUs: Int64)
    case clipSelected(clipId: String?)
    case clipAdded(trackId: String, clip: AVIRATimelineClip)
    case clipMoved(clipId: String, deltaUs: Int64)
    case clipRemoved(clipId: String)
    case clipSplit(clipId: String, atUs: Int64)
    case clipTrimmed(clipId: String, edge: Edge, deltaUs: Int64)
    case textUpdated(clipId: String, text: String)
    case keyframeAdded(clipId: String, keyframe: AVIRAKeyframe)
    case keyframeRemoved(clipId: String, keyframeId: String)
    case clipEffectUpsert(clipId: String, effect: AVIRAClipEffect)
    case clipEffectRemoved(clipId: String, effectId: String)
    case clipEffectMoved(clipId: String, effectId: String, deltaSteps: Int)
    case clipPropertiesSet(clipId: String, scale: Double?, rotation: Double?, volume: Double?)
    case clipGradeSet(clipId: String, grade: AVIRAClipColorGradePatch)
    case clipTransitionSet(clipId: String, edge: TransitionEdge, transition: AVIRAClipTransition?)
    case keyframeMoved(clipId: String, keyframeId: String, timeUs: Int64)
    case trackFlagsSet(trackId: String, flags: AVIRATrackFlags)
    case clipReordered(clipId: String, direction: ReorderDirection)
    case undo
    case redo

    public enum Edge: String, Equatable, Sendable { case start, end }
    public enum TransitionEdge: String, Equatable, Sendable { case incoming, outgoing }
    public enum ReorderDirection: String, Equatable, Sendable { case earlier, later }
}

public struct AVIRAClipColorGradePatch: Equatable, Sendable {
    public var exposure: Double?
    public var contrast: Double?
    public var saturation: Double?
    public var temperature: Double?

    public init(exposure: Double? = nil, contrast: Double? = nil, saturation: Double? = nil, temperature: Double? = nil) {
        self.exposure = exposure
        self.contrast = contrast
        self.saturation = saturation
        self.temperature = temperature
    }
}

public struct AVIRATimelineState: Equatable, Sendable {
    public var document: AVIRATimelineDocument
    public var undo: [AVIRATimelineDocument]
    public var redo: [AVIRATimelineDocument]
    public var lastTextEditClipId: String?

    public init(
        document: AVIRATimelineDocument,
        undo: [AVIRATimelineDocument] = [],
        redo: [AVIRATimelineDocument] = [],
        lastTextEditClipId: String? = nil
    ) {
        self.document = document
        self.undo = undo
        self.redo = redo
        self.lastTextEditClipId = lastTextEditClipId
    }
}

/// Twin of `timelineReducer` in `features/timeline/model.ts`. Document writes
/// go through this reducer; playhead and selection changes do not bump revision.
public enum AVIRATimelineReducer {
    public static func reduce(_ state: AVIRATimelineState, _ action: AVIRATimelineAction) -> AVIRATimelineState {
        let document = state.document
        switch action {
        case .documentRestored(let restored):
            return AVIRATimelineState(document: restored)

        case .playheadSet(let timeUs):
            var next = document
            next.playheadUs = AVIRATimelineMath.clampedSeekTarget(timeUs, durationUs: document.durationUs)
            return AVIRATimelineState(
                document: next,
                undo: state.undo,
                redo: state.redo,
                lastTextEditClipId: state.lastTextEditClipId
            )

        case .clipSelected(let clipId):
            var next = document
            next.selection.clipIds = clipId.map { [$0] } ?? []
            return AVIRATimelineState(
                document: next,
                undo: state.undo,
                redo: state.redo,
                lastTextEditClipId: state.lastTextEditClipId
            )

        case .clipAdded(let trackId, let clip):
            guard let track = document.tracks.first(where: { $0.id == trackId }), !track.locked else { return state }
            guard !document.tracks.contains(where: { $0.clips.contains(where: { $0.id == clip.id }) }) else { return state }
            var inserted = clip
            inserted.startUs = document.projectTimebase.snapToFrameUs(max(0, clip.startUs))
            var next = document
            next.tracks = document.tracks.map { candidate in
                guard candidate.id == trackId else { return candidate }
                var updated = candidate
                updated.clips.append(inserted)
                return updated
            }
            next.selection.clipIds = [inserted.id]
            next.selection.trackIds = [trackId]
            return withRevision(state, withDerivedDuration(next))

        case .clipMoved(let clipId, let deltaUs):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            let timebase = document.projectTimebase
            let next = updateClip(document, clipId: clipId) { clip in
                var updated = clip
                updated.startUs = timebase.snapToFrameUs(max(0, clip.startUs + deltaUs))
                return updated
            }
            return withRevision(state, withDerivedDuration(next))

        case .clipRemoved(let clipId):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            var next = document
            next.tracks = document.tracks.map { candidate in
                var updated = candidate
                updated.clips.removeAll { $0.id == clipId }
                return updated
            }
            next.selection.clipIds.removeAll { $0 == clipId }
            return withRevision(state, withDerivedDuration(next))

        case .clipTrimmed(let clipId, let edge, let deltaUs):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            let timebase = document.projectTimebase
            let minClipUs = max(1, Int64(timebase.frameDurationUs.rounded()))
            let next = updateClip(document, clipId: clipId) { clip in
                var updated = clip
                if edge == .start {
                    let targetStart = timebase.snapToFrameUs(clip.startUs + deltaUs)
                    let delta = max(-clip.startUs, min(targetStart - clip.startUs, clip.durationUs - minClipUs))
                    updated.startUs = clip.startUs + delta
                    if let sourceStart = clip.sourceStartUs {
                        updated.sourceStartUs = max(0, sourceStart + delta)
                    }
                    updated.durationUs = clip.durationUs - delta
                    updated.keyframes = clip.keyframes
                        .filter { $0.timeUs >= delta }
                        .map { frame in
                            var shifted = frame
                            shifted.timeUs = frame.timeUs - delta
                            return shifted
                        }
                } else {
                    let targetDuration = timebase.snapToFrameUs(clip.durationUs + deltaUs)
                    let delta = max(minClipUs - clip.durationUs, targetDuration - clip.durationUs)
                    updated.durationUs = clip.durationUs + delta
                    updated.keyframes = clip.keyframes.filter { $0.timeUs <= clip.durationUs + delta }
                }
                return updated
            }
            return withRevision(state, withDerivedDuration(next))

        case .clipSplit(let clipId, let atUs):
            var splitClip: AVIRATimelineClip?
            var splitTrack: AVIRATimelineTrack?
            for track in document.tracks {
                if let clip = track.clips.first(where: { $0.id == clipId }) {
                    splitClip = clip
                    splitTrack = track
                }
            }
            guard let splitClip, let splitTrack, !splitTrack.locked else { return state }
            let timebase = document.projectTimebase
            let minClipUs = max(1, Int64(timebase.frameDurationUs.rounded()))
            let snappedAtUs = timebase.snapToFrameUs(atUs)
            let local = snappedAtUs - splitClip.startUs
            if local < minClipUs || local > splitClip.durationUs - minClipUs { return state }
            var left = splitClip
            left.id = "\(splitClip.id)-a"
            left.durationUs = local
            left.keyframes = splitClip.keyframes.filter { $0.timeUs <= local }
            var right = splitClip
            right.id = "\(splitClip.id)-b"
            right.startUs = snappedAtUs
            if let sourceStart = splitClip.sourceStartUs {
                right.sourceStartUs = sourceStart + local
            }
            right.durationUs = splitClip.durationUs - local
            right.keyframes = splitClip.keyframes
                .filter { $0.timeUs >= local }
                .map { frame in
                    var shifted = frame
                    shifted.id = "\(frame.id)-b"
                    shifted.timeUs = frame.timeUs - local
                    return shifted
                }
            var next = document
            next.tracks = document.tracks.map { track in
                guard track.id == splitTrack.id else { return track }
                var updated = track
                updated.clips = track.clips.flatMap { clip in
                    clip.id == clipId ? [left, right] : [clip]
                }
                return updated
            }
            next.selection.clipIds = [right.id]
            next.selection.trackIds = [splitTrack.id]
            return withRevision(state, withDerivedDuration(next))

        case .textUpdated(let clipId, let text):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            let coalesce = state.lastTextEditClipId == clipId && !state.undo.isEmpty
            return withRevision(
                state,
                updateClip(document, clipId: clipId) { clip in
                    var updated = clip
                    updated.text = text
                    return updated
                },
                coalesceUndo: coalesce,
                lastTextEditClipId: clipId
            )

        case .keyframeAdded(let clipId, let keyframe):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            return withRevision(state, updateClip(document, clipId: clipId) { clip in
                var updated = clip
                updated.keyframes = clip.keyframes.filter {
                    !($0.parameter == keyframe.parameter && $0.timeUs == keyframe.timeUs)
                }
                updated.keyframes.append(keyframe)
                updated.keyframes.sort { $0.timeUs < $1.timeUs }
                return updated
            })

        case .keyframeMoved(let clipId, let keyframeId, let timeUs):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            return withRevision(state, updateClip(document, clipId: clipId) { clip in
                var updated = clip
                updated.keyframes = clip.keyframes.map { frame in
                    guard frame.id == keyframeId else { return frame }
                    var moved = frame
                    moved.timeUs = min(max(0, timeUs), clip.durationUs)
                    return moved
                }
                return updated
            })

        case .keyframeRemoved(let clipId, let keyframeId):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            return withRevision(state, updateClip(document, clipId: clipId) { clip in
                var updated = clip
                updated.keyframes.removeAll { $0.id == keyframeId }
                return updated
            })

        case .clipEffectUpsert(let clipId, let effect):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            return withRevision(state, updateClip(document, clipId: clipId) { clip in
                var updated = clip
                var stack = clip.effects ?? []
                if let index = stack.firstIndex(where: { $0.id == effect.id }) {
                    stack[index] = effect
                } else {
                    stack.append(effect)
                }
                updated.effects = stack
                return updated
            })

        case .clipEffectRemoved(let clipId, let effectId):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            return withRevision(state, updateClip(document, clipId: clipId) { clip in
                var updated = clip
                var stack = clip.effects ?? []
                stack.removeAll { $0.id == effectId }
                updated.effects = stack.isEmpty ? nil : stack
                return updated
            })

        case .clipEffectMoved(let clipId, let effectId, let deltaSteps):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked, deltaSteps != 0 else { return state }
            return withRevision(state, updateClip(document, clipId: clipId) { clip in
                var updated = clip
                var stack = clip.effects ?? []
                guard let index = stack.firstIndex(where: { $0.id == effectId }) else { return updated }
                let target = min(stack.count - 1, max(0, index + deltaSteps))
                guard target != index else { return updated }
                stack.swapAt(index, target)
                updated.effects = stack
                return updated
            })

        case .clipPropertiesSet(let clipId, let scale, let rotation, let volume):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            return withRevision(state, updateClip(document, clipId: clipId) { clip in
                var updated = clip
                if let scale { updated.scale = min(8, max(0.05, scale)) }
                if let rotation {
                    let wrapped = rotation.truncatingRemainder(dividingBy: 360)
                    updated.rotation = wrapped < 0 ? wrapped + 360 : wrapped
                }
                if let volume { updated.volume = min(2, max(0, volume)) }
                return updated
            })

        case .clipGradeSet(let clipId, let grade):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            return withRevision(state, updateClip(document, clipId: clipId) { clip in
                var updated = clip
                var nextGrade = clip.colorGrade ?? .identity
                if let exposure = grade.exposure { nextGrade.exposure = clampGrade(exposure) }
                if let contrast = grade.contrast { nextGrade.contrast = clampGrade(contrast) }
                if let saturation = grade.saturation { nextGrade.saturation = clampGrade(saturation) }
                if let temperature = grade.temperature { nextGrade.temperature = clampGrade(temperature) }
                updated.colorGrade = nextGrade
                return updated
            })

        case .clipTransitionSet(let clipId, let edge, let transition):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            return withRevision(state, updateClip(document, clipId: clipId) { clip in
                var updated = clip
                if var transition {
                    transition.durationUs = min(max(0, transition.durationUs), clip.durationUs)
                    if edge == .incoming { updated.transitionIn = transition } else { updated.transitionOut = transition }
                } else if edge == .incoming {
                    updated.transitionIn = nil
                } else {
                    updated.transitionOut = nil
                }
                return updated
            })

        case .trackFlagsSet(let trackId, let flags):
            guard document.tracks.contains(where: { $0.id == trackId }) else { return state }
            var next = document
            next.tracks = document.tracks.map { candidate in
                guard candidate.id == trackId else { return candidate }
                var updated = candidate
                if let muted = flags.muted { updated.muted = muted }
                if let solo = flags.solo { updated.solo = solo }
                if let locked = flags.locked { updated.locked = locked }
                if let hidden = flags.hidden { updated.hidden = hidden }
                return updated
            }
            return withRevision(state, next)

        case .clipReordered(let clipId, let direction):
            guard let track = findClipTrack(document, clipId: clipId), !track.locked else { return state }
            let sorted = AVIRATimelineMath.sortedClips(on: track)
            guard let idx = sorted.firstIndex(where: { $0.id == clipId }) else { return state }
            let neighborIdx = direction == .earlier ? idx - 1 : idx + 1
            guard neighborIdx >= 0 && neighborIdx < sorted.count else { return state }
            let movedClip = sorted[idx]
            let neighborClip = sorted[neighborIdx]
            let leftClip: AVIRATimelineClip
            let rightClip: AVIRATimelineClip
            if movedClip.startUs <= neighborClip.startUs {
                leftClip = movedClip
                rightClip = neighborClip
            } else {
                leftClip = neighborClip
                rightClip = movedClip
            }
            let newLeftStartUs = leftClip.startUs
            // The swapped pair is laid out back-to-back from the earlier start,
            // frame-snapped, so reordering never leaves or creates an overlap.
            let timebase = document.projectTimebase
            let newRightStartUs = timebase.snapToFrameUs(max(0, newLeftStartUs + rightClip.durationUs))
            var next = document
            next.tracks = document.tracks.map { candidate in
                guard candidate.id == track.id else { return candidate }
                var updated = candidate
                // Swap: the clip that was later takes the earlier start; the clip
                // that was earlier follows immediately after it.
                updated.clips = updated.clips.map { clip in
                    if clip.id == rightClip.id {
                        var c = clip
                        c.startUs = newLeftStartUs
                        return c
                    } else if clip.id == leftClip.id {
                        var c = clip
                        c.startUs = newRightStartUs
                        return c
                    }
                    return clip
                }
                return updated
            }
            next.selection.clipIds = [clipId]
            return withRevision(state, withDerivedDuration(next))

        case .undo:
            guard let previous = state.undo.last else { return state }
            return AVIRATimelineState(
                document: previous,
                undo: Array(state.undo.dropLast()),
                redo: [document] + state.redo
            )

        case .redo:
            guard let next = state.redo.first else { return state }
            return AVIRATimelineState(
                document: next,
                undo: state.undo + [document],
                redo: Array(state.redo.dropFirst())
            )
        }
    }

    private static func clampGrade(_ value: Double) -> Double {
        min(100, max(-100, value.rounded()))
    }

    private static func findClipTrack(_ document: AVIRATimelineDocument, clipId: String) -> AVIRATimelineTrack? {
        document.tracks.first { $0.clips.contains { $0.id == clipId } }
    }

    private static func updateClip(
        _ document: AVIRATimelineDocument,
        clipId: String,
        updater: (AVIRATimelineClip) -> AVIRATimelineClip
    ) -> AVIRATimelineDocument {
        var next = document
        next.tracks = document.tracks.map { track in
            var updated = track
            updated.clips = track.clips.map { clip in
                clip.id == clipId ? updater(clip) : clip
            }
            return updated
        }
        return next
    }

    private static func withDerivedDuration(_ document: AVIRATimelineDocument) -> AVIRATimelineDocument {
        var next = document
        next.durationUs = AVIRATimelineMath.recomputeDurationUs(of: document)
        next.playheadUs = min(document.playheadUs, next.durationUs)
        return next
    }

    private static func withRevision(
        _ state: AVIRATimelineState,
        _ document: AVIRATimelineDocument,
        coalesceUndo: Bool = false,
        lastTextEditClipId: String? = nil
    ) -> AVIRATimelineState {
        var next = document
        next.revision += 1
        return AVIRATimelineState(
            document: next,
            undo: coalesceUndo ? state.undo : state.undo + [state.document],
            redo: [],
            lastTextEditClipId: lastTextEditClipId
        )
    }
}