import Foundation

public struct AVIRAGraphClip: Equatable, Sendable {
    public var clipId: String
    public var trackId: String
    public var kind: AVIRAClipKind
    public var name: String
    public var assetId: String?
    public var sourceUri: String?
    public var sourceKind: AVIRASourceKind?
    public var startUs: Int64
    public var durationUs: Int64
    public var sourceInUs: Int64
    public var sourceOutUs: Int64
    public var positionX: Double
    public var positionY: Double
    public var opacity: Double
    public var scale: Double
    public var rotation: Double
    public var gain: Double
    public var colorGrade: AVIRAClipColorGrade
    public var transitionIn: AVIRAClipTransition?
    public var transitionOut: AVIRAClipTransition?
    public var text: String?
    public var keyframes: [AVIRAKeyframe]
}

public struct AVIRAGraphTrack: Equatable, Sendable {
    public var trackId: String
    public var kind: AVIRAClipKind
    public var name: String
    public var muted: Bool
    public var solo: Bool
    public var locked: Bool
    public var hidden: Bool
    public var clips: [AVIRAGraphClip]
}

public struct AVIRARenderGraph: Equatable, Sendable {
    public var version: Int
    public var projectId: String
    public var title: String
    public var timebase: AVIRATimebase
    public var durationUs: Int64
    public var canvas: AVIRACanvas
    public var tracks: [AVIRAGraphTrack]
    public var requiredFeatures: [String]
}

public struct AVIRAResolvedClip: Equatable, Sendable {
    public var clip: AVIRAGraphClip
    public var opacity: Double
    public var positionX: Double
    public var positionY: Double
    public var scale: Double
    public var rotation: Double
    public var gain: Double
    public var sourceTimeUs: Int64
}

public struct AVIRAGraphResolution: Equatable, Sendable {
    public var videoStack: [AVIRAResolvedClip]
    public var textStack: [AVIRAResolvedClip]
    public var audio: [AVIRAResolvedClip]
}

public struct AVIRACompositionSpecClip: Equatable, Sendable {
    public var clipId: String
    public var trackId: String
    public var kind: AVIRAClipKind
    public var uri: String?
    public var usingProxy: Bool
    public var startUs: Int64
    public var durationUs: Int64
    public var sourceInUs: Int64
    public var sourceOutUs: Int64
    public var opacity: Double
    public var gain: Double
    public var scale: Double
    public var rotation: Double
    public var colorGrade: AVIRAClipColorGrade
    public var transitionIn: AVIRAClipTransition?
    public var transitionOut: AVIRAClipTransition?
    public var opacityRamp: [AVIRAKeyframeRampPoint]
    public var volumeRamp: [AVIRAKeyframeRampPoint]
    public var text: String?
}

public struct AVIRAKeyframeRampPoint: Equatable, Sendable {
    public var timeUs: Int64
    public var value: Double
}

public struct AVIRACompositionSpec: Equatable, Sendable {
    public var version: Int
    public var mode: Mode
    public var projectId: String
    public var timebase: AVIRATimebase
    public var durationUs: Int64
    public var canvas: AVIRACanvas
    public var videoClips: [AVIRACompositionSpecClip]
    public var audioClips: [AVIRACompositionSpecClip]
    public var textClips: [AVIRACompositionSpecClip]

    public enum Mode: String, Equatable, Sendable { case preview, export }
}

/// Twin of `features/timeline/compiler.ts`. Pure compilation of a schema v4
/// timeline document into a render graph and composition spec.
public enum AVIRARenderGraphCompiler {
    public static func compile(_ document: AVIRATimelineDocument) -> AVIRARenderGraph {
        let tracks: [AVIRAGraphTrack] = document.tracks.map { track in
            AVIRAGraphTrack(
                trackId: track.id,
                kind: track.kind,
                name: track.name,
                muted: track.muted,
                solo: track.solo,
                locked: track.locked,
                hidden: track.hidden,
                clips: track.clips.map { clip in
                    let sourceIn = clip.sourceStartUs ?? 0
                    return AVIRAGraphClip(
                        clipId: clip.id,
                        trackId: track.id,
                        kind: clip.kind,
                        name: clip.name,
                        assetId: clip.assetId,
                        sourceUri: clip.sourceUri,
                        sourceKind: clip.sourceKind,
                        startUs: clip.startUs,
                        durationUs: clip.durationUs,
                        sourceInUs: sourceIn,
                        sourceOutUs: sourceIn + clip.durationUs,
                        positionX: clip.positionX,
                        positionY: clip.positionY,
                        opacity: clip.opacity,
                        scale: clip.scale ?? 1,
                        rotation: clip.rotation ?? 0,
                        gain: clip.volume ?? 1,
                        colorGrade: clip.colorGrade ?? .identity,
                        transitionIn: clip.transitionIn,
                        transitionOut: clip.transitionOut,
                        text: clip.text,
                        keyframes: clip.keyframes.sorted { $0.timeUs < $1.timeUs }
                    )
                }
            )
        }
        return AVIRARenderGraph(
            version: 1,
            projectId: document.id,
            title: document.title,
            timebase: document.projectTimebase,
            durationUs: document.durationUs,
            canvas: document.settings?.canvas ?? AVIRACanvas(width: 1080, height: 1920),
            tracks: tracks,
            requiredFeatures: requiredFeatures(document)
        )
    }

