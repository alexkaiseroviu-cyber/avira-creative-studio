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
///   track and is rendered; clips on additional video tracks are reported as
///   warnings, never silently dropped.
/// - Audio: each document audio track contributes its own composition track,
///   so parallel audio layers remain parallel.
/// - Clips are inserted in timeline order using `startUs`/`durationUs`/
///   `sourceStartUs`; invalid source ranges and overlaps are reported and
///   skipped, never clamped.
/// - The primary video track is aspect-fit into the project canvas at the
///   project frame rate via an `AVMutableVideoComposition`.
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
        }
        var primaryVideoClips: [ResolvedClip] = []
        var extraVideoClips: [ResolvedClip] = []
        var audioTracks: [[ResolvedClip]] = []
        var missingSourceIDs: [String] = []
        var playableClipCount = 0
        var primaryVideoTrackChosen = false

        for track in document.tracks {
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
                if let transition = clip.transitionIn ?? clip.transitionOut {
                    diagnostics.append(AVIRAPipelineDiagnostic(
                        severity: .warning,
                        code: .transitionsNotRendered,
                        message: "A \(transition.durationUs) µs transition on '\(clip.name)' is not rendered by the native pipeline yet.",
                        clipID: clip.id
                    ))
                }
                if clip.colorGrade != nil {
                    diagnostics.append(AVIRAPipelineDiagnostic(
                        severity: .warning,
                        code: .colorGradeNotRendered,
                        message: "Color grade on '\(clip.name)' is not rendered by the native pipeline yet.",
                        clipID: clip.id
                    ))
                }
                if !clip.keyframes.isEmpty {
                    diagnostics.append(AVIRAPipelineDiagnostic(
                        severity: .warning,
                        code: .keyframesNotRendered,
                        message: "\(clip.keyframes.count) keyframe(s) on '\(clip.name)' are not rendered by the native pipeline yet.",
                        clipID: clip.id
                    ))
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
                trackClips.append(ResolvedClip(clip: clip, url: url))
                playableClipCount += 1
            }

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

        // Primary video track.
        var primaryCompositionVideoTrack: AVMutableCompositionTrack?
        if !primaryVideoClips.isEmpty {
            let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
            primaryCompositionVideoTrack = track
            for resolved in primaryVideoClips {
                let newDiagnostics = try await insert(
                    clip: resolved.clip,
                    from: resolved.url,
                    mediaType: .video,
                    into: track
                )
                diagnostics.append(contentsOf: newDiagnostics)
                if let track {
                    clipTrackIDs[resolved.clip.id] = track.trackID
                }
            }
        }

        // One composition track per document audio track.
        for trackClips in audioTracks {
            let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            for resolved in trackClips {
                let newDiagnostics = try await insert(
                    clip: resolved.clip,
                    from: resolved.url,
                    mediaType: .audio,
                    into: track
                )
                diagnostics.append(contentsOf: newDiagnostics)
                if let track {
                    clipTrackIDs[resolved.clip.id] = track.trackID
                }
            }
        }

        let durationUs = AVIRATimelineMath.totalDurationUs(of: document)

        var videoComposition: AVMutableVideoComposition?
        if let videoTrack = primaryCompositionVideoTrack, !videoTrack.segments.isEmpty {
            let canvas = document.settings?.canvas ?? AVIRACanvas(width: 1080, height: 1920)
            let fps = max(1, document.settings?.frameRate ?? 30)
            videoComposition = try await buildVideoComposition(
                videoTrack: videoTrack,
                canvas: canvas,
                frameRate: fps,
                durationUs: durationUs
            )
        }

        let hasErrors = diagnostics.contains { $0.severity == .error }
        return AVIRACompositionPlan(
            composition: composition,
            videoComposition: videoComposition,
            durationUs: durationUs,
            diagnostics: diagnostics,
            clipTrackIDs: clipTrackIDs,
            isPlayable: playableClipCount > 0 && !hasErrors
        )
    }

    /// Inserts one clip's source range at its timeline position. Invalid
    /// source ranges are reported and skipped; nothing is silently clamped.
    private static func insert(
        clip: AVIRATimelineClip,
        from url: URL,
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
        let assetDuration = try await asset.load(.duration)
        let assetDurationUs = Int64((assetDuration.seconds * 1_000_000).rounded())
        let sourceStartUs = AVIRATimelineMath.sourceStartUs(of: clip)
        let sourceEndUs = sourceStartUs + clip.durationUs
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
            duration: usToCMTime(clip.durationUs)
        )
        let at = usToCMTime(clip.startUs)
        try track.insertTimeRange(sourceRange, of: sourceTrack, at: at)
        return []
    }

    /// Builds an aspect-fit `AVMutableVideoComposition` for the canvas.
    private static func buildVideoComposition(
        videoTrack: AVMutableCompositionTrack,
        canvas: AVIRACanvas,
        frameRate: Int,
        durationUs: Int64
    ) async throws -> AVMutableVideoComposition {
        let renderSize = CGSize(width: canvas.width, height: canvas.height)
        let fitComposition = AVMutableVideoComposition()
        fitComposition.renderSize = renderSize
        fitComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, frameRate)))
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: usToCMTime(durationUs))
        instruction.enablePostProcessing = false
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
        let fitTransform = try await aspectFitTransform(sourceTrack: videoTrack, renderSize: renderSize)
        layerInstruction.setTransform(fitTransform, at: .zero)
        instruction.layerInstructions = [layerInstruction]
        fitComposition.instructions = [instruction]
        return fitComposition
    }

    /// Computes a centering aspect-fit transform from the source track's
    /// natural size (rotation-normalized) into the render size.
    private static func aspectFitTransform(
        sourceTrack: AVMutableCompositionTrack,
        renderSize: CGSize
    ) async throws -> CGAffineTransform {
        let naturalSize = try await sourceTrack.load(.naturalSize)
        let preferredTransform = try await sourceTrack.load(.preferredTransform)
        let rotated = abs(preferredTransform.b) > abs(preferredTransform.a)
        let sourceWidth = rotated ? naturalSize.height : naturalSize.width
        let sourceHeight = rotated ? naturalSize.width : naturalSize.height
        guard sourceWidth > 0, sourceHeight > 0, renderSize.width > 0, renderSize.height > 0 else {
            return preferredTransform
        }
        let scale = min(
            renderSize.width / sourceWidth,
            renderSize.height / sourceHeight
        )
        var fit = preferredTransform
        fit = fit.concatenating(CGAffineTransform(scaleX: scale, y: scale))
        let scaledWidth = sourceWidth * scale
        let scaledHeight = sourceHeight * scale
        fit = fit.concatenating(CGAffineTransform(
            translationX: (renderSize.width - scaledWidth) / 2,
            y: (renderSize.height - scaledHeight) / 2
        ))
        return fit
    }

    private static func usToCMTime(_ microseconds: Int64) -> CMTime {
        CMTime(value: CMTimeValue(microseconds), timescale: 1_000_000)
    }
}
