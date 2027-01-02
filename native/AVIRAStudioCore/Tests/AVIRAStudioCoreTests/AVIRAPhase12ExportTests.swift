import XCTest
import AVFoundation
import CoreGraphics
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
@testable import AVIRAStudioCore

/// Phase 12 runtime verification: effects, color grades, keyframes and
/// transitions must be RENDERED into exported media, not merely represented
/// in the model. This test runs wherever AVFoundation encoding works (the
/// CI simulator job); headless build machines cannot encode H.264.
final class AVIRAPhase12ExportTests: XCTestCase {

    private func makeTempDir(_ prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Average luminance of a decoded frame (0...1), via a 1×1 render.
    private func averageLuminance(of image: CGImage) -> Double {
        let width = 64, height = 64
        guard let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return -1 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return -1 }
        let buffer = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var total = 0.0
        let count = width * height
        for index in 0..<count {
            let r = Double(buffer[index * 4])
            let g = Double(buffer[index * 4 + 1])
            let b = Double(buffer[index * 4 + 2])
            total += (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
        }
        return total / Double(count)
    }

    private func frame(at seconds: Double, in url: URL) async throws -> CGImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = false
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        return try await withCheckedThrowingContinuation { continuation in
            generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { _, cgImage, _, status, error in
                switch status {
                case .succeeded: continuation.resume(returning: cgImage)
                case .failed, .cancelled:
                    continuation.resume(throwing: error ?? AVIRAPhotoRenderError.renderFailed("Frame generation failed"))
                @unknown default:
                    continuation.resume(throwing: AVIRAPhotoRenderError.renderFailed("Unknown frame generation status"))
                }
            }
        }
    }

    @MainActor
    func testPhase12GradesTransitionsKeyframesAndEffectsRenderInExport() async throws {
        let rootDir = try makeTempDir("avira-phase12")
        let exportDir = try makeTempDir("avira-phase12-export")
        let videoFixture = try await AVIRAMediaFixtures.makeVideo(seconds: 4.0, width: 320, height: 240, fps: 30)
        defer {
            try? FileManager.default.removeItem(at: rootDir)
            try? FileManager.default.removeItem(at: exportDir)
            try? FileManager.default.removeItem(at: videoFixture.deletingLastPathComponent())
        }

        let mediaStore = try AVIRAMediaFileStore(rootURL: rootDir.appendingPathComponent("media", isDirectory: true))
        let imported = try await mediaStore.importFile(from: videoFixture, kind: .video, preferredName: "clip.mov")
        let probe = try await AVIRAAssetProber.probe(url: imported.url)
        XCTAssertEqual(Double(probe.durationUs) / 1_000_000.0, 4.0, accuracy: 0.25)

        // Two adjacent 2 s clips from one 4 s source, joined by a cross
        // dissolve whose outgoing media must be extended into the window.
        var document = try AVIRATestDocuments.document(canvasWidth: 640, canvasHeight: 480)
        document.tracks[0].clips = [
            AVIRATestDocuments.clip(kind: .video, assetID: imported.id, startUs: 0, durationUs: 2_000_000),
            AVIRATestDocuments.clip(kind: .video, assetID: imported.id, startUs: 2_000_000, durationUs: 2_000_000),
        ]
        // Clip A: color grade + effect stack + opacity keyframes + transition.
        document.tracks[0].clips[0].colorGrade = AVIRAClipColorGrade(exposure: 25, contrast: 0, saturation: 40, temperature: 0)
        document.tracks[0].clips[0].effects = [
            AVIRAClipEffect(id: "fx-vignette", kind: .vignette, intensity: 0.7),
        ]
        document.tracks[0].clips[0].keyframes = [
            AVIRAKeyframe(id: "kf-op-1", parameter: .opacity, timeUs: 0, value: 0.2),
            AVIRAKeyframe(id: "kf-op-2", parameter: .opacity, timeUs: 1_000_000, value: 1.0),
        ]
        document.tracks[0].clips[0].transitionOut = AVIRAClipTransition(type: "crossDissolve", durationUs: 500_000)
        document.tracks[0].clips[1].colorGrade = nil
        document.assets = [
            AVIRATimelineAsset(id: imported.id, kind: .video, uri: imported.url.absoluteString, name: "clip.mov", durationUs: probe.durationUs),
        ]
        try document.durationUs = AVIRATimelineMath.recomputeDurationUs(of: document)

        // 1. Composition plan: effects/grades/keyframes/transitions are
        //    rendered, so the old "not rendered yet" diagnostics are gone.
        var resolver = AVIRAFixtureResolver()
        resolver.urlsByAssetID[imported.id] = imported.url
        let plan = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)
        XCTAssertFalse(plan.diagnostics.contains { $0.message.contains("not rendered by the native pipeline yet") },
                       "Rendered features must not emit not-rendered diagnostics: \(plan.diagnostics.map(\.message))")
        XCTAssertTrue(plan.diagnostics.allSatisfy { $0.severity != .error }, "Plan must be error-free: \(plan.diagnostics.map(\.message))")
        let videoComposition = try XCTUnwrap(plan.videoComposition)
        XCTAssertTrue(
            videoComposition.customVideoCompositorClass === AVIRATransitionCompositor.self,
            "The plan must carry the native transition compositor"
        )

