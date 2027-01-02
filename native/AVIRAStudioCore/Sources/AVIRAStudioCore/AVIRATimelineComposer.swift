import Foundation
import AVFoundation
import CoreGraphics

/// Resolves a timeline clip to a local playable media URL. The SwiftUI layer
/// implements this against the durable AVIRAMediaFileStore and the document's
/// asset table; playback, proxy, and export share the same resolution rules.
public protocol AVIRAMediaSourceResolving: Sendable {
    /// Returns a playable local file URL for the clip, or nil when the source
    /// is missing. Implementations must not perform I/O on the main actor.
    func resolvePlayableURL(for clip: AVIRATimelineClip, in document: AVIRATimelineDocument) -> URL?
}

/// Diagnostics surfaced by the composition pipeline. Nothing is silently
/// dropped: every excluded clip or unrendered feature is reported explicitly.
public struct AVIRAPipelineDiagnostic: Equatable, Identifiable, Sendable {
    public enum Severity: String, Sendable { case warning, error }
    public enum Code: String, Sendable {
        case missingSource
        case unreadableSource
        case invalidSourceRange
        case overlappingClips
        case unsupportedClipKind
        case trackKindMismatch
        case extraVideoTracksNotRendered
        case transitionsNotRendered
        case colorGradeNotRendered
        case keyframesNotRendered
        case stillImagesNotRendered
        case noPlayableClips
    }

    public let id: String
    public let severity: Severity
    public let code: Code
    public let message: String
    public let clipID: String?

    public init(severity: Severity, code: Code, message: String, clipID: String? = nil) {
        self.id = UUID().uuidString
        self.severity = severity
        self.code = code
        self.message = message
        self.clipID = clipID
    }
}

/// A built, validated AVFoundation composition ready for playback or export.
/// Backward-compatible: derived entirely from the existing schema v4 document
/// — no second project model is introduced.
public struct AVIRACompositionPlan {
    public let composition: AVMutableComposition
    public let videoComposition: AVMutableVideoComposition?
    /// Volume ramps and audio cross-fades for the composition's audio tracks.
    public let audioMix: AVMutableAudioMix?
    public let durationUs: Int64
    public let diagnostics: [AVIRAPipelineDiagnostic]
    /// Composition track identifiers indexed by contributing clip id.
    public let clipTrackIDs: [String: CMPersistentTrackID]
    /// True when the plan can actually play: at least one inserted clip and no
    /// error-severity diagnostics.
    public let isPlayable: Bool

    public var fatalDiagnostics: [AVIRAPipelineDiagnostic] {
        diagnostics.filter { $0.severity == .error }
    }

    public var warningDiagnostics: [AVIRAPipelineDiagnostic] {
        diagnostics.filter { $0.severity == .warning }
    }
}

/// Errors thrown while building a composition plan.
public enum AVIRACompositionError: Error, Equatable, Sendable {
    case noPlayableClips
    case missingSources([String])
}

/// Builds an `AVMutableComposition` from an AVIRA timeline document.
///
/// Mapping rules, validated by tests:
/// - Video: the first video track that carries playable clips is the primary
///   track; each of its clips gets its own composition track so the native
///   compositor can blend transitions and composite animated frames. Clips on
///   additional video tracks are reported as warnings, never silently dropped.
/// - Audio: each document audio track contributes its own composition track,
///   so parallel audio layers remain parallel.
/// - Clips are inserted in timeline order using `startUs`/`durationUs`/
///   `sourceStartUs`; invalid source ranges and overlaps are reported and
///   skipped, never clamped.
/// - Transitions, per-clip color grades, per-clip effect stacks, keyframed
///   opacity/scale/rotation/position, and audio volume keyframes are rendered
///   by `AVIRATransitionCompositor` and the audio mix — the same renderer for
///   playback and export.
/// - The primary video track is aspect-fit into the project canvas at the
///   project frame rate.
public enum AVIRATimelineComposer {

