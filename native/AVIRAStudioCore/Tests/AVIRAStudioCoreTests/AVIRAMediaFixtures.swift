import Foundation
import AVFoundation
import CoreVideo
@testable import AVIRAStudioCore

/// Synthetic media generation for the native pipeline tests. Fixtures are
/// written to per-test temporary directories and removed by the tests.
enum AVIRAMediaFixtures {

    /// Renders a solid-color H.264 QuickTime movie.
    static func makeVideo(
        seconds: Double = 2.0,
        width: Int = 320,
        height: Int = 240,
        fps: Int = 30,
        red: UInt8 = 90,
        green: UInt8 = 60,
        blue: UInt8 = 200
    ) async throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("avira-fixtures-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("fixture-\(UUID().uuidString).mov")

        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let frameCount = Int((seconds * Double(fps)).rounded())
        for frame in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            var pixelBuffer: CVPixelBuffer?
            CVPixelBufferCreate(
                kCFAllocatorDefault,
                width,
                height,
                kCVPixelFormatType_32ARGB,
                nil,
                &pixelBuffer
            )
            guard let buffer = pixelBuffer else {
                throw CocoaError(.coderInvalidValue)
            }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                let byteCount = CVPixelBufferGetDataSize(buffer)
                memset(base, 0, byteCount)
                let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
                var row = base.assumingMemoryBound(to: UInt32.self)
                for _ in 0..<height {
                    var column = row
                    for _ in 0..<width {
                        // 32ARGB byte order: alpha, red, green, blue.
                        column.pointee = UInt32(255) << 24
                            | UInt32(red) << 16
                            | UInt32(green) << 8
                            | UInt32(blue)
                        column += 1
                    }
                    row += bytesPerRow / 4
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            let presented = adaptor.append(
                buffer,
                withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps))
            )
            guard presented else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
        }
        input.markAsFinished()
        try await finishWriting(writer: writer)
        return url
    }

    /// Renders a 440 Hz sine-wave PCM .caf audio file.
    static func makeAudio(seconds: Double = 2.0) async throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("avira-fixtures-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("fixture-\(UUID().uuidString).caf")

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let format = file.processingFormat
        let totalFrames = AVAudioFrameCount(seconds * 44_100)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: totalFrames) else {
            throw CocoaError(.coderInvalidValue)
        }
        buffer.frameLength = min(totalFrames, buffer.frameCapacity)
        if let channel = buffer.int16ChannelData?[0] {
            for frame in 0..<Int(buffer.frameLength) {
                let t = Double(frame) / 44_100.0
                let sample = sin(2.0 * Double.pi * 440.0 * t) * 0.35
                let scaled = sample * Double(Int16.max)
                let clamped = max(Double(Int16.min), min(Double(Int16.max), scaled))
                channel[frame] = Int16(clamped)
            }
        }
        try file.write(from: buffer)
        return url
    }

    private static func finishWriting(writer: AVAssetWriter) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            writer.finishWriting {
                switch writer.status {
                case .completed:
                    continuation.resume()
                default:
                    continuation.resume(throwing: writer.error ?? CocoaError(.fileWriteUnknown))
                }
            }
        }
    }
}

/// Resolver that maps clip ids or asset ids to fixture URLs.
struct AVIRAFixtureResolver: AVIRAMediaSourceResolving {
    var urlsByClipID: [String: URL] = [:]
    var urlsByAssetID: [String: URL] = [:]
    var urlsBySourceURI: [String: URL] = [:]

    init() {}

    func resolvePlayableURL(for clip: AVIRATimelineClip, in document: AVIRATimelineDocument) -> URL? {
        if let url = urlsByClipID[clip.id] { return url }
        if let assetID = clip.assetId, let url = urlsByAssetID[assetID] { return url }
        if let uri = clip.sourceUri, let url = urlsBySourceURI[uri] { return url }
        return nil
    }
}

enum AVIRATestDocuments {

    static func document(
        title: String = "Test Project",
        canvasWidth: Int = 640,
        canvasHeight: Int = 480,
        frameRate: Int = 30
    ) throws -> AVIRATimelineDocument {
        let videoTrack = AVIRATimelineTrack(
            id: UUID().uuidString.lowercased(),
            name: "Video 1",
            kind: .video
        )
        let audioTrack = AVIRATimelineTrack(
            id: UUID().uuidString.lowercased(),
            name: "Audio 1",
            kind: .audio
        )
        let settings = AVIRAProjectSettings(
            canvas: AVIRACanvas(width: canvasWidth, height: canvasHeight),
            frameRate: frameRate,
            timebase: try AVIRATimebase(num: frameRate, den: 1),
            workingColorSpace: "rec709",
            audioSampleRate: 48_000,
            audioChannels: 2
        )
        return AVIRATimelineDocument(
            id: UUID().uuidString.lowercased(),
            title: title,
            durationUs: 0,
            playheadUs: 0,
            tracks: [videoTrack, audioTrack],
            assets: [],
            markers: [],
            selection: AVIRATimelineSelection(),
            revision: 0,
            settings: settings
        )
    }

    static func clip(
        id: String = UUID().uuidString.lowercased(),
        kind: AVIRAClipKind,
        name: String = "Clip",
        assetID: String? = nil,
        startUs: Int64,
        durationUs: Int64,
        sourceStartUs: Int64? = 0
    ) -> AVIRATimelineClip {
        AVIRATimelineClip(
            id: id,
            kind: kind,
            name: name,
            assetId: assetID,
            sourceStartUs: sourceStartUs,
            startUs: startUs,
            durationUs: durationUs
        )
    }
}