    public static func resolve(_ graph: AVIRARenderGraph, at timeUs: Int64) -> AVIRAGraphResolution {
        var videoStack: [AVIRAResolvedClip] = []
        var textStack: [AVIRAResolvedClip] = []
        var audio: [AVIRAResolvedClip] = []
        let modelTracks: [AVIRATimelineTrack] = graph.tracks.map {
            AVIRATimelineTrack(
                id: $0.trackId,
                name: $0.name,
                kind: $0.kind,
                muted: $0.muted,
                solo: $0.solo,
                locked: $0.locked,
                hidden: $0.hidden
            )
        }
        for track in graph.tracks {
            guard let modelTrack = modelTracks.first(where: { $0.id == track.trackId }) else { continue }
            for clip in track.clips {
                guard timeUs >= clip.startUs, timeUs < clip.startUs + clip.durationUs else { continue }
                if clip.kind == .video, AVIRATimelineMath.isTrackVisible(modelTrack) {
                    videoStack.append(resolveClip(clip, at: timeUs, gain: 1))
                }
                if clip.kind == .text, AVIRATimelineMath.isTrackVisible(modelTrack) {
                    textStack.append(resolveClip(clip, at: timeUs, gain: 1))
                }
                if clip.kind == .audio, AVIRATimelineMath.isTrackAudible(modelTrack, allTracks: modelTracks) {
                    audio.append(resolveClip(clip, at: timeUs, gain: clip.gain))
                }
            }
        }
        return AVIRAGraphResolution(videoStack: videoStack, textStack: textStack, audio: audio)
    }

    public static func buildKeyframeRamp(_ clip: AVIRAGraphClip, parameter: AVIRAKeyframeParameter) -> [AVIRAKeyframeRampPoint] {
        let frames = clip.keyframes.filter { $0.parameter == parameter }.sorted { $0.timeUs < $1.timeUs }
        guard !frames.isEmpty else { return [] }
        let timelineClip = timelineClip(from: clip)
        var localTimes: Set<Int64> = [0, clip.durationUs]
        for (index, frame) in frames.enumerated() {
            localTimes.insert(frame.timeUs)
            let nextIndex = index + 1
            if nextIndex < frames.count {
                let next = frames[nextIndex]
                if frame.interpolation == .hold, next.timeUs > frame.timeUs + 1 {
                    localTimes.insert(next.timeUs - 1)
                }
                if frame.interpolation == .bezier {
                    localTimes.insert((frame.timeUs + next.timeUs) / 2)
                }
            }
        }
        return localTimes
            .filter { $0 >= 0 && $0 <= clip.durationUs }
            .sorted()
            .map { localTimeUs in
                AVIRAKeyframeRampPoint(
                    timeUs: clip.startUs + localTimeUs,
                    value: AVIRAKeyframeEvaluation.evaluate(timelineClip, parameter: parameter, localTimeUs: localTimeUs)
                )
            }
    }

    public static func buildCompositionSpec(
        _ graph: AVIRARenderGraph,
        document: AVIRATimelineDocument,
        mode: AVIRACompositionSpec.Mode
    ) -> AVIRACompositionSpec {
        let assetById = Dictionary(uniqueKeysWithValues: document.assets.map { ($0.id, $0) })
        func toSpecClip(_ clip: AVIRAGraphClip) -> AVIRACompositionSpecClip {
            let asset = clip.assetId.flatMap { assetById[$0] }
            let proxyUri = mode == .preview ? asset?.proxyUri : nil
            let useProxy = proxyUri != nil && !(proxyUri?.isEmpty ?? true)
            return AVIRACompositionSpecClip(
                clipId: clip.clipId,
                trackId: clip.trackId,
                kind: clip.kind,
                uri: useProxy ? proxyUri : (clip.sourceUri ?? asset?.uri),
                usingProxy: useProxy,
                startUs: clip.startUs,
                durationUs: clip.durationUs,
                sourceInUs: clip.sourceInUs,
                sourceOutUs: clip.sourceOutUs,
                opacity: clip.opacity,
                gain: clip.gain,
                scale: clip.scale,
                rotation: clip.rotation,
                colorGrade: clip.colorGrade,
                transitionIn: clip.transitionIn,
                transitionOut: clip.transitionOut,
                opacityRamp: buildKeyframeRamp(clip, parameter: .opacity),
                volumeRamp: buildKeyframeRamp(clip, parameter: .volume),
                text: clip.text
            )
        }
        let all = graph.tracks.flatMap(\.clips)
        return AVIRACompositionSpec(
            version: 1,
            mode: mode,
            projectId: graph.projectId,
            timebase: graph.timebase,
            durationUs: graph.durationUs,
            canvas: graph.canvas,
            videoClips: all.filter { $0.kind == .video }.map(toSpecClip),
            audioClips: all.filter { $0.kind == .audio }.map(toSpecClip),
            textClips: all.filter { $0.kind == .text }.map(toSpecClip)
        )
    }