    /// Validates and builds a composition plan. All AVFoundation work happens
    /// off the main actor.
    @discardableResult
    public static func makePlan(
        document: AVIRATimelineDocument,
        resolver: any AVIRAMediaSourceResolving
    ) async throws -> AVIRACompositionPlan {
        var diagnostics: [AVIRAPipelineDiagnostic] = []
        var clipTrackIDs: [String: CMPersistentTrackID] = [:]
        let composition = AVMutableComposition()

        struct ResolvedClip {
            let clip: AVIRATimelineClip
            let url: URL
            let assetDurationUs: Int64
        }
        var primaryVideoClips: [ResolvedClip] = []
        var extraVideoClips: [ResolvedClip] = []
        var audioTracks: [[ResolvedClip]] = []
        var missingSourceIDs: [String] = []
        var playableClipCount = 0
        var primaryVideoTrackChosen = false

        func resolve(track: AVIRATimelineTrack) async -> [ResolvedClip] {
            var trackClips: [ResolvedClip] = []
            for clip in AVIRATimelineMath.sortedClips(on: track) {
                if clip.kind == .text {
                    diagnostics.append(AVIRAPipelineDiagnostic(
                        severity: .warning,
                        code: .unsupportedClipKind,
                        message: "Text clip '\(clip.name)' is not rendered by the native pipeline yet.",
                        clipID: clip.id
                    ))
                    continue
                }
                if clip.kind != track.kind {
                    diagnostics.append(AVIRAPipelineDiagnostic(
                        severity: .warning,
                        code: .trackKindMismatch,
                        message: "Clip '\(clip.name)' sits on a \(track.kind.rawValue) track; it is skipped instead of mis-rendered.",
                        clipID: clip.id
                    ))
                    continue
                }
                if let asset = document.assets.first(where: { $0.id == clip.assetId }), asset.kind == .image {
                    diagnostics.append(AVIRAPipelineDiagnostic(
                        severity: .warning,
                        code: .stillImagesNotRendered,
                        message: "Still image '\(clip.name)' is not rendered by the native timeline yet.",
                        clipID: clip.id
                    ))
                    continue
                }
                if AVIRATimelineMath.overlappingClipIDs(on: track).contains(clip.id) {
                    diagnostics.append(AVIRAPipelineDiagnostic(
                        severity: .error,
                        code: .overlappingClips,
                        message: "Clip '\(clip.name)' overlaps an earlier clip on '\(track.name)'; resolve the overlap to play this track.",
                        clipID: clip.id
                    ))
                    continue
                }
                guard let url = resolver.resolvePlayableURL(for: clip, in: document) else {
                    missingSourceIDs.append(clip.id)
                    diagnostics.append(AVIRAPipelineDiagnostic(
                        severity: .error,
                        code: .missingSource,
                        message: "Media for '\(clip.name)' is missing from this device.",
                        clipID: clip.id
                    ))
                    continue
                }
                let asset = AVURLAsset(url: url, options: nil)
                let assetDuration = (try? await asset.load(.duration)) ?? .zero
                let assetDurationUs = Int64((assetDuration.seconds * 1_000_000).rounded())
                trackClips.append(ResolvedClip(clip: clip, url: url, assetDurationUs: assetDurationUs))
                playableClipCount += 1
            }
            return trackClips
        }

        for track in document.tracks {
            let trackClips = await resolve(track: track)
            switch track.kind {
            case .video where !trackClips.isEmpty:
                if primaryVideoTrackChosen {
                    extraVideoClips.append(contentsOf: trackClips)
                } else {
                    primaryVideoClips = trackClips
                    primaryVideoTrackChosen = true
                }
            case .audio where !trackClips.isEmpty:
                audioTracks.append(trackClips)
            default:
                break
            }
        }

        for extra in extraVideoClips {
            diagnostics.append(AVIRAPipelineDiagnostic(
                severity: .warning,
                code: .extraVideoTracksNotRendered,
                message: "Clip '\(extra.clip.name)' is on an additional video track; the native pipeline renders the primary video track.",
                clipID: extra.clip.id
            ))
        }

        if playableClipCount == 0 {
            if missingSourceIDs.isEmpty {
                throw AVIRACompositionError.noPlayableClips
            }
            throw AVIRACompositionError.missingSources(missingSourceIDs)
        }

        // Transition planning. The outgoing clip's source is extended into the
        // transition window so both frames exist while dissolving.
        let primarySourceAvailable = Dictionary(
            uniqueKeysWithValues: primaryVideoClips.map { resolved in
                (resolved.clip.id, max(0, resolved.assetDurationUs - AVIRATimelineMath.sourceStartUs(of: resolved.clip) - resolved.clip.durationUs))
            }
        )
        let primaryTransitionPlan = AVIRATransitionPlanner.plan(
            clips: primaryVideoClips.map(\.clip),
            sourceAvailableUs: primarySourceAvailable
        )
        diagnostics.append(contentsOf: primaryTransitionPlan.diagnostics)

        // Primary video track: one composition track per clip.
        var primaryRenderStates: [AVIRAClipRenderState] = []
        if !primaryVideoClips.isEmpty {
            for resolved in primaryVideoClips {
                let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
                let extensionUs = primaryTransitionPlan.extensionsUs[resolved.clip.id] ?? 0
                let insertDiagnostics = try await insert(
                    clip: resolved.clip,
                    from: resolved.url,
                    assetDurationUs: resolved.assetDurationUs,
                    extraDurationUs: extensionUs,
                    mediaType: .video,
                    into: track
                )
                diagnostics.append(contentsOf: insertDiagnostics)
                if let track {
                    clipTrackIDs[resolved.clip.id] = track.trackID
                    primaryRenderStates.append(AVIRAClipRenderState(
                        clipID: resolved.clip.id,
                        trackID: Int64(track.trackID),
                        startUs: resolved.clip.startUs,
                        endUs: AVIRATimelineMath.clipEndUs(resolved.clip),
                        colorGrade: resolved.clip.colorGrade,
                        keyframes: resolved.clip.keyframes,
                        effects: resolved.clip.effects ?? []
                    ))
                }
            }
        }

        // Audio tracks: one composition track per document audio track, with
        // transition cross-fades and volume keyframes rendered through the
        // audio mix.
        var audioMix: AVMutableAudioMix?
        var mixParameters: [AVMutableAudioMixInputParameters] = []
        for trackClips in audioTracks {
            let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            let sourceAvailable = Dictionary(
                uniqueKeysWithValues: trackClips.map { resolved in
                    (resolved.clip.id, max(0, resolved.assetDurationUs - AVIRATimelineMath.sourceStartUs(of: resolved.clip) - resolved.clip.durationUs))
                }
            )
            let audioTransitionPlan = AVIRATransitionPlanner.plan(
                clips: trackClips.map(\.clip),
                sourceAvailableUs: sourceAvailable
            )
            for resolved in trackClips {
                let extensionUs = audioTransitionPlan.extensionsUs[resolved.clip.id] ?? 0
                let insertDiagnostics = try await insert(
                    clip: resolved.clip,
                    from: resolved.url,
                    assetDurationUs: resolved.assetDurationUs,
                    extraDurationUs: extensionUs,
                    mediaType: .audio,
                    into: track
                )
                diagnostics.append(contentsOf: insertDiagnostics)
                if let track {
                    clipTrackIDs[resolved.clip.id] = track.trackID
                    mixParameters.append(contentsOf: volumeParameters(
                        for: resolved.clip,
                        compositionTrack: track,
                        transitionPlan: audioTransitionPlan
                    ))
                }
            }
        }
        if !mixParameters.isEmpty {
            let mix = AVMutableAudioMix()
            mix.inputParameters = mixParameters
            audioMix = mix
        }

        let durationUs = AVIRATimelineMath.totalDurationUs(of: document)

        var videoComposition: AVMutableVideoComposition?
        if !primaryRenderStates.isEmpty {
            let canvas = document.settings?.canvas ?? AVIRACanvas(width: 1080, height: 1920)
            let fps = max(1, document.settings?.frameRate ?? 30)
            videoComposition = buildVideoComposition(
                canvas: canvas,
                frameRate: fps,
                durationUs: durationUs,
                context: AVIRATransitionCompositor.Context(
                    clips: primaryRenderStates,
                    transitions: primaryTransitionPlan.windows,
                    canvas: canvas
                )
            )
        }

        let hasErrors = diagnostics.contains { $0.severity == .error }
        return AVIRACompositionPlan(
            composition: composition,
            videoComposition: videoComposition,
            audioMix: audioMix,
            durationUs: durationUs,
            diagnostics: diagnostics,
            clipTrackIDs: clipTrackIDs,
            isPlayable: playableClipCount > 0 && !hasErrors
        )
    }

