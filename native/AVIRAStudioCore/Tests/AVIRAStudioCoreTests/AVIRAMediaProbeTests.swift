import XCTest
import AVFoundation
@testable import AVIRAStudioCore

final class AVIRAMediaProbeTests: XCTestCase {

    func testProbeVideoExtractsDurationDimensionsAndTracks() async throws {
        let videoURL = try await AVIRAMediaFixtures.makeVideo(seconds: 2.0, width: 320, height: 240)
        defer { try? FileManager.default.removeItem(at: videoURL.deletingLastPathComponent()) }

        let probe = try await AVIRAAssetProber.probe(url: videoURL)
        XCTAssertEqual(Double(probe.durationUs), 2_000_000, accuracy: 100_000)
        XCTAssertEqual(probe.width, 320)
        XCTAssertEqual(probe.height, 240)
        XCTAssertTrue(probe.hasVideo)
        XCTAssertFalse(probe.hasAudio)
        XCTAssertEqual(probe.rotationDegrees, 0)
        XCTAssertEqual(probe.displayWidth, 320)
        XCTAssertEqual(probe.displayHeight, 240)
    }

    func testProbeAudioExtractsDurationAndFlags() async throws {
        let audioURL = try await AVIRAMediaFixtures.makeAudio(seconds: 1.5)
        defer { try? FileManager.default.removeItem(at: audioURL.deletingLastPathComponent()) }

        let probe = try await AVIRAAssetProber.probe(url: audioURL)
        XCTAssertEqual(Double(probe.durationUs), 1_500_000, accuracy: 100_000)
        XCTAssertTrue(probe.hasAudio)
        XCTAssertFalse(probe.hasVideo)
        XCTAssertEqual(probe.width, 0)
        XCTAssertEqual(probe.height, 0)
    }

    func testProbeRejectsMissingAndUnreadableFiles() async throws {
        do {
            _ = try await AVIRAAssetProber.probe(url: URL(fileURLWithPath: "/nonexistent/missing.mov"))
            XCTFail("Expected an error")
        } catch {
            // AVFoundation surfaces missing files as unreadable media; both are
            // surfaced as probe failures rather than silent successes.
            XCTAssertTrue(error is AVIRAAssetProbeError)
        }

        let junkDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("avira-junk-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: junkDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: junkDirectory) }
        let junkURL = junkDirectory.appendingPathComponent("junk.mov")
        try Data("not a movie".utf8).write(to: junkURL)
        do {
            _ = try await AVIRAAssetProber.probe(url: junkURL)
            XCTFail("Expected an error for non-media data")
        } catch {
            XCTAssertTrue(error is AVIRAAssetProbeError)
        }
    }

    func testSourceRangeValidation() throws {
        let probe = AVIRAAssetProbe(
            durationUs: 2_000_000, width: 320, height: 240,
            rotationDegrees: 0, hasVideo: true, hasAudio: true
        )
        let valid = AVIRATestDocuments.clip(
            kind: .video, startUs: 0, durationUs: 2_000_000, sourceStartUs: 0
        )
        XCTAssertTrue(AVIRAAssetProber.sourceRangeIsValid(clip: valid, probe: probe))

        let overlong = AVIRATestDocuments.clip(
            kind: .video, startUs: 0, durationUs: 2_500_000, sourceStartUs: 0
        )
        XCTAssertFalse(AVIRAAssetProber.sourceRangeIsValid(clip: overlong, probe: probe))

        let startsPastEnd = AVIRATestDocuments.clip(
            kind: .video, startUs: 0, durationUs: 500_000, sourceStartUs: 1_800_000
        )
        // sourceStart + duration exceeds the probe duration, so the current prober rejects it.
        XCTAssertFalse(AVIRAAssetProber.sourceRangeIsValid(clip: startsPastEnd, probe: probe))

        let startsBeyondSource = AVIRATestDocuments.clip(
            kind: .video, startUs: 0, durationUs: 500_000, sourceStartUs: 2_400_000
        )
        XCTAssertFalse(AVIRAAssetProber.sourceRangeIsValid(clip: startsBeyondSource, probe: probe))

        let zeroLength = AVIRATestDocuments.clip(
            kind: .video, startUs: 0, durationUs: 0
        )
        XCTAssertFalse(AVIRAAssetProber.sourceRangeIsValid(clip: zeroLength, probe: probe))
    }
}
