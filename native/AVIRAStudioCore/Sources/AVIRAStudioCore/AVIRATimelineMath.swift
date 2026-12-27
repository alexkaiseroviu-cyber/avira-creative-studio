import Foundation

/// Pure, side-effect-free timeline mathematics shared by playback, proxy, and
/// export. These helpers never touch AVFoundation so they can be validated on
/// any platform that can build the Swift package.
public enum AVIRATimelineMath {
    /// Minimum document duration: one second, matching project creation.
    public static let minimumDurationUs: Int64 = 1_000_000

    public static func clipEndUs(_ clip: AVIRATimelineClip) -> Int64 {
        clip.startUs + max(0, clip.durationUs)
    }

    /// Furthest clip end across all tracks. Empty timelines produce 0.
    public static func totalDurationUs(of document: AVIRATimelineDocument) -> Int64 {
        document.tracks.flatMap { $0.clips.map(clipEndUs) }.max() ?? 0
    }

    /// Latest clip end, floored at one second. Adding media beyond the previous
    /// duration extends the project; removing the longest clip shrinks it.
    public static func recomputeDurationUs(of document: AVIRATimelineDocument) -> Int64 {
        max(minimumDurationUs, totalDurationUs(of: document))
    }

    /// Clips of any kind that overlap a timeline instant on the half-open
    /// range `[start, end)`. A zero-length clip is never active.
    public static func activeClips(at timeUs: Int64, in document: AVIRATimelineDocument) -> [AVIRATimelineClip] {
        document.tracks.flatMap { track in
            track.clips.filter { clip in
                clip.durationUs > 0 && timeUs >= clip.startUs && timeUs < clipEndUs(clip)
            }
        }
    }

    public static func activeClipIDs(at timeUs: Int64, in document: AVIRATimelineDocument) -> [String] {
        activeClips(at: timeUs, in: document).map(\.id)
    }

    public static func nextBoundary(after timeUs: Int64, in document: AVIRATimelineDocument) -> Int64? {
        let boundaries = document.tracks.flatMap { track in
            track.clips.flatMap { [$0.startUs, clipEndUs($0)] }
        }
        return boundaries.filter { $0 > timeUs }.min()
    }

    public static func clampedSeekTarget(_ timeUs: Int64, durationUs: Int64) -> Int64 {
        min(max(0, timeUs), max(0, durationUs))
    }

    public static func isPlayableMediaClip(_ clip: AVIRATimelineClip) -> Bool {
        clip.kind == .video || clip.kind == .audio
    }

    public static func sourceStartUs(of clip: AVIRATimelineClip) -> Int64 {
        max(0, clip.sourceStartUs ?? 0)
    }

    public static func sourceTimeUs(of clip: AVIRATimelineClip, atTimelineTime timeUs: Int64) -> Int64 {
        max(0, timeUs - clip.startUs + sourceStartUs(of: clip))
    }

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

    public static func sortedClips(on track: AVIRATimelineTrack) -> [AVIRATimelineClip] {
        track.clips
            .filter { $0.durationUs > 0 }
            .sorted { lhs, rhs in
                lhs.startUs == rhs.startUs ? lhs.id < rhs.id : lhs.startUs < rhs.startUs
            }
    }

    public static func sortedMediaClips(on track: AVIRATimelineTrack) -> [AVIRATimelineClip] {
        track.clips
            .filter { isPlayableMediaClip($0) && $0.durationUs > 0 }
            .sorted { lhs, rhs in
                lhs.startUs == rhs.startUs ? lhs.id < rhs.id : lhs.startUs < rhs.startUs
            }
    }

    /// Identifiers of later (losing) clips in each overlapping pair on a track.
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