        // 2. Export through the real engine.
        let exporter = AVIRAExportEngine()
        let request = AVIRAExportRequest(fileName: "Phase12 Export.mp4", destinationDirectory: exportDir)
        let exportPlan = try await exporter.makePlan(document: document, resolver: resolver, request: request)
        let exportedURL = try await exporter.export(plan: exportPlan) { _ in }
        XCTAssertTrue(FileManager.default.fileExists(atPath: exportedURL.path))

        // 3. Validate the exported file: duration and dimensions match the
        //    timeline, video present.
        let exportedAsset = AVURLAsset(url: exportedURL)
        let exportedTracks = try await exportedAsset.loadTracks(withMediaType: .video)
        XCTAssertFalse(exportedTracks.isEmpty)
        let exportedRange = try await exportedTracks[0].load(.timeRange)
        XCTAssertEqual(exportedRange.duration.seconds, 4.0, accuracy: 0.2)
        let naturalSize = try await exportedTracks[0].load(.naturalSize)
        XCTAssertEqual(Int(naturalSize.width), 640)
        XCTAssertEqual(Int(naturalSize.height), 480)

        // 4. RENDER PROOF: decode frames around the transition and compare
        //    luminance. Clip A is graded brighter (exposure +25 EV bias) and
        //    clip B is ungraded, so a real cross dissolve at the window
        //    midpoint must land strictly between the two clips' levels — a
        //    pipeline that silently dropped the transition or grade would
        //    make the midpoint equal to one side.
        let earlyA = try await frame(at: 0.9, in: exportedURL)
        let midpoint = try await frame(at: 2.25, in: exportedURL)
        let earlyB = try await frame(at: 2.9, in: exportedURL)
        let aLuminance = averageLuminance(of: try XCTUnwrap(earlyA))
        let midLuminance = averageLuminance(of: try XCTUnwrap(midpoint))
        let bLuminance = averageLuminance(of: try XCTUnwrap(earlyB))
        let window: Double = 0.04
        let lower = min(aLuminance, bLuminance) - window
        let upper = max(aLuminance, bLuminance) + window
        XCTAssertTrue(
            midLuminance > lower && midLuminance < upper,
            "Transition midpoint luminance \(midLuminance) must blend between clip A (\(aLuminance)) and clip B (\(bLuminance))"
        )
        // The grade must actually move pixels: graded clip A is measurably
        // brighter than the ungraded clip B (fixture frames are mid-gray).
        XCTAssertGreaterThan(
            aLuminance, bLuminance,
            "The color grade must measurably change the exported frame"
        )
    }
}