    private static func requiredFeatures(_ document: AVIRATimelineDocument) -> [String] {
        var features = Set<String>()
        let allClips = document.tracks.flatMap(\.clips)
        if allClips.count > 1 { features.insert("multipleClips") }
        if allClips.count == 1 { features.insert("singleClip") }
        let videoClips = allClips.filter { $0.kind == .video }
        let populatedVideoTracks = document.tracks.filter { track in
            track.kind == .video && track.clips.contains { $0.kind == .video }
        }
        let overlaps = videoClips.enumerated().contains { index, a in
            videoClips.dropFirst(index + 1).contains { b in
                a.startUs < b.startUs + b.durationUs && b.startUs < a.startUs + a.durationUs
            }
        }
        if populatedVideoTracks.count > 1 || overlaps { features.insert("layers") }
        if allClips.contains(where: { $0.kind == .text }) { features.insert("text") }
        if allClips.contains(where: { $0.kind == .audio }) { features.insert("audio") }
        if allClips.contains(where: { !$0.keyframes.isEmpty }) { features.insert("keyframes") }
        if allClips.contains(where: { $0.keyframes.contains { $0.parameter == .opacity } }) {
            features.insert("opacityKeyframes")
        }
        if allClips.contains(where: { $0.keyframes.contains { $0.parameter == .volume } }) {
            features.insert("audioAutomation")
        }
        if allClips.contains(where: { clip in
            clip.keyframes.contains { [.positionX, .positionY, .scale, .rotation].contains($0.parameter) }
        }) {
            features.insert("transformKeyframes")
        }
        if allClips.contains(where: { $0.keyframes.contains { $0.interpolation == .bezier } }) {
            features.insert("bezierEasing")
        }
        if allClips.contains(where: { $0.transitionIn != nil || $0.transitionOut != nil }) {
            features.insert("transitions")
        }
        if allClips.contains(where: { clip in
            guard let grade = clip.colorGrade else { return false }
            return grade.exposure != 0 || grade.contrast != 0 || grade.saturation != 0 || grade.temperature != 0
        }) {
            features.insert("colorGrade")
        }
        let videoTracks = document.tracks.filter { $0.kind == .video && !$0.clips.isEmpty }
        if videoTracks.count > 1 { features.insert("compositing") }
        return features.sorted()
    }

    private static func timelineClip(from clip: AVIRAGraphClip) -> AVIRATimelineClip {
        AVIRATimelineClip(
            id: clip.clipId,
            kind: clip.kind,
            name: clip.name,
            startUs: clip.startUs,
            durationUs: clip.durationUs,
            color: "",
            positionX: clip.positionX,
            positionY: clip.positionY,
            opacity: clip.opacity,
            scale: clip.scale,
            rotation: clip.rotation,
            volume: clip.gain,
            keyframes: clip.keyframes
        )
    }

    private static func resolveClip(_ clip: AVIRAGraphClip, at timeUs: Int64, gain: Double) -> AVIRAResolvedClip {
        let localTimeUs = timeUs - clip.startUs
        let timelineClip = timelineClip(from: clip)
        let dissolveIn: Double
        if let transition = clip.transitionIn, transition.type == "crossDissolve", transition.durationUs > 0, localTimeUs < transition.durationUs {
            dissolveIn = Double(localTimeUs) / Double(transition.durationUs)
        } else {
            dissolveIn = 1
        }
        return AVIRAResolvedClip(
            clip: clip,
            opacity: AVIRAKeyframeEvaluation.evaluate(timelineClip, parameter: .opacity, localTimeUs: localTimeUs) * dissolveIn,
            positionX: AVIRAKeyframeEvaluation.evaluate(timelineClip, parameter: .positionX, localTimeUs: localTimeUs),
            positionY: AVIRAKeyframeEvaluation.evaluate(timelineClip, parameter: .positionY, localTimeUs: localTimeUs),
            scale: AVIRAKeyframeEvaluation.evaluate(timelineClip, parameter: .scale, localTimeUs: localTimeUs),
            rotation: AVIRAKeyframeEvaluation.evaluate(timelineClip, parameter: .rotation, localTimeUs: localTimeUs),
            gain: clip.kind == .audio
                ? AVIRAKeyframeEvaluation.evaluate(timelineClip, parameter: .volume, localTimeUs: localTimeUs)
                : gain,
            sourceTimeUs: clip.sourceInUs + localTimeUs
        )
    }
}