    /// Volume ramps for one audio clip: static volume, volume keyframes, and
    /// transition cross-fades on the clip's composition track.
    private static func volumeParameters(
        for clip: AVIRATimelineClip,
        compositionTrack: AVMutableCompositionTrack,
        transitionPlan: AVIRATransitionPlanner.Plan
    ) -> [AVMutableAudioMixInputParameters] {
        let parameters = AVMutableAudioMixInputParameters(track: compositionTrack)
        let baseVolume = min(2, max(0, clip.volume ?? 1))
        let start = usToCMTime(clip.startUs)
        let end = usToCMTime(AVIRATimelineMath.clipEndUs(clip))

        // Static volume covers the clip's whole range first.
        parameters.setVolume(Float(baseVolume), at: start)

        // Keyframed volume: a volume point at each keyframe (AVFoundation
        // ramps linearly between set points), evaluated against the clip's
        // local timeline.
        let volumeKeyframes = clip.keyframes
            .filter { $0.parameter == .volume }
            .sorted { $0.timeUs < $1.timeUs }
        for keyframe in volumeKeyframes {
            let time = usToCMTime(clip.startUs + min(max(0, keyframe.timeUs), clip.durationUs))
            parameters.setVolume(Float(min(2, max(0, keyframe.value))), at: time)
        }
        if let last = volumeKeyframes.last, last.timeUs < clip.durationUs {
            parameters.setVolume(Float(min(2, max(0, last.value))), at: end)
        }

        // Transition cross-fades override the static level in the window.
        for window in transitionPlan.windows {
            if window.outgoingClipID == clip.id {
                parameters.setVolumeRamp(
                    fromStartVolume: Float(baseVolume),
                    toEndVolume: 0,
                    timeRange: CMTimeRange(start: usToCMTime(window.startUs), end: usToCMTime(window.endUs))
                )
            }
            if window.incomingClipID == clip.id {
                parameters.setVolumeRamp(
                    fromStartVolume: 0,
                    toEndVolume: Float(baseVolume),
                    timeRange: CMTimeRange(start: usToCMTime(window.startUs), end: usToCMTime(window.endUs))
                )
            }
        }

        return [parameters]
    }

