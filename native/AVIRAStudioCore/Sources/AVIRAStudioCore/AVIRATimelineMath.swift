import Foundation

// Pure, side-effect-free timeline mathematics shared by playback, proxy, and
// export. These helpers never touch AVFoundation so they can be validated on
// any platform.

public enum AVIRATimelineMath {

    /// Minimum document duration: one second, matching project creation.
    public static let minimumDurationUs: Int64 = 1_000_000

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

    /// Latest clip end, floored at one second. Adding media beyond the previous
    /// duration extends the project; removing the longest clip shrinks it.
    public static func recomputeDurationUs(of document: AVIRATimelineDocument) -> Int64 {
        max(minimumDurationUs, totalDurationUs(of: document))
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

    /// Source time corresponding to a timeline instant for a clip.
    public static func sourceTimeUs(of clip: AVIRATimelineClip, atTimelineTime timeUs: Int64) -> Int64 {
        max(0, timeUs - clip.startUs + sourceStartUs(of: clip))
    }

    /// True when the track is not hidden.
    public static func isTrackVisible(_ track: AVIRATimelineTrack) -> Bool {
        !track.hidden
    }

    /// A solo on any audio track mutes all non-solo audio tracks.
    public static func isTrackAudible(_ track: AVIRATimelineTrack, allTracks: [AVIRATimelineTrack]) -> Bool {
        guard track.kind == .audio else { return true }
        if track.muted { return false }
        let anySolo = allTracks.contains { $0.kind == .audio && $0.solo }
        return !anySolo || track.solo
    }

    /// First clip on a track active at an instant, optionally honoring hidden
    /// and mute/solo track controls. Twin of TypeScript `getActiveClip`.
    public static func activeClip(
        on track: AVIRATimelineTrack?,
        at timeUs: Int64,
        allTracks: [AVIRATimelineTrack]? = nil,
        respectTrackControls: Bool = false
    ) -> AVIRATimelineClip? {
        guard let track else { return nil }
        if respectTrackControls {
            if track.hidden { return nil }
            if track.kind == .audio, let allTracks, !isTrackAudible(track, allTracks: allTracks) {
                return nil
            }
        }
        return track.clips.first { timeUs >= $0.startUs && timeUs < $0.startUs + $0.durationUs }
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

    /// Snaps a candidate timeline position to the nearest semantic target.
    /// Targets: 0 (start), playhead, and every other clip's start/end on all tracks.
    /// Returns the clamped, frame-snapped position, or the original candidate if
    /// no target is within `thresholdUs`.
    public static func snapPositionUs(
        _ candidateUs: Int64,
        excludingClipId: String? = nil,
        in document: AVIRATimelineDocument,
        playheadUs: Int64,
        thresholdUs: Int64 = 150_000
    ) -> Int64 {
        var targets: [Int64] = [0, playheadUs]
        for track in document.tracks {
            for clip in track.clips where clip.id != excludingClipId {
                targets.append(clip.startUs)
                targets.append(clip.startUs + clip.durationUs)
            }
        }
        var bestTarget = candidateUs
        var bestDistance = thresholdUs
        for target in targets {
            let distance = abs(candidateUs - target)
            if distance < bestDistance {
                bestDistance = distance
                bestTarget = target
            }
        }
        let clamped = max(0, bestTarget)
        return document.projectTimebase.snapToFrameUs(clamped)
    }
}
