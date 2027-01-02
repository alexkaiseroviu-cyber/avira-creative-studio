import Foundation
import AVFoundation

/// Lightweight, thread-safe media metadata probe used by import, timeline
/// placement, and source-range validation. Probing happens off the main actor;
/// the async `AVAsset.load` APIs avoid blocking and never touch the UI thread.
public struct AVIRAAssetProbe: Sendable {
    public let durationUs: Int64
    public let width: Int
    public let height: Int
    public let rotationDegrees: Int
    public let hasVideo: Bool
    public let hasAudio: Bool

    public init(durationUs: Int64, width: Int, height: Int, rotationDegrees: Int, hasVideo: Bool, hasAudio: Bool) {
        self.durationUs = durationUs
        self.width = width
        self.height = height
        self.rotationDegrees = rotationDegrees
        self.hasVideo = hasVideo
        self.hasAudio = hasAudio
    }

    /// Dimensions after applying the preferred transform (display size).
    public var displayWidth: Int {
        rotationDegrees % 180 == 0 ? width : height
    }

    public var displayHeight: Int {
        rotationDegrees % 180 == 0 ? height : width
    }
}

public enum AVIRAAssetProbeError: Error, Equatable, Sendable {
    case fileNotFound
    case unreadableMedia(String)
    case noPlayableTracks
}

public enum AVIRAAssetProber {

    /// Probes a local media file for playback-relevant metadata. Video and
    /// audio files are supported; the probe rejects files that exist but carry
    /// no decodable tracks.
    public static func probe(url: URL) async throws -> AVIRAAssetProbe {
        let asset = AVURLAsset(url: url, options: nil)
        do {
            let duration = try await asset.load(.duration)
            let tracks = try await asset.load(.tracks)
            let videoTracks = tracks.filter { $0.mediaType == .video }
            let audioTracks = tracks.filter { $0.mediaType == .audio }
            guard !videoTracks.isEmpty || !audioTracks.isEmpty else {
                throw AVIRAAssetProbeError.noPlayableTracks
            }
            var width = 0
            var height = 0
            var rotation = 0
            if let videoTrack = videoTracks.first {
                let naturalSize = try await videoTrack.load(.naturalSize)
                let transform = try await videoTrack.load(.preferredTransform)
                width = Int(naturalSize.width)
                height = Int(naturalSize.height)
                let angle = Int(atan2(Double(transform.b), Double(transform.a)) * 180 / .pi)
                rotation = angle < 0 ? angle + 360 : angle
            }
            let durationUs = Int64((duration.seconds * 1_000_000).rounded())
            return AVIRAAssetProbe(
                durationUs: max(0, durationUs),
                width: max(0, width),
                height: max(0, height),
                rotationDegrees: rotation,
                hasVideo: !videoTracks.isEmpty,
                hasAudio: !audioTracks.isEmpty
            )
        } catch let error as AVIRAAssetProbeError {
            throw error
        } catch {
            throw AVIRAAssetProbeError.unreadableMedia(error.localizedDescription)
        }
    }

    /// True when a local file exists at the URL and is non-empty.
    public static func fileIsUsable(at url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        return values?.isRegularFile == true && (values?.fileSize ?? 0) > 0
    }

    /// True when a clip's source range fits inside a probed asset duration.
    /// A small tolerance absorbs container-level rounding (±2 ms).
    public static func sourceRangeIsValid(clip: AVIRATimelineClip, probe: AVIRAAssetProbe) -> Bool {
        guard clip.durationUs > 0 else { return false }
        let start = AVIRATimelineMath.sourceStartUs(of: clip)
        let end = start + clip.durationUs
        return start + 2_000 <= probe.durationUs && end <= probe.durationUs + 2_000
    }
}