    /// Inserts one clip's source range (+ optional extension) at its timeline
    /// position. Invalid source ranges are reported and skipped; nothing is
    /// silently clamped.
    private static func insert(
        clip: AVIRATimelineClip,
        from url: URL,
        assetDurationUs: Int64,
        extraDurationUs: Int64,
        mediaType: AVMediaType,
        into track: AVMutableCompositionTrack?
    ) async throws -> [AVIRAPipelineDiagnostic] {
        guard let track else { return [] }
        let asset = AVURLAsset(url: url, options: nil)
        let allTracks = try await asset.load(.tracks)
        guard let sourceTrack = allTracks.first(where: { $0.mediaType == mediaType }) else {
            return [AVIRAPipelineDiagnostic(
                severity: .error,
                code: .unreadableSource,
                message: "Media for '\(clip.name)' has no \(mediaType == .video ? "video" : "audio") track.",
                clipID: clip.id
            )]
        }
        let sourceStartUs = AVIRATimelineMath.sourceStartUs(of: clip)
        let totalDurationUs = clip.durationUs + max(0, extraDurationUs)
        let sourceEndUs = sourceStartUs + totalDurationUs
        guard assetDurationUs > 0,
              sourceStartUs + 2_000 <= assetDurationUs,
              sourceEndUs <= assetDurationUs + 2_000 else {
            return [AVIRAPipelineDiagnostic(
                severity: .error,
                code: .invalidSourceRange,
                message: "Clip '\(clip.name)' reads up to \(sourceEndUs) µs from a source that is \(max(0, assetDurationUs)) µs long.",
                clipID: clip.id
            )]
        }
        let sourceRange = CMTimeRange(
            start: usToCMTime(sourceStartUs),
            duration: usToCMTime(totalDurationUs)
        )
        let at = usToCMTime(clip.startUs)
        try track.insertTimeRange(sourceRange, of: sourceTrack, at: at)
        return []
    }

    /// Builds the video composition driven by the custom Core Image
    /// compositor: one instruction covers the whole timeline and the
    /// compositor resolves active clips, grades, effects, keyframe geometry,
    /// and transitions per frame. Preview and export share this exact object.
    private static func buildVideoComposition(
        canvas: AVIRACanvas,
        frameRate: Int,
        durationUs: Int64,
        context: AVIRATransitionCompositor.Context
    ) -> AVMutableVideoComposition {
        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = CGSize(width: canvas.width, height: canvas.height)
        videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, frameRate)))
        videoComposition.customVideoCompositorClass = AVIRATransitionCompositor.self
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: usToCMTime(max(1, durationUs)))
        instruction.enablePostProcessing = false
        instruction.layerInstructions = []
        videoComposition.instructions = [instruction]
        return videoComposition
    }

    private static func usToCMTime(_ microseconds: Int64) -> CMTime {
        CMTime(value: CMTimeValue(microseconds), timescale: 1_000_000)
    }
}
