import Foundation

public enum AVIRAProjectFactory {
    /// Creates a blank video project with text, video, and audio tracks.
    /// Duration is clamped to 1...600 seconds. Twin of `createVideoProject`.
    public static func createVideoProject(
        title: String,
        canvas: AVIRACanvas,
        frameRate: Int,
        durationSeconds: Int,
        id: String? = nil
    ) throws -> AVIRATimelineDocument {
        let clampedSeconds = min(600, max(1, durationSeconds))
        let tracks = [
            AVIRATimelineTrack(id: "track-text", name: "Text & Titles", kind: .text),
            AVIRATimelineTrack(id: "track-video", name: "Video 1", kind: .video),
            AVIRATimelineTrack(id: "track-audio", name: "Audio", kind: .audio),
        ]
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let timebase = try AVIRATimebase(num: frameRate, den: 1)
        return AVIRATimelineDocument(
            id: id ?? "project-\(Int(Date().timeIntervalSince1970 * 1000))",
            title: trimmed.isEmpty ? "Untitled video" : trimmed,
            durationUs: Int64(clampedSeconds) * 1_000_000,
            playheadUs: 0,
            tracks: tracks,
            assets: [],
            markers: [],
            selection: AVIRATimelineSelection(),
            revision: 0,
            settings: AVIRAProjectSettings(
                canvas: canvas,
                frameRate: frameRate,
                timebase: timebase
            ),
            sequences: [AVIRATimelineSequence(id: "seq-main", name: "Main", tracks: tracks)],
            activeSequenceId: "seq-main"
        )
    }
}

public enum AVIRASampleProjects {
    /// Twin of TypeScript `SAMPLE_VIDEO_PROJECT`.
    public static let intro: AVIRATimelineDocument = {
        let title = AVIRATimelineClip(
            id: "clip-title",
            kind: .text,
            name: "A.V.I.R.A. title",
            startUs: 0,
            durationUs: 5_000_000,
            color: "#F59E0B",
            text: "CREATE BEYOND THE FRAME",
            positionX: 0.5,
            positionY: 0.76,
            opacity: 1,
            keyframes: [
                AVIRAKeyframe(id: "kf-title-0", parameter: .opacity, timeUs: 0, value: 0),
                AVIRAKeyframe(id: "kf-title-1", parameter: .opacity, timeUs: 900_000, value: 1),
            ]
        )
        let intro = AVIRATimelineClip(
            id: "clip-intro",
            kind: .video,
            name: "Intro footage",
            startUs: 0,
            durationUs: 7_200_000,
            color: "#2D6CDF",
            keyframes: [
                AVIRAKeyframe(id: "kf-video-0", parameter: .positionX, timeUs: 0, value: 0.48),
                AVIRAKeyframe(id: "kf-video-1", parameter: .positionX, timeUs: 7_200_000, value: 0.52),
            ]
        )
        let broll = AVIRATimelineClip(
            id: "clip-broll",
            kind: .video,
            name: "Creative b-roll",
            startUs: 7_200_000,
            durationUs: 4_800_000,
            color: "#2D6CDF"
        )
        let audio = AVIRATimelineClip(
            id: "clip-audio",
            kind: .audio,
            name: "Atmosphere",
            startUs: 0,
            durationUs: 12_000_000,
            color: "#10B981"
        )
        let tracks = [
            AVIRATimelineTrack(id: "track-text", name: "Text & Titles", kind: .text, clips: [title]),
            AVIRATimelineTrack(id: "track-video", name: "Video 1", kind: .video, clips: [intro, broll]),
            AVIRATimelineTrack(id: "track-audio", name: "Audio", kind: .audio, clips: [audio]),
        ]
        return AVIRATimelineDocument(
            id: "project-avira-demo",
            title: "A.V.I.R.A. Intro",
            durationUs: 12_000_000,
            playheadUs: 2_000_000,
            tracks: tracks,
            assets: [],
            markers: [],
            selection: AVIRATimelineSelection(clipIds: ["clip-intro"], trackIds: ["track-video"]),
            revision: 0
        )
    }()
}