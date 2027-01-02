import Foundation

// Pure, side-effect-free timeline mathematics shared by playback, proxy, and
// export. These helpers never touch AVFoundation so they can be validated on
// any platform.

public enum AVIRATimelineMath {

    /// Returns the end microsecond boundary of a clip.
    public static func clipEndUs(_ clip: AVIRATimelineClip) -> Int64 {
        clip.startUs + max(0, clip.durationUs)
    }

    /// Total playable duration of a document: the furthest clip end across all
    /// tracks. Text-only or empty timelines produce 0.
    public static func totalDurationUs(of document: AVIRATimelineDocument) -> Int64 {
        let playableEnds = document.tracks.flatMap { track in
            track.clips.map { clipEndUs($0) }
        }
        return playableEnds.max() ?? 0
    }

    /// Clips of any kind that overlap a timeline instant. A clip is active on
    /// the half-open range [start, end): a zero-length clip is never active.
    public static func activeClips(at timeUs: Int64, in document: AVIRATimelineDocument) -> [AVIRATimelineClip] {
        document.tracks.flatMap { track in
            track.clips.filter { clip in
                clip.durationUs > 0 && timeUs >= clip.startUs && timeUs < clipEndUs(clip)
            }
        }
    }

    /// Identifiers of clips active at a given instant, for viewport highlighting.
    public static func activeClipIDs(at timeUs: Int64, in document: AVIRATimelineDocument) -> [String] {
        activeClips(at: timeUs, in: document).map(\.id)
    }

    /// The next clip boundary strictly after `timeUs`, or nil at/past the end.
    /// Useful for stepping through edit points.
    public static func nextBoundary(after timeUs: Int64, in document: AVIRATimelineDocument) -> Int64? {
        let boundaries = document.tracks.flatMap { track in
            track.clips.flatMap { [$0.startUs, clipEndUs($0)] }
        }
        return boundaries.filter { $0 > timeUs }.min()
    }

    /// Clamps a seek target into [0, duration].
    public static func clampedSeekTarget(_ timeUs: Int64, durationUs: Int64) -> Int64 {
        min(max(0, timeUs), max(0, durationUs))
    }

    /// True when the clip is a media-backed clip (video or audio) rather than
    /// text or placeholder geometry.
    public static func isPlayableMediaClip(_ clip: AVIRATimelineClip) -> Bool {
        clip.kind == .video || clip.kind == .audio
    }

    /// Source start used for playback: clips can omit `sourceStartUs`; playback
    /// then starts at the beginning of the source.
    public static func sourceStartUs(of clip: AVIRATimelineClip) -> Int64 {
        max(0, clip.sourceStartUs ?? 0)
    }

    /// Formats a microsecond timestamp as `MM:SS.mmm` or `H:MM:SS.mmm`.
    public static func timecodeString(microseconds: Int64) -> String {
        let totalSeconds = Double(max(0, microseconds)) / 1_000_000
        let hours = Int(totalSeconds) / 3600
        let minutes = (Int(totalSeconds) % 3600) / 60
        let seconds = Int(totalSeconds) % 60
        let milliseconds = Int((totalSeconds - Double(Int(totalSeconds))) * 1000)
        if hours > 0 {
            return String(format: "%d:%02d:%02d.%03d", hours, minutes, seconds, milliseconds)
        }
        return String(format: "%02d:%02d.%03d", minutes, seconds, milliseconds)
    }

    /// Ordered clips of any kind on a track, sorted by start time.
    public static func sortedClips(on track: AVIRATimelineTrack) -> [AVIRATimelineClip] {
        track.clips
            .filter { $0.durationUs > 0 }
            .sorted { lhs, rhs in
                lhs.startUs == rhs.startUs ? lhs.id < rhs.id : lhs.startUs < rhs.startUs
            }
    }

    /// Ordered media clips on a track, sorted by start time.
    public static func sortedMediaClips(on track: AVIRATimelineTrack) -> [AVIRATimelineClip] {
        track.clips
            .filter { isPlayableMediaClip($0) && $0.durationUs > 0 }
            .sorted { lhs, rhs in
                lhs.startUs == rhs.startUs ? lhs.id < rhs.id : lhs.startUs < rhs.startUs
            }
    }

    /// Detects overlapping clip ranges on a single track. Returns the ids of
    /// the later (losing) clips in each overlapping pair.
    public static func overlappingClipIDs(on track: AVIRATimelineTrack) -> [String] {
        let sorted = sortedMediaClips(on: track)
        var overlaps: [String] = []
        var index = 1
        while index < sorted.count {
            let previous = sorted[index - 1]
            let current = sorted[index]
            if current.startUs < clipEndUs(previous) {
                overlaps.append(current.id)
            }
            index += 1
        }
        return overlaps
    }
}
